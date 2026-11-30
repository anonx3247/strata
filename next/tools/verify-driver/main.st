//! A driver for the prover until `main` has the `verify` command: `verify DIR [SELECTOR] [FLAGS]` and `samples [--z3 PATH]`. `next/tools/build-verify.sh` builds it with the compiler's modules.

use core.interim.{print_error_line, arguments, environment_variable}

use files.{SourcePackage, SourceModule, read_package}

use program.{WrittenPackage, WrittenPackageModule, Package}

use lex.{lex, line_column}

use parse.{parse_module}

use elaborate.{elaborate_package}

use verify_command.{verify_packages}

use prover_samples.{run_samples}

fn main() -> Int {
  given := arguments()
  command := given.first() or ""
  if command == "samples" {
    return run_samples(given.drop(1))
  }
  folder := given.get(1) or ""
  if command != "verify" || folder == "" {
    print_error_line("usage: verify DIR [SELECTOR] [--rung static|z3|kernel] [--require proven] [--assumed] [--no-cache] [--times] | samples")
    return 1
  }
  mut core_folder := environment_variable("NEXT_CORE") or "next/core-next"
  mut rest: List[String] = []
  mut expecting := false
  for argument in given.drop(2) {
    if expecting {
      core_folder = argument
      expecting = false
    } else if argument == "--core" {
      expecting = true
    } else {
      mut rest.push(argument)
    }
  }
  core_source := read_package(core_folder, Some("core")) except problem {
    print_error_line(problem)
    return 1
  }
  core := stored(core_source, []) except messages {
    return failed(messages)
  }
  if folder == core_folder {
    return verify_packages([core], folder, rest)
  }
  source := read_package(folder, None) except problem {
    print_error_line(problem)
    return 1
  }
  package := stored(source, [core]) except messages {
    return failed(messages)
  }
  verify_packages([core, package], folder, rest)
}

fn failed(_messages: List[String]) -> Int {
  for message in _messages {
    print_error_line(message)
  }
  1
}

/// A package read and elaborated against its dependencies.
fn stored(_source: SourcePackage, _dependencies: List[Package]) -> Result[Package, List[String]] {
  mut messages: List[String] = []
  mut modules: List[WrittenPackageModule] = []
  for module in _source.modules {
    match lex(module.text) {
      Ok(tokens) => match parse_module(tokens) {
        Ok(written) => mut modules.push(WrittenPackageModule { path: module.path, text: module.text, module: written }),
        Err(problem) => mut messages.push(located(module, problem.position, problem.message)),
      },
      Err(problem) => mut messages.push(located(module, problem.position, problem.message)),
    }
  }
  if messages.len() > 0 {
    return Err(messages)
  }
  match elaborate_package(WrittenPackage { name: _source.name, modules }, _dependencies) {
    Ok(package) => Ok(package),
    Err(problems) => {
      for problem in problems {
        text := match _source.modules.find(module -> module.path == problem.module) {
          Some(module) => located(module, problem.position, problem.message),
          None => problem.message,
        }
        mut messages.push(text)
      }
      Err(messages)
    },
  }
}

/// A message with its file, line and column.
fn located(_module: SourceModule, _position: Int, _message: String) -> String {
  place := line_column(_module.text, _position)
  f"{_module.file}:{place.line}:{place.column}: {_message}"
}
