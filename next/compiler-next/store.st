//! A package's files: each module in its module file `NAME.strata` (SPEC.md
//! section 4), or, while a package is still text, in `NAME.st`; and the one
//! way a package is written (section 14.3): every file whole, beside the old
//! one, then renamed into place.

use std.fs.Files
use std.process.Process
use tree.ModulePath
use files.{SourceModule, package_name}
use file_layout.{StoredModule, EntryHashes}
use encode.encode_module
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
/// edit that stopped half-way is finished or undone first.
pub fn read_files(
  folder: String,
  name: Option[String],
  cap disk: Files,
) -> Result[PackageFiles, String] {
  package := name or {
    match disk.read(folder + "/strata.toml") {
      Ok(toml) => package_name(toml) or {
        return folder + "/strata.toml: no `name = \"…\"`"
      },
      Err(problem) => return folder + "/strata.toml: " + problem.message,
    }
  }
  settle_journal(folder, cap disk)!
  mut files := PackageFiles { name: package, folder, stored: [], texts: [] }
  read_folder(folder, inside: [], depth: 16, mut files, cap disk)!
  files
}

/// Adds the modules of the files under `folder`, whose path in the package
/// is `inside`. `depth` bounds how deep folders are read.
fn read_folder(
  folder: String,
  inside: List[String],
  depth: Int,
  mut files: PackageFiles,
  cap disk: Files,
) -> Result[(), String] {
  names := disk.list(folder) except problem {
    return folder + ": " + problem.message
  }
  for name in names {
    file := folder + "/" + name
    if name.starts_with(".") {
      continue
    }
    if disk.is_folder(file) {
      if names.contains(name + ".strata") || names.contains(name + ".st") {
        return f"{file}: a module `{name}` beside a folder `{name}`: the folder's own module is `{name}/module.strata`"
      }
      if depth > 0 && !disk.exists(file + "/strata.toml") {
        read_folder(
          folder: file,
          inside: inside + [name],
          depth: depth - 1,
          mut files,
          cap disk,
        )!
      }
    } else if name.ends_with(".strata") {
      path := ModulePath {
        package: files.name,
        path: module_path(
          inside,
          stem: name.slice(from: 0, to: name.byte_len() - 7),
        ),
      }
      mut files.stored.push(read_module_file(file, path, cap disk)!)
    } else if name.ends_with(".st") {
      stem := name.slice(from: 0, to: name.byte_len() - 3)
      if !names.contains(stem + ".strata") {
        match disk.read(file) {
          Ok(text) => mut files.texts.push(
            SourceModule {
              path: ModulePath {
                package: files.name,
                path: module_path(inside, stem),
              },
              folder: inside,
              file,
              text,
            },
          ),
          Err(problem) => return file + ": " + problem.message,
        }
      }
    }
  }
  ()
}

/// The path of the module a file named `stem` holds in the folder at
/// `inside`: the folder's own module for `module` (SPEC.md 5.1), else the
/// folder's path and the name.
fn module_path(inside: List[String], stem: String) -> List[String] {
  if stem == "module" {
    inside
  } else {
    inside + [stem]
  }
}

/// The module a module file holds, read at `path`.
pub fn read_module_file(
  file: String,
  path: ModulePath,
  cap disk: Files,
) -> Result[ModuleFile, String] {
  given := disk.read_bytes(file) except problem {
    return file + ": " + problem.message
  }
  mut bytes: List[Int] = []
  for byte in given {
    mut bytes.push(Int(byte))
  }
  match decode_file(bytes, path) {
    Ok(stored) => ModuleFile {
      file,
      stored,
      hashes: stored_hashes(bytes, path),
    },
    Err(problem) => f"{file}: byte {problem.position}: {problem.message}",
  }
}

/// The file of a module of the package in `folder`: `NAME.strata`, or
/// `module.strata` in the folder of its name when there is one, and for the
/// package's root module.
pub fn module_file(
  folder: String,
  path: ModulePath,
  cap disk: Files,
) -> String {
  own := folder + "/" + join(parts: path.path, separator: "/")
  if path.path.len() == 0 {
    folder + "/module.strata"
  } else if disk.is_folder(own) {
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
pub fn encoded(
  _modules: List[StoredModule],
) -> Result[List[List[Int]], String] {
  mut all: List[List[Int]] = []
  for stored in _modules {
    match encode_module(stored) {
      Ok(bytes) => mut all.push(bytes),
      Err(problem) => return join(parts: stored.path.path, separator: ".")
        + ": "
        + problem.message,
    }
  }
  all
}

/// Writes these modules of the package in `folder`, and removes the files
/// `removed`: all of them or none. Every module is encoded first; each file
/// is written whole beside its place (`NAME.strata.new`); the journal lists
/// them; then each is renamed into place and the journal removed. A reader
/// that finds the journal finishes the renames; new files with no journal
/// are never read, and the next write replaces them.
pub fn write_modules(
  folder: String,
  modules: List[StoredModule],
  removed: List[String],
  cap disk: Files,
) -> Result[(), String] {
  mut steps := Steps { done: 0, stop: None }
  write_steps(folder, modules, removed, mut steps, cap disk)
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
  cap disk: Files,
) -> Result[(), String] {
  all := encoded(modules)!
  mut files: List[String] = []
  mut index := 0
  for stored in modules {
    file := module_file(folder, path: stored.path, cap disk)
    make_folders_of(file, cap disk)!
    mut content: List[u8] = []
    for byte in all.get(index) or [] {
      match u8(byte) {
        Ok(small) => mut content.push(small),
        Err(_) => (),
      }
    }
    if !goes_on(mut steps) {
      return ()
    }
    match disk.write_bytes(path: file + ".new", contents: content) {
      Ok(_) => mut files.push(file),
      Err(problem) => {
        discard(files, cap disk)
        return file + ".new: " + problem.message
      },
    }
    index += 1
  }
  match disk.make_folder(folder + "/.strata") {
    Ok(_) => (),
    Err(problem) => {
      discard(files, cap disk)
      return folder + "/.strata: " + problem.message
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
  match disk.write(
    path: journal + ".new",
    text: join(parts: lines, separator: "\n") + "\n",
  ) {
    Ok(_) => (),
    Err(problem) => {
      discard(files, cap disk)
      return journal + ": " + problem.message
    },
  }
  if !goes_on(mut steps) {
    return ()
  }
  renamed(from: journal + ".new", to: journal, cap disk)!
  finish_journal(folder, mut steps, cap disk)
}

/// Removes the new files of a write that stops before its journal.
fn discard(files: List[String], cap disk: Files) {
  for file in files {
    match disk.remove(file + ".new") {
      Ok(_) => (),
      Err(_) => (),
    }
  }
}

/// Makes the folders a file's path names.
fn make_folders_of(file: String, cap disk: Files) -> Result[(), String] {
  mut end := file.byte_len()
  while end > 0 && Int(file.byte_at(end - 1)) != 47 {
    end -= 1
  }
  if end <= 1 {
    return ()
  }
  folder := file.slice(from: 0, to: end - 1)
  if disk.is_folder(folder) {
    return ()
  }
  match disk.make_folder(folder) {
    Ok(_) => (),
    Err(problem) => folder + ": " + problem.message,
  }
}

/// Finishes the write a journal lists, then removes the journal; with no
/// journal, nothing.
pub fn settle_journal(folder: String, cap disk: Files) -> Result[(), String] {
  mut steps := Steps { done: 0, stop: None }
  finish_journal(folder, mut steps, cap disk)
}

/// The renames and removals a journal lists, then the journal's removal.
/// Each is done once, by whoever gets to it: a step another process did
/// first, the writer or a reader, is no error.
fn finish_journal(
  folder: String,
  mut steps: Steps,
  cap disk: Files,
) -> Result[(), String] {
  journal := journal_file(folder)
  if !disk.exists(journal) {
    return ()
  }
  text := disk.read(journal) except problem {
    if !disk.exists(journal) {
      return ()
    }
    return journal + ": " + problem.message
  }
  for line in text.split("\n") {
    if line.starts_with("write ") {
      file := line.slice(from: 6, to: line.byte_len())
      if disk.exists(file + ".new") {
        if !goes_on(mut steps) {
          return ()
        }
        match disk.rename(from: file + ".new", to: file) {
          Ok(_) => (),
          Err(problem) => if disk.exists(file + ".new") {
            return problem.message
          },
        }
      }
    } else if line.starts_with("remove ") {
      file := line.slice(from: 7, to: line.byte_len())
      if disk.exists(file) {
        if !goes_on(mut steps) {
          return ()
        }
        match disk.remove(file) {
          Ok(_) => (),
          Err(problem) => if disk.exists(file) {
            return file + ": " + problem.message
          },
        }
      }
    }
  }
  if !goes_on(mut steps) {
    return ()
  }
  match disk.remove(journal) {
    Ok(_) => (),
    Err(problem) => if disk.exists(journal) {
      journal + ": " + problem.message
    } else {
      ()
    },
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
pub fn lock_package(
  folder: String,
  cap disk: Files,
  cap process: Process,
) -> Result[Lock, String] {
  match disk.make_folder(folder + "/.strata") {
    Ok(_) => (),
    Err(problem) => return folder + "/.strata: " + problem.message,
  }
  owner := match process.run(
    program: "/bin/sh",
    arguments: ["-c", "echo $PPID"],
    input: "",
  ) {
    Ok(finished) => first_line(finished.output),
    Err(problem) => return "the lock: " + problem.message,
  }
  file := lock_file(folder)
  mut waited := 0
  while waited < 6000 {
    match process.run(
      program: "/bin/ln",
      arguments: ["-s", owner, file],
      input: "",
    ) {
      Ok(finished) => if finished.code == 0 {
        return Lock { file, owner }
      },
      Err(problem) => return file + ": " + problem.message,
    }
    holder := holder_of(file, cap process)
    if holder != "" && !is_running(id: holder, cap process) {
      if holder_of(file, cap process) == holder {
        _ := disk.remove(file)
      }
    } else {
      // gone: its lock is removed, if it is still the one read
      _ := process.run(program: "/bin/sleep", arguments: ["0.1"], input: "")
      waited += 1
    }
  }
  file
    + ": another edit holds the package's lock (process "
    + holder_of(file, cap process)
    + ")"
}

/// Gives a lock back.
pub fn unlock_package(lock: Lock, cap disk: Files, cap process: Process) {
  if holder_of(file: lock.file, cap process) == lock.owner {
    _ := disk.remove(lock.file)
  }
}

/// The process a lock names, or `""` when no lock is there.
fn holder_of(file: String, cap process: Process) -> String {
  match process.run(
    program: "/usr/bin/readlink",
    arguments: [file],
    input: "",
  ) {
    Ok(finished) => if finished.code == 0 {
      first_line(finished.output)
    } else {
      ""
    },
    Err(_) => "",
  }
}

/// A text's first line.
fn first_line(_text: String) -> String {
  _text.split("\n").get(0) or ""
}

/// Whether a process with this id runs.
fn is_running(id: String, cap process: Process) -> Bool {
  match process.run(program: "/bin/kill", arguments: ["-0", id], input: "") {
    Ok(finished) => finished.code == 0,
    Err(_) => false,
  }
}

/// Renames a file over another, in one step.
fn renamed(from, to: String, cap disk: Files) -> Result[(), String] {
  match disk.rename(from, to) {
    Ok(_) => (),
    Err(problem) => problem.message,
  }
}
