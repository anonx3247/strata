//! Reading a package folder: every `.st` file under it as a module's text.

use std.fs.Files
use tree.ModulePath
use program.module_place

/// A package as read from a folder.
pub type SourcePackage = { pub name: String, pub modules: List[SourceModule] }

/// A module's text, its path in its package, the folder its file sits in (from the package's folder), and the file it was read from.
pub type SourceModule = {
  pub path: ModulePath,
  pub folder: List[String],
  pub file: String,
  pub text: String,
}

/// The package in `folder`: named `name`, or else by the `name` of its
/// strata.toml.
pub fn read_package(
  folder: String,
  name: Option[String],
  cap disk: Files,
) -> Result[SourcePackage, String] {
  package := name or {
    match disk.read(folder + "/strata.toml") {
      Ok(toml) => package_name(toml) or {
        return folder + "/strata.toml: no `name = \"…\"`"
      },
      Err(problem) => return folder + "/strata.toml: " + problem.message,
    }
  }
  mut modules: List[SourceModule] = []
  match read_folder(
    package,
    folder,
    inside: [],
    depth: 16,
    mut modules,
    cap disk,
  ) {
    Ok(_) => SourcePackage { name: package, modules },
    Err(problem) => problem,
  }
}

/// The value of `name = "…"` in a strata.toml's text.
pub fn package_name(_toml: String) -> Option[String] {
  for line in _toml.split("\n") {
    entry := without_spaces(line)
    if entry.starts_with("name") {
      rest := without_spaces(entry.slice(from: 4, to: entry.byte_len()))
      if rest.starts_with("=") {
        value := without_spaces(rest.slice(from: 1, to: rest.byte_len()))
        if value.byte_len() >= 2
          && value.starts_with("\"")
          && value.ends_with("\"") {
          return value.slice(from: 1, to: value.byte_len() - 1)
        }
      }
    }
  }
  None
}

/// `line` without the spaces and tabs around it.
fn without_spaces(_line: String) -> String {
  mut start := 0
  mut end := _line.byte_len()
  while start < end
    && (Int(_line.byte_at(start)) == 32 || Int(_line.byte_at(start)) == 9) {
    start += 1
  }
  while end > start
    && (Int(_line.byte_at(end - 1)) == 32
      || Int(_line.byte_at(end - 1)) == 9
      || Int(_line.byte_at(end - 1)) == 13) {
    end -= 1
  }
  _line.slice(from: start, to: end)
}

/// Adds the modules of the `.st` files under `folder`, whose path in the
/// package is `inside`; a folder with its own strata.toml is another package
/// (SPEC.md 5.1). `depth` bounds how deep folders are read.
fn read_folder(
  package, folder: String,
  inside: List[String],
  depth: Int,
  mut modules: List[SourceModule],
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
      if depth > 0 && !disk.exists(file + "/strata.toml") {
        match read_folder(
          package,
          folder: file,
          inside: inside + [name],
          depth: depth - 1,
          mut modules,
          cap disk,
        ) {
          Ok(_) => (),
          Err(problem) => return problem,
        }
      }
    } else if name.ends_with(".st") {
      match disk.read(file) {
        Ok(text) => {
          place := module_place(
            inside + [name.slice(from: 0, to: name.byte_len() - 3)],
          )
          mut modules.push(
            SourceModule {
              path: ModulePath { package, path: place.path },
              folder: place.folder,
              file,
              text,
            },
          )
        },
        Err(problem) => return file + ": " + problem.message,
      }
    }
  }
  ()
}

/// a package's name is read from its strata.toml
test a_packages_name_is_read_from_its_strata_toml {
  assert package_name("# a program\nname = \"hello\"\n") == Some("hello")
  assert package_name("  name=\"a b\"  \nother = 1") == Some("a b")
  assert package_name("named = 3\n") == None
}
