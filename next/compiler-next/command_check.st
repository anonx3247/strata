//! `check` (SPEC.md 14.4 and 4.7): a package's text modules are elaborated;
//! a stored module stands as it was checked when it was written, unless
//! one of its definitions' stamps is no more the hash of what it relied
//! on: then the module is read again from its text and checked.
//! `--full` does that for every stored module, and compares each entry's
//! hashes with its definition's.

use std.io.Console
use std.fs.Files
use std.process.Process
use tree.{ModulePath, Module}
use program.Package
use hashes.module_hashes
use store.{PackageFiles, read_files}
use loading.{Loaded, load_files, stamps_over, trust_entries, checks_of}
use merge.{conflicts_of}
use command_edit.{plan, say_problems, json_text}
use command_line.{Options, load_around, failed}

/// The stored modules to check again: those with a definition whose stamp
/// differs from the hash of its dependencies' interface hashes now.
pub fn stale_modules(
  files: PackageFiles,
  loaded: Loaded,
  dependencies: List[Package],
) -> List[ModulePath] {
  mut stamps := stamps_over(dependencies + [loaded.package])
  mut stored: List[ModulePath] = []
  for file in files.stored {
    mut stored.push(file.stored.path)
  }
  trust_entries(mut stamps, files, unchanged: stored)
  mut stale: List[ModulePath] = []
  for file in files.stored {
    for member in loaded.package.modules {
      if member.path == file.stored.path {
        if checks_of(mut stamps, member) != file.stored.checks {
          mut stale.push(member.path)
        }
      }
    }
  }
  stale
}

/// Whether a stored module has a stamp that no longer holds.
pub fn stamps_differ(
  files: PackageFiles,
  loaded: Loaded,
  dependencies: List[Package],
  module: ModulePath,
) -> Bool {
  mut stamps := stamps_over(dependencies + [loaded.package])
  for file in files.stored {
    if file.stored.path == module {
      for member in loaded.package.modules {
        if member.path == module {
          return checks_of(mut stamps, member) != file.stored.checks
        }
      }
    }
  }
  false
}

/// What differs between a module as held and as read again from its text:
/// its tables, and each definition by name.
pub fn differences(held, read: Module) -> List[String] {
  mut found: List[String] = []
  if held.doc != read.doc {
    mut found.push("its doc")
  }
  if held.imports != read.imports {
    mut found.push("its imports")
  }
  if held.names != read.names {
    mut found.push("its names")
  }
  if held.local_names != read.local_names {
    mut found.push("its local names")
  }
  if held.docs != read.docs {
    mut found.push("its docs")
  }
  if held.comments != read.comments {
    mut found.push("its comments")
  }
  if held.definitions.len() != read.definitions.len() {
    mut found.push(
      f"{held.definitions.len()} definitions, read as {read.definitions.len()}",
    )
  }
  for index in 0..held.definitions.len().min(read.definitions.len()) {
    before := held.definitions[index]
    after := read.definitions[index]
    if before != after {
      mut found.push(
        "`"
          + (held.names.get(before.id) or f"definition {index + 1}")
          + "` ("
          + first_difference(held: before.debug(), read: after.debug())
          + ")",
      )
    }
  }
  found
}

/// Where two trees shown as text first differ: some of each from there.
fn first_difference(held, read: String) -> String {
  shared := held.byte_len().min(read.byte_len())
  mut at := 0
  while at < shared
    && held.slice(from: at, to: at + 1) == read.slice(from: at, to: at + 1) {
    at += 1
  }
  from := (at - 160).max(0)
  "after `"
    + held.slice(from, to: at)
    + "` it holds `"
    + held.slice(from: at, to: (at + 120).min(held.byte_len()))
    + "`, read as `"
    + read.slice(from: at, to: (at + 120).min(read.byte_len()))
    + "`"
}

/// The problems of the package in `folder`, and how many stored modules
/// were checked again. With `full`, every stored module is.
pub fn check_package(
  files: PackageFiles,
  dependencies: List[Package],
  full: Bool,
) -> Result[Int, List[String]] {
  loaded := load_files(files, dependencies)!
  mut problems: List[String] = []
  for file in files.stored {
    for name in conflicts_of(file.stored.module) {
      mut problems.push(
        f"{file.file}: `{name}` is a conflict, changed on both sides of a merge: `next view` shows both, and an edit that gives `{name}` resolves it",
      )
    }
  }
  if problems.len() > 0 {
    return Err(problems)
  }
  mut again := stale_modules(files, loaded, dependencies)
  if full {
    again = []
    for file in files.stored {
      mut again.push(file.stored.path)
      if file.hashes
        != module_hashes(
          own: file.stored.path,
          definitions: file.stored.module.definitions,
        ) {
        mut problems.push(
          file.file + ": the hashes its entries hold are not its definitions'",
        )
      }
    }
  }
  if again.len() > 0 {
    match plan(files, changes: [], also: again, dependencies, seed: "") {
      Ok(planned) => if full {
        for stored in planned.modules {
          for file in files.stored {
            if file.stored.path == stored.path
              && file.stored.module != stored.module {
              mut problems.push(
                file.file
                  + ": its text read again is not the tree it holds: "
                  + join(
                    parts: differences(
                      held: file.stored.module,
                      read: stored.module,
                    ),
                    separator: ", ",
                  ),
              )
            }
          }
        }
      },
      Err(messages) => {
        for message in messages {
          mut problems.push(message)
        }
      },
    }
  }
  if problems.len() > 0 {
    return problems
  }
  again.len()
}

/// `next check FOLDER [--full]`: prints each problem at its place; the
/// exit code is 1 when there is one.
pub fn run_check(
  folder: String,
  name: Option[String],
  dependencies: List[Package],
  full, json: Bool,
  cap console: Console,
  cap disk: Files,
) -> Int {
  files := read_files(folder, name, cap disk) except problem {
    say_problems(messages: [problem], json, cap console)
    return 1
  }
  match check_package(files, dependencies, full) {
    Ok(again) => {
      if json {
        console.print(
          "{\"package\": "
            + json_text(files.name)
            + f", \"modules\": {files.stored.len() + files.texts.len()}, \"stored\": {files.stored.len()}, \"checked_again\": {again}"
            + "}",
        )
      } else if files.stored.len() > 0 {
        console.print(
          f"ok: {files.stored.len() + files.texts.len()} modules, {files.stored.len()} stored, {again} checked again",
        )
      }
      0
    },
    Err(problems) => {
      say_problems(messages: problems, json, cap console)
      1
    },
  }
}

/// `next check FOLDER [--full] [--json]`.
pub fn command(
  options: Options,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  around := load_around(options, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  run_check(
    folder: options.folder,
    name: around.name,
    dependencies: around.packages,
    full: options.flags.contains("--full"),
    json: options.flags.contains("--json"),
    cap console,
    cap disk,
  )
}
