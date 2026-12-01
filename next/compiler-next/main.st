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

use files.{SourcePackage}

use program.{Package, Problem}

use loading.{load_package}

use command_edit.{run_edit, run_store}

use command_view.{run_view}

use command_check.{run_check}

use print_scope.{Settings, default_settings}

use lab_backend.{emit, emit_tests}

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
  /// `llvm` builds through the mid-level IR, LLVM and the C runtime; anything else through the lab backend.
  backend: String,
  /// The C runtime's source, for the LLVM backend.
  runtime: Option[String],
  filter: String,
  /// What follows the folder: a module, a selector.
  extras: List[String],
  /// Each `--rm NAME`.
  removals: List[String],
  /// The flags that take no value, as written.
  flags: List[String],
  /// The value of each flag that takes one, by the flag.
  values: Dict[String, String],
  /// Tests left out of a run: those whose names hold one of these.
  skip: List[String],
  rest: List[String],
}

/// A loaded program: core, std when it is there, and the program's package,
/// as read and as stored.
type Loaded = { sources: List[SourcePackage], packages: List[Package] }

fn main() -> Int {
  options := parse_options(arguments()) except problem {
    return mistaken(["next: " + problem, usage()])
  }
  if options.command == "edit" || options.command == "store" || options.command == "check" {
    around := load_around(options) except messages {
      return failed(messages)
    }
    seed := options.values.get("--seed") or ""
    json := contains(options.flags, "--json")
    if options.command == "check" {
      return run_check(options.folder, around.name, around.packages, contains(options.flags, "--full"), json)
    }
    if options.command == "store" {
      return run_store(options.folder, around.name, seed, around.packages, json)
    }
    module := get(options.extras, 0) or {
      return mistaken(["next edit: which module? `next edit FOLDER MODULE < text`"])
    }
    return run_edit(options.folder, around.name, module, options.removals, seed, around.packages, json)
  }
  loaded := load(options) except messages {
    return failed(messages)
  }
  if options.command == "view" {
    return run_view(
      loaded.packages,
      get(options.extras, 0),
      level_of(options),
      kinds_of(options),
      settings_of(options),
      contains(options.flags, "--json"),
    )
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
    return mistaken(["next: no command `" + options.command + "`", usage()])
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
  mut extras: List[String] = []
  mut removals: List[String] = []
  mut flags: List[String] = []
  mut values: Dict[String, String] = Dict {}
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
    } else if expecting == "--rm" {
      mut removals.push(argument)
      expecting = ""
    } else if expecting != "" {
      mut values.insert(expecting, argument)
      expecting = ""
    } else if argument == "--" {
      after_dashes = true
    } else if argument == "-o"
      || argument == "--core"
      || argument == "--std"
      || argument == "--backend"
      || argument == "--runtime"
      || argument == "--rm"
      || argument == "--skip"
      || contains(valued_flags(), argument) {
      expecting = argument
    } else if command == "verify" && folder != "" {
      mut rest.push(argument)
    } else if starts_with(argument, "-") {
      if !contains(plain_flags(), argument) {
        return Err("no flag `" + argument + "`")
      }
      mut flags.push(argument)
    } else if command == "" {
      command = argument
    } else if folder == "" {
      folder = argument
    } else {
      mut extras.push(argument)
    }
  }
  if expecting != "" {
    return Err("`" + expecting + "` needs a value")
  }
  if command == "" || folder == "" {
    return Err("a command and a folder are needed")
  }
  Ok(Options {
    command,
    folder,
    output,
    core,
    std,
    backend,
    runtime,
    filter: get(extras, 0) or "",
    extras,
    removals,
    flags,
    values,
    skip,
    rest,
  })
}

/// The level `--level` or `-l` asks for.
fn level_of(_options: Options) -> Option[Int] {
  written := _options.values.get("--level") or (_options.values.get("-l") or "")
  if written == "0" {
    Some(0)
  } else if written == "1" {
    Some(1)
  } else if written == "2" {
    Some(2)
  } else {
    None
  }
}

/// The kinds `--kind` or `-k` asks for, comma-separated.
fn kinds_of(_options: Options) -> List[String] {
  written := _options.values.get("--kind") or (_options.values.get("-k") or "")
  if written == "" {
    []
  } else {
    split(written, ",")
  }
}

/// The reader's settings a command's flags give (SPEC.md 2.10).
fn settings_of(_options: Options) -> Settings {
  chosen := default_settings()
  Settings {
    short_option: contains(_options.flags, "--short-option"),
    short_list: contains(_options.flags, "--short-list"),
    short_result: contains(_options.flags, "--short-result"),
    types: contains(_options.flags, "--types"),
    raw_strings: contains(_options.flags, "--raw-strings"),
    core: contains(_options.flags, "--as-core"),
    conflict_blocks: chosen.conflict_blocks,
    indentation: chosen.indentation,
    width: chosen.width,
  }
}

/// The flags that take a value.
fn valued_flags() -> List[String] {
  ["--seed", "--level", "-l", "--kind", "-k", "--width", "--indent"]
}

/// The flags that take none.
fn plain_flags() -> List[String] {
  [
    "--json",
    "--full",
    "--types",
    "--as-core",
    "--proofs",
    "--short-option",
    "--short-list",
    "--short-result",
    "--raw-strings",
  ]
}

/// Prints the messages on standard error; the exit code of a mistake in the
/// command itself.
fn mistaken(_messages: List[String]) -> Int {
  for message in _messages {
    print_error_line(message)
  }
  2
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
      "  check FOLDER [--full]   read the package in FOLDER (each module from NAME.strata, or NAME.st where there",
      "                          is none) and print its problems as path:line:column: message; a stored module is",
      "                          checked again only when a stamp of its definitions no longer holds, or with --full",
      "  view FOLDER [SELECTOR]  print the package's map, a module (what `edit` reads back), or a definition;",
      "                          -l 0|1|2 (names, interfaces, everything), -k fn,type,trait,impl,law,test,extern,let;",
      "                          --types --as-core --short-option --short-list --short-result --raw-strings",
      "  edit FOLDER MODULE      the text piped in replaces or adds the definitions it gives, ids kept by name;",
      "                          --rm NAME removes a definition, --rm 'use a.b' an import; nothing is written",
      "                          when the result doesn't check",
      "  store FOLDER            store every module that is still text as its module file, as one edit",
      "  emit FOLDER -o OUT.st   write the program as lab source text",
      "  build FOLDER -o EXE     build an executable, through the lab's strata",
      "  run FOLDER -- ARGS      build, then run with ARGS",
      "  test FOLDER [FILTER]    run the package's tests, those whose name holds FILTER: each name, its description,",
      "                          and ok or failed; exit 1 when one failed",
      "  dump FOLDER -o OUT      write the stored packages as debug text",
      "  verify FOLDER [SELECTOR] [--rung static|z3|kernel] [--require proven] [--assumed] [--times] [--scripts] [--z3 PATH]",
      "                          prove the package's obligations, or those of the definitions SELECTOR names: a line",
      "                          for each with its verdict and rung, then the count for each verdict",
      "",
      "  --json                  check, view, edit, store: results as JSON, one object a line",
      "  Exit codes: 0, 1 for problems found, 2 for a mistake in the command.",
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

/// Core, then std when its folder is there: each loaded from its folder.
fn load_dependencies(_options: Options) -> Result[Loaded, List[String]] {
  core_folder := _options.core or { environment_variable("NEXT_CORE") or "next/core" }
  core := load_package(core_folder, Some("core"), [])!
  mut sources: List[SourcePackage] = [core.source]
  mut packages: List[Package] = [core.package]
  if _options.command == "verify" && _options.folder == core_folder {
    return Ok(Loaded { sources, packages })
  }
  std_folder := _options.std or {
    environment_variable("NEXT_STD") or beside(core_folder, "std")
  }
  if is_folder(std_folder) {
    std_package := load_package(std_folder, Some("std"), packages)!
    mut sources.push(std_package.source)
    mut packages.push(std_package.package)
    if _options.command == "verify" && _options.folder == std_folder {
      return Ok(Loaded { sources, packages })
    }
  }
  Ok(Loaded { sources, packages })
}

/// The packages a command's folder is read against, and the folder's own
/// name when it is core's or std's (they have no strata.toml yet): nothing
/// for core, core for std, both for any other.
type Around = { name: Option[String], packages: List[Package] }

fn load_around(_options: Options) -> Result[Around, List[String]] {
  core_folder := _options.core or { environment_variable("NEXT_CORE") or "next/core" }
  if same_folder(_options.folder, core_folder) {
    return Ok(Around { name: Some("core"), packages: [] })
  }
  core := load_package(core_folder, Some("core"), [])!
  std_folder := _options.std or {
    environment_variable("NEXT_STD") or beside(core_folder, "std")
  }
  if same_folder(_options.folder, std_folder) {
    return Ok(Around { name: Some("std"), packages: [core.package] })
  }
  dependencies := load_dependencies(_options)!
  Ok(Around { name: None, packages: dependencies.packages })
}

/// Whether two paths name one folder, a `/` at the end apart.
fn same_folder(_left: String, _right: String) -> Bool {
  without_slash(_left) == without_slash(_right)
}

fn without_slash(_path: String) -> String {
  if byte_len(_path) > 1 && ends_with(_path, "/") {
    slice(_path, 0, byte_len(_path) - 1)
  } else {
    _path
  }
}

/// Core and std, then the program's package against them.
fn load(_options: Options) -> Result[Loaded, List[String]] {
  around := load_around(_options)!
  if around.name is Some(_) {
    program := load_package(_options.folder, around.name, around.packages)!
    return Ok(Loaded { sources: [program.source], packages: around.packages + [program.package] })
  }
  dependencies := load_dependencies(_options)!
  program := load_package(_options.folder, None, dependencies.packages)!
  Ok(Loaded {
    sources: dependencies.sources + [program.source],
    packages: dependencies.packages + [program.package],
  })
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
