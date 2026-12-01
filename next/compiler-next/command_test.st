//! `test` (SPEC.md 14.4): the package's tests built as one program, run
//! once for each test.

use std.io.Console
use std.fs.Files
use std.process.Process
use backend.build_tests_llvm
use merge.{conflict_messages}
use command_line.{Options, LoadedProgram, load, failed, program_path}
use command_edit.json_text

/// `next test FOLDER [FILTER]` through the LLVM backend: one program of the
/// package's tests, run once for each test whose name holds FILTER; each
/// test's name, the first line of its description, and `ok` or `failed`
/// (with what the failed run printed). The exit code is 1 when a test failed.
fn run_tests_llvm(
  options: Options,
  loaded: LoadedProgram,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  match disk.make_folder(options.folder + "/.next") {
    Ok(_) => (),
    Err(problem) => return failed(messages: [problem.message], cap console),
  }
  output := options.output or { options.folder + "/.next/tests" }
  runtime := options.runtime or {
    process.variable("NEXT_RUNTIME") or "next/runtime/runtime.c"
  }
  tests := build_tests_llvm(
    packages: loaded.packages,
    filter: options.filter,
    runtime_path: runtime,
    output,
    cap disk,
    cap process,
  ) except messages { return failed(messages, cap console) }
  mut passed := 0
  mut failures := 0
  mut skipped := 0
  mut position := 0
  for case in tests {
    if options.skip.any(part -> case.name.contains(part)) {
      skipped += 1
      say_test(
        options,
        verdict: "skipped",
        name: case.name,
        description: case.description,
        output: [],
        cap console,
      )
      position += 1
      continue
    }
    match process.run(
      program: program_path(output),
      arguments: [position.text()],
      input: "",
    ) {
      Ok(finished) => if finished.code == 0 {
        passed += 1
        say_test(
          options,
          verdict: "ok",
          name: case.name,
          description: case.description,
          output: [],
          cap console,
        )
      } else {
        failures += 1
        say_test(
          options,
          verdict: "failed",
          name: case.name,
          description: case.description,
          output: (finished.output + finished.errors).split("\n"),
          cap console,
        )
      },
      Err(problem) => {
        failures += 1
        say_test(
          options,
          verdict: "failed",
          name: case.name,
          description: case.description,
          output: [problem.message],
          cap console,
        )
      },
    }
    position += 1
  }
  say_summary(options, passed, failures, skipped, cap console)
  if failures > 0 {
    1
  } else {
    0
  }
}

/// `next test FOLDER [FILTER]`: the package's tests.
pub fn command(
  options: Options,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  loaded := load(options, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  held := conflict_messages(loaded.packages)
  if held.len() > 0 {
    return failed(messages: held, cap console)
  }
  run_tests_llvm(options, loaded, cap console, cap disk, cap process)
}

/// Says how a test went: its name, the first line of its description and
/// its verdict, then what a failed run printed; with `--json`, one object.
fn say_test(
  options: Options,
  verdict, name: String,
  description, output: List[String],
  cap console: Console,
) {
  mut lines: List[String] = []
  for line in output {
    if line != "" {
      mut lines.push(line)
    }
  }
  if options.flags.contains("--json") {
    mut texts: List[String] = []
    for line in lines {
      mut texts.push(json_text(line))
    }
    console.print(
      "{\"test\": "
        + json_text(name)
        + ", \"description\": "
        + json_text(description.get(0) or "")
        + ", \"verdict\": "
        + json_text(verdict)
        + ", \"output\": ["
        + join(parts: texts, separator: ", ")
        + "]}",
    )
    return
  }
  title := match description.get(0) {
    Some(line) => name + ": " + line,
    None => name,
  }
  shown := if verdict == "ok" {
    "ok      "
  } else if verdict == "failed" {
    "failed  "
  } else {
    "skipped "
  }
  console.print(shown + title)
  for line in lines {
    console.print("          " + line)
  }
}

/// The counts of a run.
fn say_summary(
  options: Options,
  passed, failures, skipped: Int,
  cap console: Console,
) {
  if options.flags.contains("--json") {
    console.print(
      "{\"passed\": "
        + passed.text()
        + ", \"failed\": "
        + failures.text()
        + ", \"skipped\": "
        + skipped.text()
        + "}",
    )
    return
  }
  summary := passed.text() + " passed, " + failures.text() + " failed"
  if skipped > 0 {
    console.print(summary + ", " + skipped.text() + " skipped")
  } else {
    console.print(summary)
  }
}
