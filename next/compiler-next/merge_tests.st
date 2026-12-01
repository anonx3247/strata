//! The merge's laws run on small modules: each version of a module is made
//! by an edit of its base, as two branches make them.

use std.fs.Files
use tree.{ModulePath, Conflict}
use program.{Package}
use elaborate_tests.{stored_core}
use print.print_module
use print_scope.default_settings
use file_layout.{StoredModule}
use store.{read_files, write_modules}
use loading.{load_files}
use renumber.{renumbered}
use command_edit.{Change, edit}
use command_check.{check_package}
use command_merge.{written_merge}
use merge.{
  Merge,
  merge_stored,
  unit_at,
  settled_definitions,
  sorted_texts,
  conflicts_of,
  taking_ours,
}

fn base_text() -> String {
  "//! Shapes.\n\n/// A shape.\npub type Shape =\n  | Circle { pub radius: Int }\n  | Square { pub side: Int }\n\n/// The area of a shape.\npub fn area(_shape: Shape) -> Int {\n  match _shape {\n    Circle { radius } => 3 * radius * radius,\n    Square { side } => side * side,\n  }\n}\n\nfn helper(_value: Int) -> Int {\n  _value + 1\n}\n\nfn unused(_value: Int) -> Int {\n  _value\n}\n"
}

fn shapes(package: String) -> ModulePath {
  ModulePath { package, path: ["shapes"] }
}

/// An empty package folder for one test.
fn folder_for(name: String, cap disk: Files) -> String {
  folder := ".next/merge/" + name
  _ := disk.make_folder(".next")
  _ := disk.make_folder(".next/merge")
  _ := disk.make_folder(folder)
  for found in disk.list(folder) except [] {
    if found.ends_with(".strata") || found.ends_with(".new") {
      _ := disk.remove(folder + "/" + found)
    }
  }
  _ := disk.write(path: folder + "/strata.toml", text: f"name = \"{name}\"\n")
  folder
}

/// The module `shapes` of the package in `folder` after an edit of `from`
/// (of nothing when there is none): a version as a branch makes it.
fn version(
  name: String,
  from: Option[StoredModule],
  text: String,
  removals: List[String],
  seed: String,
  core: Package,
  cap disk: Files,
) -> Option[StoredModule] {
  folder := ".next/merge/" + name
  match from {
    Some(stored) => write_modules(folder, modules: [stored], removed: [], cap disk) except {
      return None
    },
    None => (),
  }
  _ := edit(
    folder,
    name: None,
    changes: [Change { module: shapes(package: name), text, removals }],
    dependencies: [core],
    seed,
    cap disk,
  ) except { return None }
  files := read_files(folder, name: None, cap disk) except { return None }
  for file in files.stored {
    if file.stored.path == shapes(package: name) {
      return file.stored
    }
  }
  None
}

/// A merge's module as `view` prints it, once it is the package's module.
fn printed(name: String, merged: Merge, core: Package, cap disk: Files) -> String {
  folder := ".next/merge/" + name
  write_modules(folder, modules: [merged.stored], removed: [], cap disk) except {
    return ""
  }
  files := read_files(folder, name: None, cap disk) except { return "" }
  loaded := load_files(files, dependencies: [core]) except { return "" }
  for member in loaded.package.modules {
    if member.path == merged.stored.path {
      return print_module(
        module: member,
        program: [core, loaded.package],
        settings: default_settings(),
      )
    }
  }
  ""
}

/// merging a side with the base gives that side, whichever side it is
test merging_a_side_with_the_base_gives_that_side(cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  _ := folder_for(name: "sides", cap disk)
  base := version(name: "sides", from: None, text: base_text(), removals: [], seed: "", core, cap disk) or {
    assert false
    return ()
  }
  changed := version(
    name: "sides",
    from: Some(base),
    text: "/// The area, more exactly.\npub fn area(_shape: Shape) -> Int {\n  match _shape {\n    Circle { radius } => 314 * radius * radius / 100,\n    Square { side } => side * side,\n  }\n}\n\npub fn added(_value: Int) -> Int {\n  helper(_value) + 1\n}\n",
    removals: ["unused"],
    seed: "a",
    core,
    cap disk,
  ) or {
    assert false
    return ()
  }
  assert changed != base
  assert merge_stored(base, ours: changed, theirs: base).stored == changed
  assert merge_stored(base, ours: base, theirs: changed).stored == changed
  assert merge_stored(base, ours: base, theirs: base).stored == base
  assert merge_stored(base, ours: changed, theirs: changed).stored == changed
  assert merge_stored(base, ours: changed, theirs: base).conflicts == []
}

/// changes to different definitions are all taken, ids kept, and the merge checks
test changes_to_different_definitions_are_all_taken(cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := folder_for(name: "apart", cap disk)
  base := version(name: "apart", from: None, text: base_text(), removals: [], seed: "", core, cap disk) or {
    assert false
    return ()
  }
  ours := version(
    name: "apart",
    from: Some(base),
    text: "pub fn area(_shape: Shape) -> Int {\n  match _shape {\n    Circle { radius } => 4 * radius * radius,\n    Square { side } => side * side,\n  }\n}\n\npub fn ours_added(_value: Int) -> Int {\n  _value + 10\n}\n",
    removals: [],
    seed: "ours",
    core,
    cap disk,
  ) or {
    assert false
    return ()
  }
  theirs := version(
    name: "apart",
    from: Some(base),
    text: "fn helper(_value: Int) -> Int {\n  _value + 2\n}\n\npub fn theirs_added(_value: Int) -> Int {\n  helper(_value)\n}\n",
    removals: ["unused"],
    seed: "theirs",
    core,
    cap disk,
  ) or {
    assert false
    return ()
  }
  merged := merge_stored(base, ours, theirs)
  assert merged.conflicts == []
  assert conflicts_of(merged.stored.module) == []
  assert merged.stored.module.definitions.len() == 5
  mirrored := merge_stored(base, ours: theirs, theirs: ours)
  assert settled_definitions(merged.stored.module) == settled_definitions(mirrored.stored.module)
  assert mirrored.conflicts == []
  // each definition is its side's, under its id; the one neither touched is the base's
  for definition in base.module.definitions {
    id := definition.id
    was := unit_at(stored: base, id)
    mine := unit_at(stored: ours, id)
    yours := unit_at(stored: theirs, id)
    if mine == was && yours == was {
      assert unit_at(stored: merged.stored, id) == was
    } else if yours == was {
      assert unit_at(stored: merged.stored, id) == mine
    } else if mine == was {
      assert unit_at(stored: merged.stored, id) == yours
    }
  }
  assert written_merge(merged) is Ok(_)
  text := printed(name: "apart", merged, core, cap disk)
  assert text.contains("4 * radius * radius")
  assert text.contains("_value + 2")
  assert text.contains("pub fn ours_added")
  assert text.contains("pub fn theirs_added")
  assert !text.contains("fn unused")
  // the merge, written, reads back from its text and checks
  files := read_files(folder, name: None, cap disk) except {
    assert false
    return ()
  }
  assert check_package(files, dependencies: [core], full: true) is Ok(_)
}

/// a definition changed on both sides holds both, and an edit resolves it
test a_definition_changed_on_both_sides_holds_both_until_an_edit(cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  folder := folder_for(name: "both", cap disk)
  base := version(name: "both", from: None, text: base_text(), removals: [], seed: "", core, cap disk) or {
    assert false
    return ()
  }
  ours := version(
    name: "both",
    from: Some(base),
    text: "/// Ours.\npub fn area(_shape: Shape) -> Int {\n  match _shape {\n    Circle { radius } => 4 * radius * radius,\n    Square { side } => side * side,\n  }\n}\n",
    removals: [],
    seed: "ours",
    core,
    cap disk,
  ) or {
    assert false
    return ()
  }
  theirs := version(
    name: "both",
    from: Some(base),
    text: "/// Theirs.\npub fn area(_shape: Shape) -> Int {\n  scaled := match _shape {\n    Circle { radius } => 5 * radius * radius,\n    Square { side } => side * side,\n  }\n  helper(scaled)\n}\n\nfn helper(_value: Int) -> Int {\n  _value + 3\n}\n",
    removals: [],
    seed: "theirs",
    core,
    cap disk,
  ) or {
    assert false
    return ()
  }
  merged := merge_stored(base, ours, theirs)
  assert merged.conflicts == ["area"]
  assert conflicts_of(merged.stored.module) == ["area"]
  assert merged.stored.module.definitions.len() == base.module.definitions.len()
  mut held := 0
  for definition in merged.stored.module.definitions {
    match definition.form {
      Conflict { .. } => {
        held += 1
      },
      _ => (),
    }
  }
  assert held == 1
  // theirs' change to `helper`, which ours left, is taken
  mirrored := merge_stored(base, ours: theirs, theirs: ours)
  assert sorted_texts(mirrored.conflicts) == sorted_texts(merged.conflicts)
  assert settled_definitions(merged.stored.module) == settled_definitions(mirrored.stored.module)
  // with each conflict taken as ours, the module is ours but for `helper`
  taken := taking_ours(merged.stored.module)
  mut ours_area := 0
  for definition in ours.module.definitions {
    if ours.module.names.get(definition.id) == Some("area") {
      ours_area = definition.id
      assert taken.definitions.contains(definition)
    }
  }
  assert ours_area != 0
  assert written_merge(merged) is Ok(_)
  text := printed(name: "both", merged, core, cap disk)
  assert text.contains("<<<<<<< ours")
  assert text.contains("=======")
  assert text.contains(">>>>>>> theirs")
  assert text.contains("4 * radius * radius")
  assert text.contains("5 * radius * radius")
  assert text.contains("scaled := match _shape")
  assert text.contains("/// Ours.")
  assert text.contains("/// Theirs.")
  assert text.contains("_value + 3")
  files := read_files(folder, name: None, cap disk) except {
    assert false
    return ()
  }
  assert check_package(files, dependencies: [core], full: false) is Err(_)
  // an edit that gives another definition is refused; one that gives `area` resolves it
  other := edit(
    folder,
    name: None,
    changes: [Change { module: shapes(package: "both"), text: "fn more() -> Int {\n  1\n}\n", removals: [] }],
    dependencies: [core],
    seed: "",
    cap disk,
  )
  assert other is Err(_)
  resolved := version(
    name: "both",
    from: None,
    text: "/// Both.\npub fn area(_shape: Shape) -> Int {\n  match _shape {\n    Circle { radius } => helper(5 * radius * radius),\n    Square { side } => side * side,\n  }\n}\n",
    removals: [],
    seed: "",
    core,
    cap disk,
  ) or {
    assert false
    return ()
  }
  assert conflicts_of(resolved.module) == []
  assert resolved.module.names.get(ours_area) == Some("area")
  after := read_files(folder, name: None, cap disk) except {
    assert false
    return ()
  }
  assert check_package(files: after, dependencies: [core], full: true) is Ok(_)
}

/// one name given on both sides is a conflict; one id drawn on both sides for two names is drawn again; a deletion against a change keeps the change
test names_ids_and_deletions_met_on_both_sides(cap disk: Files) {
  core := stored_core() except {
    assert false
    return ()
  }
  _ := folder_for(name: "met", cap disk)
  base := version(name: "met", from: None, text: base_text(), removals: [], seed: "", core, cap disk) or {
    assert false
    return ()
  }
  ours := version(
    name: "met",
    from: Some(base),
    text: "pub fn added(_value: Int) -> Int {\n  _value + 10\n}\n\nfn unused(_value: Int) -> Int {\n  _value + 7\n}\n",
    removals: [],
    seed: "ours",
    core,
    cap disk,
  ) or {
    assert false
    return ()
  }
  theirs := version(
    name: "met",
    from: Some(base),
    text: "pub fn added(_value: Int) -> Int {\n  _value + 20\n}\n\npub fn other(_value: Int) -> Int {\n  added(_value)\n}\n",
    removals: ["unused"],
    seed: "theirs",
    core,
    cap disk,
  ) or {
    assert false
    return ()
  }
  merged := merge_stored(base, ours, theirs)
  assert merged.conflicts == ["added"]
  assert merged.notes.len() == 1
  // base's four, `added` once as a conflict, `other`
  assert merged.stored.module.definitions.len() == 6
  assert written_merge(merged) is Ok(_)
  mut kept := false
  for definition in merged.stored.module.definitions {
    if merged.stored.module.names.get(definition.id) == Some("unused") {
      kept = unit_at(stored: merged.stored, id: definition.id) == unit_at(stored: ours, id: definition.id)
    }
  }
  assert kept
  // theirs' `other` under the id ours drew for `added`: drawn again
  mut our_added := 0
  for definition in ours.module.definitions {
    if ours.module.names.get(definition.id) == Some("added") {
      our_added = definition.id
    }
  }
  mut their_other := 0
  for definition in theirs.module.definitions {
    if theirs.module.names.get(definition.id) == Some("other") {
      their_other = definition.id
    }
  }
  assert our_added != 0 && their_other != 0 && our_added != their_other
  mut maps: Dict[ModulePath, Dict[Int, Int]] = Dict {}
  mut change: Dict[Int, Int] = Dict {}
  mut change.insert(key: their_other, value: our_added)
  mut change.insert(key: our_added, value: their_other)
  mut maps.insert(key: theirs.path, value: change)
  clashing := StoredModule {
    path: theirs.path,
    module: renumbered(path: theirs.path, module: theirs.module, maps),
    references: theirs.references,
    checks: theirs.checks,
  }
  again := merge_stored(base, ours, theirs: clashing)
  assert again.notes.len() == 2
  assert again.stored.module.definitions.len() == 6
  mut names: List[String] = []
  for definition in again.stored.module.definitions {
    mut names.push(again.stored.module.names.get(definition.id) or "")
    assert definition.id != our_added || again.stored.module.names.get(definition.id) == Some("added")
  }
  assert names.contains("other")
  assert written_merge(again) is Ok(_)
  assert merge_stored(base, ours, theirs: clashing).stored == again.stored
}
