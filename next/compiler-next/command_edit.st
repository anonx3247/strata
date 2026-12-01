//! `edit` (SPEC.md 14.3): the one way code is written. The definitions given
//! as text replace those of the same names in a module, or are added; the
//! whole change is elaborated in memory with the modules that use it, each
//! id kept by its name in its scope (3.1), and written only if it checks.

use std.io.{Console}

use std.fs.{Files}

use std.process.{Process}

use tree.{ModulePath, WholeModule, Names}

use program.{WrittenPackage, WrittenPackageModule, Package, PackageModule, Problem}

use files.{SourceModule}

use written.{WrittenModule, WrittenDefinition, WrittenImport}

use lex.{line_column}

use print.{print_module}

use print_scope.{default_settings}

use file_layout.{StoredModule}

use store.{PackageFiles, read_files, write_modules, module_file, lock_package, unlock_package}

use command_line.{Options, load_around, failed, mistaken}

use loading.{
  load_files,
  folder_among,
  paths_of,
  written_module,
  elaborate_among,
  settled_package,
  located,
  stamps_over,
  trust_entries,
  checks_of,
  stored_form,
  named_in,
}

/// A change to one module: the text given for it, and the definitions and
/// imports to remove (`NAME`, or `use a.b`). A module still text becomes a
/// module file, with what its text holds.
pub type Change = {
  pub module: ModulePath,
  pub text: String,
  pub removals: List[String],
}

/// What an edit would write: each module's file as it would hold it, the
/// places whose ids are gone, each as `module: place`, and the modules
/// checked again because they use what changed.
pub type Planned = {
  pub modules: List[StoredModule],
  pub removed: List[String],
  pub checked_again: List[ModulePath],
}

/// A module being changed: where its text as it is now ends in the text
/// read (the text given comes after), and both texts.
type Draft = {
  path: ModulePath,
  before: String,
  given: String,
  was_stored: Bool,
  written: WrittenModule,
}

/// Edits the package in `folder`: plans the changes in memory, then writes
/// every module file of the plan, all of them or none. A plan that does
/// not check writes nothing.
pub fn edit(
  _folder: String,
  _name: Option[String],
  _changes: List[Change],
  _dependencies: List[Package],
  _seed: String,
  cap disk: Files,
) -> Result[Planned, List[String]] {
  edit_once(_folder, _name, _changes, _dependencies, _seed, false, cap disk)
}

/// `edit` under the package's lock (SPEC.md 14.3): one runs at a time in a
/// package, so what one reads is what its plan changes. With
/// `removing_text`, the same write removes the text file of each module
/// changed: a module still text becomes its module file alone.
pub fn edit_under_lock(
  folder: String,
  name: Option[String],
  changes: List[Change],
  dependencies: List[Package],
  seed: String,
  removing_text: Bool,
  cap disk: Files,
  cap process: Process,
) -> Result[Planned, List[String]] {
  lock := lock_package(folder, cap disk, cap process) except problem {
    return Err([problem])
  }
  done := edit_once(folder, name, changes, dependencies, seed, removing_text, cap disk)
  unlock_package(lock, cap disk, cap process)
  done
}

/// One edit: read, planned, written.
fn edit_once(
  _folder: String,
  _name: Option[String],
  _changes: List[Change],
  _dependencies: List[Package],
  _seed: String,
  _removing_text: Bool,
  cap disk: Files,
) -> Result[Planned, List[String]] {
  files := read_files(_folder, _name, cap disk) except problem {
    return Err([problem])
  }
  planned := plan(files, _changes, [], _dependencies, _seed)!
  mut texts: List[String] = []
  if _removing_text {
    for source in files.texts {
      if is_changed(_changes, source.path) {
        mut texts.push(source.file)
      }
    }
  }
  match write_modules(_folder, planned.modules, texts, cap disk) {
    Ok(_) => Ok(planned),
    Err(problem) => Err([problem]),
  }
}

/// The module files an edit would write, or why it is refused. The stored
/// modules `also` are read again from their text and checked with the
/// change, as those that use a changed module are.
pub fn plan(
  _files: PackageFiles,
  _changes: List[Change],
  _also: List[ModulePath],
  _dependencies: List[Package],
  _seed: String,
) -> Result[Planned, List[String]] {
  loaded := load_files(_files, _dependencies)!
  program := _dependencies + [loaded.package]
  mut drafts: List[Draft] = []
  for change in _changes {
    mut before := ""
    mut was_stored := false
    for member in loaded.package.modules {
      if member.path == change.module {
        if is_stored(_files, member.path) {
          before = print_module(member, program, default_settings())
          was_stored = true
        }
      }
    }
    for source in _files.texts {
      if source.path == change.module {
        before = source.text
      }
    }
    earlier := written_module(before) except found {
      place := line_column(before, found.position)
      return Err(
        [f"{dotted(change.module)} (as stored):{place.line}:{place.column}: {found.message}"],
      )
    }
    padded := repeat(" ", byte_len(before)) + "\n" + change.text
    given := written_module(padded) except found {
      place := line_column(change.text, found.position - byte_len(before) - 1)
      return Err([f"<input>:{place.line}:{place.column}: {found.message}"])
    }
    written := merged(earlier, before, given, padded, change.removals) except problem {
      return Err([f"{dotted(change.module)}: {problem}"])
    }
    mut drafts.push(Draft { path: change.module, before, given: change.text, was_stored, written })
  }
  mut again := dependents(_files, _changes)
  for path in _also {
    if !contains(again, path) && !is_changed(_changes, path) {
      mut again.push(path)
    }
  }
  mut modules: List[WrittenPackageModule] = []
  mut sources: List[SourceModule] = []
  mut paths := paths_of(loaded.package.modules)
  for source in _files.texts {
    mut paths.push(source.path)
  }
  for draft in drafts {
    if !contains(paths, draft.path) {
      mut paths.push(draft.path)
    }
  }
  for draft in drafts {
    mut modules.push(
      WrittenPackageModule {
        path: draft.path,
        folder: folder_among(path: draft.path, modules: paths),
        text: draft.before,
        module: draft.written,
      },
    )
  }
  for source in _files.texts {
    if !is_changed(_changes, source.path) {
      written := written_module(source.text) except found {
        return Err([located(source, found.position, found.message)])
      }
      mut modules.push(
        WrittenPackageModule { path: source.path, folder: source.folder, text: source.text, module: written },
      )
      mut sources.push(source)
    }
  }
  for member in loaded.package.modules {
    if contains(again, member.path) {
      text := print_module(member, program, default_settings())
      written := written_module(text) except found {
        place := line_column(text, found.position)
        return Err(
          [f"{dotted(member.path)} (as stored):{place.line}:{place.column}: {found.message}"],
        )
      }
      folder := folder_among(path: member.path, modules: paths)
      mut modules.push(WrittenPackageModule { path: member.path, folder, text, module: written })
      mut sources.push(
        SourceModule { path: member.path, folder, file: dotted(member.path) + " (as stored)", text },
      )
    }
  }
  mut kept: List[PackageModule] = []
  mut earlier_forms: List[PackageModule] = []
  for member in loaded.package.modules {
    if is_stored(_files, member.path) {
      if is_changed(_changes, member.path) || contains(again, member.path) {
        mut earlier_forms.push(member)
      } else {
        mut kept.push(member)
      }
    }
  }
  elaborated := elaborate_among(
    WrittenPackage { name: _files.name, modules },
    kept,
    _dependencies,
  ) except problems {
    mut messages: List[String] = []
    for found in problems {
      mut messages.push(placed_problem(drafts, sources, found))
    }
    return Err(messages)
  }
  around := _dependencies + [Package { name: _files.name, modules: kept }]
  settled := settled_package(elaborated, around, Some(earlier_forms), _seed)
  mut all: List[PackageModule] = kept
  for member in settled.modules {
    mut all.push(member)
  }
  whole := _dependencies + [Package { name: _files.name, modules: all }]
  mut stamps := stamps_over(whole)
  mut unchanged: List[ModulePath] = []
  for member in kept {
    mut unchanged.push(member.path)
  }
  trust_entries(mut stamps, _files, unchanged)
  named := named_in(whole)
  mut stored: List[StoredModule] = []
  for member in settled.modules {
    if is_changed(_changes, member.path) || contains(again, member.path) {
      checks := checks_of(mut stamps, member)
      form := stored_form(named, member, checks) except problem {
        return Err([problem])
      }
      mut stored.push(form)
    }
  }
  mut removed: List[String] = []
  for gone in settled.removed {
    mut removed.push(dotted(gone.module) + ": " + gone.place)
  }
  Ok(Planned { modules: stored, removed, checked_again: again })
}

/// A module's path as text, without its package.
pub fn dotted(_path: ModulePath) -> String {
  join(_path.path, ".")
}

fn is_stored(_files: PackageFiles, _path: ModulePath) -> Bool {
  for file in _files.stored {
    if file.stored.path == _path {
      return true
    }
  }
  false
}

fn is_changed(_changes: List[Change], _path: ModulePath) -> Bool {
  for change in _changes {
    if change.module == _path {
      return true
    }
  }
  false
}

/// The stored modules that use a changed module, directly or through
/// others, the changed ones left out: they are checked again with it.
fn dependents(_files: PackageFiles, _changes: List[Change]) -> List[ModulePath] {
  mut reached: List[ModulePath] = []
  for change in _changes {
    mut reached.push(change.module)
  }
  mut found: List[ModulePath] = []
  mut grown := true
  while grown {
    grown = false
    for file in _files.stored {
      path := file.stored.path
      if !contains(reached, path) {
        mut uses := false
        for reference in file.stored.references {
          if contains(reached, reference.key.module) {
            uses = true
          }
        }
        for imported in file.stored.module.imports {
          used := match imported {
            WholeModule { module, .. } => module,
            Names { module, .. } => module,
          }
          if contains(reached, used) {
            uses = true
          }
        }
        if uses {
          mut reached.push(path)
          mut found.push(path)
          grown = true
        }
      }
    }
  }
  found
}

/// What a definition is matched by in its module (SPEC.md 3.1): its name,
/// or for an impl, which has none, its trait and target as written.
fn definition_key(_definition: WrittenDefinition, _text: String) -> String {
  if _definition.name != "" {
    return _definition.name
  }
  mut end := _definition.position
  while end < byte_len(_text) && Int(byte_at(_text, end)) != 123 {
    end += 1
  }
  mut key := ""
  for part in split(slice(_text, _definition.position, end), " ") {
    for piece in split(part, "\n") {
      key += piece
    }
  }
  key
}

fn import_key(_import: WrittenImport) -> String {
  join(_import.path, ".")
}

/// A module as written with the definitions and imports given put in: each
/// replaces the one of its name, or is added after the others; then the
/// removals are made. A removal of what the module does not have is an
/// error.
fn merged(
  _earlier: WrittenModule,
  _earlier_text: String,
  _given: WrittenModule,
  _given_text: String,
  _removals: List[String],
) -> Result[WrittenModule, String] {
  mut imports: List[WrittenImport] = []
  for imported in _earlier.imports {
    mut replaced := imported
    for given in _given.imports {
      if import_key(given) == import_key(imported) {
        replaced = given
      }
    }
    mut imports.push(replaced)
  }
  for given in _given.imports {
    mut known := false
    for imported in _earlier.imports {
      if import_key(given) == import_key(imported) {
        known = true
      }
    }
    if !known {
      mut imports.push(given)
    }
  }
  mut definitions: List[WrittenDefinition] = []
  for definition in _earlier.definitions {
    mut replaced := definition
    for given in _given.definitions {
      if definition_key(given, _given_text) == definition_key(definition, _earlier_text) {
        replaced = given
      }
    }
    mut definitions.push(replaced)
  }
  for given in _given.definitions {
    mut known := false
    for definition in _earlier.definitions {
      if definition_key(given, _given_text) == definition_key(definition, _earlier_text) {
        known = true
      }
    }
    if !known {
      mut definitions.push(given)
    }
  }
  for removal in _removals {
    if starts_with(removal, "use ") {
      wanted := slice(removal, 4, byte_len(removal))
      mut left: List[WrittenImport] = []
      for imported in imports {
        if import_key(imported) != wanted {
          mut left.push(imported)
        }
      }
      if len(left) == len(imports) {
        return Err(f"no import `{wanted}` to remove")
      }
      imports = left
    } else {
      mut left: List[WrittenDefinition] = []
      for definition in definitions {
        if definition.name != removal {
          mut left.push(definition)
        }
      }
      if len(left) == len(definitions) {
        return Err(f"no definition `{removal}` to remove")
      }
      definitions = left
    }
  }
  doc := if len(_given.doc) > 0 {
    _given.doc
  } else {
    _earlier.doc
  }
  Ok(WrittenModule { doc, imports, definitions })
}

/// A problem at its place: in the text given for a changed module
/// (`<input>`), in that module as it was, or in another module's text.
fn placed_problem(_drafts: List[Draft], _sources: List[SourceModule], _problem: Problem) -> String {
  for draft in _drafts {
    if draft.path == _problem.module {
      start := byte_len(draft.before) + 1
      if _problem.position >= start {
        place := line_column(draft.given, _problem.position - start)
        return f"<input>:{place.line}:{place.column}: {_problem.message}"
      }
      place := line_column(draft.before, _problem.position)
      return f"{dotted(draft.path)} (as it was):{place.line}:{place.column}: {_problem.message}"
    }
  }
  for source in _sources {
    if source.path == _problem.module {
      return located(source, _problem.position, _problem.message)
    }
  }
  dotted(_problem.module) + ": " + _problem.message
}

/// A text as a JSON string.
pub fn json_text(_text: String) -> String {
  mut out := "\""
  mut index := 0
  mut start := 0
  while index < byte_len(_text) {
    byte := Int(byte_at(_text, index))
    escape := if byte == 34 {
      "\\\""
    } else if byte == 92 {
      "\\\\"
    } else if byte == 10 {
      "\\n"
    } else if byte == 13 {
      "\\r"
    } else if byte == 9 {
      "\\t"
    } else {
      ""
    }
    if escape != "" {
      out = out + slice(_text, start, index) + escape
      start = index + 1
    }
    index += 1
  }
  out + slice(_text, start, byte_len(_text)) + "\""
}

/// Texts as a JSON array of strings.
pub fn json_list(_texts: List[String]) -> String {
  mut parts: List[String] = []
  for text in _texts {
    mut parts.push(json_text(text))
  }
  "[" + join(parts, ", ") + "]"
}

/// Prints problems: each on standard error, or with `--json` as one object
/// on standard output, with its file, line and column when it has them.
pub fn say_problems(_messages: List[String], _json: Bool, cap console: Console) {
  for message in _messages {
    if _json {
      console.print(json_problem(message))
    } else {
      console.print_error(message)
    }
  }
}

/// A problem written `file:line:column: message` as a JSON object of those
/// four; any other as its message alone.
pub fn json_problem(_message: String) -> String {
  parts := split(_message, ":")
  if len(parts) >= 4 && is_number(parts[1]) && is_number(parts[2]) {
    start := byte_len(parts[0]) + byte_len(parts[1]) + byte_len(parts[2]) + 3
    rest := slice(_message, start, byte_len(_message))
    text := if starts_with(rest, " ") {
      slice(rest, 1, byte_len(rest))
    } else {
      rest
    }
    return "{\"file\": "
      + json_text(parts[0])
      + ", \"line\": "
      + parts[1]
      + ", \"column\": "
      + parts[2]
      + ", \"message\": "
      + json_text(text)
      + "}"
  }
  "{\"message\": " + json_text(_message) + "}"
}

fn is_number(_text: String) -> Bool {
  mut index := 0
  while index < byte_len(_text) {
    byte := Int(byte_at(_text, index))
    if byte < 48 || byte > 57 {
      return false
    }
    index += 1
  }
  byte_len(_text) > 0
}

/// Says what an edit wrote, or why it was refused; the exit code.
pub fn report(_folder: String, _result: Result[Planned, List[String]], _json: Bool, cap console: Console, cap disk: Files) -> Int {
  match _result {
    Ok(planned) => {
      mut written: List[String] = []
      for stored in planned.modules {
        mut written.push(module_file(_folder, stored.path, cap disk))
      }
      mut again: List[String] = []
      for path in planned.checked_again {
        mut again.push(dotted(path))
      }
      if _json {
        console.print(
          "{\"written\": "
            + json_list(written)
            + ", \"removed\": "
            + json_list(planned.removed)
            + ", \"checked_again\": "
            + json_list(again)
            + "}",
        )
      } else {
        for file in written {
          console.print("wrote " + file)
        }
        for place in planned.removed {
          console.print("removed " + place)
        }
        if len(again) > 0 {
          console.print("checked again: " + join(again, ", "))
        }
      }
      0
    },
    Err(messages) => {
      say_problems(messages, _json, cap console)
      1
    },
  }
}

/// The seed new ids are drawn from: the one given (`--seed`, for tests and
/// for builds that must give the same ids), else one drawn at random, so
/// that two edits on two branches don't draw the same ids.
pub fn seed_of(_given: Option[String], cap process: Process) -> String {
  match _given {
    Some(given) => given,
    None => match process.run("od", ["-An", "-N8", "-tu8", "/dev/urandom"], "") {
      Ok(finished) => {
        drawn := trimmed(finished.output)
        if finished.code == 0 && drawn != "" {
          "random:" + drawn
        } else {
          "random"
        }
      },
      Err(_) => "random",
    },
  }
}

/// A text without the spaces and newlines around it.
fn trimmed(_text: String) -> String {
  mut start := 0
  mut end := byte_len(_text)
  while start < end && is_blank(Int(byte_at(_text, start))) {
    start += 1
  }
  while end > start && is_blank(Int(byte_at(_text, end - 1))) {
    end -= 1
  }
  slice(_text, start, end)
}

fn is_blank(_byte: Int) -> Bool {
  _byte == 32 || _byte == 10 || _byte == 9 || _byte == 13
}

/// `next edit FOLDER MODULE [--rm NAME]…`: the text piped in replaces or
/// adds the definitions it gives in the module; with `--rm`, nothing is
/// read and the names given are removed.
pub fn run_edit(
  _folder: String,
  _name: Option[String],
  _module: String,
  _removals: List[String],
  _seed: String,
  _dependencies: List[Package],
  _json: Bool,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  files := read_files(_folder, _name, cap disk) except problem {
    console.print_error(problem)
    return 1
  }
  text := if len(_removals) > 0 {
    ""
  } else {
    disk.read("/dev/stdin") except problem {
      console.print_error("next edit: the definitions are piped in: " + problem.message)
      return 2
    }
  }
  change := Change {
    module: ModulePath { package: files.name, path: split(_module, ".") },
    text,
    removals: _removals,
  }
  done := edit_under_lock(
    folder: _folder,
    name: _name,
    changes: [change],
    dependencies: _dependencies,
    seed: _seed,
    removing_text: false,
    cap disk,
    cap process,
  )
  report(_folder, done, _json, cap console, cap disk)
}

/// `next edit FOLDER MODULE [--rm NAME]… [--seed SEED] [--json] < text`.
pub fn command(_options: Options, cap console: Console, cap disk: Files, cap process: Process) -> Int {
  module := get(_options.extras, 0) or {
    return mistaken(["next edit: which module? `next edit FOLDER MODULE < text`"], cap console)
  }
  around := load_around(_options, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  run_edit(
    _options.folder,
    around.name,
    module,
    _options.removals,
    seed_of(_options.values.get("--seed"), cap process),
    around.packages,
    contains(_options.flags, "--json"),
    cap console,
    cap disk,
    cap process,
  )
}
