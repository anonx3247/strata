//! The `next` command: checks a package of the new language, prints it as lab code, and builds and runs it through the lab's `strata`. It has no `test` and no `dump` command yet.

use core.interim.{
  print_line,
  print_error_line,
  write_file,
  arguments,
  run_program,
  run_program_in,
  environment_variable,
  remove_file,
  make_folder,
  file_exists,
}

use files.{SourcePackage, SourceModule, read_package}

use program.{WrittenPackage, WrittenPackageModule, Package, Problem}

use lex.{lex, line_column}

use parse.{parse_module}

use elaborate.{elaborate_package}

use lab_backend.{emit}

use backend.{build_llvm}

/// A command line: `next COMMAND FOLDER [-o OUTPUT] [--core FOLDER] [--
/// ARGUMENTS]`.
type Options = {
  command: String,
  folder: String,
  output: Option[String],
  core: Option[String],
  /// `llvm` builds through the mid-level IR, LLVM and the C runtime; anything else through the lab backend.
  backend: String,
  /// The C runtime's source, for the LLVM backend.
  runtime: Option[String],
  rest: List[String],
}

/// A loaded program: core and the program's package as read, and as stored.
type Loaded = { sources: List[SourcePackage], packages: List[Package] }

fn main() -> Int {
  options := parse_options(arguments()) except problem {
    return failed(["next: " + problem, usage()])
  }
  loaded := load(options) except messages {
    return failed(messages)
  }
  if options.command == "check" {
    return 0
  }
  if options.backend == "llvm" {
    return build_through_llvm(options, loaded)
  }
  text := lab_text(loaded) except messages {
    return failed(messages)
  }
  if options.command == "emit" {
    return match options.output {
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
  if options.command != "build" && options.command != "run" {
    return failed(["next: no command `" + options.command + "`", usage()])
  }
  output := options.output or {
    match make_folder(options.folder + "/.next") {
      Ok(_) => (),
      Err(problem) => return failed([problem]),
    }
    options.folder + "/.next/program"
  }
  match build_lab(text, output) {
    Ok(_) => (),
    Err(messages) => return failed(messages),
  }
  if options.command == "build" {
    return 0
  }
  program := if contains(output, "/") {
    output
  } else {
    "./" + output
  }
  match run_program(program, options.rest, "") {
    Ok(finished) => {
      print_line(finished.1)
      print_error_line(finished.2)
      if finished.0 == 0 {
        0
      } else {
        1
      }
    },
    Err(problem) => failed([program + ": " + problem]),
  }
}

/// `build` and `run` through the LLVM backend: the executable `output`, beside its LLVM IR `output.ll`.
fn build_through_llvm(_options: Options, _loaded: Loaded) -> Int {
  if _options.command != "build" && _options.command != "run" {
    return failed(["next: no command `" + _options.command + "` with the LLVM backend", usage()])
  }
  output := _options.output or {
    match make_folder(_options.folder + "/.next") {
      Ok(_) => (),
      Err(problem) => return failed([problem]),
    }
    _options.folder + "/.next/program"
  }
  runtime := _options.runtime or { environment_variable("NEXT_RUNTIME") or "next/runtime/runtime.c" }
  match build_llvm(_loaded.packages, runtime, output) {
    Ok(_) => (),
    Err(messages) => return failed(messages),
  }
  if _options.command == "build" {
    return 0
  }
  program := if contains(output, "/") {
    output
  } else {
    "./" + output
  }
  match run_program(program, _options.rest, "") {
    Ok(finished) => {
      print_line(finished.1)
      print_error_line(finished.2)
      Int(finished.0)
    },
    Err(problem) => failed([program + ": " + problem]),
  }
}

/// Prints the messages on standard error; the exit code of a failure.
fn failed(_messages: List[String]) -> Int {
  for message in _messages {
    print_error_line(message)
  }
  1
}

fn load(_options: Options) -> Result[Loaded, List[String]] {
  core_folder := _options.core or { environment_variable("NEXT_CORE") or "next/core" }
  core_source := read_package(core_folder, Some("core")) except problem {
    return Err([problem])
  }
  core := stored_package(core_source, [])!
  source := read_package(_options.folder, None) except problem {
    return Err([problem])
  }
  match stored_package(source, [core]) {
    Ok(package) => Ok(Loaded {
      sources: [core_source, source],
      packages: [core, package],
    }),
    Err(messages) => Err(messages),
  }
}

/// Builds the lab text into the executable `output`: stored beside it as
/// `output.lab.st` and `output_lab.strata`, then built by the lab's `strata`.
fn build_lab(_text: String, _output: String) -> Result[(), List[String]] {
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

/// The byte offset after the last `/` of a path, 0 when it has none.
fn name_start(_path: String) -> Int {
  mut start := 0
  mut i := 0
  while i < byte_len(_path) {
    if Int(byte_at(_path, i)) == 47 {
      start = i + 1
    }
    i += 1
  }
  start
}

fn parse_options(_arguments: List[String]) -> Result[Options, String] {
  mut command := ""
  mut folder := ""
  mut output: Option[String] = None
  mut core: Option[String] = None
  mut backend := "lab"
  mut runtime: Option[String] = None
  mut rest: List[String] = []
  mut expecting := ""
  mut after_dashes := false
  for argument in _arguments {
    if after_dashes {
      mut rest.push(argument)
    } else if expecting == "-o" {
      output = argument
      expecting = ""
    } else if expecting == "--core" {
      core = argument
      expecting = ""
    } else if expecting == "--backend" {
      backend = argument
      expecting = ""
    } else if expecting == "--runtime" {
      runtime = argument
      expecting = ""
    } else if argument == "--" {
      after_dashes = true
    } else if argument == "-o" || argument == "--core" || argument == "--backend" || argument == "--runtime" {
      expecting = argument
    } else if command == "" {
      command = argument
    } else if folder == "" {
      folder = argument
    } else {
      return "unexpected argument `" + argument + "`"
    }
  }
  if expecting != "" {
    return "`" + expecting + "` needs a value"
  }
  if command == "" || folder == "" {
    return "a command and a folder are needed"
  }
  Options { command, folder, output, core, backend, runtime, rest }
}

fn usage() -> String {
  join(
    [
      "USAGE: next COMMAND FOLDER [-o OUTPUT] [--core FOLDER] [-- ARGUMENTS]",
      "",
      "  check FOLDER            read the package in FOLDER (every .st file is a module, strata.toml names it),",
      "                          and print its problems as path:line:column: message",
      "  emit FOLDER -o OUT.st   write the program as lab source text",
      "  build FOLDER -o EXE     build an executable, through the lab's strata",
      "  run FOLDER -- ARGS      build, then run with ARGS",
      "",
      "  --core FOLDER           the folder of the package core (default: $NEXT_CORE, else next/core)",
      "  --backend llvm          build through the mid-level IR, LLVM and the C runtime (with the core next/core-next)",
      "  --runtime FILE          the C runtime's source (default: $NEXT_RUNTIME, else next/runtime/runtime.c)",
      "  The lab's strata is $NEXT_LAB_STRATA, else `strata`.",
    ],
    "\n",
  )
}

/// The stored package of a package's texts: lexed, parsed and elaborated
/// against `dependencies`. Else every problem found, as messages.
fn stored_package(
  _source: SourcePackage,
  _dependencies: List[Package],
) -> Result[Package, List[String]] {
  mut messages: List[String] = []
  mut modules: List[WrittenPackageModule] = []
  for module in _source.modules {
    match lex(module.text) {
      Ok(tokens) => match parse_module(tokens) {
        Ok(written) => mut modules.push(
          WrittenPackageModule {
            path: module.path,
            text: module.text,
            module: written,
          },
        ),
        Err(problem) => mut messages.push(
          located(module, problem.position, problem.message),
        ),
      },
      Err(problem) => mut messages.push(
        located(module, problem.position, problem.message),
      ),
    }
  }
  if len(messages) > 0 {
    return messages
  }
  match elaborate_package(
    WrittenPackage { name: _source.name, modules },
    _dependencies,
  ) {
    Ok(package) => Ok(package),
    Err(problems) => {
      for problem in problems {
        mut messages.push(problem_text(_source, problem))
      }
      Err(messages)
    },
  }
}

/// `file:line:column: message` for a byte offset of a module's text.
fn located(_module: SourceModule, _position: Int, _message: String) -> String {
  place := line_column(_module.text, _position)
  _module.file
    + ":"
    + Display.text(place.line)
    + ":"
    + Display.text(place.column)
    + ": "
    + _message
}

/// A problem as a message at its place in its module's file.
fn problem_text(_source: SourcePackage, _problem: Problem) -> String {
  for module in _source.modules {
    if module.path == _problem.module {
      return located(module, _problem.position, _problem.message)
    }
  }
  join(_problem.module.path, ".") + ": " + _problem.message
}

/// The program's lab source text.
fn lab_text(_loaded: Loaded) -> Result[String, List[String]] {
  match emit(_loaded.packages) {
    Ok(text) => Ok(text),
    Err(problems) => {
      mut messages: List[String] = []
      for problem in problems {
        mut found := join(problem.module.path, ".") + ": " + problem.message
        for source in _loaded.sources {
          for module in source.modules {
            if module.path == problem.module {
              found = module.file + ": " + problem.message
            }
          }
        }
        mut messages.push(found)
      }
      Err(messages)
    },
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
