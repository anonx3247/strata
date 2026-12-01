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
  cap disk: Files,
) -> Result[SourcePackage, String] {
  package := _name or {
    match disk.read(_folder + "/strata.toml") {
      Ok(toml) => package_name(toml) or {
        return _folder + "/strata.toml: no `name = \"…\"`"
      },
      Err(problem) => return _folder + "/strata.toml: " + problem.message,
    }
  }
  mut modules: List[SourceModule] = []
  match read_folder(package, _folder, [], 16, mut modules, cap disk) {
    Ok(_) => SourcePackage { name: package, modules },
    Err(problem) => problem,
  }
}

/// The package's name in a strata.toml's text: `name = "…"` of `[package]`,
/// or before any section.
pub fn package_name(_toml: String) -> Option[String] {
  mut section := ""
  for line in split(_toml, "\n") {
    entry := without_spaces(line)
    if starts_with(entry, "[") {
      section = entry
    } else if (section == "" || section == "[package]") && starts_with(entry, "name") {
      rest := without_spaces(slice(entry, 4, byte_len(entry)))
      if starts_with(rest, "=") {
        value := without_spaces(slice(rest, 1, byte_len(rest)))
        if byte_len(value) >= 2
          && starts_with(value, "\"")
          && ends_with(value, "\"") {
          return Some(slice(value, 1, byte_len(value) - 1))
        }
      }
    }
  }
  None
}

/// A package another uses: its name, and the path to its folder as
/// strata.toml writes it.
pub type Dependency = { pub name: String, pub path: String }

/// The `[dependencies]` of a strata.toml's text (SPEC.md 5.1): each
/// `name = { path = "…" }`. Else what is wrong with a line of the section.
pub fn package_dependencies(_toml: String) -> Result[List[Dependency], String] {
  mut found: List[Dependency] = []
  mut section := ""
  for line in split(_toml, "\n") {
    entry := without_spaces(line)
    if starts_with(entry, "[") {
      section = entry
    } else if section == "[dependencies]" && entry != "" && !starts_with(entry, "#") {
      dependency := dependency_of(entry) or {
        return Err("`" + entry + "`: a dependency is written `name = \{ path = \"folder\" \}`")
      }
      for other in found {
        if other.name == dependency.name {
          return Err("the dependency `" + dependency.name + "` is listed twice")
        }
      }
      mut found.push(dependency)
    }
  }
  Ok(found)
}

/// One line of `[dependencies]`: `name = { path = "…" }`.
fn dependency_of(_entry: String) -> Option[Dependency] {
  parts := split(_entry, "=")
  if len(parts) != 3 {
    return None
  }
  name := without_spaces(parts[0])
  opening := without_spaces(parts[1])
  closing := without_spaces(parts[2])
  if name == "" || !starts_with(opening, "{") || without_spaces(slice(opening, 1, byte_len(opening))) != "path" || !ends_with(closing, "}") {
    return None
  }
  quoted := without_spaces(slice(closing, 0, byte_len(closing) - 1))
  if byte_len(quoted) < 2 || !starts_with(quoted, "\"") || !ends_with(quoted, "\"") {
    return None
  }
  Some(Dependency { name, path: slice(quoted, 1, byte_len(quoted) - 1) })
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
  cap disk: Files,
) -> Result[(), String] {
  names := disk.list(_folder) except problem {
    return _folder + ": " + problem.message
  }
  for name in names {
    file := _folder + "/" + name
    if starts_with(name, ".") {
      continue
    }
    if disk.is_folder(file) {
      if _depth > 0 && !disk.exists(file + "/strata.toml") {
        match read_folder(
          _package,
          file,
          _inside + [name],
          _depth - 1,
          mut _modules,
          cap disk,
        ) {
          Ok(_) => (),
          Err(problem) => return problem,
        }
      }
    } else if ends_with(name, ".st") {
      match disk.read(file) {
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

/// a package's name is read from `[package]`, and its dependencies from `[dependencies]`
test a_packages_dependencies_are_read_from_its_strata_toml {
  toml := "[package]\nname = \"shop\"\n\n[dependencies]\nmoney = \{ path = \"../money\" \}\n# a note\ntax={path=\"tax\"}\n"
  assert package_name(toml) == Some("shop")
  assert package_dependencies(toml) == Ok([Dependency { name: "money", path: "../money" }, Dependency { name: "tax", path: "tax" }])
  assert package_dependencies("name = \"hello\"\n") == Ok([])
  assert package_dependencies("[dependencies]\nmoney = \"../money\"\n") is Err(_)
  assert package_dependencies("[dependencies]\na = \{ path = \"a\" \}\na = \{ path = \"b\" \}\n") is Err(_)
  assert package_name("[dependencies]\nname = \{ path = \"x\" \}\n") == None
}
