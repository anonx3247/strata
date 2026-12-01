//! `merge-file`, `view-file` and `setup-git` (SPEC.md 4.9 and 14.6): git
//! merges a module file through `merge-file` and shows one as code through
//! `view-file`; `setup-git` tells git so.

use std.io.Console
use std.fs.Files
use std.process.Process
use tree.{Module, ModulePath}
use program.{Package, PackageModule, module_place}
use files.{package_name}
use file_layout.{StoredModule}
use encode.{encode_module}
use decode.{decode_file}
use print.{print_module}
use print_scope.{default_settings}
use merge.{Merge, merge_stored}
use command_line.{Options, load_dependencies, failed, mistaken}

/// `next merge-file BASE OURS THEIRS [PATH]`: merges the module files OURS
/// and THEIRS, two versions of BASE, and writes the merge to OURS. PATH is
/// where the module is in the repository. The exit code is 0 when the
/// merge holds no conflict, 1 when it holds one (git then lists the file
/// as conflicted), 2 when a file can't be read: OURS is then as it was.
pub fn command(
  options: Options,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  if options.command == "setup-git" {
    return setup_git(folder: options.folder, next: options.extras.get(0) or "next", cap console, cap disk, cap process)
  }
  if options.command == "view-file" {
    return view_file(options, cap console, cap disk, cap process)
  }
  ours_file := options.extras.get(0) or {
    return mistaken(messages: ["next merge-file BASE OURS THEIRS [PATH]"], cap console)
  }
  theirs_file := options.extras.get(1) or {
    return mistaken(messages: ["next merge-file BASE OURS THEIRS [PATH]"], cap console)
  }
  shown := options.extras.get(2) or ours_file
  path := match options.extras.get(2) {
    Some(place) => path_of(file: place, cap disk),
    None => no_path(),
  }
  base := module_in(file: options.folder, path, cap disk) except problem {
    console.print_error(problem)
    return 2
  }
  ours := module_in(file: ours_file, path, cap disk) except problem {
    console.print_error(problem)
    return 2
  }
  theirs := module_in(file: theirs_file, path, cap disk) except problem {
    console.print_error(problem)
    return 2
  }
  merged := merge_stored(base, ours, theirs)
  written := written_merge(merged) except problem {
    console.print_error(f"{shown}: the merge can't be written: {problem}")
    return 2
  }
  match disk.write_bytes(path: ours_file, contents: written) {
    Ok(_) => (),
    Err(problem) => {
      console.print_error(ours_file + ": " + problem.message)
      return 2
    },
  }
  for note in merged.notes {
    console.print_error(f"{shown}: {note}")
  }
  for name in merged.conflicts {
    console.print_error(f"{shown}: `{name}` is changed on both sides: it holds both, until an edit gives it")
  }
  if merged.conflicts.len() > 0 {
    1
  } else {
    0
  }
}

/// The bytes of a merge's file. The file is read back before it is
/// written: what git gets is a module file that holds the merge.
pub fn written_merge(_merged: Merge) -> Result[List[u8], String] {
  bytes := encode_module(_merged.stored) except problem {
    return problem.message
  }
  match decode_file(bytes, path: _merged.stored.path) {
    Ok(read) => if read != _merged.stored {
      return "its file reads back as another module"
    },
    Err(problem) => return f"its file is refused at byte {problem.position}: {problem.message}",
  }
  mut content: List[u8] = []
  for byte in bytes {
    match u8(byte) {
      Ok(small) => mut content.push(small),
      Err(_) => (),
    }
  }
  content
}

/// The module a file holds; an empty file (git's base for a file both
/// sides added) holds an empty module.
fn module_in(file: String, path: ModulePath, cap disk: Files) -> Result[StoredModule, String] {
  given := disk.read_bytes(file) except problem {
    return file + ": " + problem.message
  }
  if given.len() == 0 {
    return StoredModule {
      path,
      module: Module {
        doc: [],
        imports: [],
        definitions: [],
        names: Dict {},
        local_names: Dict {},
        docs: Dict {},
        comments: Dict {},
      },
      references: [],
      checks: [],
    }
  }
  mut bytes: List[Int] = []
  for byte in given {
    mut bytes.push(Int(byte))
  }
  match decode_file(bytes, path) {
    Ok(stored) => stored,
    Err(problem) => f"{file}: byte {problem.position}: {problem.message}",
  }
}

/// The path of a module read with no place in a package.
fn no_path() -> ModulePath {
  ModulePath { package: "module file", path: ["module"] }
}

/// The module a file of a repository holds, from where it is: its package
/// is the nearest folder above it with a strata.toml.
pub fn path_of(file: String, cap disk: Files) -> ModulePath {
  parts := file.split("/")
  mut depth := parts.len() - 1
  while depth >= 0 {
    folder := if depth == 0 {
      "."
    } else {
      join(parts: parts.take(depth), separator: "/")
    }
    match disk.read(folder + "/strata.toml") {
      Ok(toml) => match package_name(toml) {
        Some(package) => {
          mut inside: List[String] = parts.drop(depth)
          last := inside.len() - 1
          stem := inside.get(last) or ""
          if stem.ends_with(".strata") && last >= 0 {
            inside = inside.take(last) + [stem.slice(from: 0, to: stem.byte_len() - 7)]
          }
          return ModulePath { package, path: module_place(inside).path }
        },
        None => (),
      },
      Err(_) => (),
    }
    depth -= 1
  }
  no_path()
}

/// `next view-file FILE`: a module file alone, as code: what git shows for
/// it in `git diff`, `git log -p` and `git show`. The other modules of its
/// package are not read: git gives the file alone, so a name of theirs is
/// the one the file recorded.
fn view_file(
  options: Options,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  stored := module_in(file: options.folder, path: no_path(), cap disk) except problem {
    return failed(messages: [problem], cap console)
  }
  around := load_dependencies(options, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  mut program: List[Package] = around.packages
  mut known: List[ModulePath] = []
  for package in program {
    for member in package.modules {
      mut known.push(member.path)
    }
  }
  // the modules the file names and that are not read: each as its names
  mut others: Dict[ModulePath, Module] = Dict {}
  for reference in stored.references {
    if !known.contains(reference.key.module) {
      mut module := others.get(reference.key.module) or {
        Module {
          doc: [],
          imports: [],
          definitions: [],
          names: Dict {},
          local_names: Dict {},
          docs: Dict {},
          comments: Dict {},
        }
      }
      mut module.names.insert(key: reference.key.id, value: reference.name)
      mut others.insert(key: reference.key.module, value: module)
    }
  }
  for (path, module) in others.items() {
    mut program.push(Package { name: path.package, modules: [PackageModule { path, module }] })
  }
  member := PackageModule { path: stored.path, module: stored.module }
  mut program.push(Package { name: stored.path.package, modules: [member] })
  console.print(print_module(module: member, program, settings: default_settings()))
  0
}

/// `next setup-git FOLDER [NEXT]`: in the repository FOLDER is in, git
/// merges the module files under FOLDER through `NEXT merge-file` and shows
/// them through `NEXT view-file` (NEXT is the command git runs, `next` when
/// not given). The two settings go in the repository's git config, the
/// line that names them in FOLDER/.gitattributes.
fn setup_git(
  folder: String,
  next: String,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  settings := [
    ["merge.strata-module.name", "Strata module files, merged definition by definition"],
    ["merge.strata-module.driver", next + " merge-file %O %A %B %P"],
    ["diff.strata-module.textconv", next + " view-file"],
  ]
  for setting in settings {
    match process.run(
      program: "git",
      arguments: ["-C", folder, "config", setting.get(0) or "", setting.get(1) or ""],
      input: "",
    ) {
      Ok(finished) => if finished.code != 0 {
        return failed(messages: ["git config: " + finished.errors], cap console)
      },
      Err(problem) => return failed(messages: ["git: " + problem.message], cap console),
    }
  }
  line := "*.strata merge=strata-module diff=strata-module"
  file := folder + "/.gitattributes"
  held := disk.read(file) except { "" }
  if !held.split("\n").contains(line) {
    text := if held == "" || held.ends_with("\n") {
      held + line + "\n"
    } else {
      held + "\n" + line + "\n"
    }
    match disk.write(path: file, text) {
      Ok(_) => (),
      Err(problem) => return failed(messages: [file + ": " + problem.message], cap console),
    }
  }
  console.print(f"git merges and shows the module files under {folder} through `{next}` ({file})")
  0
}
