//! Asks Z3: one process for each query, under a budget of resource units, with named assertions so an unsat core names the facts used.

use core.interim.{run_program, environment_variable, file_exists}
use smt_terms.{Terms, Assertion, Unknown, script, reached, standing_name}

/// The resource units one query may spend: 2 000 000 unless a caller says otherwise (SPEC.md 8.2).
pub fn default_budget() -> Int where it > 0 {
  2000000
}

/// The seconds one solver process may run, whatever its budget.
fn time_limit() -> Int {
  60
}

/// The megabytes one solver process may hold: past it the solver stops and the obligation is unknown. A query on sequences can pass 3 GB well inside its budget of units.
fn memory_limit() -> Int {
  1024
}

/// The value a model gives a name, as SMT-LIB text.
pub type ModelValue = { pub name: String, pub value: String }

/// What the solver answered a query.
pub type SolverAnswer =
  | Unsatisfiable { pub core: List[String], pub units: Int }
  | Satisfiable { pub model: List[ModelValue], pub units: Int }
  | Undecided { pub reason: String, pub units: Int }
  | Failed { pub message: String }

/// A piece of the solver's output: a word, or a parenthesized group.
pub type Listed =
  | Word { pub text: String }
  | Group { pub items: List[Listed] }

/// The solver's path: after `--z3` in the arguments, else `$STRATA_Z3`, else the one installed beside `strata` (`~/.strata/lib/strata/z3`, `~/.strata/bin/z3`), else one on the PATH.
pub fn find_solver(_arguments: List[String]) -> Result[String, String] {
  mut expecting := false
  for argument in _arguments {
    if expecting {
      return Ok(argument)
    }
    expecting = argument == "--z3"
  }
  match environment_variable("STRATA_Z3") {
    Some(given) => if given != "" {
      return Ok(given)
    },
    None => (),
  }
  home := environment_variable("HOME") or ""
  for candidate in [home + "/.strata/lib/strata/z3", home + "/.strata/bin/z3"] {
    if home != "" && file_exists(candidate) {
      return Ok(candidate)
    }
  }
  for folder in (environment_variable("PATH") or "").split(":") {
    if folder != "" && file_exists(folder + "/z3") {
      return Ok(folder + "/z3")
    }
  }
  Err("no z3 was found: give its path after `--z3` or in `STRATA_Z3`")
}

/// The whole text sent for a query: options, the script of its assertions, and the questions asked after `check-sat`.
pub fn query_text(terms: Terms, assertions: List[Assertion]) -> String {
  "(set-option :produce-unsat-cores true)\n(set-option :produce-models true)\n"
    + script(terms, assertions)
    + "(check-sat)\n(get-info :reason-unknown)\n(get-unsat-core)\n(get-model)\n(get-info :rlimit)\n"
}

/// Whether a byte ends a word.
fn ends_word(_byte: u8) -> Bool {
  _byte == 40
    || _byte == 41
    || _byte == 32
    || _byte == 10
    || _byte == 9
    || _byte == 13
}

/// The offset after the word that starts at `start`: a quoted symbol up to its closing bar, a string up to its closing quote, any other word up to a space or a parenthesis.
fn word_end(text: String, start: Int where 0 <= it) -> Int
  requires start < text.byte_len()
  ensures start < it <= text.byte_len() {
  length := text.byte_len()
  first := text.byte_at(start)
  mut at := start + 1
  if first == 124 || first == 34 {
    while at < length
      decreases length - at {
      if text.byte_at(at) == first {
        if first == 34 && at + 1 < length && text.byte_at(at + 1) == 34 {
          at += 2
          continue
        }
        return at + 1
      }
      at += 1
    }
    return length
  }
  while at < length && !ends_word(text.byte_at(at))
    decreases length - at {
    at += 1
  }
  at
}

/// The solver's output as its top-level pieces, or nothing when its parentheses don't match. A `;` outside a word starts a comment, to the end of its line.
pub fn read_listed(_text: String) -> Option[List[Listed]] {
  length := _text.byte_len()
  mut open: List[List[Listed]] = []
  mut current: List[Listed] = []
  mut at := 0
  while at < length
    decreases length - at {
    byte := _text.byte_at(at)
    if byte == 40 {
      mut open.push(current)
      current = []
      at += 1
    } else if byte == 41 {
      mut outer := mut open.pop()?
      mut outer.push(Group { items: current })
      current = outer
      at += 1
    } else if ends_word(byte) {
      at += 1
    } else if byte == 59 {
      while at < length && _text.byte_at(at) != 10
        decreases length - at {
        at += 1
      }
    } else {
      end := word_end(text: _text, start: at)
      mut current.push(Word { text: _text.slice(from: at, to: end) })
      at = end
    }
  }
  if open.len() != 0 {
    return None
  }
  current
}

/// A piece of output as text again.
pub fn listed_text(_listed: Listed) -> String {
  match _listed {
    Word { text } => text,
    Group { items } => "("
      + join(parts: [listed_text(item) for item in items], separator: " ")
      + ")",
  }
}

/// A word without the bars or quotes around it.
fn bare(_word: String) -> String {
  length := _word.byte_len()
  if length >= 2 && (_word.byte_at(0) == 124 || _word.byte_at(0) == 34) {
    _word.slice(from: 1, to: length - 1)
  } else {
    _word
  }
}

/// The first word of a group, or the word itself.
fn head(_listed: Listed) -> String {
  match _listed {
    Word { text } => text,
    Group { items } => match items.first() {
      Some(Word { text }) => text,
      _ => "",
    },
  }
}

/// The piece after a group's head.
fn second(_listed: Listed) -> Option[Listed] {
  match _listed {
    Word { .. } => None,
    Group { items } => items.get(1),
  }
}

/// The names of a core: the words of the first group that is neither an answer to `get-info` nor an error.
fn core_of(_pieces: List[Listed]) -> Option[List[String]] {
  for piece in _pieces {
    match piece {
      Group { items } => {
        name := head(piece)
        if name != "error" && !name.starts_with(":") {
          mut names: List[String] = []
          for item in items {
            match item {
              Word { text } => mut names.push(bare(text)),
              Group { .. } => return None,
            }
          }
          return names
        }
      },
      Word { .. } => (),
    }
  }
  None
}

/// The values of a model: each `define-fun` of the first group that holds one, a constant's as its value, a function's as its whole definition.
fn model_of(_pieces: List[Listed]) -> Option[List[ModelValue]] {
  for piece in _pieces {
    match piece {
      Group { items } => {
        name := head(piece)
        is_model := items.all(item -> item is Group { .. })
        if name != "error" && !name.starts_with(":") && is_model {
          mut values: List[ModelValue] = []
          for item in items {
            match item {
              Group { items: parts } => if parts.len() == 5
                && head(item) == "define-fun" {
                value := if listed_text(parts[2]) == "()" {
                  listed_text(parts[4])
                } else {
                  f"{listed_text(parts[2])} {listed_text(parts[4])}"
                }
                mut values.push(
                  ModelValue { name: bare(listed_text(parts[1])), value },
                )
              },
              Word { .. } => (),
            }
          }
          return values
        }
      },
      Word { .. } => (),
    }
  }
  None
}

/// The value of an answer to `get-info`: the piece after its keyword.
fn info(pieces: List[Listed], keyword: String) -> Option[String] {
  for piece in pieces {
    if head(piece) == keyword {
      match piece {
        Group { .. } => {
          value := second(piece)?
          return bare(listed_text(value))
        },
        Word { .. } => (),
      }
    }
  }
  None
}

/// The first error among the pieces.
fn first_error(_pieces: List[Listed]) -> Option[String] {
  for piece in _pieces {
    if head(piece) == "error" {
      match piece {
        Group { .. } => {
          value := second(piece)?
          return bare(listed_text(value))
        },
        Word { .. } => (),
      }
    }
  }
  None
}

/// What a solver's output says. Anything but a whole, well-formed answer is `Failed`: an answer is never guessed.
pub fn read_answer(_output: String) -> SolverAnswer {
  pieces := read_listed(_output) or {
    return Failed { message: "the solver's output is cut: " + _output }
  }
  first := pieces.first() or {
    return Failed { message: "the solver gave no answer" }
  }
  units := (info(pieces, keyword: ":rlimit") or "").parse_int() or 0
  match first {
    Word { text } => {
      if text == "unsat" {
        return match core_of(pieces) {
          Some(core) => Unsatisfiable { core, units },
          None => Failed { message: "the solver gave `unsat` with no core" },
        }
      }
      if text == "sat" {
        return match model_of(pieces) {
          Some(model) => Satisfiable { model, units },
          None => Failed { message: "the solver gave `sat` with no model" },
        }
      }
      if text == "unknown" {
        return Undecided {
          reason: info(pieces, keyword: ":reason-unknown") or "no reason given",
          units,
        }
      }
      if text == "timeout" {
        return Undecided { reason: "time limit", units }
      }
      Failed { message: "the solver answered `" + text + "`" }
    },
    Group { .. } => Failed {
      message: first_error(
        pieces,
      ) or "the solver's answer starts with no verdict",
    },
  }
}

/// The names of the unknowns the assertions reach.
pub fn unknown_names(
  terms: Terms,
  assertions: List[Assertion],
) -> List[String] {
  marks := reached(terms, roots: [assertion.term for assertion in assertions])
  mut names: List[String] = []
  for id in 0..terms.nodes.len() {
    if marks[id] {
      match terms.nodes[id].form {
        Unknown { standing } => mut names.push(standing_name(standing)),
        _ => (),
      }
    }
  }
  names
}

/// Asks the solver at `solver` whether the assertions can all hold, in a process of its own, within `budget` resource units. A model keeps the values of the unknowns only.
pub fn ask(
  solver: String,
  terms: Terms,
  assertions: List[Assertion],
  budget: Int where it > 0,
) -> SolverAnswer {
  text := query_text(terms, assertions)
  match run_program(
    program: solver,
    arguments: [
      "-in",
      "-smt2",
      f"rlimit={budget}",
      f"-T:{time_limit()}",
      f"-memory:{memory_limit()}",
    ],
    input: text,
  ) {
    Ok(finished) => {
      (_, output, errors) := finished
      if output.trimmed() == "" {
        return Failed { message: "the solver printed nothing: " + errors }
      }
      match read_answer(output) {
        Satisfiable { model, units } => {
          names := unknown_names(terms, assertions)
          Satisfiable {
            model: model.filter(value -> names.contains(value.name)),
            units,
          }
        },
        other => other,
      }
    },
    Err(problem) => Failed { message: problem },
  }
}

/// An answer is `unsat` only when the output's first word is.
law unsatisfiable_only_when_said(output: String)
  requires read_answer(output) is Unsatisfiable { .. }
  holds match read_listed(output) {
    Some(pieces) => pieces.first() == Some(Word { text: "unsat" }),
    None => false,
  }

/// An answer is `sat` only when the output's first word is.
law satisfiable_only_when_said(output: String)
  requires read_answer(output) is Satisfiable { .. }
  holds match read_listed(output) {
    Some(pieces) => pieces.first() == Some(Word { text: "sat" }),
    None => false,
  }

/// Reading a printed piece gives the piece back.
law listed_round_trip(listed: Listed where it is Group { .. })
  holds read_listed(listed_text(listed)) == Some([listed])
