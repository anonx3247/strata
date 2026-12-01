//! Reading a package folder: every `.st` file under it as a module's text.

use std.fs.{Files}

use tree.{ModulePath}

use program.{module_place}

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
  _folder: String,
  _name: Option[String],
  cap files: Files,
) -> Result[SourcePackage, String] {
  package := _name or {
    match files.read(_folder + "/strata.toml") {
      Ok(toml) => package_name(toml) or {
        return _folder + "/strata.toml: no `name = \"…\"`"
      },
      Err(problem) => return _folder + "/strata.toml: " + problem.message,
    }
  }
  mut modules: List[SourceModule] = []
  match read_folder(package, _folder, [], 16, mut modules, cap files) {
    Ok(_) => SourcePackage { name: package, modules },
    Err(problem) => problem,
  }
}

/// The value of `name = "…"` in a strata.toml's text.
pub fn package_name(_toml: String) -> Option[String] {
  for line in split(_toml, "\n") {
    entry := without_spaces(line)
    if starts_with(entry, "name") {
      rest := without_spaces(slice(entry, 4, byte_len(entry)))
      if starts_with(rest, "=") {
        value := without_spaces(slice(rest, 1, byte_len(rest)))
        if byte_len(value) >= 2
          && starts_with(value, "\"")
          && ends_with(value, "\"") {
          return slice(value, 1, byte_len(value) - 1)
        }
      }
    }
  }
  None
}

/// `line` without the spaces and tabs around it.
fn without_spaces(_line: String) -> String {
  mut start := 0
  mut end := byte_len(_line)
  while start < end
    && (Int(byte_at(_line, start)) == 32 || Int(byte_at(_line, start)) == 9) {
    start += 1
  }
  while end > start
    && (Int(byte_at(_line, end - 1)) == 32
      || Int(byte_at(_line, end - 1)) == 9
      || Int(byte_at(_line, end - 1)) == 13) {
    end -= 1
  }
  slice(_line, start, end)
}

/// Adds the modules of the `.st` files under `folder`, whose path in the
/// package is `inside`; a folder with its own strata.toml is another package
/// (SPEC.md 5.1). `depth` bounds how deep folders are read.
fn read_folder(
  _package: String,
  _folder: String,
  _inside: List[String],
  _depth: Int,
  mut _modules: List[SourceModule],
  cap files: Files,
) -> Result[(), String] {
  names := files.list(_folder) except problem {
    return _folder + ": " + problem.message
  }
  for name in names {
    file := _folder + "/" + name
    if starts_with(name, ".") {
      continue
    }
    if files.is_folder(file) {
      if _depth > 0 && !files.exists(file + "/strata.toml") {
        match read_folder(
          _package,
          file,
          _inside + [name],
          _depth - 1,
          mut _modules,
          cap files,
        ) {
          Ok(_) => (),
          Err(problem) => return problem,
        }
      }
    } else if ends_with(name, ".st") {
      match files.read(file) {
        Ok(text) => {
          place := module_place(_inside + [slice(name, 0, byte_len(name) - 3)])
          mut _modules.push(
            SourceModule {
              path: ModulePath { package: _package, path: place.path },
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
}

/// a package's name is read from its strata.toml
test a_packages_name_is_read_from_its_strata_toml {
  assert package_name("# a program\nname = \"hello\"\n") == Some("hello")
  assert package_name("  name=\"a b\"  \nother = 1") == Some("a b")
  assert package_name("named = 3\n") == None
}
