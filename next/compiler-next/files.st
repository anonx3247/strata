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

/// The package's name in a strata.toml's text: `name = "…"` of `[package]`,
/// or before any section.
pub fn package_name(_toml: String) -> Option[String] {
  mut section := ""
  for line in _toml.split("\n") {
    entry := without_spaces(line)
    if entry.starts_with("[") {
      section = entry
    } else if (section == "" || section == "[package]")
      && entry.starts_with("name") {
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

/// A package another uses: its name, and the path to its folder as
/// strata.toml writes it.
pub type Dependency = { pub name: String, pub path: String }

/// The `[dependencies]` of a strata.toml's text (SPEC.md 5.1): each
/// `name = { path = "…" }`. Else what is wrong with a line of the section.
pub fn package_dependencies(_toml: String) -> Result[List[Dependency], String] {
  mut found: List[Dependency] = []
  mut section := ""
  for line in _toml.split("\n") {
    entry := without_spaces(line)
    if entry.starts_with("[") {
      section = entry
    } else if section == "[dependencies]"
      && entry != ""
      && !entry.starts_with("#") {
      dependency := dependency_of(entry) or {
        return "`"
          + entry
          + "`: a dependency is written `name = { path = \"folder\" }`"
      }
      for other in found {
        if other.name == dependency.name {
          return "the dependency `" + dependency.name + "` is listed twice"
        }
      }
      mut found.push(dependency)
    }
  }
  found
}

/// One line of `[dependencies]`: `name = { path = "…" }`.
fn dependency_of(_entry: String) -> Option[Dependency] {
  parts := _entry.split("=")
  if parts.len() != 3 {
    return None
  }
  name := without_spaces(parts[0])
  opening := without_spaces(parts[1])
  closing := without_spaces(parts[2])
  if name == ""
    || !opening.starts_with("{")
    || without_spaces(opening.slice(from: 1, to: opening.byte_len())) != "path"
    || !closing.ends_with("}") {
    return None
  }
  quoted := without_spaces(closing.slice(from: 0, to: closing.byte_len() - 1))
  if quoted.byte_len() < 2
    || !quoted.starts_with("\"")
    || !quoted.ends_with("\"") {
    return None
  }
  Dependency { name, path: quoted.slice(from: 1, to: quoted.byte_len() - 1) }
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

/// a package's name is read from `[package]`, and its dependencies from `[dependencies]`
test a_packages_dependencies_are_read_from_its_strata_toml {
  toml := "[package]\nname = \"shop\"\n\n[dependencies]\nmoney = { path = \"../money\" }\n# a note\ntax={path=\"tax\"}\n"
  assert package_name(toml) == Some("shop")
  assert package_dependencies(toml)
    == Ok(
      [
        Dependency { name: "money", path: "../money" },
        Dependency { name: "tax", path: "tax" },
      ],
    )
  assert package_dependencies("name = \"hello\"\n") == Ok([])
  assert package_dependencies(
    "[dependencies]\nmoney = \"../money\"\n",
  ) is Err(_)
  assert package_dependencies(
    "[dependencies]\na = { path = \"a\" }\na = { path = \"b\" }\n",
  ) is Err(_)
  assert package_name("[dependencies]\nname = { path = \"x\" }\n") == None
}
