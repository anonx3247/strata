//! `test` (SPEC.md 14.4): the package's tests built as one program, run
//! once for each test, through LLVM or the lab backend.

use core.interim.{print_line, run_program, environment_variable, make_folder}

use lab_backend.{emit_tests}

use backend.{build_tests_llvm}

use command_line.{Options, LoadedProgram, load, failed, program_path, problem_messages}

use command_build.{build_lab}

use command_edit.{json_text}

/// `next test FOLDER [FILTER]` through the LLVM backend: one program of the
/// package's tests, run once for each test whose name holds FILTER; each
/// test's name, the first line of its description, and `ok` or `failed`
/// (with what the failed run printed). The exit code is 1 when a test failed.
fn run_tests_llvm(_options: Options, _loaded: LoadedProgram) -> Int {
  match make_folder(_options.folder + "/.next") {
    Ok(_) => (),
    Err(problem) => return failed([problem]),
  }
  output := _options.output or { _options.folder + "/.next/tests" }
  runtime := _options.runtime or { environment_variable("NEXT_RUNTIME") or "next/runtime/runtime.c" }
  tests := build_tests_llvm(_loaded.packages, _options.filter, runtime, output) except messages {
    return failed(messages)
  }
  mut passed := 0
  mut failures := 0
  mut skipped := 0
  mut position := 0
  for case in tests {
    if _options.skip.any(part -> contains(case.name, part)) {
      skipped += 1
      say_test(_options, "skipped", case.name, case.description, [])
      position += 1
      continue
    }
    match run_program(program_path(output), [Display.text(position)], "") {
      Ok(finished) => if finished.0 == 0 {
        passed += 1
        say_test(_options, "ok", case.name, case.description, [])
      } else {
        failures += 1
        say_test(_options, "failed", case.name, case.description, split(finished.1 + finished.2, "\n"))
      },
      Err(problem) => {
        failures += 1
        say_test(_options, "failed", case.name, case.description, [problem])
      },
    }
    position += 1
  }
  say_summary(_options, passed, failures, skipped)
  if failures > 0 {
    1
  } else {
    0
  }
}

/// `next test FOLDER [FILTER]`: builds a program of the package's tests,
/// runs it once for each test whose name holds FILTER, and prints each
/// test's name, the first line of its description, and `ok` or `failed`
/// (with what the failed run printed). The exit code is 1 when a test
/// failed.
fn run_tests(_options: Options, _loaded: LoadedProgram) -> Int {
  tests := emit_tests(_loaded.packages, _options.filter) except problems {
    return failed(problem_messages(_loaded, problems))
  }
  match make_folder(_options.folder + "/.next") {
    Ok(_) => (),
    Err(problem) => return failed([problem]),
  }
  output := _options.output or { _options.folder + "/.next/tests" }
  match build_lab(tests.text, output) {
    Ok(_) => (),
    Err(messages) => return failed(messages),
  }
  mut passed := 0
  mut failures := 0
  mut position := 0
  for case in tests.tests {
    match run_program(program_path(output), [Display.text(position)], "") {
      Ok(finished) => if finished.0 == 0 {
        passed += 1
        say_test(_options, "ok", case.name, case.description, [])
      } else {
        failures += 1
        say_test(_options, "failed", case.name, case.description, split(finished.1 + finished.2, "\n"))
      },
      Err(problem) => {
        failures += 1
        say_test(_options, "failed", case.name, case.description, [problem])
      },
    }
    position += 1
  }
  say_summary(_options, passed, failures, 0)
  if failures > 0 {
    1
  } else {
    0
  }
}

/// `next test FOLDER [FILTER]`: the package's tests, through LLVM with
/// `--backend llvm`, else through the lab backend.
pub fn command(_options: Options) -> Int {
  loaded := load(_options) except messages {
    return failed(messages)
  }
  if _options.backend == "llvm" {
    return run_tests_llvm(_options, loaded)
  }
  run_tests(_options, loaded)
}

/// Says how a test went: its name, the first line of its description and
/// its verdict, then what a failed run printed; with `--json`, one object.
fn say_test(_options: Options, _verdict: String, _name: String, _description: List[String], _output: List[String]) {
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
    print_line(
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
  print_line(shown + title)
  for line in lines {
    print_line("          " + line)
  }
}

/// The counts of a run.
fn say_summary(_options: Options, _passed: Int, _failures: Int, _skipped: Int) {
  if contains(_options.flags, "--json") {
    print_line(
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
    print_line(summary + ", " + Display.text(_skipped) + " skipped")
  } else {
    print_line(summary)
  }
}
