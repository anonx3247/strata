//! `edit` (SPEC.md 14.3): the one way code is written. The definitions given
//! as text replace those of the same names in a module, or are added; the
//! whole change is elaborated in memory with the modules that use it, each
//! id kept by its name in its scope (3.1), and written only if it checks.

use std.io.Console
use std.fs.Files
use std.process.Process
use tree.{ModulePath, WholeModule, Names}
use program.{
  WrittenPackage,
  WrittenPackageModule,
  Package,
  PackageModule,
  Problem,
}
use files.SourceModule
use written.{WrittenModule, WrittenDefinition, WrittenImport}
use lex.line_column
use print.print_module
use print_scope.default_settings
use file_layout.StoredModule
use store.{
  PackageFiles,
  read_files,
  write_modules,
  module_file,
  lock_package,
  unlock_package,
}
use command_line.{Options, load_around, failed, mistaken}
use merge.{conflicts_of, taking_ours}
use loading.{
  Loaded,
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
  folder: String,
  name: Option[String],
  changes: List[Change],
  dependencies: List[Package],
  seed: String,
  cap disk: Files,
) -> Result[Planned, List[String]] {
  edit_once(
    folder,
    name,
    changes,
    dependencies,
    seed,
    removing_text: false,
    cap disk,
  )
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
  done := edit_once(
    folder,
    name,
    changes,
    dependencies,
    seed,
    removing_text,
    cap disk,
  )
  unlock_package(lock, cap disk, cap process)
  done
}

/// One edit: read, planned, written.
fn edit_once(
  folder: String,
  name: Option[String],
  changes: List[Change],
  dependencies: List[Package],
  seed: String,
  removing_text: Bool,
  cap disk: Files,
) -> Result[Planned, List[String]] {
  files := read_files(folder, name, cap disk) except problem {
    return Err([problem])
  }
  planned := plan(files, changes, also: [], dependencies, seed)!
  mut texts: List[String] = []
  if removing_text {
    for source in files.texts {
      if is_changed(changes, path: source.path) {
        mut texts.push(source.file)
      }
    }
  }
  match write_modules(
    folder,
    modules: planned.modules,
    removed: texts,
    cap disk,
  ) {
    Ok(_) => planned,
    Err(problem) => Err([problem]),
  }
}

/// The module files an edit would write, or why it is refused. The stored
/// modules `also` are read again from their text and checked with the
/// change, as those that use a changed module are.
pub fn plan(
  files: PackageFiles,
  changes: List[Change],
  also: List[ModulePath],
  dependencies: List[Package],
  seed: String,
) -> Result[Planned, List[String]] {
  read := load_files(files, dependencies)!
  // a module being edited that holds conflicts (SPEC.md 4.9) is edited
  // from its ours side: the text given resolves each
  mut unresolved: List[(ModulePath, String)] = []
  mut members: List[PackageModule] = []
  for member in read.package.modules {
    held := conflicts_of(member.module)
    if held.len() > 0 && is_changed(changes, path: member.path) {
      for name in held {
        mut unresolved.push((member.path, name))
      }
      mut members.push(PackageModule { path: member.path, module: taking_ours(member.module) })
    } else {
      mut members.push(member)
    }
  }
  loaded := Loaded {
    files: read.files,
    package: Package { name: read.package.name, modules: members },
    source: read.source,
  }
  program := dependencies + [loaded.package]
  mut drafts: List[Draft] = []
  for change in changes {
    mut before := ""
    mut was_stored := false
    for member in loaded.package.modules {
      if member.path == change.module {
        if is_stored(files, path: member.path) {
          before = print_module(
            module: member,
            program,
            settings: default_settings(),
          )
          was_stored = true
        }
      }
    }
    for source in files.texts {
      if source.path == change.module {
        before = source.text
      }
    }
    earlier := written_module(before) except found {
      place := line_column(text: before, position: found.position)
      return Err(
        [
          f"{dotted(change.module)} (as stored):{place.line}:{place.column}: {found.message}",
        ],
      )
    }
    padded := " ".repeat(before.byte_len()) + "\n" + change.text
    given := written_module(padded) except found {
      place := line_column(
        text: change.text,
        position: found.position - before.byte_len() - 1,
      )
      return Err([f"<input>:{place.line}:{place.column}: {found.message}"])
    }
    for (path, name) in unresolved {
      if path == change.module && !change.removals.contains(name) {
        mut given_it := false
        for definition in given.definitions {
          if definition_key(definition, text: padded) == name {
            given_it = true
          }
        }
        if !given_it {
          return Err(
            [
              f"{dotted(change.module)}: `{name}` is a conflict, changed on both sides of a merge: `next view` shows both, and an edit that gives `{name}` resolves it",
            ],
          )
        }
      }
    }
    written := merged(
      earlier,
      earlier_text: before,
      given,
      given_text: padded,
      removals: change.removals,
    ) except problem { return Err([f"{dotted(change.module)}: {problem}"]) }
    mut drafts.push(
      Draft {
        path: change.module,
        before,
        given: change.text,
        was_stored,
        written,
      },
    )
  }
  mut again := dependents(files, changes)
  for path in also {
    if !again.contains(path) && !is_changed(changes, path) {
      mut again.push(path)
    }
  }
  mut modules: List[WrittenPackageModule] = []
  mut sources: List[SourceModule] = []
  mut paths := paths_of(loaded.package.modules)
  for source in files.texts {
    mut paths.push(source.path)
  }
  for draft in drafts {
    if !paths.contains(draft.path) {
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
  for source in files.texts {
    if !is_changed(changes, path: source.path) {
      written := written_module(source.text) except found {
        return Err(
          [
            located(
              module: source,
              position: found.position,
              message: found.message,
            ),
          ],
        )
      }
      mut modules.push(
        WrittenPackageModule {
          path: source.path,
          folder: source.folder,
          text: source.text,
          module: written,
        },
      )
      mut sources.push(source)
    }
  }
  for member in loaded.package.modules {
    if again.contains(member.path) {
      text := print_module(
        module: member,
        program,
        settings: default_settings(),
      )
      written := written_module(text) except found {
        place := line_column(text, position: found.position)
        return Err(
          [
            f"{dotted(member.path)} (as stored):{place.line}:{place.column}: {found.message}",
          ],
        )
      }
      folder := folder_among(path: member.path, modules: paths)
      mut modules.push(
        WrittenPackageModule {
          path: member.path,
          folder,
          text,
          module: written,
        },
      )
      mut sources.push(
        SourceModule {
          path: member.path,
          folder,
          file: dotted(member.path) + " (as stored)",
          text,
        },
      )
    }
  }
  mut kept: List[PackageModule] = []
  mut earlier_forms: List[PackageModule] = []
  for member in loaded.package.modules {
    if is_stored(files, path: member.path) {
      if is_changed(changes, path: member.path) || again.contains(member.path) {
        mut earlier_forms.push(member)
      } else {
        mut kept.push(member)
      }
    }
  }
  elaborated := elaborate_among(
    written: WrittenPackage { name: files.name, modules },
    stored: kept,
    dependencies,
  ) except problems {
    mut messages: List[String] = []
    for found in problems {
      mut messages.push(placed_problem(drafts, sources, problem: found))
    }
    return messages
  }
  around := dependencies + [Package { name: files.name, modules: kept }]
  settled := settled_package(
    fresh: elaborated,
    around,
    stored: earlier_forms,
    seed,
  )
  mut all := kept
  for member in settled.modules {
    mut all.push(member)
  }
  whole := dependencies + [Package { name: files.name, modules: all }]
  mut stamps := stamps_over(whole)
  mut unchanged: List[ModulePath] = []
  for member in kept {
    mut unchanged.push(member.path)
  }
  trust_entries(mut stamps, files, unchanged)
  named := named_in(whole)
  mut stored: List[StoredModule] = []
  for member in settled.modules {
    if is_changed(changes, path: member.path) || again.contains(member.path) {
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
  Planned { modules: stored, removed, checked_again: again }
}

/// A module's path as text, without its package.
pub fn dotted(_path: ModulePath) -> String {
  join(parts: _path.path, separator: ".")
}

fn is_stored(files: PackageFiles, path: ModulePath) -> Bool {
  for file in files.stored {
    if file.stored.path == path {
      return true
    }
  }
  false
}

fn is_changed(changes: List[Change], path: ModulePath) -> Bool {
  for change in changes {
    if change.module == path {
      return true
    }
  }
  false
}

/// The stored modules that use a changed module, directly or through
/// others, the changed ones left out: they are checked again with it.
fn dependents(files: PackageFiles, changes: List[Change]) -> List[ModulePath] {
  mut reached: List[ModulePath] = []
  for change in changes {
    mut reached.push(change.module)
  }
  mut found: List[ModulePath] = []
  mut grown := true
  while grown {
    grown = false
    for file in files.stored {
      path := file.stored.path
      if !reached.contains(path) {
        mut uses := false
        for reference in file.stored.references {
          if reached.contains(reference.key.module) {
            uses = true
          }
        }
        for imported in file.stored.module.imports {
          used := match imported {
            WholeModule { module, .. } => module,
            Names { module, .. } => module,
          }
          if reached.contains(used) {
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
fn definition_key(definition: WrittenDefinition, text: String) -> String {
  if definition.name != "" {
    return definition.name
  }
  mut end := definition.position
  while end < text.byte_len() && Int(text.byte_at(end)) != 123 {
    end += 1
  }
  mut key := ""
  for part in text.slice(from: definition.position, to: end).split(" ") {
    for piece in part.split("\n") {
      key += piece
    }
  }
  key
}

fn import_key(_import: WrittenImport) -> String {
  join(parts: _import.path, separator: ".")
}

/// A module as written with the definitions and imports given put in: each
/// replaces the one of its name, or is added after the others; then the
/// removals are made. A removal of what the module does not have is an
/// error.
fn merged(
  earlier: WrittenModule,
  earlier_text: String,
  given: WrittenModule,
  given_text: String,
  removals: List[String],
) -> Result[WrittenModule, String] {
  mut imports: List[WrittenImport] = []
  for imported in earlier.imports {
    mut replaced := imported
    for given_ in given.imports {
      if import_key(given_) == import_key(imported) {
        replaced = given_
      }
    }
    mut imports.push(replaced)
  }
  for given_ in given.imports {
    mut known := false
    for imported in earlier.imports {
      if import_key(given_) == import_key(imported) {
        known = true
      }
    }
    if !known {
      mut imports.push(given_)
    }
  }
  mut definitions: List[WrittenDefinition] = []
  for definition in earlier.definitions {
    mut replaced := definition
    for given_ in given.definitions {
      if definition_key(definition: given_, text: given_text)
        == definition_key(definition, text: earlier_text) {
        replaced = given_
      }
    }
    mut definitions.push(replaced)
  }
  for given_ in given.definitions {
    mut known := false
    for definition in earlier.definitions {
      if definition_key(definition: given_, text: given_text)
        == definition_key(definition, text: earlier_text) {
        known = true
      }
    }
    if !known {
      mut definitions.push(given_)
    }
  }
  for removal in removals {
    if removal.starts_with("use ") {
      wanted := removal.slice(from: 4, to: removal.byte_len())
      mut left: List[WrittenImport] = []
      for imported in imports {
        if import_key(imported) != wanted {
          mut left.push(imported)
        }
      }
      if left.len() == imports.len() {
        return f"no import `{wanted}` to remove"
      }
      imports = left
    } else {
      mut left: List[WrittenDefinition] = []
      for definition in definitions {
        if definition.name != removal {
          mut left.push(definition)
        }
      }
      if left.len() == definitions.len() {
        return f"no definition `{removal}` to remove"
      }
      definitions = left
    }
  }
  doc := if given.doc.len() > 0 {
    given.doc
  } else {
    earlier.doc
  }
  WrittenModule { doc, imports, definitions }
}

/// A problem at its place: in the text given for a changed module
/// (`<input>`), in that module as it was, or in another module's text.
fn placed_problem(
  drafts: List[Draft],
  sources: List[SourceModule],
  problem: Problem,
) -> String {
  for draft in drafts {
    if draft.path == problem.module {
      start := draft.before.byte_len() + 1
      if problem.position >= start {
        place := line_column(
          text: draft.given,
          position: problem.position - start,
        )
        return f"<input>:{place.line}:{place.column}: {problem.message}"
      }
      place := line_column(text: draft.before, position: problem.position)
      return f"{dotted(draft.path)} (as it was):{place.line}:{place.column}: {problem.message}"
    }
  }
  for source in sources {
    if source.path == problem.module {
      return located(
        module: source,
        position: problem.position,
        message: problem.message,
      )
    }
  }
  dotted(problem.module) + ": " + problem.message
}

/// A text as a JSON string.
pub fn json_text(_text: String) -> String {
  mut out := "\""
  mut index := 0
  mut start := 0
  while index < _text.byte_len() {
    byte := Int(_text.byte_at(index))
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
      out = out + _text.slice(from: start, to: index) + escape
      start = index + 1
    }
    index += 1
  }
  out + _text.slice(from: start, to: _text.byte_len()) + "\""
}

/// Texts as a JSON array of strings.
pub fn json_list(_texts: List[String]) -> String {
  mut parts: List[String] = []
  for text in _texts {
    mut parts.push(json_text(text))
  }
  "[" + join(parts, separator: ", ") + "]"
}

/// Prints problems: each on standard error, or with `--json` as one object
/// on standard output, with its file, line and column when it has them.
pub fn say_problems(messages: List[String], json: Bool, cap console: Console) {
  for message in messages {
    if json {
      console.print(json_problem(message))
    } else {
      console.print_error(message)
    }
  }
}

/// A problem written `file:line:column: message` as a JSON object of those
/// four; any other as its message alone.
pub fn json_problem(_message: String) -> String {
  parts := _message.split(":")
  if parts.len() >= 4 && is_number(parts[1]) && is_number(parts[2]) {
    start := parts[0].byte_len() + parts[1].byte_len() + parts[2].byte_len() + 3
    rest := _message.slice(from: start, to: _message.byte_len())
    text := if rest.starts_with(" ") {
      rest.slice(from: 1, to: rest.byte_len())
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
  while index < _text.byte_len() {
    byte := Int(_text.byte_at(index))
    if byte < 48 || byte > 57 {
      return false
    }
    index += 1
  }
  _text.byte_len() > 0
}

/// Says what an edit wrote, or why it was refused; the exit code.
pub fn report(
  folder: String,
  result: Result[Planned, List[String]],
  json: Bool,
  cap console: Console,
  cap disk: Files,
) -> Int {
  match result {
    Ok(planned) => {
      mut written: List[String] = []
      for stored in planned.modules {
        mut written.push(module_file(folder, path: stored.path, cap disk))
      }
      mut again: List[String] = []
      for path in planned.checked_again {
        mut again.push(dotted(path))
      }
      if json {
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
        if again.len() > 0 {
          console.print("checked again: " + join(parts: again, separator: ", "))
        }
      }
      0
    },
    Err(messages) => {
      say_problems(messages, json, cap console)
      1
    },
  }
}

/// The seed new ids are drawn from: the one given (`--seed`, for tests and
/// for builds that must give the same ids), else one drawn at random, so
/// that two edits on two branches don't draw the same ids.
pub fn seed_of(given: Option[String], cap process: Process) -> String {
  match given {
    Some(given_) => given_,
    None => match process.run(
      program: "od",
      arguments: ["-An", "-N8", "-tu8", "/dev/urandom"],
      input: "",
    ) {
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
  mut end := _text.byte_len()
  while start < end && is_blank(Int(_text.byte_at(start))) {
    start += 1
  }
  while end > start && is_blank(Int(_text.byte_at(end - 1))) {
    end -= 1
  }
  _text.slice(from: start, to: end)
}

fn is_blank(_byte: Int) -> Bool {
  _byte == 32 || _byte == 10 || _byte == 9 || _byte == 13
}

/// `next edit FOLDER MODULE [--rm NAME]…`: the text piped in replaces or
/// adds the definitions it gives in the module; with `--rm`, nothing is
/// read and the names given are removed.
pub fn run_edit(
  folder: String,
  name: Option[String],
  module: String,
  removals: List[String],
  seed: String,
  dependencies: List[Package],
  json: Bool,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  files := read_files(folder, name, cap disk) except problem {
    console.print_error(problem)
    return 1
  }
  text := if removals.len() > 0 {
    ""
  } else {
    disk.read("/dev/stdin") except problem {
      console.print_error(
        "next edit: the definitions are piped in: " + problem.message,
      )
      return 2
    }
  }
  change := Change {
    module: ModulePath { package: files.name, path: module.split(".") },
    text,
    removals,
  }
  done := edit_under_lock(
    folder,
    name,
    changes: [change],
    dependencies,
    seed,
    removing_text: false,
    cap disk,
    cap process,
  )
  report(folder, result: done, json, cap console, cap disk)
}

/// `next edit FOLDER MODULE [--rm NAME]… [--seed SEED] [--json] < text`.
pub fn command(
  options: Options,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  module := options.extras.get(0) or {
    return mistaken(
      messages: ["next edit: which module? `next edit FOLDER MODULE < text`"],
      cap console,
    )
  }
  around := load_around(options, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  run_edit(
    folder: options.folder,
    name: around.name,
    module,
    removals: options.removals,
    seed: seed_of(given: options.values.get("--seed"), cap process),
    dependencies: around.packages,
    json: options.flags.contains("--json"),
    cap console,
    cap disk,
    cap process,
  )
}
