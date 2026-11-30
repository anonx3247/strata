//! The `next` command: checks a package of the new language, prints it as lab code, and builds it through the lab's `strata`.

use core.interim.{print_line, write_file, arguments, run_program}

use files.{SourcePackage, SourceModule, read_package}

use program.{WrittenPackage, WrittenPackageModule, Package, Problem}

use lex.{lex, line_column}

use parse.{parse_module}

use elaborate.{elaborate_package}

use lab_backend.{emit}

/// A command line: `next COMMAND FOLDER [-o OUTPUT] [--core FOLDER] [--
/// ARGUMENTS]`.
type Options = {
  command: String,
  folder: String,
  output: Option[String],
  core: Option[String],
  rest: List[String],
}

/// A loaded program: core and the program's package as read, and as stored.
type Loaded = { sources: List[SourcePackage], packages: List[Package] }

fn main() {
  options := parse_options(arguments()) except problem {
    return failed(["next: " + problem, usage()])
  }
  loaded := load(options) except messages {
    return failed(messages)
  }
  if options.command == "check" {
    return ()
  }
  text := lab_text(loaded) except messages {
    return failed(messages)
  }
  if options.command == "emit" {
    return match options.output {
      Some(output) => match write_file(output, text) {
        Ok(_) => (),
        Err(problem) => failed([problem]),
      },
      None => print_line(text),
    }
  }
  if options.command != "build" {
    return failed(["next: no command `" + options.command + "`", usage()])
  }
  output := options.output or { options.folder + "/program" }
  match build_lab(text, output) {
    Ok(_) => (),
    Err(messages) => failed(messages),
  }
}

/// Prints the messages. The interim core gives a program no exit code.
fn failed(_messages: List[String]) {
  for message in _messages {
    print_line(message)
  }
}

fn load(_options: Options) -> Result[Loaded, List[String]] {
  core_folder := _options.core or "next/core"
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
  stored := _output + "_lab.strata"
  match write_file(_output + ".lab.st", _text) {
    Ok(_) => (),
    Err(problem) => return Err([problem]),
  }
  match run_program("rm", ["-f", stored], "") {
    Ok(_) => (),
    Err(problem) => return Err(["rm: " + problem]),
  }
  match run_program("strata", ["--file", stored, "edit", "--as-given"], _text) {
    Ok(finished) => if finished.0 != 0 {
      return Err(["the lab refused the program's lab text ("
        + _output
        + ".lab.st):", without_warnings(finished.1 + finished.2)])
    },
    Err(problem) => return Err(["strata: " + problem]),
  }
  match run_program("strata", ["--file", stored, "build", "--no-verify", "-o", _output], "") {
    Ok(finished) => if finished.0 == 0 {
      Ok(())
    } else {
      Err(["the lab did not build the program's lab text ("
        + _output
        + ".lab.st):", without_warnings(finished.1 + finished.2)])
    },
    Err(problem) => Err(["strata: " + problem]),
  }
}

fn parse_options(_arguments: List[String]) -> Result[Options, String] {
  mut command := ""
  mut folder := ""
  mut output: Option[String] = None
  mut core: Option[String] = None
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
    } else if argument == "--" {
      after_dashes = true
    } else if argument == "-o" || argument == "--core" {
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
  Options { command, folder, output, core, rest }
}

fn usage() -> String {
  join(
    [
      "USAGE: next COMMAND FOLDER [-o OUTPUT] [--core FOLDER]",
      "",
      "  check FOLDER            read the package in FOLDER (every .st file is a module, strata.toml names it),",
      "                          and print its problems as path:line:column: message",
      "  emit FOLDER -o OUT.st   write the program as lab source text",
      "  build FOLDER -o EXE     build an executable, through the lab's strata",
      "",
      "  --core FOLDER           the folder of the package core (default: next/core)",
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
