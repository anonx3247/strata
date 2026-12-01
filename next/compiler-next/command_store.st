//! `store` (an interim command until the coordinator converts the
//! sources): every module of a package that is still text is stored as its
//! module file, through `edit`'s one write path, as one edit.

use core.interim.{print_error_line}

use program.{Package}

use store.{read_files}

use command_line.{Options, load_around, failed}

use command_edit.{Change, edit, report, seed_of}

/// `next store FOLDER [--seed SEED] [--json]`.
pub fn command(_options: Options) -> Int {
  around := load_around(_options) except messages {
    return failed(messages)
  }
  run_store(_options.folder, around.name, seed_of(_options.values.get("--seed")), around.packages, contains(_options.flags, "--json"))
}

/// Stores every text module of the package in `folder` as one edit.
pub fn run_store(
  _folder: String,
  _name: Option[String],
  _seed: String,
  _dependencies: List[Package],
  _json: Bool,
) -> Int {
  files := read_files(_folder, _name) except problem {
    print_error_line(problem)
    return 1
  }
  mut changes: List[Change] = []
  for source in files.texts {
    mut changes.push(Change { module: source.path, text: "", removals: [] })
  }
  report(_folder, edit(_folder, _name, changes, _dependencies, _seed), _json)
}
