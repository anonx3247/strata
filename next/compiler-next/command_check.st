//! `check` (SPEC.md 14.4 and 4.7): a package's text modules are elaborated;
//! a stored module stands as it was checked when it was written, unless
//! one of its definitions' stamps is no more the hash of what it relied
//! on: then the module is read again from its text and checked.
//! `--full` does that for every stored module, and compares each entry's
//! hashes with its definition's.

use std.io.{Console}

use std.fs.{Files}

use std.process.{Process}

use tree.{ModulePath}

use program.{Package}

use hashes.{module_hashes}

use store.{PackageFiles, read_files}

use loading.{Loaded, load_files, stamps_over, trust_entries, checks_of}

use command_edit.{plan, say_problems, json_text}

use command_line.{Options, load_around, failed}

/// The stored modules to check again: those with a definition whose stamp
/// differs from the hash of its dependencies' interface hashes now.
pub fn stale_modules(_files: PackageFiles, _loaded: Loaded, _dependencies: List[Package]) -> List[ModulePath] {
  mut stamps := stamps_over(_dependencies + [_loaded.package])
  mut stored: List[ModulePath] = []
  for file in _files.stored {
    mut stored.push(file.stored.path)
  }
  trust_entries(mut stamps, _files, stored)
  mut stale: List[ModulePath] = []
  for file in _files.stored {
    for member in _loaded.package.modules {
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
  _files: PackageFiles,
  _loaded: Loaded,
  _dependencies: List[Package],
  _module: ModulePath,
) -> Bool {
  mut stamps := stamps_over(_dependencies + [_loaded.package])
  for file in _files.stored {
    if file.stored.path == _module {
      for member in _loaded.package.modules {
        if member.path == _module {
          return checks_of(mut stamps, member) != file.stored.checks
        }
      }
    }
  }
  false
}

/// The problems of the package in `folder`, and how many stored modules
/// were checked again. With `full`, every stored module is.
pub fn check_package(
  _files: PackageFiles,
  _dependencies: List[Package],
  _full: Bool,
) -> Result[Int, List[String]] {
  loaded := load_files(_files, _dependencies)!
  mut problems: List[String] = []
  mut again := stale_modules(_files, loaded, _dependencies)
  if _full {
    again = []
    for file in _files.stored {
      mut again.push(file.stored.path)
      if file.hashes != module_hashes(file.stored.path, file.stored.module.definitions) {
        mut problems.push(file.file + ": the hashes its entries hold are not its definitions'")
      }
    }
  }
  if len(again) > 0 {
    match plan(_files, [], again, _dependencies, "") {
      Ok(planned) => if _full {
        for stored in planned.modules {
          for file in _files.stored {
            if file.stored.path == stored.path && file.stored.module != stored.module {
              mut problems.push(file.file + ": its text read again is not the tree it holds")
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
  if len(problems) > 0 {
    return Err(problems)
  }
  Ok(len(again))
}

/// `next check FOLDER [--full]`: prints each problem at its place; the
/// exit code is 1 when there is one.
pub fn run_check(
  _folder: String,
  _name: Option[String],
  _dependencies: List[Package],
  _full: Bool,
  _json: Bool,
  cap console: Console,
  cap disk: Files,
) -> Int {
  files := read_files(_folder, _name, cap disk) except problem {
    say_problems([problem], _json, cap console)
    return 1
  }
  match check_package(files, _dependencies, _full) {
    Ok(again) => {
      if _json {
        console.print(
          "{\"package\": "
            + json_text(files.name)
            + f", \"modules\": {len(files.stored) + len(files.texts)}, \"stored\": {len(files.stored)}, \"checked_again\": {again}"
            + "}",
        )
      } else if len(files.stored) > 0 {
        console.print(
          f"ok: {len(files.stored) + len(files.texts)} modules, {len(files.stored)} stored, {again} checked again",
        )
      }
      0
    },
    Err(problems) => {
      say_problems(problems, _json, cap console)
      1
    },
  }
}

/// `next check FOLDER [--full] [--json]`.
pub fn command(_options: Options, cap console: Console, cap disk: Files, cap process: Process) -> Int {
  around := load_around(_options, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  run_check(_options.folder, around.name, around.packages, contains(_options.flags, "--full"), contains(_options.flags, "--json"), cap console, cap disk)
}
