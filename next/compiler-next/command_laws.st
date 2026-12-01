//! The laws of the commands that read and write module files (SPEC.md 2.11,
//! 3.1, 4.7, 14.3), stated, and run over small packages and the accepted
//! samples, each stored in a folder under `.next/laws`.

use std.io.{Console}

use std.fs.{Files}

use std.process.{Process, TheSystemProcess}

use tree.{ModulePath, Id, Key}

use program.{Package, PackageModule}

use elaborate_tests.{Source, stored_core, sources_in, elaborate_sources}

use print.{print_module}

use print_scope.{default_settings}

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
  _files: PackageFiles,
  _loaded: Loaded,
  _dependencies: List[Package],
  _module: ModulePath,
)
  requires !stamps_differ(_files, _loaded, _dependencies, _module)
  holds !contains(stale_modules(_files, _loaded, _dependencies), _module)

/// SPEC.md 14.7, `edit_all_or_nothing`: an edit refused leaves every file
/// of the package as it was.
law refused_edit_writes_nothing(
  _folder: String,
  _changes: List[Change],
  _dependencies: List[Package],
  _seed: String,
  _before: PackageFiles,
  cap disk: Files,
)
  requires read_files(_folder, None, cap disk) == Ok(_before)
    && edit(_folder, None, _changes, _dependencies, _seed, cap disk) is Err(_)
  holds read_files(_folder, None, cap disk) == Ok(_before)

/// The module a module file holds once written, read back.
pub fn read_back(_folder: String, _module: StoredModule, cap disk: Files) -> Option[StoredModule] {
  write_modules(_folder, [_module], [], cap disk) except {
    return None
  }
  match read_module_file(module_file(_folder, _module.path, cap disk), _module.path, cap disk) {
    Ok(read) => Some(read.stored),
    Err(_) => None,
  }
}

/// SPEC.md 4.11, `decode_encode`, through the file system:
/// decode(read(write(encode(m)))) == m.
law a_written_module_file_is_read_back_as_its_module(_folder: String, _module: StoredModule, cap disk: Files)
  requires write_modules(_folder, [_module], [], cap disk) is Ok(_)
  holds read_back(_folder, _module, cap disk) == Some(_module)

/// A stored module printed, read and elaborated into its place again.
pub fn elaborated_again(
  _stored: PackageModule,
  _others: List[PackageModule],
  _around: List[Package],
) -> Option[PackageModule] {
  program := _around + [Package { name: _stored.path.package, modules: _others + [_stored] }]
  written := written_module(print_module(_stored, program, default_settings())) except {
    return None
  }
  match elaborate_into(_stored, written, _others, _around, "") {
    Ok(module) => Some(module),
    Err(_) => None,
  }
}

/// SPEC.md 2.11, `stored_round_trip`: print, parse, elaborate into the
/// stored module gives back that module, every id kept.
law stored_round_trip(_stored: PackageModule, _others: List[PackageModule], _around: List[Package])
  holds elaborated_again(_stored, _others, _around) == Some(_stored)

/// The stored module of a package's files at a path.
pub fn stored_at(_files: PackageFiles, _path: ModulePath) -> Option[StoredModule] {
  for file in _files.stored {
    if file.stored.path == _path {
      return Some(file.stored)
    }
  }
  None
}

/// A stored module's text, as `view` prints it.
pub fn viewed(_files: PackageFiles, _dependencies: List[Package], _path: ModulePath) -> Option[String] {
  loaded := load_files(_files, _dependencies) except {
    return None
  }
  for member in loaded.package.modules {
    if member.path == _path && stored_at(_files, _path) is Some(_) {
      return Some(print_module(member, _dependencies + [loaded.package], default_settings()))
    }
  }
  None
}

/// What `edit` would store for a module given its own text back.
pub fn stored_again(
  _files: PackageFiles,
  _dependencies: List[Package],
  _path: ModulePath,
) -> Option[StoredModule] {
  text := viewed(_files, _dependencies, _path) or {
    return None
  }
  planned := plan(_files, [Change { module: _path, text, removals: [] }], [], _dependencies, "") except {
    return None
  }
  for stored in planned.modules {
    if stored.path == _path {
      return Some(stored)
    }
  }
  None
}

/// SPEC.md 2.11, `stored_round_trip`, through the files: a stored module's
/// text given back to `edit` is the module, every id kept.
law view_then_edit_is_the_module(_files: PackageFiles, _dependencies: List[Package], _path: ModulePath)
  requires stored_at(_files, _path) is Some(_) && viewed(_files, _dependencies, _path) is Some(_)
  holds stored_again(_files, _dependencies, _path) == stored_at(_files, _path)

/// The id of each name a stored module declares.
pub fn ids_by_name(_stored: StoredModule) -> Dict[String, List[Id]] {
  mut found: Dict[String, List[Id]] = Dict {}
  for (id, name) in items(_stored.module.names) {
    mut known := found.get(name) or []
    mut known.push(id)
    mut found.insert(name, known)
  }
  found
}

/// Whether every id of `earlier` is an id of `later` under the same name.
pub fn keeps_ids(_earlier: StoredModule, _later: StoredModule) -> Bool {
  for (id, name) in items(_earlier.module.names) {
    if _later.module.names.get(id) != Some(name) {
      return false
    }
  }
  true
}

/// SPEC.md 3.1: an edit that removes and renames nothing keeps every id.
law an_edit_that_removes_nothing_keeps_every_id(
  _files: PackageFiles,
  _dependencies: List[Package],
  _change: Change,
  _earlier: StoredModule,
  _later: StoredModule,
)
  requires stored_at(_files, _change.module) == Some(_earlier)
    && planned_module(_files, _dependencies, _change) == Some(_later)
    && planned_removals(_files, _dependencies, _change) == Some([])
  holds keeps_ids(_earlier, _later)

/// The module an edit of one module would store.
pub fn planned_module(
  _files: PackageFiles,
  _dependencies: List[Package],
  _change: Change,
) -> Option[StoredModule] {
  planned := plan(_files, [_change], [], _dependencies, "") except {
    return None
  }
  for stored in planned.modules {
    if stored.path == _change.module {
      return Some(stored)
    }
  }
  None
}

/// The places an edit of one module would report as removed.
pub fn planned_removals(
  _files: PackageFiles,
  _dependencies: List[Package],
  _change: Change,
) -> Option[List[String]] {
  match plan(_files, [_change], [], _dependencies, "") {
    Ok(planned) => Some(planned.removed),
    Err(_) => None,
  }
}

/// A folder under `.next/laws` holding an empty package of that name.
fn empty_package(_name: String, cap disk: Files) -> String {
  folder := ".next/laws/" + _name
  _ := disk.make_folder(".next")
  _ := disk.make_folder(".next/laws")
  _ := disk.make_folder(folder)
  for name in disk.list(folder) except [] {
    if ends_with(name, ".strata") || ends_with(name, ".st") || ends_with(name, ".new") {
      _ := disk.remove(folder + "/" + name)
    }
  }
  _ := disk.write(folder + "/strata.toml", f"name = \"{_name}\"\n")
  folder
}

fn at(_package: String, _module: String) -> ModulePath {
  ModulePath { package: _package, path: [_module] }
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
fn bytes_of(_file: String, cap disk: Files) -> List[u8] {
  disk.read_bytes(_file) except []
}

/// Stores the three modules of the laws' package, each by an edit.
fn stored_shapes(_name: String, _core: Package, cap disk: Files) -> String {
  folder := empty_package(_name, cap disk)
  _ := edit(folder, None, [Change { module: at(_name, "shapes"), text: shapes_text(), removals: [] }], [_core], "", cap disk)
  _ := edit(folder, None, [Change { module: at(_name, "user"), text: user_text(), removals: [] }], [_core], "", cap disk)
  _ := edit(folder, None, [Change { module: at(_name, "alone"), text: alone_text(), removals: [] }], [_core], "", cap disk)
  folder
}

/// a module's text given back to edit is the module, every id kept
test a_modules_text_given_back_to_edit_is_the_module_every_id_kept(cap console: Console, cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := stored_shapes("round", core, cap disk)
  files := read_files(folder, None, cap disk) except problem {
    console.print(problem)
    assert false
    return ()
  }
  assert len(files.stored) == 3
  for file in files.stored {
    again := stored_again(files, [core], file.stored.path)
    if again != Some(file.stored) {
      console.print(f"{file.file}: its text given back is another module")
    }
    assert again == Some(file.stored)
  }
}

/// the accepted samples, stored, read back from their text as themselves
test the_accepted_samples_stored_read_back_from_their_text_as_themselves(cap console: Console, cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  mut seen := 0
  mut same := 0
  for source in sources_in("../elaborate_samples/accepted") {
    folder := empty_package("sample", cap disk)
    path := at("sample", "main")
    match edit(folder, None, [Change { module: path, text: source.text, removals: [] }], [core], "", cap disk) {
      Ok(_) => {
        seen += 1
        files := read_files(folder, None, cap disk) except {
          assert false
          return ()
        }
        if stored_again(files, [core], path) == stored_at(files, path) {
          same += 1
        } else {
          console.print(f"{join(source.path, ".")}: its text given back is another module")
        }
      },
      Err(_) => (),
    }
  }
  assert seen >= 10
  assert same == seen
}

/// an edit that renames nothing keeps every id; a new name draws one; a removal is reported
test an_edit_keeps_ids_draws_new_ones_and_reports_removals(cap console: Console, cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := stored_shapes("kept", core, cap disk)
  path := at("kept", "shapes")
  before := read_files(folder, None, cap disk) except {
    assert false
    return ()
  }
  earlier := stored_at(before, path) or {
    assert false
    return ()
  }
  changed := "/// The area of a shape, more or less.\npub fn area(_shape: Shape) -> Int {\n  match _shape {\n    Circle { radius } => 3 * radius * radius + 0,\n    Square { side } => side * side,\n  }\n}\n\nfn added(_value: Int) -> Int {\n  helper(_value)\n}\n"
  planned := edit(folder, None, [Change { module: path, text: changed, removals: [] }], [core], "", cap disk) except messages {
    for message in messages {
      console.print(message)
    }
    assert false
    return ()
  }
  assert planned.removed == []
  after := read_files(folder, None, cap disk) except {
    assert false
    return ()
  }
  later := stored_at(after, path) or {
    assert false
    return ()
  }
  assert keeps_ids(earlier, later)
  assert len(later.module.definitions) == len(earlier.module.definitions) + 1
  for (id, name) in items(later.module.names) {
    if name == "added" {
      assert !earlier.module.names.contains(id)
    }
  }
  gone := edit(folder, None, [Change { module: path, text: "", removals: ["added"] }], [core], "", cap disk) except {
    assert false
    return ()
  }
  assert len(gone.removed) >= 1
  assert contains(gone.removed, "shapes: added")
  last := read_files(folder, None, cap disk) except {
    assert false
    return ()
  }
  assert stored_at(last, path) == Some(earlier) || keeps_ids(earlier, stored_at(last, path) or earlier)
  assert len((stored_at(last, path) or later).module.definitions) == len(earlier.module.definitions)
}

/// a refused edit writes nothing
test a_refused_edit_writes_nothing(cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := stored_shapes("refused", core, cap disk)
  path := at("refused", "shapes")
  file := module_file(folder, path, cap disk)
  user := module_file(folder, at("refused", "user"), cap disk)
  before := bytes_of(file, cap disk)
  user_before := bytes_of(user, cap disk)
  assert len(before) > 52
  wrong_type := edit(folder, None, [Change { module: path, text: "pub fn area(_shape: Shape) -> Int {\n  \"no\"\n}\n", removals: [] }], [core], "", cap disk)
  assert wrong_type is Err(_)
  breaks_user := edit(folder, None, [Change { module: path, text: "", removals: ["area"] }], [core], "", cap disk)
  assert breaks_user is Err(_)
  unread := edit(folder, None, [Change { module: path, text: "pub fn (", removals: [] }], [core], "", cap disk)
  assert unread is Err(_)
  missing := edit(folder, None, [Change { module: path, text: "", removals: ["no_such_name"] }], [core], "", cap disk)
  assert missing is Err(_)
  assert bytes_of(file, cap disk) == before
  assert bytes_of(user, cap disk) == user_before
  assert !disk.exists(file + ".new")
  assert !disk.exists(folder + "/.strata/edit.journal")
}

/// a stamp that holds stands; a change to an interface checks its users again, and no other module
test a_stamp_that_holds_stands_and_a_changed_interface_checks_its_users_again(cap console: Console, cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := stored_shapes("stamps", core, cap disk)
  files := read_files(folder, None, cap disk) except {
    assert false
    return ()
  }
  loaded := load_files(files, [core]) except {
    assert false
    return ()
  }
  assert stale_modules(files, loaded, [core]) == []
  assert check_package(files, [core], false) == Ok(0)
  assert check_package(files, [core], true) == Ok(3)
  alone := module_file(folder, at("stamps", "alone"), cap disk)
  user := module_file(folder, at("stamps", "user"), cap disk)
  alone_before := bytes_of(alone, cap disk)
  user_before := bytes_of(user, cap disk)
  wider := "/// The area of a shape.\npub fn area(_shape: Shape, _scale: Int = 1) -> Int {\n  match _shape {\n    Circle { radius } => 3 * radius * radius * _scale,\n    Square { side } => side * side * _scale,\n  }\n}\n"
  planned := edit(folder, None, [Change { module: at("stamps", "shapes"), text: wider, removals: [] }], [core], "", cap disk) except messages {
    for message in messages {
      console.print(message)
    }
    assert false
    return ()
  }
  assert planned.checked_again == [at("stamps", "user")]
  assert bytes_of(alone, cap disk) == alone_before
  assert bytes_of(user, cap disk) != user_before
  again := read_files(folder, None, cap disk) except {
    assert false
    return ()
  }
  assert check_package(again, [core], false) == Ok(0)
}

/// a module file written is read back as the module stored
test a_module_file_written_is_read_back_as_the_module_stored(cap console: Console, cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := empty_package("files", cap disk)
  path := at("files", "shapes")
  planned := edit(folder, None, [Change { module: path, text: shapes_text(), removals: [] }], [core], "", cap disk) except {
    assert false
    return ()
  }
  assert len(planned.modules) == 1
  for stored in planned.modules {
    match read_module_file(module_file(folder, stored.path, cap disk), stored.path, cap disk) {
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
test the_compilers_own_modules_elaborated_into_their_place_are_themselves(cap console: Console) {
  core := stored_core() except {
    assert false
    return ()
  }
  wanted := ["tree", "token", "bytes", "sha256", "walk", "number"]
  mut sources: List[Source] = []
  for source in sources_in(".") {
    if contains(wanted, join(source.path, ".")) {
      mut sources.push(source)
    }
  }
  assert len(sources) == len(wanted)
  compiler := elaborate_sources("compiler", sources, [core]) except problems {
    for problem in problems {
      console.print(problem)
    }
    assert false
    return ()
  }
  for member in compiler.modules {
    mut others: List[PackageModule] = []
    for other in compiler.modules {
      if other.path != member.path {
        mut others.push(other)
      }
    }
    again := elaborated_again(member, others, [core])
    if again != Some(member) {
      console.print(f"{join(member.path.path, ".")}: elaborated into its place, it is another module")
    }
    assert again == Some(member)
  }
}

/// the samples stored, printed, read and elaborated into their place, are themselves
test the_stored_samples_elaborated_into_their_place_are_themselves(cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := stored_shapes("into", core, cap disk)
  files := read_files(folder, None, cap disk) except {
    assert false
    return ()
  }
  loaded := load_files(files, [core]) except {
    assert false
    return ()
  }
  assert len(loaded.package.modules) == 3
  for member in loaded.package.modules {
    mut others: List[PackageModule] = []
    for other in loaded.package.modules {
      if other.path != member.path {
        mut others.push(other)
      }
    }
    assert elaborated_again(member, others, [core]) == Some(member)
  }
}

fn doubling_text() -> String {
  "pub fn double(_x: Int) -> Int {\n  _x + _x\n}\n"
}

fn proofs_text() -> String {
  "use doubling.{double}\n\n/// Doubling is adding twice.\nlaw double_adds(x: Int)\n  holds double(x) == x + x\n  by {\n    unfold double\n    simplify\n  }\n\npub fn quadruple(_x: Int) -> Int {\n  double(double(_x))\n}\n"
}

/// The check a stored module holds for its definition of that name.
fn check_named(_files: PackageFiles, _path: ModulePath, _name: String) -> Option[Check] {
  stored := stored_at(_files, _path) or {
    return None
  }
  mut index := 0
  for definition in stored.module.definitions {
    if stored.module.names.get(definition.id) == Some(_name) {
      return get(stored.checks, index)
    }
    index += 1
  }
  None
}

/// an unfold is a dependency on a body: its stamp holds the callee's code hash, and a change to that body changes it; a plain call's does not
test an_unfold_depends_on_the_body_and_a_plain_call_on_the_interface(cap console: Console, cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := empty_package("bodies", cap disk)
  doubling := at("bodies", "doubling")
  proofs := at("bodies", "proofs")
  _ := edit(folder, None, [Change { module: doubling, text: doubling_text(), removals: [] }], [core], "", cap disk)
  stored := edit(folder, None, [Change { module: proofs, text: proofs_text(), removals: [] }], [core], "", cap disk)
  match stored {
    Ok(_) => (),
    Err(messages) => {
      for message in messages {
        console.print(message)
      }
    },
  }
  assert stored is Ok(_)
  before := read_files(folder, None, cap disk) except {
    assert false
    return ()
  }
  law_check := check_named(before, proofs, "double_adds") or {
    assert false
    return ()
  }
  call_check := check_named(before, proofs, "quadruple") or {
    assert false
    return ()
  }
  module := stored_at(before, doubling) or {
    assert false
    return ()
  }
  double := get(module.module.definitions, 0) or {
    assert false
    return ()
  }
  key := Key { module: doubling, id: double.id }
  assert law_check.dependencies.any(found -> found.key == key && found.on_body)
  assert call_check.dependencies.any(found -> found.key == key && !found.on_body)
  changed := edit(folder, None, [Change { module: doubling, text: "pub fn double(_x: Int) -> Int {\n  2 * _x\n}\n", removals: [] }], [core], "", cap disk)
  assert changed is Ok(_)
  after := read_files(folder, None, cap disk) except {
    assert false
    return ()
  }
  assert check_named(after, proofs, "double_adds") != Some(law_check)
  assert check_named(after, proofs, "quadruple") == Some(call_check)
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
  mut steps := Steps { done: 0, stop: Some(stop) }
  write_steps(folder, modules, removed: [], mut steps, cap disk) except {
    return None
  }
  files := read_files(folder, None, cap disk) except {
    return None
  }
  mut found: List[StoredModule] = []
  for file in files.stored {
    mut found.push(file.stored)
  }
  found
}

/// The modules of `before`, each replaced by the module of `written` at its
/// path.
pub fn with_written(before: List[StoredModule], written: List[StoredModule]) -> List[StoredModule] {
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
  before: List[StoredModule],
  written: List[StoredModule],
  stop: Int,
  cap disk: Files,
)
  requires after_stopped_write(folder, modules: before, stop: 1000000, cap disk) == Some(before)
    && written.all(changed -> before.any(stored -> stored.path == changed.path))
  holds after_stopped_write(folder, modules: written, stop, cap disk) == Some(before)
    || after_stopped_write(folder, modules: written, stop, cap disk) == Some(with_written(before, written))

/// a write killed between any two of its steps leaves the package as before or as after
test a_write_killed_between_its_steps_leaves_the_package_as_before_or_as_after(cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := stored_shapes("killed", core, cap disk)
  files := read_files(folder, None, cap disk) except {
    assert false
    return ()
  }
  mut before: List[StoredModule] = []
  for file in files.stored {
    mut before.push(file.stored)
  }
  assert len(before) == 3
  changes := [
    Change { module: at("killed", "shapes"), text: "pub fn added(_value: Int) -> Int {\n  _value\n}\n", removals: [] },
    Change { module: at("killed", "alone"), text: "pub fn more(_value: Int) -> Int {\n  _value + 2\n}\n", removals: [] },
  ]
  planned := plan(files, changes, [], [core], "") except {
    assert false
    return ()
  }
  assert len(planned.modules) >= 2
  after := with_written(before, written: planned.modules)
  assert after != before
  mut steps := Steps { done: 0, stop: None }
  assert write_steps(folder, modules: planned.modules, removed: [], mut steps, cap disk) is Ok(_)
  // each file beside its place, the journal, each rename, the journal's removal
  assert steps.done == 2 * len(planned.modules) + 2
  mut left_before := 0
  mut left_after := 0
  for stop in 0..steps.done + 1 {
    assert write_modules(folder, before, [], cap disk) is Ok(_)
    found := after_stopped_write(folder, modules: planned.modules, stop, cap disk)
    assert found == Some(before) || found == Some(after)
    assert !disk.exists(folder + "/.strata/edit.journal")
    if found == Some(before) {
      left_before += 1
    } else {
      left_after += 1
    }
  }
  // before the journal is in place the write is undone, after it finished
  assert left_before == len(planned.modules) + 1
  assert left_after == len(planned.modules) + 2
}

/// the lock is held by one process, and the lock of a process that is gone is taken
test the_lock_of_a_process_that_is_gone_is_taken(cap disk: Files) {
  process := TheSystemProcess
  folder := empty_package("locked", cap disk)
  held := lock_package(folder, cap disk, cap process) except {
    assert false
    return ()
  }
  assert links(held.file, target: "1", cap process) != Some(0)
  unlock_package(held, cap disk, cap process)
  // a process that has ended: the shell that printed its own id
  gone := match process.run("/bin/sh", ["-c", "echo $$"], "") {
    Ok(finished) => get(split(finished.output, "\n"), 0) or "",
    Err(_) => "",
  }
  assert gone != ""
  assert links(held.file, target: gone, cap process) == Some(0)
  again := lock_package(folder, cap disk, cap process) except {
    assert false
    return ()
  }
  assert again.owner != gone
  unlock_package(again, cap disk, cap process)
  assert links(held.file, target: "1", cap process) == Some(0)
  _ := disk.remove(held.file)
}

/// The exit code of making the link `file` to `target`, which fails when
/// `file` is there.
fn links(_file: String, target: String, cap process: Process) -> Option[Int] {
  match process.run("/bin/ln", ["-s", target, _file], "") {
    Ok(finished) => Some(finished.code),
    Err(_) => None,
  }
}
