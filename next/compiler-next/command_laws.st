//! The laws of the commands that read and write module files (SPEC.md 2.11,
//! 3.1, 4.7, 14.3), stated, and run over small packages and the accepted
//! samples, each stored in a folder under `.next/laws`.

use std.io.Console
use std.fs.Files
use std.process.{Process, TheSystemProcess}
use tree.{ModulePath, Id, Key}
use program.{Package, PackageModule}
use elaborate_tests.{Source, stored_core, sources_in, elaborate_sources}
use print.print_module
use print_scope.default_settings
use file_layout.{StoredModule, Check}
use store.{
  PackageFiles,
  Steps,
  read_files,
  read_module_file,
  module_file,
  write_modules,
  write_steps,
  lock_package,
  unlock_package,
}
use loading.{Loaded, load_files, written_module, elaborate_into}
use command_edit.{Change, edit, plan}
use command_check.{stale_modules, stamps_differ, check_package}

/// SPEC.md 4.7, `stamp_unchanged_check_holds`, for the files: a stored
/// module none of whose stamps differ is not checked again, its verdict
/// stands.
law equal_stamps_keep_the_stored_verdict(
  files: PackageFiles,
  loaded: Loaded,
  dependencies: List[Package],
  module: ModulePath,
)
  requires !stamps_differ(files, loaded, dependencies, module)
  holds !stale_modules(files, loaded, dependencies).contains(module)

/// SPEC.md 14.7, `edit_all_or_nothing`: an edit refused leaves every file
/// of the package as it was.
law refused_edit_writes_nothing(
  folder: String,
  changes: List[Change],
  dependencies: List[Package],
  seed: String,
  before: PackageFiles,
  cap disk: Files,
)
  requires read_files(folder, name: None, cap disk) == Ok(before)
    && edit(folder, name: None, changes, dependencies, seed, cap disk) is Err(_)
  holds read_files(folder, name: None, cap disk) == Ok(before)

/// The module a module file holds once written, read back.
pub fn read_back(
  folder: String,
  module: StoredModule,
  cap disk: Files,
) -> Option[StoredModule] {
  write_modules(folder, modules: [module], removed: [], cap disk) except {
    return None
  }
  match read_module_file(
    file: module_file(folder, path: module.path, cap disk),
    path: module.path,
    cap disk,
  ) {
    Ok(read) => read.stored,
    Err(_) => None,
  }
}

/// SPEC.md 4.11, `decode_encode`, through the file system:
/// decode(read(write(encode(m)))) == m.
law a_written_module_file_is_read_back_as_its_module(
  folder: String,
  module: StoredModule,
  cap disk: Files,
)
  requires write_modules(
    folder,
    modules: [module],
    removed: [],
    cap disk,
  ) is Ok(_)
  holds read_back(folder, module, cap disk) == Some(module)

/// A stored module printed, read and elaborated into its place again.
pub fn elaborated_again(
  stored: PackageModule,
  others: List[PackageModule],
  around: List[Package],
) -> Option[PackageModule] {
  program := around
    + [Package { name: stored.path.package, modules: others + [stored] }]
  written := written_module(
    print_module(module: stored, program, settings: default_settings()),
  ) except { return None }
  match elaborate_into(stored, written, others, around, seed: "") {
    Ok(module) => module,
    Err(_) => None,
  }
}

/// SPEC.md 2.11, `stored_round_trip`: print, parse, elaborate into the
/// stored module gives back that module, every id kept.
law stored_round_trip(
  stored: PackageModule,
  others: List[PackageModule],
  around: List[Package],
)
  holds elaborated_again(stored, others, around) == Some(stored)

/// The stored module of a package's files at a path.
pub fn stored_at(
  files: PackageFiles,
  path: ModulePath,
) -> Option[StoredModule] {
  for file in files.stored {
    if file.stored.path == path {
      return file.stored
    }
  }
  None
}

/// A stored module's text, as `view` prints it.
pub fn viewed(
  files: PackageFiles,
  dependencies: List[Package],
  path: ModulePath,
) -> Option[String] {
  loaded := load_files(files, dependencies) except { return None }
  for member in loaded.package.modules {
    if member.path == path && stored_at(files, path) is Some(_) {
      return print_module(
        module: member,
        program: dependencies + [loaded.package],
        settings: default_settings(),
      )
    }
  }
  None
}

/// What `edit` would store for a module given its own text back.
pub fn stored_again(
  files: PackageFiles,
  dependencies: List[Package],
  path: ModulePath,
) -> Option[StoredModule] {
  text := viewed(files, dependencies, path) or { return None }
  planned := plan(
    files,
    changes: [Change { module: path, text, removals: [] }],
    also: [],
    dependencies,
    seed: "",
  ) except { return None }
  for stored in planned.modules {
    if stored.path == path {
      return stored
    }
  }
  None
}

/// SPEC.md 2.11, `stored_round_trip`, through the files: a stored module's
/// text given back to `edit` is the module, every id kept.
law view_then_edit_is_the_module(
  files: PackageFiles,
  dependencies: List[Package],
  path: ModulePath,
)
  requires stored_at(files, path) is Some(_)
    && viewed(files, dependencies, path) is Some(_)
  holds stored_again(files, dependencies, path) == stored_at(files, path)

/// The id of each name a stored module declares.
pub fn ids_by_name(_stored: StoredModule) -> Dict[String, List[Id]] {
  mut found: Dict[String, List[Id]] = Dict {}
  for (id, name) in _stored.module.names.items() {
    mut known := found.get(name) or []
    mut known.push(id)
    mut found.insert(key: name, value: known)
  }
  found
}

/// Whether every id of `earlier` is an id of `later` under the same name.
pub fn keeps_ids(earlier, later: StoredModule) -> Bool {
  for (id, name) in earlier.module.names.items() {
    if later.module.names.get(id) != Some(name) {
      return false
    }
  }
  true
}

/// SPEC.md 3.1: an edit that removes and renames nothing keeps every id.
law an_edit_that_removes_nothing_keeps_every_id(
  files: PackageFiles,
  dependencies: List[Package],
  change: Change,
  earlier, later: StoredModule,
)
  requires stored_at(files, path: change.module) == Some(earlier)
    && planned_module(files, dependencies, change) == Some(later)
    && planned_removals(files, dependencies, change) == Some([])
  holds keeps_ids(earlier, later)

/// The module an edit of one module would store.
pub fn planned_module(
  files: PackageFiles,
  dependencies: List[Package],
  change: Change,
) -> Option[StoredModule] {
  planned := plan(
    files,
    changes: [change],
    also: [],
    dependencies,
    seed: "",
  ) except { return None }
  for stored in planned.modules {
    if stored.path == change.module {
      return stored
    }
  }
  None
}

/// The places an edit of one module would report as removed.
pub fn planned_removals(
  files: PackageFiles,
  dependencies: List[Package],
  change: Change,
) -> Option[List[String]] {
  match plan(files, changes: [change], also: [], dependencies, seed: "") {
    Ok(planned) => planned.removed,
    Err(_) => None,
  }
}

/// A folder under `.next/laws` holding an empty package of that name.
fn empty_package(name: String, cap disk: Files) -> String {
  folder := ".next/laws/" + name
  _ := disk.make_folder(".next")
  _ := disk.make_folder(".next/laws")
  _ := disk.make_folder(folder)
  for name_ in disk.list(folder) except [] {
    if name_.ends_with(".strata")
      || name_.ends_with(".st")
      || name_.ends_with(".new") {
      _ := disk.remove(folder + "/" + name_)
    }
  }
  _ := disk.write(path: folder + "/strata.toml", text: f"name = \"{name}\"\n")
  folder
}

fn at(package, module: String) -> ModulePath {
  ModulePath { package, path: [module] }
}

fn shapes_text() -> String {
  "//! Shapes.\n\n/// A shape.\npub type Shape =\n  | Circle { pub radius: Int }\n  | Square { pub side: Int }\n\n/// The area of a shape.\npub fn area(_shape: Shape) -> Int {\n  match _shape {\n    Circle { radius } => 3 * radius * radius,\n    Square { side } => side * side,\n  }\n}\n\nfn helper(_value: Int) -> Int {\n  _value + 1\n}\n"
}

fn user_text() -> String {
  "use shapes.{Circle, area}\n\npub fn round_area(_radius: Int) -> Int {\n  area(Circle { radius: _radius })\n}\n"
}

fn alone_text() -> String {
  "pub fn double(_value: Int) -> Int {\n  _value * 2\n}\n"
}

/// The bytes of a file, empty when it can't be read.
fn bytes_of(file: String, cap disk: Files) -> List[u8] {
  disk.read_bytes(file) except []
}

/// Stores the three modules of the laws' package, each by an edit.
fn stored_shapes(name: String, core: Package, cap disk: Files) -> String {
  folder := empty_package(name, cap disk)
  _ := edit(
    folder,
    name: None,
    changes: [
      Change {
        module: at(package: name, module: "shapes"),
        text: shapes_text(),
        removals: [],
      },
    ],
    dependencies: [core],
    seed: "",
    cap disk,
  )
  _ := edit(
    folder,
    name: None,
    changes: [
      Change {
        module: at(package: name, module: "user"),
        text: user_text(),
        removals: [],
      },
    ],
    dependencies: [core],
    seed: "",
    cap disk,
  )
  _ := edit(
    folder,
    name: None,
    changes: [
      Change {
        module: at(package: name, module: "alone"),
        text: alone_text(),
        removals: [],
      },
    ],
    dependencies: [core],
    seed: "",
    cap disk,
  )
  folder
}

/// a module's text given back to edit is the module, every id kept
test a_modules_text_given_back_to_edit_is_the_module_every_id_kept(
  cap console: Console,
  cap disk: Files,
) {
  core := stored_core() except {
    assert false
    return
  }
  folder := stored_shapes(name: "round", core, cap disk)
  files := read_files(folder, name: None, cap disk) except problem {
    console.print(problem)
    assert false
    return
  }
  assert files.stored.len() == 3
  for file in files.stored {
    again := stored_again(files, dependencies: [core], path: file.stored.path)
    if again != Some(file.stored) {
      console.print(f"{file.file}: its text given back is another module")
    }
    assert again == Some(file.stored)
  }
}

/// the accepted samples, stored, read back from their text as themselves
test the_accepted_samples_stored_read_back_from_their_text_as_themselves(
  cap console: Console,
  cap disk: Files,
) {
  core := stored_core() except {
    assert false
    return
  }
  mut seen := 0
  mut same := 0
  for source in sources_in("../elaborate_samples/accepted") {
    folder := empty_package(name: "sample", cap disk)
    path := at(package: "sample", module: "main")
    match edit(
      folder,
      name: None,
      changes: [Change { module: path, text: source.text, removals: [] }],
      dependencies: [core],
      seed: "",
      cap disk,
    ) {
      Ok(_) => {
        seen += 1
        files := read_files(folder, name: None, cap disk) except {
          assert false
          return
        }
        if stored_again(files, dependencies: [core], path)
          == stored_at(files, path) {
          same += 1
        } else {
          console.print(
            f"{join(parts: source.path, separator: ".")}: its text given back is another module",
          )
        }
      },
      Err(_) => (),
    }
  }
  assert seen >= 10
  assert same == seen
}

/// an edit that renames nothing keeps every id; a new name draws one; a removal is reported
test an_edit_keeps_ids_draws_new_ones_and_reports_removals(
  cap console: Console,
  cap disk: Files,
) {
  core := stored_core() except {
    assert false
    return
  }
  folder := stored_shapes(name: "kept", core, cap disk)
  path := at(package: "kept", module: "shapes")
  before := read_files(folder, name: None, cap disk) except {
    assert false
    return
  }
  earlier := stored_at(files: before, path) or {
    assert false
    return
  }
  changed := "/// The area of a shape, more or less.\npub fn area(_shape: Shape) -> Int {\n  match _shape {\n    Circle { radius } => 3 * radius * radius + 0,\n    Square { side } => side * side,\n  }\n}\n\nfn added(_value: Int) -> Int {\n  helper(_value)\n}\n"
  planned := edit(
    folder,
    name: None,
    changes: [Change { module: path, text: changed, removals: [] }],
    dependencies: [core],
    seed: "",
    cap disk,
  ) except messages {
    for message in messages {
      console.print(message)
    }
    assert false
    return
  }
  assert planned.removed == []
  after := read_files(folder, name: None, cap disk) except {
    assert false
    return
  }
  later := stored_at(files: after, path) or {
    assert false
    return
  }
  assert keeps_ids(earlier, later)
  assert later.module.definitions.len() == earlier.module.definitions.len() + 1
  for (id, name) in later.module.names.items() {
    if name == "added" {
      assert !earlier.module.names.contains(id)
    }
  }
  gone := edit(
    folder,
    name: None,
    changes: [Change { module: path, text: "", removals: ["added"] }],
    dependencies: [core],
    seed: "",
    cap disk,
  ) except {
    assert false
    return
  }
  assert gone.removed.len() >= 1
  assert gone.removed.contains("shapes: added")
  last := read_files(folder, name: None, cap disk) except {
    assert false
    return
  }
  assert stored_at(files: last, path) == Some(earlier)
    || keeps_ids(earlier, later: stored_at(files: last, path) or earlier)
  assert (stored_at(files: last, path) or later).module.definitions.len()
    == earlier.module.definitions.len()
}

/// a refused edit writes nothing
test a_refused_edit_writes_nothing(cap disk: Files) {
  core := stored_core() except {
    assert false
    return
  }
  folder := stored_shapes(name: "refused", core, cap disk)
  path := at(package: "refused", module: "shapes")
  file := module_file(folder, path, cap disk)
  user := module_file(
    folder,
    path: at(package: "refused", module: "user"),
    cap disk,
  )
  before := bytes_of(file, cap disk)
  user_before := bytes_of(file: user, cap disk)
  assert before.len() > 52
  wrong_type := edit(
    folder,
    name: None,
    changes: [
      Change {
        module: path,
        text: "pub fn area(_shape: Shape) -> Int {\n  \"no\"\n}\n",
        removals: [],
      },
    ],
    dependencies: [core],
    seed: "",
    cap disk,
  )
  assert wrong_type is Err(_)
  breaks_user := edit(
    folder,
    name: None,
    changes: [Change { module: path, text: "", removals: ["area"] }],
    dependencies: [core],
    seed: "",
    cap disk,
  )
  assert breaks_user is Err(_)
  unread := edit(
    folder,
    name: None,
    changes: [Change { module: path, text: "pub fn (", removals: [] }],
    dependencies: [core],
    seed: "",
    cap disk,
  )
  assert unread is Err(_)
  missing := edit(
    folder,
    name: None,
    changes: [Change { module: path, text: "", removals: ["no_such_name"] }],
    dependencies: [core],
    seed: "",
    cap disk,
  )
  assert missing is Err(_)
  assert bytes_of(file, cap disk) == before
  assert bytes_of(file: user, cap disk) == user_before
  assert !disk.exists(file + ".new")
  assert !disk.exists(folder + "/.strata/edit.journal")
}

/// a stamp that holds stands; a change to an interface checks its users again, and no other module
test a_stamp_that_holds_stands_and_a_changed_interface_checks_its_users_again(
  cap console: Console,
  cap disk: Files,
) {
  core := stored_core() except {
    assert false
    return
  }
  folder := stored_shapes(name: "stamps", core, cap disk)
  files := read_files(folder, name: None, cap disk) except {
    assert false
    return
  }
  loaded := load_files(files, dependencies: [core]) except {
    assert false
    return
  }
  assert stale_modules(files, loaded, dependencies: [core]) == []
  assert check_package(files, dependencies: [core], full: false) == Ok(0)
  assert check_package(files, dependencies: [core], full: true) == Ok(3)
  alone := module_file(
    folder,
    path: at(package: "stamps", module: "alone"),
    cap disk,
  )
  user := module_file(
    folder,
    path: at(package: "stamps", module: "user"),
    cap disk,
  )
  alone_before := bytes_of(file: alone, cap disk)
  user_before := bytes_of(file: user, cap disk)
  wider := "/// The area of a shape.\npub fn area(_shape: Shape, _scale: Int = 1) -> Int {\n  match _shape {\n    Circle { radius } => 3 * radius * radius * _scale,\n    Square { side } => side * side * _scale,\n  }\n}\n"
  planned := edit(
    folder,
    name: None,
    changes: [
      Change {
        module: at(package: "stamps", module: "shapes"),
        text: wider,
        removals: [],
      },
    ],
    dependencies: [core],
    seed: "",
    cap disk,
  ) except messages {
    for message in messages {
      console.print(message)
    }
    assert false
    return
  }
  assert planned.checked_again == [at(package: "stamps", module: "user")]
  assert bytes_of(file: alone, cap disk) == alone_before
  assert bytes_of(file: user, cap disk) != user_before
  again := read_files(folder, name: None, cap disk) except {
    assert false
    return
  }
  assert check_package(files: again, dependencies: [core], full: false) == Ok(0)
}

/// a module file written is read back as the module stored
test a_module_file_written_is_read_back_as_the_module_stored(
  cap console: Console,
  cap disk: Files,
) {
  core := stored_core() except {
    assert false
    return
  }
  folder := empty_package(name: "files", cap disk)
  path := at(package: "files", module: "shapes")
  planned := edit(
    folder,
    name: None,
    changes: [Change { module: path, text: shapes_text(), removals: [] }],
    dependencies: [core],
    seed: "",
    cap disk,
  ) except {
    assert false
    return
  }
  assert planned.modules.len() == 1
  for stored in planned.modules {
    match read_module_file(
      file: module_file(folder, path: stored.path, cap disk),
      path: stored.path,
      cap disk,
    ) {
      Ok(read) => {
        assert read.stored == stored
      },
      Err(problem) => {
        console.print(problem)
        assert false
      },
    }
  }
  assert !disk.exists(module_file(folder, path, cap disk) + ".new")
  assert !disk.exists(folder + "/.strata/edit.journal")
}

/// a stored module of the compiler, printed, read and elaborated into its place, is itself
test the_compilers_own_modules_elaborated_into_their_place_are_themselves(
  cap console: Console,
) {
  core := stored_core() except {
    assert false
    return
  }
  wanted := ["tree", "token", "bytes", "sha256", "walk", "number"]
  mut sources: List[Source] = []
  for source in sources_in(".") {
    if wanted.contains(join(parts: source.path, separator: ".")) {
      mut sources.push(source)
    }
  }
  assert sources.len() == wanted.len()
  compiler := elaborate_sources(
    name: "compiler",
    sources,
    dependencies: [core],
  ) except problems {
    for problem in problems {
      console.print(problem)
    }
    assert false
    return
  }
  for member in compiler.modules {
    mut others: List[PackageModule] = []
    for other in compiler.modules {
      if other.path != member.path {
        mut others.push(other)
      }
    }
    again := elaborated_again(stored: member, others, around: [core])
    if again != Some(member) {
      console.print(
        f"{join(parts: member.path.path, separator: ".")}: elaborated into its place, it is another module",
      )
    }
    assert again == Some(member)
  }
}

/// the samples stored, printed, read and elaborated into their place, are themselves
test the_stored_samples_elaborated_into_their_place_are_themselves(
  cap disk: Files,
) {
  core := stored_core() except {
    assert false
    return
  }
  folder := stored_shapes(name: "into", core, cap disk)
  files := read_files(folder, name: None, cap disk) except {
    assert false
    return
  }
  loaded := load_files(files, dependencies: [core]) except {
    assert false
    return
  }
  assert loaded.package.modules.len() == 3
  for member in loaded.package.modules {
    mut others: List[PackageModule] = []
    for other in loaded.package.modules {
      if other.path != member.path {
        mut others.push(other)
      }
    }
    assert elaborated_again(stored: member, others, around: [core])
      == Some(member)
  }
}

fn doubling_text() -> String {
  "pub fn double(_x: Int) -> Int {\n  _x + _x\n}\n"
}

fn proofs_text() -> String {
  "use doubling.{double}\n\n/// Doubling is adding twice.\nlaw double_adds(x: Int)\n  holds double(x) == x + x\n  by {\n    unfold double\n    simplify\n  }\n\npub fn quadruple(_x: Int) -> Int {\n  double(double(_x))\n}\n"
}

/// The check a stored module holds for its definition of that name.
fn check_named(
  files: PackageFiles,
  path: ModulePath,
  name: String,
) -> Option[Check] {
  stored := stored_at(files, path) or { return None }
  mut index := 0
  for definition in stored.module.definitions {
    if stored.module.names.get(definition.id) == Some(name) {
      return stored.checks.get(index)
    }
    index += 1
  }
  None
}

/// an unfold is a dependency on a body: its stamp holds the callee's code hash, and a change to that body changes it; a plain call's does not
test an_unfold_depends_on_the_body_and_a_plain_call_on_the_interface(
  cap console: Console,
  cap disk: Files,
) {
  core := stored_core() except {
    assert false
    return
  }
  folder := empty_package(name: "bodies", cap disk)
  doubling := at(package: "bodies", module: "doubling")
  proofs := at(package: "bodies", module: "proofs")
  _ := edit(
    folder,
    name: None,
    changes: [Change { module: doubling, text: doubling_text(), removals: [] }],
    dependencies: [core],
    seed: "",
    cap disk,
  )
  stored := edit(
    folder,
    name: None,
    changes: [Change { module: proofs, text: proofs_text(), removals: [] }],
    dependencies: [core],
    seed: "",
    cap disk,
  )
  match stored {
    Ok(_) => (),
    Err(messages) => {
      for message in messages {
        console.print(message)
      }
    },
  }
  assert stored is Ok(_)
  before := read_files(folder, name: None, cap disk) except {
    assert false
    return
  }
  law_check := check_named(
    files: before,
    path: proofs,
    name: "double_adds",
  ) or {
    assert false
    return
  }
  call_check := check_named(files: before, path: proofs, name: "quadruple") or {
    assert false
    return
  }
  module := stored_at(files: before, path: doubling) or {
    assert false
    return
  }
  double := module.module.definitions.get(0) or {
    assert false
    return
  }
  key := Key { module: doubling, id: double.id }
  assert law_check.dependencies.any(found -> found.key == key && found.on_body)
  assert call_check.dependencies.any(
    found -> found.key == key && !found.on_body,
  )
  changed := edit(
    folder,
    name: None,
    changes: [
      Change {
        module: doubling,
        text: "pub fn double(_x: Int) -> Int {\n  2 * _x\n}\n",
        removals: [],
      },
    ],
    dependencies: [core],
    seed: "",
    cap disk,
  )
  assert changed is Ok(_)
  after := read_files(folder, name: None, cap disk) except {
    assert false
    return
  }
  assert check_named(files: after, path: proofs, name: "double_adds")
    != Some(law_check)
  assert check_named(files: after, path: proofs, name: "quadruple")
    == Some(call_check)
}

/// The stored modules of the package in `folder` as a reader finds them
/// after a write of `modules` that stops, as a killed process does, when
/// `stop` of its steps are done.
pub fn after_stopped_write(
  folder: String,
  modules: List[StoredModule],
  stop: Int,
  cap disk: Files,
) -> Option[List[StoredModule]] {
  mut steps := Steps { done: 0, stop: stop }
  write_steps(folder, modules, removed: [], mut steps, cap disk) except {
    return None
  }
  files := read_files(folder, name: None, cap disk) except { return None }
  mut found: List[StoredModule] = []
  for file in files.stored {
    mut found.push(file.stored)
  }
  found
}

/// The modules of `before`, each replaced by the module of `written` at its
/// path.
pub fn with_written(before, written: List[StoredModule]) -> List[StoredModule] {
  mut after: List[StoredModule] = []
  for stored in before {
    mut now := stored
    for changed in written {
      if changed.path == stored.path {
        now = changed
      }
    }
    mut after.push(now)
  }
  after
}

/// SPEC.md 14.3: a write stopped after any number of its steps leaves the
/// package as it was or as the whole write leaves it, never between.
law a_stopped_write_is_all_or_nothing(
  folder: String,
  before, written: List[StoredModule],
  stop: Int,
  cap disk: Files,
)
  requires after_stopped_write(folder, modules: before, stop: 1000000, cap disk)
    == Some(before)
    && written.all(changed -> before.any(stored -> stored.path == changed.path))
  holds after_stopped_write(folder, modules: written, stop, cap disk)
    == Some(before)
    || after_stopped_write(folder, modules: written, stop, cap disk)
      == Some(with_written(before, written))

/// a write killed between any two of its steps leaves the package as before or as after
test a_write_killed_between_its_steps_leaves_the_package_as_before_or_as_after(
  cap disk: Files,
) {
  core := stored_core() except {
    assert false
    return
  }
  folder := stored_shapes(name: "killed", core, cap disk)
  files := read_files(folder, name: None, cap disk) except {
    assert false
    return
  }
  mut before: List[StoredModule] = []
  for file in files.stored {
    mut before.push(file.stored)
  }
  assert before.len() == 3
  changes := [
    Change {
      module: at(package: "killed", module: "shapes"),
      text: "pub fn added(_value: Int) -> Int {\n  _value\n}\n",
      removals: [],
    },
    Change {
      module: at(package: "killed", module: "alone"),
      text: "pub fn more(_value: Int) -> Int {\n  _value + 2\n}\n",
      removals: [],
    },
  ]
  planned := plan(
    files,
    changes,
    also: [],
    dependencies: [core],
    seed: "",
  ) except {
    assert false
    return
  }
  assert planned.modules.len() >= 2
  after := with_written(before, written: planned.modules)
  assert after != before
  mut steps := Steps { done: 0, stop: None }
  assert write_steps(
    folder,
    modules: planned.modules,
    removed: [],
    mut steps,
    cap disk,
  ) is Ok(_)
  // each file beside its place, the journal, each rename, the journal's removal
  assert steps.done == 2 * planned.modules.len() + 2
  mut left_before := 0
  mut left_after := 0
  for stop in 0..steps.done + 1 {
    assert write_modules(
      folder,
      modules: before,
      removed: [],
      cap disk,
    ) is Ok(_)
    found := after_stopped_write(
      folder,
      modules: planned.modules,
      stop,
      cap disk,
    )
    assert found == Some(before) || found == Some(after)
    assert !disk.exists(folder + "/.strata/edit.journal")
    if found == Some(before) {
      left_before += 1
    } else {
      left_after += 1
    }
  }
  // before the journal is in place the write is undone, after it finished
  assert left_before == planned.modules.len() + 1
  assert left_after == planned.modules.len() + 2
}

/// the lock is held by one process, and the lock of a process that is gone is taken
test the_lock_of_a_process_that_is_gone_is_taken(cap disk: Files) {
  process := TheSystemProcess
  folder := empty_package(name: "locked", cap disk)
  held := lock_package(folder, cap disk, cap process) except {
    assert false
    return
  }
  assert links(file: held.file, target: "1", cap process) != Some(0)
  unlock_package(lock: held, cap disk, cap process)
  // a process that has ended: the shell that printed its own id
  gone := match process.run(
    program: "/bin/sh",
    arguments: ["-c", "echo $$"],
    input: "",
  ) {
    Ok(finished) => finished.output.split("\n").get(0) or "",
    Err(_) => "",
  }
  assert gone != ""
  assert links(file: held.file, target: gone, cap process) == Some(0)
  again := lock_package(folder, cap disk, cap process) except {
    assert false
    return
  }
  assert again.owner != gone
  unlock_package(lock: again, cap disk, cap process)
  assert links(file: held.file, target: "1", cap process) == Some(0)
  _ := disk.remove(held.file)
}

/// The exit code of making the link `file` to `target`, which fails when
/// `file` is there.
fn links(file, target: String, cap process: Process) -> Option[Int] {
  match process.run(
    program: "/bin/ln",
    arguments: ["-s", target, file],
    input: "",
  ) {
    Ok(finished) => finished.code,
    Err(_) => None,
  }
}
