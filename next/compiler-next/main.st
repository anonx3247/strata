//! The `next` command: checks a package of the new language, builds and runs it through LLVM, runs its tests, proves it, and writes its stored form.

use std.io.{Console}

use std.fs.{Files}

use std.process.{Process}

use files.{SourcePackage, SourceModule, read_package}

use program.{WrittenPackage, WrittenPackageModule, Package, Problem}

use lex.{lex, line_column}

use parse.{parse_module}

use elaborate.{elaborate_package}

use backend.{build_llvm, build_tests_llvm}

use verify_command.{verify_packages}

/// A command line: `next COMMAND FOLDER [FILTER] [-o OUTPUT] [--core FOLDER]
/// [--std FOLDER] [-- ARGUMENTS]`.
type Options = {
  command: String,
  folder: String,
  output: Option[String],
  core: Option[String],
  std: Option[String],
  /// The C runtime's source.
  runtime: Option[String],
  filter: String,
  /// Tests left out of a run: those whose names hold one of these.
  skip: List[String],
  rest: List[String],
}

/// A loaded program: core, std when it is there, and the program's package,
/// as read and as stored.
type Loaded = { sources: List[SourcePackage], packages: List[Package] }

fn main(cap console: Console, cap files: Files, cap process: Process) -> Int {
  options := parse_options(process.arguments()) except problem {
    return failed(["next: " + problem, usage()], cap console)
  }
  loaded := load(options, cap files, cap process) except messages {
    return failed(messages, cap console)
  }
  if options.command == "check" {
    return 0
  }
  if options.command == "test" {
    return run_tests(options, loaded, cap console, cap files, cap process)
  }
  if options.command == "verify" {
    return verify_packages(loaded.packages, options.folder, options.rest)
  }
  if options.command == "dump" {
    return match files.write(options.output or "stored.txt", debug(loaded.packages)) {
      Ok(_) => 0,
      Err(problem) => failed([problem.message], cap console),
    }
  }
  build_and_run(options, loaded, cap console, cap files, cap process)
}

/// `next test FOLDER [FILTER]`: one program of the
/// package's tests, run once for each test whose name holds FILTER; each
/// test's name, the first line of its description, and `ok` or `failed`
/// (with what the failed run printed). The exit code is 1 when a test failed.
fn run_tests(_options: Options, _loaded: Loaded, cap console: Console, cap files: Files, cap process: Process) -> Int {
  match files.make_folder(_options.folder + "/.next") {
    Ok(_) => (),
    Err(problem) => return failed([problem.message], cap console),
  }
  output := _options.output or { _options.folder + "/.next/tests" }
  runtime := _options.runtime or { process.variable("NEXT_RUNTIME") or "next/runtime/runtime.c" }
  tests := build_tests_llvm(_loaded.packages, _options.filter, runtime, output, cap files, cap process) except messages {
    return failed(messages, cap console)
  }
  mut passed := 0
  mut failures := 0
  mut skipped := 0
  mut position := 0
  for case in tests {
    title := match get(case.description, 0) {
      Some(line) => case.name + ": " + line,
      None => case.name,
    }
    if _options.skip.any(part -> contains(case.name, part)) {
      skipped += 1
      console.print("skipped " + title)
      position += 1
      continue
    }
    match process.run(program_path(output), [Display.text(position)], "") {
      Ok(finished) => if finished.code == 0 {
        passed += 1
        console.print("ok      " + title)
      } else {
        failures += 1
        console.print("failed  " + title)
        for line in split(finished.output + finished.errors, "\n") {
          if line != "" {
            console.print("          " + line)
          }
        }
      },
      Err(problem) => {
        failures += 1
        console.print("failed  " + title)
        console.print("          " + problem.message)
      },
    }
    position += 1
  }
  summary := Display.text(passed) + " passed, " + Display.text(failures) + " failed"
  if skipped > 0 {
    console.print(summary + ", " + Display.text(skipped) + " skipped")
  } else {
    console.print(summary)
  }
  if failures > 0 {
    1
  } else {
    0
  }
}

/// `build` and `run`: the executable `output`, beside its LLVM IR `output.ll`.
fn build_and_run(_options: Options, _loaded: Loaded, cap console: Console, cap files: Files, cap process: Process) -> Int {
  if _options.command != "build" && _options.command != "run" {
    return failed(["next: no command `" + _options.command + "`", usage()], cap console)
  }
  output := _options.output or {
    match files.make_folder(_options.folder + "/.next") {
      Ok(_) => (),
      Err(problem) => return failed([problem.message], cap console),
    }
    _options.folder + "/.next/program"
  }
  runtime := _options.runtime or { process.variable("NEXT_RUNTIME") or "next/runtime/runtime.c" }
  match build_llvm(_loaded.packages, runtime, output, cap files, cap process) {
    Ok(_) => (),
    Err(messages) => return failed(messages, cap console),
  }
  if _options.command == "build" {
    return 0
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

/// A path the system runs as a program: one with no `/` is in this folder.
fn program_path(_output: String) -> String {
  if contains(_output, "/") {
    _output
  } else {
    "./" + _output
  }
}

/// A program's exit code as this one's: 1 for one outside 0 to 255.
fn exit_code(_code: Int) -> Int {
  if _code >= 0 && _code <= 255 {
    _code
  } else {
    1
  }
}

/// Prints a captured output, line by line, without the empty line after its
/// last newline.
fn print_lines(_output: String, cap console: Console) {
  lines := split(_output, "\n")
  mut index := 0
  while index < len(lines) {
    if index + 1 < len(lines) || lines[index] != "" {
      console.print(lines[index])
    }
    index += 1
  }
}

/// `print_lines` on standard error.
fn print_error_lines(_output: String, cap console: Console) {
  lines := split(_output, "\n")
  mut index := 0
  while index < len(lines) {
    if index + 1 < len(lines) || lines[index] != "" {
      console.print_error(lines[index])
    }
    index += 1
  }
}

fn parse_options(_arguments: List[String]) -> Result[Options, String] {
  mut command := ""
  mut folder := ""
  mut output: Option[String] = None
  mut core: Option[String] = None
  mut std: Option[String] = None
  mut runtime: Option[String] = None
  mut filter := ""
  mut filtered := false
  mut skip: List[String] = []
  mut rest: List[String] = []
  mut expecting := ""
  mut after_dashes := false
  for argument in _arguments {
    if after_dashes {
      mut rest.push(argument)
    } else if expecting == "-o" {
      output = Some(argument)
      expecting = ""
    } else if expecting == "--core" {
      core = Some(argument)
      expecting = ""
    } else if expecting == "--std" {
      std = Some(argument)
      expecting = ""
    } else if expecting == "--skip" {
      mut skip.push(argument)
      expecting = ""
    } else if expecting == "--backend" {
      if argument != "llvm" {
        return Err("the one backend is `llvm`, not `" + argument + "`")
      }
      expecting = ""
    } else if expecting == "--runtime" {
      runtime = Some(argument)
      expecting = ""
    } else if argument == "--" {
      after_dashes = true
    } else if argument == "-o"
      || argument == "--core"
      || argument == "--std"
      || argument == "--backend"
      || argument == "--skip"
      || argument == "--runtime" {
      expecting = argument
    } else if command == "" {
      command = argument
    } else if folder == "" {
      folder = argument
    } else if command == "verify" {
      mut rest.push(argument)
    } else if command == "test" && !filtered {
      filter = argument
      filtered = true
    } else {
      return Err("unexpected argument `" + argument + "`")
    }
  }
  if expecting != "" {
    return Err("`" + expecting + "` needs a value")
  }
  if command == "" || folder == "" {
    return Err("a command and a folder are needed")
  }
  Ok(Options { command, folder, output, core, std, runtime, filter, skip, rest })
}

/// Prints the messages on standard error; the exit code of a failure.
fn failed(_messages: List[String], cap console: Console) -> Int {
  for message in _messages {
    console.print_error(message)
  }
  1
}

fn usage() -> String {
  join(
    [
      "USAGE: next COMMAND FOLDER [-o OUTPUT] [--core FOLDER] [--std FOLDER] [-- ARGUMENTS]",
      "",
      "  check FOLDER            read the package in FOLDER (every .st file is a module, strata.toml names it),",
      "                          and print its problems as path:line:column: message",
      "  build FOLDER -o EXE     build an executable through LLVM and the C runtime (beside it EXE.ll, its LLVM text)",
      "  run FOLDER -- ARGS      build, then run with ARGS",
      "  test FOLDER [FILTER]    run the package's tests, those whose name holds FILTER: each name, its description,",
      "                          and ok or failed; exit 1 when one failed",
      "  dump FOLDER -o OUT      write the stored packages as debug text",
      "  verify FOLDER [SELECTOR] [--rung static|z3|kernel] [--require proven] [--assumed] [--times] [--scripts] [--z3 PATH]",
      "                          prove the package's obligations, or those of the definitions SELECTOR names: a line",
      "                          for each with its verdict and rung, then the count for each verdict",
      "",
      "  --core FOLDER           the folder of the package core (default: $NEXT_CORE, else next/core-next)",
      "  --std FOLDER            the folder of the package std (default: $NEXT_STD, else `std-next` beside core); left out when it is not there",
      "  --skip NAME             with `test`: leave out the tests whose names hold NAME (may be given several times)",
      "  --backend llvm          the one backend, accepted for the scripts of older compilers",
      "  --runtime FILE          the C runtime's source (default: $NEXT_RUNTIME, else next/runtime/runtime.c)",
    ],
    "\n",
  )
}

/// Reads and stores core, then std when its folder is there, then the
/// program's package against them.
fn load(_options: Options, cap files: Files, cap process: Process) -> Result[Loaded, List[String]] {
  core_folder := _options.core or { process.variable("NEXT_CORE") or "next/core-next" }
  core_source := read_package(core_folder, Some("core"), cap files) except problem {
    return Err([problem])
  }
  core := stored_package(core_source, [])!
  mut sources: List[SourcePackage] = [core_source]
  mut packages: List[Package] = [core]
  if _options.command == "verify" && _options.folder == core_folder {
    return Ok(Loaded { sources, packages })
  }
  std_folder := _options.std or {
    process.variable("NEXT_STD") or beside(core_folder, "std-next")
  }
  if files.is_folder(std_folder) {
    std_source := read_package(std_folder, Some("std"), cap files) except problem {
      return Err([problem])
    }
    std_package := stored_package(std_source, [core])!
    mut sources.push(std_source)
    mut packages.push(std_package)
    if _options.command == "verify" && _options.folder == std_folder {
      return Ok(Loaded { sources, packages })
    }
  }
  source := read_package(_options.folder, None, cap files) except problem {
    return Err([problem])
  }
  match stored_package(source, packages) {
    Ok(package) => Ok(Loaded {
      sources: sources + [source],
      packages: packages + [package],
    }),
    Err(messages) => Err(messages),
  }
}

/// The folder `name` beside the folder at `path`.
fn beside(_path: String, _name: String) -> String {
  slice(_path, 0, name_start(_path)) + _name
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
            folder: module.folder,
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
