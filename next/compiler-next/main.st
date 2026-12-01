//! The `next` command: checks a package of the new language, prints it as lab code, builds and runs it through the lab's `strata`, runs its tests, and writes its stored form.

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
  is_folder,
}

use files.{SourcePackage, SourceModule, read_package}

use program.{WrittenPackage, WrittenPackageModule, Package, Problem}

use lex.{lex, line_column}

use parse.{parse_module}

use elaborate.{elaborate_package}

use lab_backend.{emit, emit_tests}

use backend.{build_llvm, build_tests_llvm}

use verify_command.{verify_packages}

use convert_names.{converted}

use print.{print_module_beside}

use print_scope.{default_settings, module_scope}

/// A command line: `next COMMAND FOLDER [FILTER] [-o OUTPUT] [--core FOLDER]
/// [--std FOLDER] [-- ARGUMENTS]`.
type Options = {
  command: String,
  folder: String,
  output: Option[String],
  core: Option[String],
  std: Option[String],
  /// `llvm` builds through the mid-level IR, LLVM and the C runtime; anything else through the lab backend.
  backend: String,
  /// The C runtime's source, for the LLVM backend.
  runtime: Option[String],
  filter: String,
  /// Tests left out of a run: those whose names hold one of these.
  skip: List[String],
  rest: List[String],
}

/// A loaded program: core, std when it is there, and the program's package,
/// as read and as stored.
type Loaded = { sources: List[SourcePackage], packages: List[Package] }

fn main() -> Int {
  options := parse_options(arguments()) except problem {
    return failed(["next: " + problem, usage()])
  }
  if options.command == "rename-parameters" {
    return rename_parameters(options)
  }
  loaded := load(options) except messages {
    return failed(messages)
  }
  if options.command == "check" {
    return 0
  }
  if options.command == "test" && options.backend == "llvm" {
    return run_tests_llvm(options, loaded)
  }
  if options.command == "test" {
    return run_tests(options, loaded)
  }
  if options.command == "verify" {
    return verify_packages(loaded.packages, options.folder, options.rest)
  }
  if options.backend == "llvm" && options.command != "dump" && options.command != "emit" {
    return build_through_llvm(options, loaded)
  }
  if options.command == "dump" {
    return match write_file(options.output or "stored.txt", debug(loaded.packages)) {
      Ok(_) => 0,
      Err(problem) => failed([problem]),
    }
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
  match run_program(program_path(output), options.rest, "") {
    Ok(finished) => {
      print_lines(finished.1)
      print_error_lines(finished.2)
      exit_code(Int(finished.0))
    },
    Err(problem) => failed([program_path(output) + ": " + problem]),
  }
}

/// The name of the package in a folder: its strata.toml's, else `core` or
/// `std` for a folder named after one (`core-next`, `std`).
fn folder_package(_folder: String) -> Option[String] {
  if file_exists(_folder + "/strata.toml") {
    return None
  }
  mut path := _folder
  while ends_with(path, "/") {
    path = slice(path, 0, byte_len(path) - 1)
  }
  name := slice(path, name_start(path), byte_len(path))
  if starts_with(name, "core") {
    Some("core")
  } else if starts_with(name, "std") {
    Some("std")
  } else {
    None
  }
}

/// `next rename-parameters FOLDER` (temporary): converts the package's names
/// to the naming rules (`convert_names`) and prints every module back to its
/// file, or with `-o FOLDER` to `FOLDER/MODULE.st`. Core is read alone, std
/// against core, any other package against both; the packages it is read
/// against are converted too, in memory, so calls of their functions are
/// printed by the names they will have.
fn rename_parameters(_options: Options) -> Int {
  named := folder_package(_options.folder)
  source := read_package(_options.folder, named) except problem {
    return failed([problem])
  }
  mut dependencies: List[Package] = []
  mut renamed: List[Package] = []
  if source.name != "core" {
    core_folder := _options.core or { environment_variable("NEXT_CORE") or "next/core" }
    core_source := read_package(core_folder, Some("core")) except problem {
      return failed([problem])
    }
    core := stored_package(core_source, []) except messages {
      return failed(messages)
    }
    mut dependencies.push(core)
    mut renamed.push(converted(core, []).package)
    std_folder := _options.std or {
      environment_variable("NEXT_STD") or beside(core_folder, "std")
    }
    if source.name != "std" && is_folder(std_folder) {
      std_source := read_package(std_folder, Some("std")) except problem {
        return failed([problem])
      }
      std_package := stored_package(std_source, dependencies) except messages {
        return failed(messages)
      }
      mut dependencies.push(std_package)
      mut renamed.push(converted(std_package, [core]).package)
    }
  }
  stored := stored_package(source, dependencies) except messages {
    return failed(messages)
  }
  result := converted(stored, dependencies)
  program := renamed + [result.package]
  mut written := 0
  first := get(result.package.modules, 0) or {
    return failed([_options.folder + ": no module"])
  }
  site := module_scope(first, program, default_settings())
  for module in result.package.modules {
    text := print_module_beside(site, module)
    for file in source.modules {
      if file.path == module.path {
        target := match _options.output {
          Some(folder) => folder + "/" + join(module.path.path, "__") + ".st",
          None => file.file,
        }
        if text != file.text || _options.output is Some(_) {
          match write_file(target, text) {
            Ok(_) => (),
            Err(problem) => return failed([problem]),
          }
          written += 1
        }
      }
    }
  }
  for clash in result.clashes {
    print_line("renamed: " + clash)
  }
  print_line(
    _options.folder
      + ": "
      + Display.text(result.parameters)
      + " parameters and "
      + Display.text(result.fields)
      + " fields renamed, "
      + Display.text(written)
      + " of "
      + Display.text(len(result.package.modules))
      + " files written",
  )
  0
}

/// `next test FOLDER [FILTER]` through the LLVM backend: one program of the
/// package's tests, run once for each test whose name holds FILTER; each
/// test's name, the first line of its description, and `ok` or `failed`
/// (with what the failed run printed). The exit code is 1 when a test failed.
fn run_tests_llvm(_options: Options, _loaded: Loaded) -> Int {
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
    title := match get(case.description, 0) {
      Some(line) => case.name + ": " + line,
      None => case.name,
    }
    if _options.skip.any(part -> contains(case.name, part)) {
      skipped += 1
      print_line("skipped " + title)
      position += 1
      continue
    }
    match run_program(program_path(output), [Display.text(position)], "") {
      Ok(finished) => if finished.0 == 0 {
        passed += 1
        print_line("ok      " + title)
      } else {
        failures += 1
        print_line("failed  " + title)
        for line in split(finished.1 + finished.2, "\n") {
          if line != "" {
            print_line("          " + line)
          }
        }
      },
      Err(problem) => {
        failures += 1
        print_line("failed  " + title)
        print_line("          " + problem)
      },
    }
    position += 1
  }
  summary := Display.text(passed) + " passed, " + Display.text(failures) + " failed"
  if skipped > 0 {
    print_line(summary + ", " + Display.text(skipped) + " skipped")
  } else {
    print_line(summary)
  }
  if failures > 0 {
    1
  } else {
    0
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
  match run_program(program_path(output), _options.rest, "") {
    Ok(finished) => {
      print_lines(finished.1)
      print_error_lines(finished.2)
      exit_code(Int(finished.0))
    },
    Err(problem) => failed([program_path(output) + ": " + problem]),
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
fn print_lines(_output: String) {
  lines := split(_output, "\n")
  mut index := 0
  while index < len(lines) {
    if index + 1 < len(lines) || lines[index] != "" {
      print_line(lines[index])
    }
    index += 1
  }
}

/// `print_lines` on standard error.
fn print_error_lines(_output: String) {
  lines := split(_output, "\n")
  mut index := 0
  while index < len(lines) {
    if index + 1 < len(lines) || lines[index] != "" {
      print_error_line(lines[index])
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
  mut backend := "lab"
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
      backend = argument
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
  Ok(Options { command, folder, output, core, std, backend, runtime, filter, skip, rest })
}

/// Prints the messages on standard error; the exit code of a failure.
fn failed(_messages: List[String]) -> Int {
  for message in _messages {
    print_error_line(message)
  }
  1
}

fn usage() -> String {
  join(
    [
      "USAGE: next COMMAND FOLDER [-o OUTPUT] [--core FOLDER] [--std FOLDER] [--backend llvm] [-- ARGUMENTS]",
      "",
      "  check FOLDER            read the package in FOLDER (every .st file is a module, strata.toml names it),",
      "                          and print its problems as path:line:column: message",
      "  emit FOLDER -o OUT.st   write the program as lab source text",
      "  build FOLDER -o EXE     build an executable, through the lab's strata",
      "  run FOLDER -- ARGS      build, then run with ARGS",
      "  test FOLDER [FILTER]    run the package's tests, those whose name holds FILTER: each name, its description,",
      "                          and ok or failed; exit 1 when one failed",
      "  dump FOLDER -o OUT      write the stored packages as debug text",
      "  rename-parameters FOLDER  (temporary) convert the package's names to the naming rules and print",
      "                          every module back to its file",
      "  verify FOLDER [SELECTOR] [--rung static|z3|kernel] [--require proven] [--assumed] [--times] [--scripts] [--z3 PATH]",
      "                          prove the package's obligations, or those of the definitions SELECTOR names: a line",
      "                          for each with its verdict and rung, then the count for each verdict",
      "",
      "  --core FOLDER           the folder of the package core (default: $NEXT_CORE, else next/core)",
      "  --std FOLDER            the folder of the package std (default: $NEXT_STD, else `std` beside core); left out when it is not there",
      "  --skip NAME             with `test`: leave out the tests whose names hold NAME (may be given several times)",
      "  --backend llvm          build through the mid-level IR, LLVM and the C runtime (with the core next/core-next)",
      "  --runtime FILE          the C runtime's source (default: $NEXT_RUNTIME, else next/runtime/runtime.c)",
      "  The lab's strata is $NEXT_LAB_STRATA, else `strata`.",
    ],
    "\n",
  )
}

/// Reads and stores core, then std when its folder is there, then the
/// program's package against them.
fn load(_options: Options) -> Result[Loaded, List[String]] {
  core_folder := _options.core or { environment_variable("NEXT_CORE") or "next/core" }
  core_source := read_package(core_folder, Some("core")) except problem {
    return Err([problem])
  }
  core := stored_package(core_source, [])!
  mut sources: List[SourcePackage] = [core_source]
  mut packages: List[Package] = [core]
  if _options.command == "verify" && _options.folder == core_folder {
    return Ok(Loaded { sources, packages })
  }
  std_folder := _options.std or {
    environment_variable("NEXT_STD") or beside(core_folder, "std")
  }
  if is_folder(std_folder) {
    std_source := read_package(std_folder, Some("std")) except problem {
      return Err([problem])
    }
    std_package := stored_package(std_source, [core])!
    mut sources.push(std_source)
    mut packages.push(std_package)
    if _options.command == "verify" && _options.folder == std_folder {
      return Ok(Loaded { sources, packages })
    }
  }
  source := read_package(_options.folder, None) except problem {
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

/// `next test FOLDER [FILTER]`: builds a program of the package's tests,
/// runs it once for each test whose name holds FILTER, and prints each
/// test's name, the first line of its description, and `ok` or `failed`
/// (with what the failed run printed). The exit code is 1 when a test
/// failed.
fn run_tests(_options: Options, _loaded: Loaded) -> Int {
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
    title := match get(case.description, 0) {
      Some(line) => case.name + ": " + line,
      None => case.name,
    }
    match run_program(program_path(output), [Display.text(position)], "") {
      Ok(finished) => if finished.0 == 0 {
        passed += 1
        print_line("ok      " + title)
      } else {
        failures += 1
        print_line("failed  " + title)
        for line in split(finished.1 + finished.2, "\n") {
          if line != "" {
            print_line("          " + line)
          }
        }
      },
      Err(problem) => {
        failures += 1
        print_line("failed  " + title)
        print_line("          " + problem)
      },
    }
    position += 1
  }
  print_line(Display.text(passed) + " passed, " + Display.text(failures) + " failed")
  if failures > 0 {
    1
  } else {
    0
  }
}

/// The backend's problems as messages, each after its module's file.
fn problem_messages(_loaded: Loaded, _problems: List[Problem]) -> List[String] {
  mut messages: List[String] = []
  for problem in _problems {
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
  messages
}

/// The program's lab source text.
fn lab_text(_loaded: Loaded) -> Result[String, List[String]] {
  match emit(_loaded.packages) {
    Ok(text) => Ok(text),
    Err(problems) => Err(problem_messages(_loaded, problems)),
  }
}

/// Builds the lab text into the executable `output`: stored beside it as
/// `output.lab.st` and `output_lab.strata`, then built by the lab's `strata`,
/// run in the output's folder so that the file is a program of its own
/// whatever package folder is around it.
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
