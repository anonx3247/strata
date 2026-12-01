//! `test` (SPEC.md 14.4): the package's tests built as one program, run
//! once for each test.

use std.io.{Console}

use std.fs.{Files}

use std.process.{Process}

use backend.{build_tests_llvm}

use command_line.{Options, LoadedProgram, load, failed, program_path}

use command_edit.{json_text}

/// `next test FOLDER [FILTER]` through the LLVM backend: one program of the
/// package's tests, run once for each test whose name holds FILTER; each
/// test's name, the first line of its description, and `ok` or `failed`
/// (with what the failed run printed). The exit code is 1 when a test failed.
fn run_tests_llvm(_options: Options, _loaded: LoadedProgram, cap console: Console, cap disk: Files, cap process: Process) -> Int {
  match disk.make_folder(_options.folder + "/.next") {
    Ok(_) => (),
    Err(problem) => return failed([problem.message], cap console),
  }
  output := _options.output or { _options.folder + "/.next/tests" }
  runtime := _options.runtime or { process.variable("NEXT_RUNTIME") or "next/runtime/runtime.c" }
  tests := build_tests_llvm(_loaded.packages, _options.filter, runtime, output, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  mut passed := 0
  mut failures := 0
  mut skipped := 0
  mut position := 0
  for case in tests {
    if _options.skip.any(part -> contains(case.name, part)) {
      skipped += 1
      say_test(_options, "skipped", case.name, case.description, [], cap console)
      position += 1
      continue
    }
    match process.run(program_path(output), [Display.text(position)], "") {
      Ok(finished) => if finished.code == 0 {
        passed += 1
        say_test(_options, "ok", case.name, case.description, [], cap console)
      } else {
        failures += 1
        say_test(_options, "failed", case.name, case.description, split(finished.output + finished.errors, "\n"), cap console)
      },
      Err(problem) => {
        failures += 1
        say_test(_options, "failed", case.name, case.description, [problem.message], cap console)
      },
    }
    position += 1
  }
  say_summary(_options, passed, failures, skipped, cap console)
  if failures > 0 {
    1
  } else {
    0
  }
}

/// `next test FOLDER [FILTER]`: the package's tests.
pub fn command(_options: Options, cap console: Console, cap disk: Files, cap process: Process) -> Int {
  loaded := load(_options, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  run_tests_llvm(_options, loaded, cap console, cap disk, cap process)
}

/// Says how a test went: its name, the first line of its description and
/// its verdict, then what a failed run printed; with `--json`, one object.
fn say_test(_options: Options, _verdict: String, _name: String, _description: List[String], _output: List[String], cap console: Console) {
  mut lines: List[String] = []
  for line in _output {
    if line != "" {
      mut lines.push(line)
    }
  }
  if contains(_options.flags, "--json") {
    mut texts: List[String] = []
    for line in lines {
      mut texts.push(json_text(line))
    }
    console.print(
      "{\"test\": "
        + json_text(_name)
        + ", \"description\": "
        + json_text(get(_description, 0) or "")
        + ", \"verdict\": "
        + json_text(_verdict)
        + ", \"output\": ["
        + join(texts, ", ")
        + "]}",
    )
    return
  }
  title := match get(_description, 0) {
    Some(line) => _name + ": " + line,
    None => _name,
  }
  shown := if _verdict == "ok" {
    "ok      "
  } else if _verdict == "failed" {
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
fn say_summary(_options: Options, _passed: Int, _failures: Int, _skipped: Int, cap console: Console) {
  if contains(_options.flags, "--json") {
    console.print(
      "{\"passed\": "
        + Display.text(_passed)
        + ", \"failed\": "
        + Display.text(_failures)
        + ", \"skipped\": "
        + Display.text(_skipped)
        + "}",
    )
    return
  }
  summary := Display.text(_passed) + " passed, " + Display.text(_failures) + " failed"
  if _skipped > 0 {
    console.print(summary + ", " + Display.text(_skipped) + " skipped")
  } else {
    console.print(summary)
  }
}
