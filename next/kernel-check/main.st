//! The kernel as a program, until the `next` command has `verify`: `kernel-check goals` runs the kernel's own goals; `kernel-check dump FOLDER NAME` prints a stored definition's nodes; `kernel-check prove FOLDER` proves each law of the package in FOLDER that has a written proof, from its text.

use core.interim.{print_line, print_error_line, arguments, environment_variable}
use std.fs.Files
use files.{SourcePackage, read_package}
use program.{WrittenPackage, WrittenPackageModule, Package}
use lex.lex
use parse.parse_module
use elaborate.elaborate_package
use dump.lines_of
use kernel_translate.{translator_for, prove_with, laws_of}
use verdict.{Proven, FailedProof, Unknown, NotEncoded, verdict_text}
use kernel_goals.failures_of_all

fn stored_package(
  source: SourcePackage,
  dependencies: List[Package],
) -> Result[Package, List[String]] {
  mut messages: List[String] = []
  mut modules: List[WrittenPackageModule] = []
  for module in source.modules {
    match lex(module.text) {
      Ok(tokens) => match parse_module(tokens) {
        Ok(written) => {
          mut modules.push(
            WrittenPackageModule {
              path: module.path,
              folder: module.folder,
              text: module.text,
              module: written,
            },
          )
        },
        Err(problem) => {
          mut messages.push(
            f"{module.file}: at byte {problem.position}: {problem.message}",
          )
        },
      },
      Err(problem) => {
        mut messages.push(
          f"{module.file}: at byte {problem.position}: {problem.message}",
        )
      },
    }
  }
  if messages.len() > 0 {
    return messages
  }
  match elaborate_package(
    written: WrittenPackage { name: source.name, modules },
    dependencies,
  ) {
    Ok(package) => package,
    Err(problems) => [f"{join(parts: problem.module.path, separator: ".")}: at byte {problem.position}: {problem.message}" for problem in problems],
  }
}

/// Core and the package in `folder`, stored.
fn loaded(
  folder: String,
  cap disk: Files,
) -> Result[List[Package], List[String]] {
  core_folder := environment_variable("NEXT_CORE") or "next/core"
  core_source := read_package(
    folder: core_folder,
    name: "core",
    cap disk,
  ) except problem { return Err([problem]) }
  core := stored_package(source: core_source, dependencies: [])!
  mut dependencies: List[Package] = [core]
  std_folder := environment_variable("NEXT_STD") or "next/std"
  match read_package(folder: std_folder, name: "std", cap disk) {
    Ok(std_source) => {
      std := stored_package(source: std_source, dependencies: [core])!
      mut dependencies.push(std)
    },
    Err(_) => {},
  }
  source := read_package(folder, name: None, cap disk) except problem {
    return Err([problem])
  }
  package := stored_package(source, dependencies)!
  Ok(dependencies + [package])
}

/// Proves each law of the last package, and prints one line a law. Gives how many are not proven.
fn proved(packages: List[Package], filter: String) -> Int {
  mut translator := translator_for(packages) except error {
    print_error_line(f"{error.step}: {error.reason} ({error.goal})")
    return 1
  }
  mut open := 0
  for stated in laws_of(packages[packages.len() - 1]) {
    if !stated.0.contains(filter) {
      continue
    }
    match prove_with(t: mut translator, key: stated.1) {
      Proven { core: basis, .. } => if basis.len() == 0 {
        print_line(f"proven [kernel]  {stated.0}")
      } else {
        print_line(
          f"proven [kernel, with {join(parts: basis, separator: ", ")}]  {stated.0}",
        )
      },
      FailedProof { step, goal, reason } => {
        print_line(
          f"failed proof     {stated.0}: at `{step}`: {reason}; goal {goal}",
        )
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

fn main(cap disk: Files) -> Int {
  given := arguments()
  if given.len() == 1 && given[0] == "goals" {
    failures := failures_of_all()
    print_line(f"{failures} failures")
    return failures
  }
  if given.len() < 2 {
    print_error_line(
      "kernel-check goals | kernel-check dump FOLDER NAME | kernel-check prove FOLDER",
    )
    return 1
  }
  packages := loaded(folder: given[1], cap disk) except messages {
    for message in messages {
      print_error_line(message)
    }
    return 1
  }
  if given[0] == "dump" && given.len() == 3 {
    for line in lines_of(
      packages: [packages[0]],
      stored: packages[1],
      name: given[2],
    ) {
      print_line(line)
    }
    return 0
  }
  if given[0] == "prove" {
    return proved(
      packages,
      filter: if given.len() > 2 {
        given[2]
      } else {
        ""
      },
    )
  }
  print_error_line(
    "kernel-check goals | kernel-check dump FOLDER NAME | kernel-check prove FOLDER",
  )
  1
}
