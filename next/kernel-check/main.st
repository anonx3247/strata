//! The kernel as a program, until the `next` command has `verify`: `kernel-check goals` runs the kernel's own goals; `kernel-check dump FOLDER NAME` prints a stored definition's nodes; `kernel-check prove FOLDER` proves each law of the package in FOLDER that has a written proof, from its text.

use core.interim.{print_line, print_error_line, arguments, environment_variable}

use std.fs.{Files}

use files.{SourcePackage, read_package}

use program.{WrittenPackage, WrittenPackageModule, Package}

use lex.{lex}

use parse.{parse_module}

use elaborate.{elaborate_package}

use dump.{lines_of}

use kernel_translate.{translator_for, prove_with, laws_of}

use verdict.{Proven, FailedProof, Unknown, NotEncoded, verdict_text}

use kernel_goals.{failures_of_all}

fn stored_package(_source: SourcePackage, _dependencies: List[Package]) -> Result[Package, List[String]] {
  mut messages: List[String] = []
  mut modules: List[WrittenPackageModule] = []
  for module in _source.modules {
    match lex(module.text) {
      Ok(tokens) => match parse_module(tokens) {
        Ok(written) => {
          mut modules.push(WrittenPackageModule { path: module.path, folder: module.folder, text: module.text, module: written })
        },
        Err(problem) => {
          mut messages.push(f"{module.file}: at byte {problem.position}: {problem.message}")
        },
      },
      Err(problem) => {
        mut messages.push(f"{module.file}: at byte {problem.position}: {problem.message}")
      },
    }
  }
  if len(messages) > 0 {
    return Err(messages)
  }
  match elaborate_package(WrittenPackage { name: _source.name, modules }, _dependencies) {
    Ok(package) => Ok(package),
    Err(problems) => Err(problems.map(problem -> f"{join(problem.module.path, ".")}: at byte {problem.position}: {problem.message}")),
  }
}

/// Core and the package in `folder`, stored.
fn loaded(_folder: String, cap files: Files) -> Result[List[Package], List[String]] {
  core_folder := environment_variable("NEXT_CORE") or "next/core-next"
  core_source := read_package(core_folder, Some("core"), cap files) except problem {
    return Err([problem])
  }
  core := stored_package(core_source, [])!
  source := read_package(_folder, None, cap files) except problem {
    return Err([problem])
  }
  package := stored_package(source, [core])!
  Ok([core, package])
}

/// Proves each law of the last package, and prints one line a law. Gives how many are not proven.
fn proved(_packages: List[Package], _filter: String) -> Int {
  mut translator := translator_for(_packages) except error {
    print_error_line(f"{error.step}: {error.reason} ({error.goal})")
    return 1
  }
  mut open := 0
  for stated in laws_of(_packages[len(_packages) - 1]) {
    if !contains(stated.0, _filter) {
      continue
    }
    match prove_with(mut translator, stated.1) {
      Proven { core: basis, .. } => if len(basis) == 0 {
        print_line(f"proven [kernel]  {stated.0}")
      } else {
        print_line(f"proven [kernel, with {join(basis, ", ")}]  {stated.0}")
      },
      FailedProof { step, goal, reason } => {
        print_line(f"failed proof     {stated.0}: at `{step}`: {reason}; goal {goal}")
        open += 1
      },
      Unknown { reason: NotEncoded { reason } } => {
        print_line(f"unknown          {stated.0}: {reason}")
        open += 1
      },
      other => {
        print_line(f"unknown          {stated.0}: {verdict_text(other)}")
        open += 1
      },
    }
  }
  open
}

fn main(cap files: Files) -> Int {
  given := arguments()
  if len(given) == 1 && given[0] == "goals" {
    failures := failures_of_all()
    print_line(f"{failures} failures")
    return failures
  }
  if len(given) < 2 {
    print_error_line("kernel-check goals | kernel-check dump FOLDER NAME | kernel-check prove FOLDER")
    return 1
  }
  packages := loaded(given[1], cap files) except messages {
    for message in messages {
      print_error_line(message)
    }
    return 1
  }
  if given[0] == "dump" && len(given) == 3 {
    for line in lines_of([packages[0]], packages[1], given[2]) {
      print_line(line)
    }
    return 0
  }
  if given[0] == "prove" {
    return proved(packages, if len(given) > 2 { given[2] } else { "" })
  }
  print_error_line("kernel-check goals | kernel-check dump FOLDER NAME | kernel-check prove FOLDER")
  1
}
