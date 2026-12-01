//! The `next` command's line: its options and flags, the packages a
//! command reads (core, std, the package), and its exit codes (SPEC.md
//! 14.1): 0, 1 for findings, 2 for a mistake in the command, 4 when `run`
//! can't build its program.

use std.io.Console
use std.fs.Files
use std.process.Process
use files.{SourcePackage, package_name, package_dependencies}
use program.{Package, Problem}
use loading.load_package
use print_scope.{Settings, default_settings}

/// A command line: `next COMMAND FOLDER [FILTER] [-o OUTPUT] [--core FOLDER]
/// [--std FOLDER] [-- ARGUMENTS]`.
pub type Options = {
  pub command: String,
  pub folder: String,
  pub output: Option[String],
  pub core: Option[String],
  pub std: Option[String],
  /// The C runtime's source.
  pub runtime: Option[String],
  pub filter: String,
  /// What follows the folder: a module, a selector.
  pub extras: List[String],
  /// Each `--rm NAME`.
  pub removals: List[String],
  /// The flags that take no value, as written.
  pub flags: List[String],
  /// The value of each flag that takes one, by the flag.
  pub values: Dict[String, String],
  /// Tests left out of a run: those whose names hold one of these.
  pub skip: List[String],
  pub rest: List[String],
  /// What `run --copies` and `run --stalls` ask the program's runtime to report (SPEC.md 9.6, 9.13), as the variables it reads.
  pub reports: List[String],
}

/// A loaded program: core, std when it is there, and the program's package,
/// as read and as stored.
pub type LoadedProgram = {
  pub sources: List[SourcePackage],
  pub packages: List[Package],
}

/// A path the system runs as a program: one with no `/` is in this folder.
pub fn program_path(_output: String) -> String {
  if _output.contains("/") {
    _output
  } else {
    "./" + _output
  }
}

/// A program's exit code as this one's: 1 for one outside 0 to 255.
pub fn exit_code(_code: Int) -> Int {
  if _code >= 0 && _code <= 255 {
    _code
  } else {
    1
  }
}

/// Prints a captured output, line by line, without the empty line after its
/// last newline.
pub fn print_lines(output: String, cap console: Console) {
  lines := output.split("\n")
  mut index := 0
  while index < lines.len() {
    if index + 1 < lines.len() || lines[index] != "" {
      console.print(lines[index])
    }
    index += 1
  }
}

/// `print_lines` on standard error.
pub fn print_error_lines(output: String, cap console: Console) {
  lines := output.split("\n")
  mut index := 0
  while index < lines.len() {
    if index + 1 < lines.len() || lines[index] != "" {
      console.print_error(lines[index])
    }
    index += 1
  }
}

pub fn parse_options(_arguments: List[String]) -> Result[Options, String] {
  mut command := ""
  mut folder := ""
  mut output: Option[String] = None
  mut core: Option[String] = None
  mut std: Option[String] = None
  mut runtime: Option[String] = None
  mut extras: List[String] = []
  mut removals: List[String] = []
  mut flags: List[String] = []
  mut values: Dict[String, String] = Dict {}
  mut skip: List[String] = []
  mut rest: List[String] = []
  mut reports: List[String] = []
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
        return "the one backend is `llvm`, not `" + argument + "`"
      }
      expecting = ""
    } else if expecting == "--runtime" {
      runtime = Some(argument)
      expecting = ""
    } else if expecting == "--rm" {
      mut removals.push(argument)
      expecting = ""
    } else if expecting != "" {
      mut values.insert(key: expecting, value: argument)
      expecting = ""
    } else if argument == "--" {
      after_dashes = true
    } else if argument == "--copies" {
      mut reports.push("STRATA_COPIES=1")
    } else if argument == "--stalls" {
      mut reports.push("STRATA_STALLS=1")
    } else if argument == "-o"
      || argument == "--core"
      || argument == "--std"
      || argument == "--backend"
      || argument == "--runtime"
      || argument == "--rm"
      || argument == "--skip"
      || valued_flags().contains(argument) {
      expecting = argument
    } else if command == "verify" && folder != "" {
      mut rest.push(argument)
    } else if argument.starts_with("-") {
      if !plain_flags().contains(argument) {
        return "no flag `" + argument + "`"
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
    return "`" + expecting + "` needs a value"
  }
  if command == "" || folder == "" {
    return "a command and a folder are needed"
  }
  Options {
    command,
    folder,
    output,
    core,
    std,
    runtime,
    filter: extras.get(0) or "",
    extras,
    removals,
    flags,
    values,
    skip,
    rest,
    reports,
  }
}

/// The level `--level` or `-l` asks for.
pub fn level_of(_options: Options) -> Option[Int] {
  written := _options.values.get("--level") or {
    _options.values.get("-l") or ""
  }
  if written == "0" {
    0
  } else if written == "1" {
    1
  } else if written == "2" {
    2
  } else {
    None
  }
}

/// The kinds `--kind` or `-k` asks for, comma-separated.
pub fn kinds_of(_options: Options) -> List[String] {
  written := _options.values.get("--kind") or {
    _options.values.get("-k") or ""
  }
  if written == "" {
    []
  } else {
    written.split(",")
  }
}

/// The reader's settings a command's flags give (SPEC.md 2.10).
pub fn settings_of(_options: Options) -> Settings {
  chosen := default_settings()
  Settings {
    short_option: _options.flags.contains("--short-option"),
    short_list: _options.flags.contains("--short-list"),
    short_result: _options.flags.contains("--short-result"),
    types: _options.flags.contains("--types"),
    raw_strings: _options.flags.contains("--raw-strings"),
    core: _options.flags.contains("--as-core"),
    conflict_blocks: chosen.conflict_blocks,
    indentation: at_least(
      written: _options.values.get("--indent"),
      least: 0,
    ) or chosen.indentation,
    width: at_least(
      written: _options.values.get("--width"),
      least: 1,
    ) or chosen.width,
  }
}

/// The flags that take a value.
pub fn valued_flags() -> List[String] {
  ["--seed", "--level", "-l", "--kind", "-k", "--width", "--indent"]
}

/// The flags that take none.
pub fn plain_flags() -> List[String] {
  [
    "--json",
    "--remove-text",
    "--full",
    "--types",
    "--as-core",
    "--proofs",
    "--short-option",
    "--short-list",
    "--short-result",
    "--raw-strings",
    "--no-verify",
  ]
}

/// Prints the messages on standard error; the exit code of a mistake in the
/// command itself.
pub fn mistaken(messages: List[String], cap console: Console) -> Int {
  for message in messages {
    console.print_error(message)
  }
  2
}

/// Prints the messages on standard error; the exit code of a failure.
pub fn failed(messages: List[String], cap console: Console) -> Int {
  for message in messages {
    console.print_error(message)
  }
  1
}

pub fn usage() -> String {
  join(
    parts: [
      "USAGE: next COMMAND FOLDER [-o OUTPUT] [--core FOLDER] [--std FOLDER] [-- ARGUMENTS]",
      "",
      "  check FOLDER [--full]   read the package in FOLDER (each module from NAME.strata, or NAME.st where there",
      "                          is none) and print its problems as path:line:column: message; a stored module is",
      "                          checked again only when a stamp of its definitions no longer holds, or with --full",
      "  view FOLDER [SELECTOR]  print the package's map, a module (what `edit` reads back), or a definition;",
      "                          -l 0|1|2 (names, interfaces, everything), -k fn,type,trait,impl,law,test,extern,let;",
      "                          --types --as-core --short-option --short-list --short-result --raw-strings",
      "  holes FOLDER [SELECTOR] the holes left in the package (`?name`, a conflict's choices), each with its goal,",
      "                          the names in scope there with their types, and its definition's interface",
      "  edit FOLDER MODULE      the text piped in replaces or adds the definitions it gives, ids kept by name;",
      "                          --rm NAME removes a definition, --rm 'use a.b' an import; nothing is written",
      "                          when the result doesn't check",
      "  store FOLDER            store every module that is still text as its module file, as one edit",
      "  merge-file O A B [PATH] merge the module files A and B, two versions of O, into A, definition by definition",
      "  view-file FILE          print a module file alone as code (what git shows for it)",
      "  setup-git FOLDER [NEXT] make git merge and show the module files under FOLDER through NEXT (`next`)",
      "  build FOLDER -o EXE     build an executable through LLVM and the C runtime (beside it EXE.ll, its LLVM text)",
      "    --no-verify           keep every run-time check: without it a check proven in strata.proofs is left out",
      "  run FOLDER -- ARGS      build, then run with ARGS; --copies reports each copy made between tasks,",
      "                          --stalls each call that held its carrier past a time slice",
      "  test FOLDER [FILTER]    run the package's tests, those whose name holds FILTER: each name, its description,",
      "                          and ok or failed; exit 1 when one failed",
      "  dump FOLDER -o OUT      write the stored packages as debug text",
      "  verify FOLDER [SELECTOR] [--rung static|z3|kernel] [--require proven] [--assumed] [--times] [--scripts] [--z3 PATH]",
      "                          prove the package's obligations, or those of the definitions SELECTOR names: a line",
      "                          for each with its verdict and rung, then the count for each verdict",
      "",
      "  --json                  results as JSON, one object a line (next/README.md has each command's shape)",
      "  --remove-text           store: remove each module's .st file in the same write",
      "  Exit codes: 0, 1 for problems found, 2 for a mistake in the command.",
      "  --core FOLDER           the folder of the package core (default: $NEXT_CORE, else next/core)",
      "  --std FOLDER            the folder of the package std (default: $NEXT_STD, else `std` beside core); left out when it is not there",
      "  --skip NAME             with `test`: leave out the tests whose names hold NAME (may be given several times)",
      "  --backend llvm          the one backend, accepted for the scripts of older compilers",
      "  --runtime FILE          the C runtime's source (default: $NEXT_RUNTIME, else next/runtime/runtime.c)",
    ],
    separator: "\n",
  )
}

/// What a package is loaded against: every package it reaches, each after
/// those it uses (core first), with their sources; and the packages the
/// package itself may name: core, std and its own `[dependencies]`.
pub type Dependencies = {
  pub sources: List[SourcePackage],
  pub packages: List[Package],
  pub direct: List[Package],
}

/// A dependency loaded: its folder, its name and its package.
type Known = { folder: String, name: String, package: Package }

/// Core, std when its folder is there, and the `[dependencies]` of the
/// package in the command's folder (SPEC.md 5.1), each loaded once, a
/// dependency before the package that uses it.
pub fn load_dependencies(
  options: Options,
  cap disk: Files,
  cap process: Process,
) -> Result[Dependencies, List[String]] {
  core_folder := options.core or {
    process.variable("NEXT_CORE") or "next/core"
  }
  core := load_package(
    folder: core_folder,
    name: "core",
    dependencies: [],
    cap disk,
  )!
  mut sources := [core.source]
  mut packages := [core.package]
  if same_folder(left: options.folder, right: core_folder) {
    return Dependencies { sources, packages, direct: packages }
  }
  std_folder := options.std or {
    process.variable("NEXT_STD") or beside(path: core_folder, name: "std")
  }
  if disk.is_folder(std_folder) {
    std_package := load_package(
      folder: std_folder,
      name: "std",
      dependencies: packages,
      cap disk,
    )!
    mut sources.push(std_package.source)
    mut packages.push(std_package.package)
    if same_folder(left: options.folder, right: std_folder) {
      return Dependencies { sources, packages, direct: packages }
    }
  }
  given := packages
  mut known: List[Known] = []
  direct := load_listed(
    folder: normal_path(options.folder),
    given,
    chain: [],
    mut known,
    mut sources,
    mut packages,
    cap disk,
  )!
  Dependencies { sources, packages, direct: given + direct }
}

/// Loads the packages the package in `folder` lists, those not loaded yet,
/// each after its own; gives the listed ones. `chain` is the folders being
/// loaded, from the command's package down: one met again is a cycle.
fn load_listed(
  folder: String,
  given: List[Package],
  chain: List[String],
  mut known: List[Known],
  mut sources: List[SourcePackage],
  mut packages: List[Package],
  cap disk: Files,
) -> Result[List[Package], List[String]] {
  file := folder + "/strata.toml"
  toml := match disk.read(file) {
    Ok(text) => text,
    Err(problem) => return Err([file + ": " + problem.message]),
  }
  listed := package_dependencies(toml) except problem {
    return Err([file + ": " + problem])
  }
  own := package_name(toml) or ""
  chain_ := chain + [folder]
  mut direct: List[Package] = []
  for dependency in listed {
    if dependency.name == "core" || dependency.name == "std" {
      return Err(
        [
          file
            + ": `"
            + dependency.name
            + "` is every package's: it is not listed",
        ],
      )
    }
    if dependency.name == own {
      return Err([file + ": the package `" + own + "` lists itself"])
    }
    if disk.exists(folder + "/" + dependency.name + ".st")
      || disk.exists(folder + "/" + dependency.name + ".strata")
      || disk.is_folder(folder + "/" + dependency.name)
        && !disk.exists(folder + "/" + dependency.name + "/strata.toml") {
      return Err(
        [
          file
            + ": the dependency `"
            + dependency.name
            + "` has the name of a module of this package: `use "
            + dependency.name
            + "` would name both",
        ],
      )
    }
    folder_ := normal_path(folder + "/" + dependency.path)
    if chain_.contains(folder_) {
      mut names: List[String] = []
      for at in chain_ {
        mut names.push(at)
      }
      return Err(
        [
          file
            + ": the packages depend on each other in a cycle: "
            + join(parts: names + [folder_], separator: " -> "),
        ],
      )
    }
    mut loaded: Option[Package] = None
    for other in known {
      if other.folder == folder_ {
        loaded = Some(other.package)
      } else if other.name == dependency.name {
        return Err(
          [
            file
              + ": two packages are named `"
              + dependency.name
              + "`: "
              + other.folder
              + " and "
              + folder_,
          ],
        )
      }
    }
    package := match loaded {
      Some(found) => found,
      None => {
        if !disk.is_folder(folder_) {
          return Err(
            [
              file
                + ": the dependency `"
                + dependency.name
                + "` has no folder at "
                + folder_,
            ],
          )
        }
        theirs := load_listed(
          folder: folder_,
          given,
          chain: chain_,
          mut known,
          mut sources,
          mut packages,
          cap disk,
        )!
        made := load_package(
          folder: folder_,
          name: None,
          dependencies: given + theirs,
          cap disk,
        )!
        if made.package.name != dependency.name {
          return Err(
            [
              file
                + ": the dependency `"
                + dependency.name
                + "` is the package `"
                + made.package.name
                + "` ("
                + folder_
                + "/strata.toml)",
            ],
          )
        }
        mut sources.push(made.source)
        mut packages.push(made.package)
        mut known.push(
          Known {
            folder: folder_,
            name: dependency.name,
            package: made.package,
          },
        )
        made.package
      },
    }
    mut direct.push(package)
  }
  direct
}

/// A path without `.` parts, a part and the `..` after it, and a `/` at its end.
pub fn normal_path(_path: String) -> String {
  mut kept: List[String] = []
  for part in _path.split("/") {
    if part == "." || part == "" && kept.len() > 0 {
      continue
    }
    last := kept.get(kept.len() - 1) or ""
    if part == ".." && kept.len() > 0 && last != ".." && last != "" {
      _ := mut kept.pop()
    } else {
      mut kept.push(part)
    }
  }
  if kept.len() == 0 {
    return "."
  }
  join(parts: kept, separator: "/")
}

/// The packages a command's folder is read against, and the folder's own
/// name when it is core's or std's (they have no strata.toml yet): nothing
/// for core, core for std, both for any other.
pub type Around = { pub name: Option[String], pub packages: List[Package] }

pub fn load_around(
  options: Options,
  cap disk: Files,
  cap process: Process,
) -> Result[Around, List[String]] {
  core_folder := options.core or {
    process.variable("NEXT_CORE") or "next/core"
  }
  if same_folder(left: options.folder, right: core_folder) {
    return Around { name: "core", packages: [] }
  }
  core := load_package(
    folder: core_folder,
    name: "core",
    dependencies: [],
    cap disk,
  )!
  std_folder := options.std or {
    process.variable("NEXT_STD") or beside(path: core_folder, name: "std")
  }
  if same_folder(left: options.folder, right: std_folder) {
    return Around { name: "std", packages: [core.package] }
  }
  dependencies := load_dependencies(options, cap disk, cap process)!
  Around { name: None, packages: dependencies.direct }
}

/// Whether two paths name one folder, a `/` at the end apart.
pub fn same_folder(left, right: String) -> Bool {
  without_slash(left) == without_slash(right)
}

pub fn without_slash(_path: String) -> String {
  if _path.byte_len() > 1 && _path.ends_with("/") {
    _path.slice(from: 0, to: _path.byte_len() - 1)
  } else {
    _path
  }
}

/// Core and std, then the program's package against them.
pub fn load(
  options: Options,
  cap disk: Files,
  cap process: Process,
) -> Result[LoadedProgram, List[String]] {
  around := load_around(options, cap disk, cap process)!
  if around.name is Some(_) {
    program := load_package(
      folder: options.folder,
      name: around.name,
      dependencies: around.packages,
      cap disk,
    )!
    return LoadedProgram {
      sources: [program.source],
      packages: around.packages + [program.package],
    }
  }
  dependencies := load_dependencies(options, cap disk, cap process)!
  program := load_package(
    folder: options.folder,
    name: None,
    dependencies: dependencies.direct,
    cap disk,
  )!
  LoadedProgram {
    sources: dependencies.sources + [program.source],
    packages: dependencies.packages + [program.package],
  }
}

/// The folder `name` beside the folder at `path`.
pub fn beside(path, name: String) -> String {
  path.slice(from: 0, to: name_start(path)) + name
}

/// The byte offset after the last `/` of a path, 0 when it has none.
pub fn name_start(_path: String) -> Int {
  mut start := 0
  mut i := 0
  while i < _path.byte_len() {
    if Int(_path.byte_at(i)) == 47 {
      start = i + 1
    }
    i += 1
  }
  start
}

/// The backend's problems as messages, each after its module's file.
pub fn problem_messages(
  loaded: LoadedProgram,
  problems: List[Problem],
) -> List[String] {
  mut messages: List[String] = []
  for problem in problems {
    mut found := join(parts: problem.module.path, separator: ".")
      + ": "
      + problem.message
    for source in loaded.sources {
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

/// A flag's value as a number, when it is one and at least `least`.
fn at_least(written: Option[String], least: Int) -> Option[Int] {
  value := (written or "").parse_int() or { return None }
  if value >= least {
    value
  } else {
    None
  }
}
