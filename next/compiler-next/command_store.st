//! `store` (an interim command until the coordinator converts the
//! sources): every module of a package that is still text is stored as its
//! module file, through `edit`'s one write path, as one edit.

use std.io.{Console}

use std.fs.{Files}

use std.process.{Process}

use program.{Package}

use store.{read_files}

use command_line.{Options, load_around, failed}

use command_edit.{Change, edit_under_lock, report, seed_of}

/// `next store FOLDER [--seed SEED] [--remove-text] [--json]`: with
/// `--remove-text` the same write removes each module's `.st` file.
pub fn command(_options: Options, cap console: Console, cap disk: Files, cap process: Process) -> Int {
  around := load_around(_options, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  run_store(
    _options.folder,
    around.name,
    seed_of(_options.values.get("--seed"), cap process),
    around.packages,
    contains(_options.flags, "--json"),
    contains(_options.flags, "--remove-text"),
    cap console,
    cap disk,
    cap process,
  )
}

/// Stores every text module of the package in `folder` as one edit.
pub fn run_store(
  _folder: String,
  _name: Option[String],
  _seed: String,
  _dependencies: List[Package],
  _json: Bool,
  _removing_text: Bool,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  files := read_files(_folder, _name, cap disk) except problem {
    console.print_error(problem)
    return 1
  }
  mut changes: List[Change] = []
  for source in files.texts {
    mut changes.push(Change { module: source.path, text: "", removals: [] })
  }
  stored := edit_under_lock(
    folder: _folder,
    name: _name,
    changes,
    dependencies: _dependencies,
    seed: _seed,
    removing_text: _removing_text,
    cap disk,
    cap process,
  )
  report(_folder, stored, _json, cap console, cap disk)
}
