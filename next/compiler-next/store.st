//! A package's files: each module in its module file `NAME.strata` (SPEC.md
//! section 4), or, while a package is still text, in `NAME.st`; and the one
//! way a package is written (section 14.3): every file whole, beside the old
//! one, then renamed into place.

use core.interim.{
  read_file,
  read_bytes,
  write_bytes,
  write_file,
  list_folder,
  is_folder,
  file_exists,
  remove_file,
  make_folder,
  run_program,
}

use tree.{ModulePath}

use files.{SourceModule, package_name}

use file_layout.{StoredModule, EntryHashes}

use encode.{encode_module}

use decode.{decode_file, stored_hashes}

/// A module read from its module file: the hashes are those its entries
/// hold.
pub type ModuleFile = {
  pub file: String,
  pub stored: StoredModule,
  pub hashes: List[EntryHashes],
}

/// A package as its folder holds it: the modules stored, and those still
/// text. A module with both files is read from its module file.
pub type PackageFiles = {
  pub name: String,
  pub folder: String,
  pub stored: List[ModuleFile],
  pub texts: List[SourceModule],
}

/// The package in `folder`: named `name`, or else by its strata.toml. An
/// edit that stopped half-way is finished first.
pub fn read_files(_folder: String, _name: Option[String]) -> Result[PackageFiles, String] {
  settle_journal(_folder)!
  read_settled(_folder, _name)
}

/// `read_files` for the holder of the package's lock.
pub fn read_files_locked(_folder: String, _name: Option[String]) -> Result[PackageFiles, String] {
  mut steps := Steps { done: 0, stop: None }
  finish_journal(_folder, mut steps)!
  read_settled(_folder, _name)
}

/// The package in a folder with no journal.
fn read_settled(_folder: String, _name: Option[String]) -> Result[PackageFiles, String] {
  package := _name or {
    match read_file(_folder + "/strata.toml") {
      Ok(toml) => package_name(toml) or {
        return Err(_folder + "/strata.toml: no `name = \"…\"`")
      },
      Err(problem) => return Err(_folder + "/strata.toml: " + problem),
    }
  }
  mut files := PackageFiles { name: package, folder: _folder, stored: [], texts: [] }
  read_folder(_folder, [], 16, mut files)!
  Ok(files)
}

/// Adds the modules of the files under `folder`, whose path in the package
/// is `inside`. `depth` bounds how deep folders are read.
fn read_folder(
  _folder: String,
  _inside: List[String],
  _depth: Int,
  mut _files: PackageFiles,
) -> Result[(), String] {
  names := list_folder(_folder) except problem {
    return Err(_folder + ": " + problem)
  }
  for name in names {
    file := _folder + "/" + name
    if starts_with(name, ".") {
      continue
    }
    if is_folder(file) {
      if contains(names, name + ".strata") || contains(names, name + ".st") {
        return Err(f"{file}: a module `{name}` beside a folder `{name}`: the folder's own module is `{name}/module.strata`")
      }
      if _depth > 0 && !file_exists(file + "/strata.toml") {
        read_folder(file, _inside + [name], _depth - 1, mut _files)!
      }
    } else if ends_with(name, ".strata") {
      path := ModulePath {
        package: _files.name,
        path: module_path(_inside, slice(name, 0, byte_len(name) - 7)),
      }
      mut _files.stored.push(read_module_file(file, path)!)
    } else if ends_with(name, ".st") {
      stem := slice(name, 0, byte_len(name) - 3)
      if !contains(names, stem + ".strata") {
        match read_file(file) {
          Ok(text) => mut _files.texts.push(
            SourceModule {
              path: ModulePath { package: _files.name, path: module_path(_inside, stem) },
              folder: _inside,
              file,
              text,
            },
          ),
          Err(problem) => return Err(file + ": " + problem),
        }
      }
    }
  }
  Ok(())
}

/// The path of the module a file named `stem` holds in the folder at
/// `inside`: the folder's own module for `module` (SPEC.md 5.1), else the
/// folder's path and the name.
fn module_path(_inside: List[String], _stem: String) -> List[String] {
  if _stem == "module" {
    _inside
  } else {
    _inside + [_stem]
  }
}

/// The module a module file holds, read at `path`.
pub fn read_module_file(_file: String, _path: ModulePath) -> Result[ModuleFile, String] {
  given := read_bytes(_file) except problem {
    return Err(_file + ": " + problem)
  }
  mut bytes: List[Int] = []
  for byte in given {
    mut bytes.push(Int(byte))
  }
  match decode_file(bytes, _path) {
    Ok(stored) => Ok(ModuleFile { file: _file, stored, hashes: stored_hashes(bytes, _path) }),
    Err(problem) => Err(f"{_file}: byte {problem.position}: {problem.message}"),
  }
}

/// The file of a module of the package in `folder`: `NAME.strata`, or
/// `module.strata` in the folder of its name when there is one, and for the
/// package's root module.
pub fn module_file(_folder: String, _path: ModulePath) -> String {
  own := _folder + "/" + join(_path.path, "/")
  if len(_path.path) == 0 {
    _folder + "/module.strata"
  } else if is_folder(own) {
    own + "/module.strata"
  } else {
    own + ".strata"
  }
}

/// Where an edit of the package in `folder` lists the files it is writing.
fn journal_file(_folder: String) -> String {
  _folder + "/.strata/edit.journal"
}

/// The bytes of each module's file, or the first module no file can hold.
pub fn encoded(_modules: List[StoredModule]) -> Result[List[List[Int]], String] {
  mut all: List[List[Int]] = []
  for stored in _modules {
    match encode_module(stored) {
      Ok(bytes) => mut all.push(bytes),
      Err(problem) => return Err(join(stored.path.path, ".") + ": " + problem.message),
    }
  }
  Ok(all)
}

/// Writes these modules of the package in `folder`, and removes the files
/// `removed`: all of them or none. Every module is encoded first; each file
/// is written whole beside its place (`NAME.strata.new`); the journal lists
/// them; then each is renamed into place and the journal removed. A reader
/// that finds the journal finishes the renames; new files with no journal
/// are never read, and the next write replaces them.
pub fn write_modules(
  _folder: String,
  _modules: List[StoredModule],
  _removed: List[String],
) -> Result[(), String] {
  mut steps := Steps { done: 0, stop: None }
  write_steps(folder: _folder, modules: _modules, removed: _removed, mut steps)
}

/// The steps of a write counted, and the count after which it stops as a
/// killed process does: `None` for a write that runs to its end.
pub type Steps = { pub done: Int, pub stop: Option[Int] }

/// Whether the write goes on to its next step, which it counts.
fn goes_on(mut steps: Steps) -> Bool {
  match steps.stop {
    Some(last) => if steps.done >= last {
      return false
    },
    None => (),
  }
  mut steps.done += 1
  true
}

/// `write_modules`, step by step: a file written beside its place, the
/// journal put in place, a file renamed or removed, the journal removed.
pub fn write_steps(
  folder: String,
  modules: List[StoredModule],
  removed: List[String],
  mut steps: Steps,
) -> Result[(), String] {
  all := encoded(modules)!
  mut files: List[String] = []
  mut index := 0
  for stored in modules {
    file := module_file(folder, stored.path)
    make_folders_of(file)!
    mut content: List[u8] = []
    for byte in get(all, index) or [] {
      match u8(byte) {
        Ok(small) => mut content.push(small),
        Err(_) => (),
      }
    }
    if !goes_on(mut steps) {
      return Ok(())
    }
    match write_bytes(file + ".new", content) {
      Ok(_) => mut files.push(file),
      Err(problem) => {
        discard(files)
        return Err(file + ".new: " + problem)
      },
    }
    index += 1
  }
  match make_folder(folder + "/.strata") {
    Ok(_) => (),
    Err(problem) => {
      discard(files)
      return Err(folder + "/.strata: " + problem)
    },
  }
  mut lines: List[String] = []
  for file in files {
    mut lines.push("write " + file)
  }
  for file in removed {
    mut lines.push("remove " + file)
  }
  // the journal is whole or absent: written beside its place, then renamed
  journal := journal_file(folder)
  match write_file(journal + ".new", join(lines, "\n") + "\n") {
    Ok(_) => (),
    Err(problem) => {
      discard(files)
      return Err(journal + ": " + problem)
    },
  }
  if !goes_on(mut steps) {
    return Ok(())
  }
  renamed(journal + ".new", journal)!
  finish_journal(folder, mut steps)
}

/// Removes the new files of a write that stops before its journal.
fn discard(_files: List[String]) {
  for file in _files {
    match remove_file(file + ".new") {
      Ok(_) => (),
      Err(_) => (),
    }
  }
}

/// Makes the folders a file's path names.
fn make_folders_of(_file: String) -> Result[(), String] {
  mut end := byte_len(_file)
  while end > 0 && Int(byte_at(_file, end - 1)) != 47 {
    end -= 1
  }
  if end <= 1 {
    return Ok(())
  }
  folder := slice(_file, 0, end - 1)
  if is_folder(folder) {
    return Ok(())
  }
  match make_folder(folder) {
    Ok(_) => Ok(()),
    Err(problem) => Err(folder + ": " + problem),
  }
}

/// Finishes the write a journal lists, under the package's lock, then
/// removes the journal; with no journal, nothing.
pub fn settle_journal(_folder: String) -> Result[(), String] {
  if !file_exists(journal_file(_folder)) {
    return Ok(())
  }
  lock := lock_package(folder: _folder)!
  mut steps := Steps { done: 0, stop: None }
  finished := finish_journal(_folder, mut steps)
  unlock_package(lock)
  finished
}

/// The renames and removals a journal lists, then the journal's removal.
/// Each is done once: a step done before a stop is skipped.
fn finish_journal(_folder: String, mut steps: Steps) -> Result[(), String] {
  journal := journal_file(_folder)
  if !file_exists(journal) {
    return Ok(())
  }
  text := read_file(journal) except problem {
    return Err(journal + ": " + problem)
  }
  for line in split(text, "\n") {
    if starts_with(line, "write ") {
      file := slice(line, 6, byte_len(line))
      if file_exists(file + ".new") {
        if !goes_on(mut steps) {
          return Ok(())
        }
        renamed(file + ".new", file)!
      }
    } else if starts_with(line, "remove ") {
      file := slice(line, 7, byte_len(line))
      if file_exists(file) {
        if !goes_on(mut steps) {
          return Ok(())
        }
        match remove_file(file) {
          Ok(_) => (),
          Err(problem) => return Err(file + ": " + problem),
        }
      }
    }
  }
  if !goes_on(mut steps) {
    return Ok(())
  }
  match remove_file(journal) {
    Ok(_) => Ok(()),
    Err(problem) => Err(journal + ": " + problem),
  }
}

/// A package's lock held: the link that is the lock, and the process that
/// made it.
pub type Lock = { pub file: String, pub owner: String }

/// Where the lock of the package in `folder` is: a link whose target is
/// the id of the process that holds it. Making a link fails when one is
/// there, so one process holds it.
fn lock_file(_folder: String) -> String {
  _folder + "/.strata/edit.lock"
}

/// Takes the lock of the package in `folder` (SPEC.md 14.3): one `edit`
/// runs at a time, a second waits. The lock of a process that is gone is
/// removed. Waiting ends as an error after ten minutes.
pub fn lock_package(folder: String) -> Result[Lock, String] {
  match make_folder(folder + "/.strata") {
    Ok(_) => (),
    Err(problem) => return Err(folder + "/.strata: " + problem),
  }
  owner := match run_program("/bin/sh", ["-c", "echo $PPID"], "") {
    Ok(finished) => first_line(finished.1),
    Err(problem) => return Err("the lock: " + problem),
  }
  file := lock_file(folder)
  mut waited := 0
  while waited < 6000 {
    match run_program("/bin/ln", ["-s", owner, file], "") {
      Ok(finished) => if finished.0 == 0 {
        return Ok(Lock { file, owner })
      },
      Err(problem) => return Err(file + ": " + problem),
    }
    holder := holder_of(file)
    if holder != "" && !is_running(process: holder) {
      // gone: its lock is removed, if it is still the one read
      if holder_of(file) == holder {
        _ := remove_file(file)
      }
    } else {
      _ := run_program("/bin/sleep", ["0.1"], "")
      waited += 1
    }
  }
  Err(file + ": another edit holds the package's lock (process " + holder_of(file) + ")")
}

/// Gives a lock back.
pub fn unlock_package(_lock: Lock) {
  if holder_of(_lock.file) == _lock.owner {
    _ := remove_file(_lock.file)
  }
}

/// The process a lock names, or `""` when no lock is there.
fn holder_of(_file: String) -> String {
  match run_program("/usr/bin/readlink", [_file], "") {
    Ok(finished) => if finished.0 == 0 {
      first_line(finished.1)
    } else {
      ""
    },
    Err(_) => "",
  }
}

/// A text's first line.
fn first_line(_text: String) -> String {
  get(split(_text, "\n"), 0) or ""
}

/// Whether a process with this id runs.
fn is_running(process: String) -> Bool {
  match run_program("/bin/kill", ["-0", process], "") {
    Ok(finished) => finished.0 == 0,
    Err(_) => false,
  }
}

/// Renames a file over another, in one step.
fn renamed(_from: String, _to: String) -> Result[(), String] {
  match run_program("/bin/mv", ["-f", _from, _to], "") {
    Ok(finished) => if finished.0 == 0 {
      Ok(())
    } else {
      Err(_to + ": " + finished.2)
    },
    Err(problem) => Err(_to + ": " + problem),
  }
}
