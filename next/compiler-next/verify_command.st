//! `next verify DIR [SELECTOR] [--rung static|z3|kernel|1|2|3] [--require proven] [--assumed] [--cache] [--times] [--scripts] [--z3 PATH]`, and `--samples` for the prover's parts on sample terms (SPEC.md 14.4): walks each function and law of the package, sends each obligation up the ladder, prints a line for each as it is decided, then the count for each verdict. Interim: `strata.proofs` is read and written only under `--cache`, while `interim_hashes` stands in for the real hashes.

use std.fs.Files
use std.process.Process
use std.io.Console
use core.interim.{print_line, print_error_line, run_program}
use tree.{Key, Function, Extern, Impl, Requires, Ensures}
use program.Package
use command_line
use command_edit.json_text
use lower_index.{name_of, key_text}
use solver.{find_solver, default_budget}
use smt_terms.script
use facts.assertions_of
use verdict.{Static, Refuted, Unknown, NotEncoded}
use proof_cache.{empty_cache, prover_version, load, save}
use ladder.{Settings, Outcome, NotAsked}
use kernel_translate.{Translator, translator_for, prove_with}
use obligations.{Stated, LawHolds}
use prover_samples.run_samples
use verify.{Line, read_options, verify_stated, counts_of, accepted, report}
use obligation_walk.{
  Walk,
  Placed,
  start_walk,
  walk_function,
  provable,
  doubt_of,
  kernel_reason,
}

/// The milliseconds since 1970, asked of `perl`: the interim world has no clock. 0 when it can't be asked.
fn milliseconds() -> Int {
  match run_program(
    program: "/usr/bin/perl",
    arguments: [
      "-MTime::HiRes",
      "-e",
      "printf '%d', Time::HiRes::time() * 1000",
    ],
    input: "",
  ) {
    Ok(finished) => finished.1.trimmed().parse_int() or 0,
    Err(_) => 0,
  }
}

/// The name a placed function is shown by: its module's path and its own name.
fn shown_name(walk: Walk, placed: Placed) -> String {
  key := Key { module: placed.module, id: placed.function.id }
  owner := if placed.top.id == placed.function.id {
    ""
  } else {
    match placed.top.form {
      Impl { .. } => f"impl#{placed.top.id}.",
      _ => "",
    }
  }
  f"{join(parts: placed.module.path, separator: ".")}.{owner}{name_of(index: walk.logic.index, key)}"
}

/// The selector among the arguments: the first that is neither a flag nor a flag's value.
fn selector_of(_arguments: List[String]) -> Option[String] {
  mut skip := false
  for argument in _arguments {
    if skip {
      skip = false
    } else if argument == "--rung"
      || argument == "--require"
      || argument == "--z3" {
      skip = true
    } else if !argument.starts_with("--") {
      return argument
    }
  }
  None
}

/// The arguments with a rung's number written as its name.
fn with_rung_names(_arguments: List[String]) -> List[String] {
  mut named: List[String] = []
  mut after_rung := false
  for argument in _arguments {
    if after_rung && argument == "1" {
      mut named.push("static")
    } else if after_rung && argument == "2" {
      mut named.push("z3")
    } else if after_rung && argument == "3" {
      mut named.push("kernel")
    } else {
      mut named.push(argument)
    }
    after_rung = argument == "--rung"
  }
  named
}

/// Each contract of the package that is trusted and never checked: an `assumed` one, and an extern's `ensures`.
fn assumed_lines(walk: Walk, package: Package) -> List[String] {
  mut lines: List[String] = []
  for item in package.modules {
    for top in item.module.definitions {
      name := f"{join(parts: item.path.path, separator: ".")}.{name_of(index: walk.logic.index, key: Key { module: item.path, id: top.id })}"
      match top.form {
        Function { contracts, .. } => {
          for contract in contracts {
            if contract.assumed_ {
              mut lines.push(f"{name}: an assumed contract")
            }
          }
        },
        Extern { contracts, .. } => {
          for contract in contracts {
            match contract.form {
              Ensures { .. } => mut lines.push(
                f"{name}: an extern's `ensures`",
              ),
              Requires { .. } => if contract.assumed_ {
                mut lines.push(f"{name}: an assumed contract")
              },
              _ => (),
            }
          }
        },
        _ => (),
      }
    }
  }
  lines
}

/// Verifies the last of the packages, the program's own, kept in `folder`. The exit code: 0 when `verify` accepts what it found.
pub fn verify_packages(
  packages: List[Package],
  folder: String,
  arguments: List[String],
) -> Int {
  given := with_rung_names(arguments)
  if given.contains("--samples") {
    return run_samples(given)
  }
  options := read_options(given) except problem {
    print_error_line("next verify: " + problem)
    return 1
  }
  package := packages.last() or {
    print_error_line("next verify: no package")
    return 1
  }
  solver_path := find_solver(given) except problem {
    if options.rung == Some(Static) {
      ""
    } else {
      print_error_line("next verify: " + problem)
      return 1
    }
  }
  settings := Settings {
    solver: solver_path,
    budget: default_budget(),
    prover: prover_version(),
    only: options.rung,
  }
  timed := given.contains("--times")
  json := given.contains("--json")
  selector := selector_of(given)
  keeps := given.contains("--cache")
  mut cache := if keeps {
    load(folder, prover: prover_version())
  } else {
    empty_cache(prover_version())
  }
  mut walk := start_walk(packages, hashing: keeps)
  if options.list_assumed {
    for line in assumed_lines(walk, package) {
      print_line(line)
    }
  }
  mut lines: List[Line] = []
  mut translator: Option[Translator] = None
  for placed in provable(walk, package) {
    name := shown_name(walk, placed)
    wanted := match selector {
      Some(text) => name == text
        || name.ends_with("." + text)
        || name.starts_with(text + "."),
      None => true,
    }
    if wanted {
      started := if timed {
        milliseconds()
      } else {
        0
      }
      walk_function(mut walk, placed)
      stated: List[Stated] = walk.stated
      if given.contains("--scripts") {
        for asked in stated {
          mut store := walk.logic.terms
          match assertions_of(
            terms: mut store,
            facts: asked.obligation.facts,
            goal: asked.obligation.goal,
          ) {
            Ok(assertions) => print_line(
              f"; {name} node {asked.obligation.node}\n{script(terms: store, assertions)}",
            ),
            Err(_) => print_line(
              f"; {name} node {asked.obligation.node}: no script",
            ),
          }
        }
      }
      walked := if timed {
        milliseconds()
      } else {
        0
      }
      reached := verify_stated(
        settings,
        terms: mut walk.logic.terms,
        mut cache,
        stated,
      )
      mut decided: List[Line] = []
      mut asked_at := 0
      for line in reached {
        doubt := match line.outcome.verdict {
          Refuted { .. } => match walk.soft.get(asked_at) {
            Some(reason) => Some(reason),
            None => match stated.get(asked_at) {
              Some(asked) => match doubt_of(
                walk,
                obligation: asked.obligation,
              ) {
                Some(role) => Some(f"no counterexample: it rests on {role}"),
                None => None,
              },
              None => None,
            },
          },
          _ => None,
        }
        by_kernel := match stated.get(asked_at) {
          Some(asked) => asked.kind == LawHolds
            && asked.blocked == Some(kernel_reason()),
          None => false,
        }
        if by_kernel {
          found := match translator {
            Some(kept) => Some(kept),
            None => match translator_for(packages) {
              Ok(begun) => Some(begun),
              Err(_) => None,
            },
          }
          match found {
            Some(ready) => {
              mut prover := ready
              proven := prove_with(
                t: mut prover,
                key: Key { module: placed.module, id: placed.function.id },
              )
              translator = Some(prover)
              mut decided.push(
                Line {
                  ...line,
                  outcome: Outcome { verdict: proven, how: NotAsked },
                  finding: None,
                },
              )
            },
            None => mut decided.push(line),
          }
          asked_at += 1
          continue
        }
        match doubt {
          Some(reason) => mut decided.push(
            Line {
              ...line,
              outcome: Outcome {
                verdict: Unknown { reason: NotEncoded { reason } },
                how: line.outcome.how,
              },
              finding: None,
            },
          ),
          None => mut decided.push(line),
        }
        asked_at += 1
      }
      for line in decided {
        mut lines.push(line)
      }
      text := report(decided)
      for position in 0..text.len() - 1 {
        shown := text[position].replace(
          old_: key_text(Key { module: placed.module, id: placed.function.id }),
          new: name,
        )
        if json {
          node := match decided.get(position) {
            Some(line) => line.node,
            None => 0,
          }
          print_line(
            "{\"definition\": "
              + json_text(name)
              + f", \"node\": {node}, \"line\": "
              + json_text(shown)
              + "}",
          )
        } else {
          print_line(shown)
        }
      }
      if timed {
        finished := milliseconds()
        print_line(
          f"  {name}: {decided.len()} obligations, {walked - started} ms to state, {finished - walked} ms to decide",
        )
      }
    }
  }
  if keeps {
    match save(folder, cache) {
      Ok(_) => (),
      Err(problem) => print_error_line("next verify: " + problem),
    }
  }
  counts := counts_of(lines)
  if json {
    print_line(
      "{"
        + f"\"proven\": {counts.proven}, \"proven_if_they_end\": {counts.proven_if_it_ends}, \"refuted\": {counts.refuted}, \"fuzzed\": {counts.fuzzed}, \"unknown\": {counts.unknown}, \"failed_proofs\": {counts.failed_proofs}, \"accepted\": {accepted(counts, options)}"
        + "}",
    )
  } else {
    print_line(report(lines).last() or "")
  }
  if accepted(counts, options) {
    0
  } else {
    1
  }
}

/// `next verify FOLDER [SELECTOR] [--rung …] [--require proven] …`.
pub fn command(
  options: command_line.Options,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  loaded := command_line.load(options, cap disk, cap process) except messages {
    return command_line.failed(messages, cap console)
  }
  verify_packages(
    packages: loaded.packages,
    folder: options.folder,
    arguments: options.rest,
  )
}
