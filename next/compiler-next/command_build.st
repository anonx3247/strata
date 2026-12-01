//! `build`, `run` and `dump` (SPEC.md 14.5): the program read from its
//! module files (and text where there is no module file), and built through
//! LLVM.

use std.io.{Console}

use std.fs.{Files}

use std.process.{Process}

use backend.{build_llvm}

use proven_checks.{proven_checks}

use command_line.{
  Options,
  LoadedProgram,
  load,
  failed,
  mistaken,
  usage,
  program_path,
  exit_code,
  print_lines,
  print_error_lines,
}

use command_edit.{say_problems, json_text}

/// `build` and `run`: the executable `output`, beside its LLVM IR `output.ll`.
fn build_through_llvm(_options: Options, _loaded: LoadedProgram, cap console: Console, cap disk: Files, cap process: Process) -> Int {
  if _options.command != "build" && _options.command != "run" {
    return mistaken(["next: no command `" + _options.command + "`", usage()], cap console)
  }
  output := _options.output or {
    match disk.make_folder(_options.folder + "/.next") {
      Ok(_) => (),
      Err(problem) => return failed([problem.message], cap console),
    }
    _options.folder + "/.next/program"
  }
  runtime := _options.runtime or { process.variable("NEXT_RUNTIME") or "next/runtime/runtime.c" }
  left_out := if _options.flags.contains("--no-verify") { Set {} } else { proven_checks(_loaded.packages, _options.folder) }
  match build_llvm(_loaded.packages, runtime, output, left_out, cap disk, cap process) {
    Ok(_) => (),
    Err(messages) => return not_built(_options, messages, cap console),
  }
  if _options.command == "build" {
    return built(_options, output, cap console)
  }
  match process.run(program_path(output), _options.rest, "") {
    Ok(finished) => {
      print_lines(finished.output, cap console)
      print_error_lines(finished.errors, cap console)
      exit_code(Int(finished.code))
    },
    Err(problem) => failed([program_path(output) + ": " + problem.message], cap console),
  }
}

/// `next build|run|dump FOLDER`: the program built through LLVM; `run` runs
/// it then, and exits with its code; `dump` writes the stored packages as
/// debug text.
pub fn command(_options: Options, cap console: Console, cap disk: Files, cap process: Process) -> Int {
  loaded := load(_options, cap disk, cap process) except messages {
    return not_built(_options, messages, cap console)
  }
  if _options.command == "dump" {
    return match disk.write(_options.output or "stored.txt", debug(loaded.packages)) {
      Ok(_) => 0,
      Err(problem) => failed([problem.message], cap console),
    }
  }
  build_through_llvm(_options, loaded, cap console, cap disk, cap process)
}

/// Says why the program was not built; the exit code: 4 for `run`, whose
/// own codes are its program's (SPEC.md 14.5), else 1.
fn not_built(_options: Options, _messages: List[String], cap console: Console) -> Int {
  say_problems(_messages, contains(_options.flags, "--json"), cap console)
  if _options.command == "run" {
    4
  } else {
    1
  }
}

/// Says where the program was built, with `--json`; the exit code.
fn built(_options: Options, _output: String, cap console: Console) -> Int {
  if contains(_options.flags, "--json") {
    console.print("{\"built\": " + json_text(_output) + "}")
  }
  0
}
