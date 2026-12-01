//! `build`, `run` and `dump` (SPEC.md 14.5): the program read from its
//! module files (and text where there is no module file), and built through
//! LLVM.

use std.io.Console
use std.fs.Files
use std.process.Process
use backend.build_llvm
use proven_checks.proven_checks

use merge.{conflict_messages}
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
fn build_through_llvm(
  options: Options,
  loaded: LoadedProgram,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  if options.command != "build" && options.command != "run" {
    return mistaken(
      messages: ["next: no command `" + options.command + "`", usage()],
      cap console,
    )
  }
  output := options.output or {
    match disk.make_folder(options.folder + "/.next") {
      Ok(_) => (),
      Err(problem) => return failed(messages: [problem.message], cap console),
    }
    options.folder + "/.next/program"
  }
  runtime := options.runtime or {
    process.variable("NEXT_RUNTIME") or "next/runtime/runtime.c"
  }
  left_out: Set[String] = if options.flags.contains("--no-verify") {
    Set {}
  } else {
    proven_checks(packages: loaded.packages, folder: options.folder)
  }
  match build_llvm(
    packages: loaded.packages,
    runtime_path: runtime,
    output,
    left_out,
    cap disk,
    cap process,
  ) {
    Ok(_) => (),
    Err(messages) => return not_built(options, messages, cap console),
  }
  if options.command == "build" {
    return built(options, output, cap console)
  }
  ran := if options.reports.len() == 0 {
    process.run(
      program: program_path(output),
      arguments: options.rest,
      input: "",
    )
  } else {
    process.run(
      program: "/usr/bin/env",
      arguments: options.reports + [program_path(output)] + options.rest,
      input: "",
    )
  }
  match ran {
    Ok(finished) => {
      print_lines(output: finished.output, cap console)
      print_error_lines(output: finished.errors, cap console)
      exit_code(finished.code)
    },
    Err(problem) => failed(
      messages: [program_path(output) + ": " + problem.message],
      cap console,
    ),
  }
}

/// `next build|run|dump FOLDER`: the program built through LLVM; `run` runs
/// it then, and exits with its code; `dump` writes the stored packages as
/// debug text.
pub fn command(
  options: Options,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  loaded := load(options, cap disk, cap process) except messages {
    return not_built(options, messages, cap console)
  }
  held := conflict_messages(loaded.packages)
  if held.len() > 0 && options.command != "dump" {
    return not_built(options, messages: held, cap console)
  }
  if options.command == "dump" {
    return match disk.write(
      path: options.output or "stored.txt",
      text: loaded.packages.debug(),
    ) {
      Ok(_) => 0,
      Err(problem) => failed(messages: [problem.message], cap console),
    }
  }
  build_through_llvm(options, loaded, cap console, cap disk, cap process)
}

/// Says why the program was not built; the exit code: 4 for `run`, whose
/// own codes are its program's (SPEC.md 14.5), else 1.
fn not_built(
  options: Options,
  messages: List[String],
  cap console: Console,
) -> Int {
  say_problems(messages, json: options.flags.contains("--json"), cap console)
  if options.command == "run" {
    4
  } else {
    1
  }
}

/// Says where the program was built, with `--json`; the exit code.
fn built(options: Options, output: String, cap console: Console) -> Int {
  if options.flags.contains("--json") {
    console.print("{\"built\": " + json_text(output) + "}")
  }
  0
}
