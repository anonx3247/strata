//! `build`, `run`, `emit` and `dump` (SPEC.md 14.5): the program read
//! from its module files (and text where there is no module file), built
//! through LLVM, or through the lab backend as lab text.

use core.interim.{
  print_line,
  write_file,
  run_program,
  run_program_in,
  environment_variable,
  remove_file,
  make_folder,
  file_exists,
}

use lab_backend.{emit}

use backend.{build_llvm}

use proven_checks.{proven_checks}

use command_line.{
  Options,
  LoadedProgram,
  load,
  failed,
  mistaken,
  usage,
  name_start,
  program_path,
  exit_code,
  print_lines,
  print_error_lines,
  problem_messages,
}

use command_edit.{say_problems, json_text}

/// `build` and `run` through the LLVM backend: the executable `output`, beside its LLVM IR `output.ll`.
fn build_through_llvm(_options: Options, _loaded: LoadedProgram) -> Int {
  if _options.command != "build" && _options.command != "run" {
    return mistaken(["next: no command `" + _options.command + "` with the LLVM backend", usage()])
  }
  output := _options.output or {
    match make_folder(_options.folder + "/.next") {
      Ok(_) => (),
      Err(problem) => return failed([problem]),
    }
    _options.folder + "/.next/program"
  }
  runtime := _options.runtime or { environment_variable("NEXT_RUNTIME") or "next/runtime/runtime.c" }
  left_out := if _options.flags.contains("--no-verify") { Set {} } else { proven_checks(_loaded.packages, _options.folder) }
  match build_llvm(_loaded.packages, runtime, output, left_out) {
    Ok(_) => (),
    Err(messages) => return not_built(_options, messages),
  }
  if _options.command == "build" {
    return built(_options, output)
  }
  match run_program(program_path(output), _options.rest, "") {
    Ok(finished) => {
      print_lines(finished.1)
      print_error_lines(finished.2)
      exit_code(Int(finished.0))
    },
    Err(problem) => failed([program_path(output) + ": " + problem]),
  }
}

/// The program's lab source text.
fn lab_text(_loaded: LoadedProgram) -> Result[String, List[String]] {
  match emit(_loaded.packages) {
    Ok(text) => Ok(text),
    Err(problems) => Err(problem_messages(_loaded, problems)),
  }
}

/// Builds the lab text into the executable `output`: stored beside it as
/// `output.lab.st` and `output_lab.strata`, then built by the lab's `strata`,
/// run in the output's folder so that the file is a program of its own
/// whatever package folder is around it.
pub fn build_lab(_text: String, _output: String) -> Result[(), List[String]] {
  strata := environment_variable("NEXT_LAB_STRATA") or "strata"
  stored := _output + "_lab.strata"
  start := name_start(_output)
  folder := slice(_output, 0, start)
  name := slice(_output, start, byte_len(_output))
  match write_file(_output + ".lab.st", _text) {
    Ok(_) => (),
    Err(problem) => return Err([problem]),
  }
  if file_exists(stored) {
    match remove_file(stored) {
      Ok(_) => (),
      Err(problem) => return Err([problem]),
    }
  }
  match run_program_in(
    strata,
    ["--file", name + "_lab.strata", "edit", "--as-given", "--no-search"],
    _text,
    folder,
  ) {
    Ok(finished) => if finished.0 != 0 || !file_exists(stored) {
      return Err(["the lab refused the program's lab text ("
        + _output
        + ".lab.st):", without_warnings(finished.1 + finished.2)])
    },
    Err(problem) => return Err([strata + ": " + problem]),
  }
  match run_program_in(
    strata,
    ["--file", name + "_lab.strata", "build", "--no-verify", "-o", name],
    "",
    folder,
  ) {
    Ok(finished) => if finished.0 == 0 {
      Ok(())
    } else {
      Err(["the lab did not build the program's lab text ("
        + _output
        + ".lab.st):", without_warnings(finished.1 + finished.2)])
    },
    Err(problem) => Err([strata + ": " + problem]),
  }
}

/// The lines of a lab compiler's output that are not warnings.
fn without_warnings(_output: String) -> String {
  mut kept: List[String] = []
  for line in split(_output, "\n") {
    if !starts_with(line, "warning") && line != "" {
      mut kept.push(line)
    }
  }
  join(kept, "\n")
}

/// `next build|run|emit|dump FOLDER`: the program built through LLVM with
/// `--backend llvm`, else as lab text through the lab's `strata`; `run`
/// runs it then, and exits with its code.
pub fn command(_options: Options) -> Int {
  loaded := load(_options) except messages {
    return not_built(_options, messages)
  }
  if _options.backend == "llvm" && _options.command != "dump" && _options.command != "emit" {
    return build_through_llvm(_options, loaded)
  }
  if _options.command == "dump" {
    return match write_file(_options.output or "stored.txt", debug(loaded.packages)) {
      Ok(_) => 0,
      Err(problem) => failed([problem]),
    }
  }
  text := lab_text(loaded) except messages {
    return not_built(_options, messages)
  }
  if _options.command == "emit" {
    return match _options.output {
      Some(output) => match write_file(output, text) {
        Ok(_) => 0,
        Err(problem) => failed([problem]),
      },
      None => {
        print_line(text)
        0
      },
    }
  }
  output := _options.output or {
    match make_folder(_options.folder + "/.next") {
      Ok(_) => (),
      Err(problem) => return not_built(_options, [problem]),
    }
    _options.folder + "/.next/program"
  }
  match build_lab(text, output) {
    Ok(_) => (),
    Err(messages) => return not_built(_options, messages),
  }
  if _options.command == "build" {
    return built(_options, output)
  }
  match run_program(program_path(output), _options.rest, "") {
    Ok(finished) => {
      print_lines(finished.1)
      print_error_lines(finished.2)
      exit_code(Int(finished.0))
    },
    Err(problem) => failed([program_path(output) + ": " + problem]),
  }
}

/// Says why the program was not built; the exit code: 4 for `run`, whose
/// own codes are its program's (SPEC.md 14.5), else 1.
fn not_built(_options: Options, _messages: List[String]) -> Int {
  say_problems(_messages, contains(_options.flags, "--json"))
  if _options.command == "run" {
    4
  } else {
    1
  }
}

/// Says where the program was built, with `--json`; the exit code.
fn built(_options: Options, _output: String) -> Int {
  if contains(_options.flags, "--json") {
    print_line("{\"built\": " + json_text(_output) + "}")
  }
  0
}
