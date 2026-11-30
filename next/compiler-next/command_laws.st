//! The laws of the commands that read and write module files (SPEC.md 2.11,
//! 3.1, 4.7, 14.3), stated, and run over small packages and the accepted
//! samples, each stored in a folder under `.next/laws`.

use core.interim.{
  print_line,
  read_bytes,
  write_file,
  make_folder,
  file_exists,
  remove_file,
  list_folder,
}

use tree.{ModulePath, Id}

use program.{Package}

use elaborate_tests.{stored_core, sources_in}

use print.{print_module}

use print_scope.{default_settings}

use file_layout.{StoredModule}

use store.{PackageFiles, read_files, read_module_file, module_file}

use loading.{load_files}

use command_edit.{Change, edit, plan}

use command_check.{stale_modules, check_package}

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
fn empty_package(_name: String) -> String {
  folder := ".next/laws/" + _name
  _ := make_folder(".next")
  _ := make_folder(".next/laws")
  _ := make_folder(folder)
  for name in list_folder(folder) except [] {
    if ends_with(name, ".strata") || ends_with(name, ".st") || ends_with(name, ".new") {
      _ := remove_file(folder + "/" + name)
    }
  }
  _ := write_file(folder + "/strata.toml", f"name = \"{_name}\"\n")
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
fn bytes_of(_file: String) -> List[u8] {
  read_bytes(_file) except []
}

/// Stores the three modules of the laws' package, each by an edit.
fn stored_shapes(_name: String, _core: Package) -> String {
  folder := empty_package(_name)
  _ := edit(folder, None, [Change { module: at(_name, "shapes"), text: shapes_text(), removals: [] }], [_core], "")
  _ := edit(folder, None, [Change { module: at(_name, "user"), text: user_text(), removals: [] }], [_core], "")
  _ := edit(folder, None, [Change { module: at(_name, "alone"), text: alone_text(), removals: [] }], [_core], "")
  folder
}

/// a module's text given back to edit is the module, every id kept
test a_modules_text_given_back_to_edit_is_the_module_every_id_kept {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := stored_shapes("round", core)
  files := read_files(folder, None) except problem {
    print_line(problem)
    assert false
    return ()
  }
  assert len(files.stored) == 3
  for file in files.stored {
    again := stored_again(files, [core], file.stored.path)
    if again != Some(file.stored) {
      print_line(f"{file.file}: its text given back is another module")
    }
    assert again == Some(file.stored)
  }
}

/// the accepted samples, stored, read back from their text as themselves
test the_accepted_samples_stored_read_back_from_their_text_as_themselves {
  core := stored_core() except {
    assert false
    return ()
  }
  mut seen := 0
  mut same := 0
  for source in sources_in("../elaborate_samples/accepted") {
    folder := empty_package("sample")
    path := at("sample", "main")
    match edit(folder, None, [Change { module: path, text: source.text, removals: [] }], [core], "") {
      Ok(_) => {
        seen += 1
        files := read_files(folder, None) except {
          assert false
          return ()
        }
        if stored_again(files, [core], path) == stored_at(files, path) {
          same += 1
        } else {
          print_line(f"{join(source.path, ".")}: its text given back is another module")
        }
      },
      Err(_) => (),
    }
  }
  assert seen >= 10
  assert same == seen
}

/// an edit that renames nothing keeps every id; a new name draws one; a removal is reported
test an_edit_keeps_ids_draws_new_ones_and_reports_removals {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := stored_shapes("kept", core)
  path := at("kept", "shapes")
  before := read_files(folder, None) except {
    assert false
    return ()
  }
  earlier := stored_at(before, path) or {
    assert false
    return ()
  }
  changed := "/// The area of a shape, more or less.\npub fn area(_shape: Shape) -> Int {\n  match _shape {\n    Circle { radius } => 3 * radius * radius + 0,\n    Square { side } => side * side,\n  }\n}\n\nfn added(_value: Int) -> Int {\n  helper(_value)\n}\n"
  planned := edit(folder, None, [Change { module: path, text: changed, removals: [] }], [core], "") except messages {
    for message in messages {
      print_line(message)
    }
    assert false
    return ()
  }
  assert planned.removed == []
  after := read_files(folder, None) except {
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
  gone := edit(folder, None, [Change { module: path, text: "", removals: ["added"] }], [core], "") except {
    assert false
    return ()
  }
  assert len(gone.removed) >= 1
  assert contains(gone.removed, "shapes: added")
  last := read_files(folder, None) except {
    assert false
    return ()
  }
  assert stored_at(last, path) == Some(earlier) || keeps_ids(earlier, stored_at(last, path) or earlier)
  assert len((stored_at(last, path) or later).module.definitions) == len(earlier.module.definitions)
}

/// a refused edit writes nothing
test a_refused_edit_writes_nothing {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := stored_shapes("refused", core)
  path := at("refused", "shapes")
  file := module_file(folder, path)
  user := module_file(folder, at("refused", "user"))
  before := bytes_of(file)
  user_before := bytes_of(user)
  assert len(before) > 52
  wrong_type := edit(folder, None, [Change { module: path, text: "pub fn area(_shape: Shape) -> Int {\n  \"no\"\n}\n", removals: [] }], [core], "")
  assert wrong_type is Err(_)
  breaks_user := edit(folder, None, [Change { module: path, text: "", removals: ["area"] }], [core], "")
  assert breaks_user is Err(_)
  unread := edit(folder, None, [Change { module: path, text: "pub fn (", removals: [] }], [core], "")
  assert unread is Err(_)
  missing := edit(folder, None, [Change { module: path, text: "", removals: ["no_such_name"] }], [core], "")
  assert missing is Err(_)
  assert bytes_of(file) == before
  assert bytes_of(user) == user_before
  assert !file_exists(file + ".new")
  assert !file_exists(folder + "/.strata/edit.journal")
}

/// a stamp that holds stands; a change to an interface checks its users again, and no other module
test a_stamp_that_holds_stands_and_a_changed_interface_checks_its_users_again {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := stored_shapes("stamps", core)
  files := read_files(folder, None) except {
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
  alone := module_file(folder, at("stamps", "alone"))
  user := module_file(folder, at("stamps", "user"))
  alone_before := bytes_of(alone)
  user_before := bytes_of(user)
  wider := "/// The area of a shape.\npub fn area(_shape: Shape, _scale: Int = 1) -> Int {\n  match _shape {\n    Circle { radius } => 3 * radius * radius * _scale,\n    Square { side } => side * side * _scale,\n  }\n}\n"
  planned := edit(folder, None, [Change { module: at("stamps", "shapes"), text: wider, removals: [] }], [core], "") except messages {
    for message in messages {
      print_line(message)
    }
    assert false
    return ()
  }
  assert planned.checked_again == [at("stamps", "user")]
  assert bytes_of(alone) == alone_before
  assert bytes_of(user) != user_before
  again := read_files(folder, None) except {
    assert false
    return ()
  }
  assert check_package(again, [core], false) == Ok(0)
}

/// a module file written is read back as the module stored
test a_module_file_written_is_read_back_as_the_module_stored {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := empty_package("files")
  path := at("files", "shapes")
  planned := edit(folder, None, [Change { module: path, text: shapes_text(), removals: [] }], [core], "") except {
    assert false
    return ()
  }
  assert len(planned.modules) == 1
  for stored in planned.modules {
    match read_module_file(module_file(folder, stored.path), stored.path) {
      Ok(read) => {
        assert read.stored == stored
      },
      Err(problem) => {
        print_line(problem)
        assert false
      },
    }
  }
  assert !file_exists(module_file(folder, path) + ".new")
  assert !file_exists(folder + "/.strata/edit.journal")
}
