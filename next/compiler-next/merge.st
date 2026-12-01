//! Merging two module files against their base (SPEC.md 4.9), definition by
//! definition, matched by id. A definition changed on one side takes that
//! side; one changed on both, or given the same name on both, becomes a
//! `Conflict` definition holding both whole definitions. Node-by-node
//! merging inside a definition is not built.

use tree.{
  Module,
  ModulePath,
  Import,
  WholeModule,
  Names,
  ImportedName,
  Key,
  Id,
  NodeKey,
  NodeIndex,
  Definition,
  Conflict,
  Test,
  Tuple,
  Expression,
  Local,
  Call,
  Bound,
  Pattern,
}
use program.{Package}
use walk.{
  Node,
  DefinitionNode,
  ExpressionNode,
  PatternNode,
  map_children,
  children,
}
use nodes.{stored_type}
use number.{node_count, own_index}
use file_layout.{
  StoredModule,
  ReferenceName,
  Check,
  Dependency,
  id_table,
  module_ids,
  references,
  text_order,
}
use hashes.{code_hash, stamp_of}
use sha256.{sha256_of}
use renumber.{renumbered, is_derived}

/// A merge's result: the module, the definitions left as conflicts, and
/// what else the merge says (a deletion not kept, an id drawn again).
pub type Merge = {
  pub stored: StoredModule,
  pub conflicts: List[String],
  pub notes: List[String],
}

/// SPEC.md 4.9: merging a side with the base gives that side.
law merging_a_side_with_its_base_gives_the_side(base, side: StoredModule)
  holds merge_stored(base, ours: side, theirs: base).stored == side
    && merge_stored(base, ours: base, theirs: side).stored == side

/// Which side is ours matters only inside conflicts: the two merges hold
/// the same definitions outside them, and conflicts of the same names.
law merging_is_symmetric_outside_conflicts(base, left, right: StoredModule)
  holds settled_definitions(merge_stored(base, ours: left, theirs: right).stored.module)
    == settled_definitions(merge_stored(base, ours: right, theirs: left).stored.module)
    && sorted_texts(merge_stored(base, ours: left, theirs: right).conflicts)
      == sorted_texts(merge_stored(base, ours: right, theirs: left).conflicts)

/// A definition neither side touched is in the merge as it was, under its
/// id.
law untouched_definitions_are_kept(base, ours, theirs: StoredModule, id: Id)
  requires unit_at(stored: base, id) is Some(_)
    && unit_at(stored: ours, id) == unit_at(stored: base, id)
    && unit_at(stored: theirs, id) == unit_at(stored: base, id)
  holds unit_at(stored: merge_stored(base, ours, theirs).stored, id) == unit_at(stored: base, id)

/// A merge with no conflict has no `Conflict` definition, and one with
/// conflicts names each.
law conflicts_are_the_conflict_definitions(base, ours, theirs: StoredModule)
  holds merge_stored(base, ours, theirs).conflicts.len()
    == conflicts_of(merge_stored(base, ours, theirs).stored.module).len()

/// A definition with what the module's tables hold for it: the names of
/// the ids it declares, and its nodes' names, docs and comments by index.
pub type Unit = {
  pub definition: Definition,
  pub check: Check,
  pub names: Dict[Id, String],
  pub local_names: Dict[Int, String],
  pub docs: Dict[Int, List[String]],
  pub comments: Dict[Int, List[String]],
}

/// The unit of the definition with this id.
pub fn unit_at(stored: StoredModule, id: Id) -> Option[Unit] {
  mut index := 0
  for definition in stored.module.definitions {
    if definition.id == id {
      return Some(unit_of(stored, index))
    }
    index += 1
  }
  None
}

/// The unit of the definition at `index`.
fn unit_of(stored: StoredModule, index: Int) -> Unit {
  module := stored.module
  definition := module.definitions.get(index) or {
    return Unit {
      definition: Definition { id: 1, public: false, form: Conflict { ours: nothing(), theirs: nothing() } },
      check: no_check(),
      names: Dict {},
      local_names: Dict {},
      docs: Dict {},
      comments: Dict {},
    }
  }
  mut names: Dict[Id, String] = Dict {}
  for id in id_table([definition]).ids {
    if id > 0 && id < 4294967296 {
      match module.names.get(id) {
        Some(name) => mut names.insert(key: id, value: name),
        None => (),
      }
    }
  }
  mut local_names: Dict[Int, String] = Dict {}
  for (key, name) in module.local_names.items() {
    if key.definition == definition.id {
      mut local_names.insert(key: key.node, value: name)
    }
  }
  mut docs: Dict[Int, List[String]] = Dict {}
  for (key, lines) in module.docs.items() {
    if key.definition == definition.id {
      mut docs.insert(key: key.node, value: lines)
    }
  }
  mut comments: Dict[Int, List[String]] = Dict {}
  for (key, lines) in module.comments.items() {
    if key.definition == definition.id {
      mut comments.insert(key: key.node, value: lines)
    }
  }
  Unit {
    definition,
    check: stored.checks.get(index) or no_check(),
    names,
    local_names,
    docs,
    comments,
  }
}

/// A definition that holds nothing: what stands where there is none.
fn nothing() -> Definition {
  Definition {
    id: 1,
    public: false,
    form: Test {
      parameters: [],
      body: Expression { type_: None, form: Tuple { elements: [] } },
    },
  }
}

/// The check of a definition not checked yet: no dependency, and a stamp
/// no dependency's hashes give, so `check` reads the definition again.
fn no_check() -> Check {
  Check { dependencies: [], stamp: stamp_of([stamp_of([])]) }
}

/// The name a definition has in its unit, or how it is told without one.
fn unit_name(_unit: Unit) -> String {
  _unit.names.get(_unit.definition.id) or f"the definition {_unit.definition.id}"
}

/// The ids of a module's definitions, in order.
fn ids_of(_stored: StoredModule) -> List[Id] {
  mut ids: List[Id] = []
  for definition in _stored.module.definitions {
    mut ids.push(definition.id)
  }
  ids
}

/// The units of a module by id.
fn units_of(_stored: StoredModule) -> Dict[Id, Unit] {
  mut units: Dict[Id, Unit] = Dict {}
  mut index := 0
  for definition in _stored.module.definitions {
    mut units.insert(key: definition.id, value: unit_of(stored: _stored, index))
    index += 1
  }
  units
}

/// The definitions of a module that are no conflict, sorted by id.
pub fn settled_definitions(_module: Module) -> List[Definition] {
  mut found: List[Definition] = []
  for definition in _module.definitions {
    match definition.form {
      Conflict { .. } => (),
      _ => {
        mut at := found.len()
        while at > 0 && (found.get(at - 1) or definition).id > definition.id {
          at -= 1
        }
        mut found.insert(index: at, item: definition)
      },
    }
  }
  found
}

/// Texts in order.
pub fn sorted_texts(_texts: List[String]) -> List[String] {
  mut sorted: List[String] = []
  for text in _texts {
    mut at := sorted.len()
    while at > 0 && text_order(left: sorted.get(at - 1) or "", right: text) > 0 {
      at -= 1
    }
    mut sorted.insert(index: at, item: text)
  }
  sorted
}

/// The names of a module's conflicts.
pub fn conflicts_of(_module: Module) -> List[String] {
  mut found: List[String] = []
  for definition in _module.definitions {
    match definition.form {
      Conflict { .. } => mut found.push(
        _module.names.get(definition.id) or f"the definition {definition.id}",
      ),
      _ => (),
    }
  }
  found
}

/// What stops a program that holds conflicts from being built: one line
/// for each.
pub fn conflict_messages(_packages: List[Package]) -> List[String] {
  mut messages: List[String] = []
  for package in _packages {
    for member in package.modules {
      for name in conflicts_of(member.module) {
        mut messages.push(
          f"{join(parts: [package.name] + member.path.path, separator: ".")}: `{name}` is a conflict, changed on both sides of a merge: an edit that gives `{name}` resolves it",
        )
      }
    }
  }
  messages
}

/// The merge of `ours` and `theirs`, two versions of the module `base`.
pub fn merge_stored(base, ours, theirs: StoredModule) -> Merge {
  mut notes: List[String] = []
  incoming := redrawn(base, ours, theirs, mut notes)
  base_units := units_of(base)
  our_units := units_of(ours)
  their_units := units_of(incoming)
  // the order of the side that changed it; ours when both did
  ours_leads := !same_order(left: ids_of(base), right: ids_of(ours), units: our_units)
    || same_order(left: ids_of(base), right: ids_of(incoming), units: their_units)
  spine := if ours_leads { ours } else { incoming }
  other := if ours_leads { incoming } else { ours }
  mut conflicts: List[String] = []
  mut merged: Dict[Id, Unit] = Dict {}
  mut all: List[Id] = ids_of(spine)
  for id in ids_of(other) {
    if !all.contains(id) {
      mut all.push(id)
    }
  }
  for id in ids_of(base) {
    if !all.contains(id) {
      mut all.push(id)
    }
  }
  for id in all {
    was := base_units.get(id)
    mine := our_units.get(id)
    yours := their_units.get(id)
    if mine == yours {
      match mine {
        Some(unit) => mut merged.insert(key: id, value: unit),
        None => (),
      }
    } else if mine == was {
      match yours {
        Some(unit) => mut merged.insert(key: id, value: unit),
        None => (),
      }
    } else if yours == was {
      match mine {
        Some(unit) => mut merged.insert(key: id, value: unit),
        None => (),
      }
    } else {
      match (mine, yours) {
        (Some(left), Some(right)) => {
          mut conflicts.push(unit_name(left))
          mut merged.insert(key: id, value: conflict_unit(ours: left, theirs: right))
        },
        (Some(left), None) => {
          mut notes.push(f"`{unit_name(left)}` is deleted on their side and changed on ours: the change is kept")
          mut merged.insert(key: id, value: left)
        },
        (None, Some(right)) => {
          mut notes.push(f"`{unit_name(right)}` is deleted on our side and changed on theirs: the change is kept")
          mut merged.insert(key: id, value: right)
        },
        (None, None) => (),
      }
    }
  }
  // two definitions given one name, one on each side
  for id in ids_of(incoming) {
    if !base_units.contains(id) && !our_units.contains(id) {
      match merged.get(id) {
        Some(right) => match right.names.get(id) {
          Some(name) => {
            for other_id in ids_of(ours) {
              if !base_units.contains(other_id) && other_id != id {
                match merged.get(other_id) {
                  Some(left) => if left.names.get(other_id) == Some(name) && !is_conflict(left.definition) {
                    mut conflicts.push(name)
                    mut merged.insert(key: other_id, value: conflict_unit(ours: left, theirs: right))
                    mut merged.remove(id)
                  },
                  None => (),
                }
              }
            }
          },
          None => (),
        },
        None => (),
      }
    }
  }
  mut order: List[Id] = []
  for id in ids_of(spine) {
    if merged.contains(id) {
      mut order.push(id)
    }
  }
  mut before: Option[Id] = None
  for id in ids_of(other) {
    if merged.contains(id) && !order.contains(id) {
      mut at := order.len()
      match before {
        Some(previous) => {
          mut index := 0
          for placed in order {
            if placed == previous {
              at = index + 1
            }
            index += 1
          }
        },
        None => {
          at = 0
        },
      }
      mut order.insert(index: at, item: id)
    }
    if merged.contains(id) {
      before = Some(id)
    }
  }
  mut module := Module {
    doc: three_way(was: base.module.doc, mine: ours.module.doc, yours: incoming.module.doc),
    imports: merged_imports(
      was: base.module.imports,
      mine: ours.module.imports,
      yours: incoming.module.imports,
    ),
    definitions: [],
    names: Dict {},
    local_names: Dict {},
    docs: Dict {},
    comments: Dict {},
  }
  mut checks: List[Check] = []
  // the names that follow from what they name (structural fields): both sides'
  for side in [incoming.module, ours.module] {
    for (id, name) in side.names.items() {
      if is_derived(id) {
        mut module.names.insert(key: id, value: name)
      }
    }
  }
  for id in order {
    match merged.get(id) {
      Some(unit) => {
        mut module.definitions.push(unit.definition)
        mut checks.push(unit.check)
        for (named, name) in unit.names.items() {
          mut module.names.insert(key: named, value: name)
        }
        for (node, name) in unit.local_names.items() {
          mut module.local_names.insert(key: node_key(definition: id, node), value: name)
        }
        for (node, lines) in unit.docs.items() {
          mut module.docs.insert(key: node_key(definition: id, node), value: lines)
        }
        for (node, lines) in unit.comments.items() {
          mut module.comments.insert(key: node_key(definition: id, node), value: lines)
        }
      },
      None => (),
    }
  }
  Merge {
    stored: StoredModule {
      path: ours.path,
      module,
      references: merged_references(path: ours.path, module, checks, ours, theirs: incoming),
      checks,
    },
    conflicts,
    notes,
  }
}

fn node_key(definition: Id, node: Int) -> NodeKey {
  if node >= 0 && node < 4294967296 {
    NodeKey { definition, node }
  } else {
    NodeKey { definition, node: 0 }
  }
}

fn is_conflict(_definition: Definition) -> Bool {
  match _definition.form {
    Conflict { .. } => true,
    _ => false,
  }
}

/// Whether `right` holds the ids of `left` that it still has in `left`'s
/// order, its new ones aside.
fn same_order(left, right: List[Id], units: Dict[Id, Unit]) -> Bool {
  mut kept_left: List[Id] = []
  for id in left {
    if units.contains(id) {
      mut kept_left.push(id)
    }
  }
  mut kept_right: List[Id] = []
  for id in right {
    if left.contains(id) {
      mut kept_right.push(id)
    }
  }
  kept_left == kept_right
}

/// The value of the side that changed it; ours when both did.
fn three_way[T: Eq](was, mine, yours: T) -> T {
  if mine == was {
    yours
  } else {
    mine
  }
}

/// The module an import names, and whether it names it whole.
fn import_place(_import: Import) -> (ModulePath, Bool) {
  match _import {
    WholeModule { module, .. } => (module, true),
    Names { module, .. } => (module, false),
  }
}

fn import_at(imports: List[Import], place: (ModulePath, Bool)) -> Option[Import] {
  for found in imports {
    if import_place(found) == place {
      return Some(found)
    }
  }
  None
}

/// The imports of the merge: an import one side changed, added or removed
/// is as that side has it; the names two sides added to one import are all
/// kept.
fn merged_imports(was, mine, yours: List[Import]) -> List[Import] {
  mut merged: List[Import] = []
  for found in mine {
    place := import_place(found)
    before := import_at(imports: was, place)
    theirs := import_at(imports: yours, place)
    match theirs {
      None => if before != Some(found) {
        mut merged.push(found)
      },
      Some(other) => if Some(found) == before {
        mut merged.push(other)
      } else if Some(other) == before || other == found {
        mut merged.push(found)
      } else {
        mut merged.push(both_names(was: before, mine: found, yours: other))
      },
    }
  }
  for found in yours {
    place := import_place(found)
    if import_at(imports: mine, place) == None {
      if import_at(imports: was, place) != Some(found) {
        mut merged.push(found)
      }
    }
  }
  merged
}

/// One import changed on both sides: our names without those theirs
/// removed, then the names theirs added.
fn both_names(was: Option[Import], mine, yours: Import) -> Import {
  match (mine, yours) {
    (Names { module, names: ours }, Names { names: theirs, .. }) => {
      before: List[ImportedName] = match was {
        Some(found) => match found {
          Names { names, .. } => names,
          WholeModule { .. } => [],
        },
        None => [],
      }
      mut names: List[ImportedName] = []
      for name in ours {
        if theirs.contains(name) || !before.contains(name) {
          mut names.push(name)
        }
      }
      for name in theirs {
        if !ours.contains(name) && !before.contains(name) {
          mut names.push(name)
        }
      }
      Names { module, names }
    },
    _ => mine,
  }
}

/// The names of the other modules' keys the merged module uses, each as
/// the side that used it named it.
fn merged_references(
  path: ModulePath,
  module: Module,
  checks: List[Check],
  ours, theirs: StoredModule,
) -> List[ReferenceName] {
  mut known: Dict[Key, String] = Dict {}
  for side in [theirs.references, ours.references] {
    for reference in side {
      mut known.insert(key: reference.key, value: reference.name)
    }
  }
  used := references(own: path, module, checks, declared: module_ids(module).positions) except {
    return ours.references
  }
  mut names: List[ReferenceName] = []
  for key in used.keys {
    mut names.push(ReferenceName { key, name: known.get(key) or f"id_{key.id}" })
  }
  names
}

/// `theirs`, with a new id for each definition it added under an id ours
/// added for a definition of another name (SPEC.md 4.9): the id follows
/// from the old one and the definition's code hash, and theirs' references
/// to it are rewritten.
fn redrawn(base, ours, theirs: StoredModule, mut notes: List[String]) -> StoredModule {
  mut taken: Dict[Int, Bool] = Dict {}
  for side in [base, ours, theirs] {
    for id in module_ids(side.module).ids {
      mut taken.insert(key: id, value: true)
    }
  }
  mut changes: Dict[Int, Int] = Dict {}
  for definition in theirs.module.definitions {
    id := definition.id
    if !ids_of(base).contains(id) && ids_of(ours).contains(id) {
      mine := ours.module.names.get(id)
      yours := theirs.module.names.get(id)
      if mine != yours {
        again := drawn_again(id, hash: code_hash(own: theirs.path, definition), mut taken)
        mut changes.insert(key: id, value: again)
        mut notes.push(
          f"`{yours or "a definition"}` and `{mine or "a definition"}` drew the id {id}: theirs is now {again}",
        )
      }
    }
  }
  if changes.len() == 0 {
    return theirs
  }
  mut maps: Dict[ModulePath, Dict[Int, Int]] = Dict {}
  mut maps.insert(key: theirs.path, value: changes)
  mut checks: List[Check] = []
  for check in theirs.checks {
    mut dependencies: List[Dependency] = []
    for dependency in check.dependencies {
      moved := if dependency.key.module == theirs.path {
        changes.get(dependency.key.id) or dependency.key.id
      } else {
        dependency.key.id
      }
      mut dependencies.push(
        Dependency {
          key: Key { module: dependency.key.module, id: as_id(moved) },
          on_body: dependency.on_body,
        },
      )
    }
    mut checks.push(Check { dependencies, stamp: check.stamp })
  }
  StoredModule {
    path: theirs.path,
    module: renumbered(path: theirs.path, module: theirs.module, maps),
    references: theirs.references,
    checks,
  }
}

fn as_id(_number: Int) -> Id {
  if _number > 0 && _number < 4294967296 {
    _number
  } else {
    1
  }
}

/// A new id for a definition: four bytes of the SHA-256 of its old id and
/// its code hash, below 2^31 as drawn ids are; the next four while that is
/// 0 or taken.
fn drawn_again(id: Id, hash: List[Int], mut taken: Dict[Int, Bool]) -> Id {
  mut message: List[Int] = [id / 16777216 % 256, id / 65536 % 256, id / 256 % 256, id % 256]
  for byte in hash {
    mut message.push(byte)
  }
  mut round := 0
  while round < 64 {
    digest := sha256_of(message)
    mut at := 0
    while at + 4 <= digest.len() {
      candidate := ((digest.get(at) or 0) % 128) * 16777216
        + (digest.get(at + 1) or 0) * 65536
        + (digest.get(at + 2) or 0) * 256
        + (digest.get(at + 3) or 0)
      if candidate > 0 && !taken.contains(candidate) {
        mut taken.insert(key: candidate, value: true)
        return as_id(candidate)
      }
      at += 4
    }
    mut message.push(round)
    round += 1
  }
  id
}

/// How the node indices of a definition change when it moves into or out of
/// a conflict: an index below `interface` (the definition's interface, its
/// own node last) moves by `low`, a body's by `high`.
type Shift = { interface: Int, low: Int, high: Int }

fn moved(shift: Shift, index: Int) -> Int {
  if index < shift.interface {
    index + shift.low
  } else {
    index + shift.high
  }
}

/// The unit of a conflict between two units: a `Conflict` definition under
/// ours' id holding both whole definitions, its nodes numbered as one
/// definition's (ours' interface, theirs', the conflict, ours' bodies,
/// theirs'), and the tables' entries moved with them. An id both declare
/// has ours' name.
fn conflict_unit(ours, theirs: Unit) -> Unit {
  our_interface := own_index(ours.definition) + 1
  their_interface := own_index(theirs.definition) + 1
  our_bodies := node_count(ours.definition) - our_interface
  ours_in := Shift { interface: our_interface, low: 0, high: their_interface + 1 }
  theirs_in := Shift {
    interface: their_interface,
    low: our_interface,
    high: our_interface + 1 + our_bodies,
  }
  mut names: Dict[Id, String] = Dict {}
  for (id, name) in theirs.names.items() {
    mut names.insert(key: id, value: name)
  }
  for (id, name) in ours.names.items() {
    mut names.insert(key: id, value: name)
  }
  mut local_names: Dict[Int, String] = Dict {}
  mut docs: Dict[Int, List[String]] = Dict {}
  mut comments: Dict[Int, List[String]] = Dict {}
  for (node, name) in ours.local_names.items() {
    mut local_names.insert(key: moved(shift: ours_in, index: node), value: name)
  }
  for (node, name) in theirs.local_names.items() {
    mut local_names.insert(key: moved(shift: theirs_in, index: node), value: name)
  }
  for (node, lines) in ours.docs.items() {
    mut docs.insert(key: moved(shift: ours_in, index: node), value: lines)
  }
  for (node, lines) in theirs.docs.items() {
    mut docs.insert(key: moved(shift: theirs_in, index: node), value: lines)
  }
  for (node, lines) in ours.comments.items() {
    mut comments.insert(key: moved(shift: ours_in, index: node), value: lines)
  }
  for (node, lines) in theirs.comments.items() {
    mut comments.insert(key: moved(shift: theirs_in, index: node), value: lines)
  }
  Unit {
    definition: Definition {
      id: ours.definition.id,
      public: ours.definition.public,
      form: Conflict {
        ours: shifted(definition: ours.definition, shift: ours_in),
        theirs: shifted(definition: theirs.definition, shift: theirs_in),
      },
    },
    check: no_check(),
    names,
    local_names,
    docs,
    comments,
  }
}

/// A module with each conflict replaced by its ours side, numbered as a
/// definition of its own again: the module an `edit` that gives the
/// conflict's definition starts from.
pub fn taking_ours(_module: Module) -> Module {
  mut module := Module {
    doc: _module.doc,
    imports: _module.imports,
    definitions: [],
    names: _module.names,
    local_names: Dict {},
    docs: Dict {},
    comments: Dict {},
  }
  mut shifts: Dict[Id, Shift] = Dict {}
  mut ends: Dict[Id, Int] = Dict {}
  for definition in _module.definitions {
    match definition.form {
      Conflict { ours, theirs } => {
        our_interface := own_index(ours) + 1
        their_interface := own_index(theirs) + 1
        out := Shift { interface: our_interface, low: 0, high: 0 - their_interface - 1 }
        taken := shifted(definition: ours, shift: out)
        mut module.definitions.push(taken)
        mut shifts.insert(key: definition.id, value: out)
        mut ends.insert(key: definition.id, value: node_count(taken))
      },
      _ => mut module.definitions.push(definition),
    }
  }
  for (key, name) in _module.local_names.items() {
    match kept_node(key, shifts, ends) {
      Some(node) => mut module.local_names.insert(key: node, value: name),
      None => (),
    }
  }
  for (key, lines) in _module.docs.items() {
    match kept_node(key, shifts, ends) {
      Some(node) => mut module.docs.insert(key: node, value: lines),
      None => (),
    }
  }
  for (key, lines) in _module.comments.items() {
    match kept_node(key, shifts, ends) {
      Some(node) => mut module.comments.insert(key: node, value: lines),
      None => (),
    }
  }
  module
}

/// Where a table's entry is once conflicts are replaced by their ours
/// side: as it was outside a conflict; inside one, ours' nodes moved back,
/// theirs' and the conflict's own gone.
fn kept_node(key: NodeKey, shifts: Dict[Id, Shift], ends: Dict[Id, Int]) -> Option[NodeKey] {
  match shifts.get(key.definition) {
    None => Some(key),
    Some(shift) => {
      end := ends.get(key.definition) or 0
      their_interface := 0 - shift.high - 1
      if key.node < shift.interface {
        Some(key)
      } else if key.node < shift.interface + their_interface + 1 {
        None
      } else if key.node + shift.high < end {
        Some(node_key(definition: key.definition, node: key.node + shift.high))
      } else {
        None
      }
    },
  }
}

/// A definition with each node index it holds (a local's binder, a bound
/// call's type parameter) moved, in its types too.
fn shifted(definition: Definition, shift: Shift) -> Definition {
  mut types: Dict[Expression, Expression] = Dict {}
  gather_types(mut types, node: DefinitionNode(definition), shift)
  match shifted_node(node: DefinitionNode(definition), shift, types) {
    DefinitionNode(changed) => changed,
    _ => definition,
  }
}

/// Enters each type of the nodes at and below a node, moved, in `types`: a
/// type is moved once, after the types its own nodes have.
fn gather_types(mut types: Dict[Expression, Expression], node: Node, shift: Shift) {
  for child in children(node) {
    gather_types(mut types, node: child, shift)
  }
  match stored_type(node) {
    Some(found) => if !types.contains(found) {
      gather_types(mut types, node: ExpressionNode(found), shift)
      match shifted_node(node: ExpressionNode(found), shift, types) {
        ExpressionNode(changed) => mut types.insert(key: found, value: changed),
        _ => (),
      }
    },
    None => (),
  }
}

fn shifted_type(stored: Option[Expression], types: Dict[Expression, Expression]) -> Option[Expression] {
  match stored {
    Some(found) => Some(types.get(found) or found),
    None => None,
  }
}

fn shifted_index(shift: Shift, index: Int) -> NodeIndex {
  changed := moved(shift, index)
  if changed >= 0 && changed < 4294967296 {
    changed
  } else {
    0
  }
}

fn shifted_node(node: Node, shift: Shift, types: Dict[Expression, Expression]) -> Node {
  below := map_children(node, change: child -> shifted_node(node: child, shift, types))
  match below {
    ExpressionNode(expression) => {
      form := match expression.form {
        Local { binder } => Local { binder: shifted_index(shift, index: binder) },
        Call { target, arguments } => match target {
          Bound { type_parameter, method } => Call {
            target: Bound {
              type_parameter: shifted_index(shift, index: type_parameter),
              method,
            },
            arguments,
          },
          _ => expression.form,
        },
        _ => expression.form,
      }
      ExpressionNode(Expression { type_: shifted_type(stored: expression.type_, types), form })
    },
    PatternNode(pattern) => PatternNode(
      Pattern { type_: shifted_type(stored: pattern.type_, types), form: pattern.form },
    ),
    _ => below,
  }
}
