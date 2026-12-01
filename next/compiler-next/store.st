//! A package's files: each module in its module file `NAME.strata` (SPEC.md
//! section 4), or, while a package is still text, in `NAME.st`; and the one
//! way a package is written (section 14.3): every file whole, beside the old
//! one, then renamed into place.

use std.fs.{Files}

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
/// edit that stopped half-way is finished or undone first.
pub fn read_files(_folder: String, _name: Option[String], cap disk: Files) -> Result[PackageFiles, String] {
  package := _name or {
    match disk.read(_folder + "/strata.toml") {
      Ok(toml) => package_name(toml) or {
        return Err(_folder + "/strata.toml: no `name = \"…\"`")
      },
      Err(problem) => return Err(_folder + "/strata.toml: " + problem.message),
    }
  }
  settle_journal(_folder, cap disk)!
  mut files := PackageFiles { name: package, folder: _folder, stored: [], texts: [] }
  read_folder(_folder, [], 16, mut files, cap disk)!
  Ok(files)
}

/// Adds the modules of the files under `folder`, whose path in the package
/// is `inside`. `depth` bounds how deep folders are read.
fn read_folder(
  _folder: String,
  _inside: List[String],
  _depth: Int,
  mut _files: PackageFiles,
  cap disk: Files,
) -> Result[(), String] {
  names := disk.list(_folder) except problem {
    return Err(_folder + ": " + problem.message)
  }
  for name in names {
    file := _folder + "/" + name
    if starts_with(name, ".") {
      continue
    }
    if disk.is_folder(file) {
      if contains(names, name + ".strata") || contains(names, name + ".st") {
        return Err(f"{file}: a module `{name}` beside a folder `{name}`: the folder's own module is `{name}/module.strata`")
      }
      if _depth > 0 && !disk.exists(file + "/strata.toml") {
        read_folder(file, _inside + [name], _depth - 1, mut _files, cap disk)!
      }
    } else if ends_with(name, ".strata") {
      path := ModulePath {
        package: _files.name,
        path: module_path(_inside, slice(name, 0, byte_len(name) - 7)),
      }
      mut _files.stored.push(read_module_file(file, path, cap disk)!)
    } else if ends_with(name, ".st") {
      stem := slice(name, 0, byte_len(name) - 3)
      if !contains(names, stem + ".strata") {
        match disk.read(file) {
          Ok(text) => mut _files.texts.push(
            SourceModule {
              path: ModulePath { package: _files.name, path: module_path(_inside, stem) },
              folder: _inside,
              file,
              text,
            },
          ),
          Err(problem) => return Err(file + ": " + problem.message),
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
pub fn read_module_file(_file: String, _path: ModulePath, cap disk: Files) -> Result[ModuleFile, String] {
  given := disk.read_bytes(_file) except problem {
    return Err(_file + ": " + problem.message)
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
pub fn module_file(_folder: String, _path: ModulePath, cap disk: Files) -> String {
  own := _folder + "/" + join(_path.path, "/")
  if len(_path.path) == 0 {
    _folder + "/module.strata"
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
/// that finds the journal finishes the renames; one that finds new files
/// and no journal removes them.
pub fn write_modules(
  _folder: String,
  _modules: List[StoredModule],
  _removed: List[String],
  cap disk: Files,
) -> Result[(), String] {
  all := encoded(_modules)!
  mut files: List[String] = []
  mut index := 0
  for stored in _modules {
    file := module_file(_folder, stored.path, cap disk)
    make_folders_of(file, cap disk)!
    mut content: List[u8] = []
    for byte in get(all, index) or [] {
      match u8(byte) {
        Ok(small) => mut content.push(small),
        Err(_) => (),
      }
    }
    match disk.write_bytes(file + ".new", content) {
      Ok(_) => mut files.push(file),
      Err(problem) => {
        discard(files, cap disk)
        return Err(file + ".new: " + problem.message)
      },
    }
    index += 1
  }
  match disk.make_folder(_folder + "/.strata") {
    Ok(_) => (),
    Err(problem) => {
      discard(files, cap disk)
      return Err(_folder + "/.strata: " + problem.message)
    },
  }
  mut lines: List[String] = []
  for file in files {
    mut lines.push("write " + file)
  }
  for file in _removed {
    mut lines.push("remove " + file)
  }
  match disk.write(journal_file(_folder), join(lines, "\n") + "\n") {
    Ok(_) => (),
    Err(problem) => {
      discard(files, cap disk)
      return Err(journal_file(_folder) + ": " + problem.message)
    },
  }
  settle_journal(_folder, cap disk)
}

/// Removes the new files of a write that stops before its journal.
fn discard(_files: List[String], cap disk: Files) {
  for file in _files {
    match disk.remove(file + ".new") {
      Ok(_) => (),
      Err(_) => (),
    }
  }
}

/// Makes the folders a file's path names.
fn make_folders_of(_file: String, cap disk: Files) -> Result[(), String] {
  mut end := byte_len(_file)
  while end > 0 && Int(byte_at(_file, end - 1)) != 47 {
    end -= 1
  }
  if end <= 1 {
    return Ok(())
  }
  folder := slice(_file, 0, end - 1)
  if disk.is_folder(folder) {
    return Ok(())
  }
  match disk.make_folder(folder) {
    Ok(_) => Ok(()),
    Err(problem) => Err(folder + ": " + problem.message),
  }
}

/// Finishes the write a journal lists, then removes the journal; with no
/// journal, nothing.
pub fn settle_journal(_folder: String, cap disk: Files) -> Result[(), String] {
  journal := journal_file(_folder)
  if !disk.exists(journal) {
    return Ok(())
  }
  text := disk.read(journal) except problem {
    return Err(journal + ": " + problem.message)
  }
  for line in split(text, "\n") {
    if starts_with(line, "write ") {
      file := slice(line, 6, byte_len(line))
      if disk.exists(file + ".new") {
        renamed(file + ".new", file, cap disk)!
      }
    } else if starts_with(line, "remove ") {
      file := slice(line, 7, byte_len(line))
      if disk.exists(file) {
        match disk.remove(file) {
          Ok(_) => (),
          Err(problem) => return Err(file + ": " + problem.message),
        }
      }
    }
  }
  match disk.remove(journal) {
    Ok(_) => Ok(()),
    Err(problem) => Err(journal + ": " + problem.message),
  }
}

/// Renames a file over another, in one step.
fn renamed(_from: String, _to: String, cap disk: Files) -> Result[(), String] {
  match disk.rename(_from, _to) {
    Ok(_) => Ok(()),
    Err(problem) => Err(problem.message),
  }
}
