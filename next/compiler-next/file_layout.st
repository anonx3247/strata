//! What the encoder, the decoder and the hashes of SPEC.md section 4 all
//! compute from a module: the id table, the keys of other modules, the type
//! lists, each definition's texts, and the orders the file sorts by.

use tree.{
  Module,
  ModulePath,
  WholeModule,
  Names,
  ImportedDefinition,
  ImportedModule,
  Key,
  Definition,
  Impl,
  Conflict,
  Expression,
}
use bytes.Byte
use walk.{Node, DefinitionNode, ExpressionNode}
use nodes.{
  interface_children,
  bodies,
  stored_type,
  declared_ids,
  own_keys,
  is_local_type,
  definition_node_count,
}

/// A module as its file holds it: the tree, the path the file is at, the
/// names of the other modules' keys it uses (sorted by key), and one check
/// per definition.
pub type StoredModule = {
  pub path: ModulePath,
  pub module: Module,
  pub references: List[ReferenceName],
  pub checks: List[Check],
}

/// The name another module gave one of its ids when the file was written.
pub type ReferenceName = { pub key: Key, pub name: String }

/// What a definition's last check relied on: its dependencies, sorted by
/// key, each key once, and the hash of their hashes then.
pub type Check = { pub dependencies: List[Dependency], pub stamp: Hash }

/// A definition a check relied on: on its interface, whose hash is then in
/// the stamp, or `on_body`, on its body too, and its code hash is.
pub type Dependency = { pub key: Key, pub on_body: Bool }

/// The keys of dependencies, in their order.
pub fn dependency_keys(_dependencies: List[Dependency]) -> List[Key] {
  mut keys: List[Key] = []
  for dependency in _dependencies {
    mut keys.push(dependency.key)
  }
  keys
}

/// A module's id table: the ids its definitions' nodes declare, as
/// `id_table` gives them, then the ids its `names` names and no node
/// declares (the ids of structural fields and of function types'
/// parameters, which follow from their names), in increasing order, each
/// its own owner.
pub fn module_ids(_module: Module) -> IdTable {
  mut table := id_table(_module.definitions)
  mut others: List[Int] = []
  for (id, _) in _module.names.items() {
    if !table.positions.contains(id) {
      mut at := others.len()
      while at > 0 && (others.get(at - 1) or 0) > id {
        at -= 1
      }
      mut others.insert(index: at, item: id)
    }
  }
  for id in others {
    mut table.positions.insert(key: id, value: table.ids.len())
    mut table.owners.push(table.ids.len())
    mut table.ids.push(id)
  }
  table
}

/// The first 16 bytes of a SHA-256 digest.
pub type Hash = List[Byte] where it.len() == 16

/// The two hashes an entry stores.
pub type EntryHashes = { pub interface_hash: Hash, pub code_hash: Hash }

/// Why a module can't be written.
pub type EncodeError = { pub message: String }

/// The id table's `declared` part (section 4.3): every id of the module
/// once, with the index of the definition that first declares it. The ids
/// are held as plain numbers: the lab checks a list of refined numbers
/// whole at every call.
pub type IdTable = {
  pub ids: List[Int],
  pub owners: List[Int],
  pub positions: Dict[Int, Int],
  pub seen_types: Dict[Expression, Bool],
}

/// The keys of other modules a file refers to, sorted by key, and the
/// modules it names, sorted by path (the `refs` and `modules` of section
/// 4.3).
pub type References = { pub modules: List[ModulePath], pub keys: List[Key] }

/// What collecting keys keeps: those of other modules, and whether a key of
/// this module names an id nothing declares.
type KeyCollector = {
  own: ModulePath,
  type_: Dict[Int, Int],
  found: Dict[Key, Bool],
  keys: List[Key],
  seen_types: Dict[Expression, Bool],
  dangling: Bool,
}

/// The type lists of a file (section 4.4): the types the interfaces use,
/// the further types the bodies use, each definition's own, and the index
/// of each shared type.
pub type TypeLists = {
  pub interfaces: List[Expression],
  pub bodies: List[Expression],
  pub locals: List[LocalTypes],
  pub shared: Dict[Expression, Int],
}

/// The types one definition alone stores: those that refer to its nodes.
pub type LocalTypes = {
  pub interface: List[Expression],
  pub bodies: List[Expression],
}

/// What collecting types keeps while it walks the nodes in written order.
type TypeCollector = {
  shared: List[Expression],
  shared_index: Dict[Expression, Int],
  local: List[Expression],
  local_index: Dict[Expression, Int],
}

/// A definition's texts (section 4.5), each list sorted by node index.
pub type DefinitionTexts = {
  pub local_names: List[NodeName],
  pub docs: List[NodeLines],
  pub comments: List[NodeLines],
}

/// The name of a node that binds without an id.
pub type NodeName = { pub node: Int, pub name: String }

/// The doc or comment lines of a node.
pub type NodeLines = { pub node: Int, pub lines: List[String] }

/// Whether keys are sorted by `key_order`, each once.
pub fn keys_increase(_keys: List[Key]) -> Bool {
  mut index := 1
  while index < _keys.len()
    invariant index >= 1 {
    if key_order(left: _keys[index - 1], right: _keys[index]) >= 0 {
      return false
    }
    index += 1
  }
  true
}

/// The order of keys: by module path, then by id.
pub fn key_order(left, right: Key) -> Int {
  by_path := path_order(left: left.module, right: right.module)
  if by_path != 0 {
    by_path
  } else if left.id < right.id {
    -1
  } else if left.id > right.id {
    1
  } else {
    0
  }
}

/// The order of module paths: by package, then by path, part by part, a
/// path before the longer ones it starts.
pub fn path_order(left, right: ModulePath) -> Int {
  by_package := text_order(left: left.package, right: right.package)
  if by_package != 0 {
    return by_package
  }
  mut index := 0
  while index < left.path.len() && index < right.path.len()
    invariant index >= 0 {
    by_part := text_order(left: left.path[index], right: right.path[index])
    if by_part != 0 {
      return by_part
    }
    index += 1
  }
  if left.path.len() < right.path.len() {
    -1
  } else if left.path.len() > right.path.len() {
    1
  } else {
    0
  }
}

/// -1, 0 or 1 as `left` sorts before, with or after `right`, comparing bytes.
pub fn text_order(left, right: String) -> Int {
  mut index := 0
  while index < left.byte_len() && index < right.byte_len()
    invariant index >= 0 {
    if Int(left.byte_at(index)) < Int(right.byte_at(index)) {
      return -1
    }
    if Int(left.byte_at(index)) > Int(right.byte_at(index)) {
      return 1
    }
    index += 1
  }
  if left.byte_len() < right.byte_len() {
    -1
  } else if left.byte_len() > right.byte_len() {
    1
  } else {
    0
  }
}

/// The ids of a module in the order of `declared`. For each definition: its
/// own id, then the ids its nodes declare, in node order, the interface's
/// then the bodies'. A node's type comes after the node's children and
/// before the node's own ids. An id met again keeps its first place.
pub fn id_table(_definitions: List[Definition]) -> IdTable {
  mut table := IdTable {
    ids: [],
    owners: [],
    positions: Dict {},
    seen_types: Dict {},
  }
  for definition in _definitions {
    owner: Int = table.positions.get(definition.id) or table.ids.len()
    add_id(mut table, id: definition.id, owner)
    add_ids(mut table, node: DefinitionNode(definition), owner)
    for body in bodies(definition) {
      add_ids(mut table, node: ExpressionNode(body), owner)
    }
  }
  table
}

/// Adds an id at its first declaration.
fn add_id(mut table: IdTable, id, owner: Int) {
  if !table.positions.contains(id) {
    value := table.ids.len()
    mut table.positions.insert(key: id, value)
    mut table.ids.push(id)
    mut table.owners.push(owner)
  }
}

/// Adds the ids declared at and below a node, and in their types.
fn add_ids(mut table: IdTable, node: Node, owner: Int) {
  for child in interface_children(node) {
    add_ids(mut table, node: child, owner)
  }
  match stored_type(node) {
    Some(stored) => if !table.seen_types.contains(stored) {
      mut table.seen_types.insert(key: stored, value: true)
      add_ids(mut table, node: ExpressionNode(stored), owner)
    },
    None => (),
  }
  for id in declared_ids(node) {
    add_id(mut table, id, owner)
  }
}

/// The ids of the module's impls, which have no name.
pub fn impl_ids(_definitions: List[Definition]) -> Dict[Int, Bool] {
  mut found: Dict[Int, Bool] = Dict {}
  for definition in _definitions {
    add_impl_ids(mut found, definition)
  }
  found
}

/// Adds the id of a definition that is an impl, and of those in a conflict.
fn add_impl_ids(mut found: Dict[Int, Bool], definition: Definition) {
  match definition.form {
    Impl { .. } => mut found.insert(key: definition.id, value: true),
    Conflict { ours, theirs } => {
      add_impl_ids(mut found, definition: ours)
      add_impl_ids(mut found, definition: theirs)
    },
    _ => (),
  }
}

/// The references of a module at `own`: every key of another module its
/// imports, nodes, types and checks use. An error when a key of this module
/// names an id outside `declared`, or an import names this module.
pub fn references(
  own: ModulePath,
  module: Module,
  checks: List[Check],
  declared: Dict[Int, Int],
) -> Result[References, EncodeError] {
  mut collector := KeyCollector {
    own,
    type_: declared,
    found: Dict {},
    keys: [],
    seen_types: Dict {},
    dangling: false,
  }
  mut paths: List[ModulePath] = []
  for imported in module.imports {
    match imported {
      WholeModule { module: path, .. } => mut paths.push(path),
      Names { module: path, names } => {
        mut paths.push(path)
        for name in names {
          match name {
            ImportedDefinition { key, .. } => add_key(mut collector, key),
            ImportedModule { .. } => (),
          }
        }
      },
    }
  }
  for definition in module.definitions {
    add_keys(mut collector, node: DefinitionNode(definition))
    for body in bodies(definition) {
      add_keys(mut collector, node: ExpressionNode(body))
    }
  }
  for check in checks {
    for dependency in check.dependencies {
      add_key(mut collector, key: dependency.key)
    }
  }
  if collector.dangling {
    return EncodeError {
      message: "a key of this module names an id nothing in it declares",
    }
  }
  for key in collector.keys {
    mut paths.push(key.module)
  }
  modules := sorted_paths(paths)
  for path in modules {
    if path == own {
      return EncodeError { message: "the module imports itself" }
    }
  }
  References { modules, keys: sorted_keys(collector.keys) }
}

/// Adds a key the file uses.
fn add_key(mut collector: KeyCollector, key: Key) {
  if key.module == collector.own {
    if !collector.type_.contains(key.id) {
      mut collector.dangling = true
    }
  } else if !collector.found.contains(key) {
    mut collector.found.insert(key, value: true)
    mut collector.keys.push(key)
  }
}

/// Adds the keys used at and below a node, and in their types.
fn add_keys(mut collector: KeyCollector, node: Node) {
  for child in interface_children(node) {
    add_keys(mut collector, node: child)
  }
  match stored_type(node) {
    Some(stored) => if !collector.seen_types.contains(stored) {
      mut collector.seen_types.insert(key: stored, value: true)
      add_keys(mut collector, node: ExpressionNode(stored))
    },
    None => (),
  }
  for key in own_keys(node) {
    add_key(mut collector, key)
  }
}

/// Module paths sorted by `path_order`, each once.
fn sorted_paths(_paths: List[ModulePath]) -> List[ModulePath] {
  mut sorted: List[ModulePath] = []
  for path in _paths {
    mut at := sorted.len()
    mut found := false
    mut index := 0
    while index < sorted.len()
      invariant index >= 0 {
      order := path_order(left: path, right: sorted[index])
      if order == 0 {
        found = true
        break
      }
      if order < 0 {
        at = index
        break
      }
      index += 1
    }
    if !found && at >= 0 && at <= sorted.len() {
      mut sorted.insert(index: at, item: path)
    }
  }
  sorted
}

/// Keys sorted by `key_order`.
pub fn sorted_keys(_keys: List[Key]) -> List[Key]
  decreases _keys.len() {
  if _keys.len() < 2 {
    return _keys
  }
  middle := _keys.len() / 2
  left := sorted_keys(_keys[0..middle])
  right := sorted_keys(_keys[middle.._keys.len()])
  mut merged: List[Key] = []
  mut from_left := 0
  mut from_right := 0
  while from_left < left.len() || from_right < right.len()
    invariant from_left >= 0 && from_right >= 0
    decreases left.len() - from_left + right.len() - from_right {
    if from_right >= right.len()
      || from_left < left.len()
        && key_order(left: left[from_left], right: right[from_right]) <= 0 {
      if from_left < left.len() {
        mut merged.push(left[from_left])
      }
      from_left += 1
    } else {
      mut merged.push(right[from_right])
      from_right += 1
    }
  }
  merged
}

/// The type lists of a module's definitions.
pub fn type_lists(_definitions: List[Definition]) -> TypeLists {
  mut collector := TypeCollector {
    shared: [],
    shared_index: Dict {},
    local: [],
    local_index: Dict {},
  }
  mut of_interfaces: List[List[Expression]] = []
  for definition in _definitions {
    mut collector.local = []
    mut collector.local_index = Dict {}
    collect_types(mut collector, node: DefinitionNode(definition))
    mut of_interfaces.push(collector.local)
  }
  interfaces := collector.shared
  mut locals: List[LocalTypes] = []
  mut index := 0
  for definition in _definitions {
    interface := if index < of_interfaces.len() {
      of_interfaces[index]
    } else {
      []
    }
    mut collector.local = interface
    mut collector.local_index = positions_of(interface)
    for body in bodies(definition) {
      collect_types(mut collector, node: ExpressionNode(body))
    }
    mut locals.push(
      LocalTypes {
        interface,
        bodies: collector.local[interface.len()..collector.local.len()],
      },
    )
    index += 1
  }
  TypeLists {
    interfaces,
    bodies: collector.shared[interfaces.len()..collector.shared.len()],
    locals,
    shared: collector.shared_index,
  }
}

/// Enters the types the nodes at and below `node` need, in postorder.
fn collect_types(mut collector: TypeCollector, node: Node) {
  for child in interface_children(node) {
    collect_types(mut collector, node: child)
  }
  match stored_type(node) {
    Some(stored) => need_type(mut collector, stored),
    None => (),
  }
}

/// Enters a type at its first need, after the types its own nodes need.
fn need_type(mut collector: TypeCollector, stored: Expression) {
  if collector.shared_index.contains(stored)
    || collector.local_index.contains(stored) {
    return
  }
  collect_types(mut collector, node: ExpressionNode(stored))
  if is_local_type(stored) {
    value := collector.local.len()
    mut collector.local_index.insert(key: stored, value)
    mut collector.local.push(stored)
  } else {
    value_2 := collector.shared.len()
    mut collector.shared_index.insert(key: stored, value: value_2)
    mut collector.shared.push(stored)
  }
}

/// Each type's position in a list.
pub fn positions_of(_types: List[Expression]) -> Dict[Expression, Int] {
  mut positions: Dict[Expression, Int] = Dict {}
  mut index := 0
  for stored in _types {
    mut positions.insert(key: stored, value: index)
    index += 1
  }
  positions
}

/// Each definition's texts, from the module's tables. An error when a table
/// names a node no definition has, or two definitions have one id.
pub fn module_texts(
  _module: Module,
) -> Result[List[DefinitionTexts], EncodeError] {
  mut places: Dict[Int, Int] = Dict {}
  mut counts: List[Int] = []
  mut texts: List[DefinitionTexts] = []
  for definition in _module.definitions {
    if places.contains(definition.id) {
      return EncodeError { message: "two definitions have one id" }
    }
    mut places.insert(key: definition.id, value: texts.len())
    mut counts.push(definition_node_count(definition))
    mut texts.push(DefinitionTexts { local_names: [], docs: [], comments: [] })
  }
  unknown := EncodeError {
    message: "a name, doc or comment is of a node no definition has",
  }
  for (key, name) in _module.local_names.items() {
    place := places.get(key.definition) or -1
    if place < 0
      || place >= texts.len()
      || place >= counts.len()
      || key.node >= counts[place] {
      return unknown
    }
    mut texts[place] = DefinitionTexts {
      ...texts[place],
      local_names: with_name(
        names: texts[place].local_names,
        added: NodeName { node: key.node, name },
      ),
    }
    ()
  }
  for (key, lines) in _module.docs.items() {
    place := places.get(key.definition) or -1
    if place < 0
      || place >= texts.len()
      || place >= counts.len()
      || key.node >= counts[place] {
      return unknown
    }
    mut texts[place] = DefinitionTexts {
      ...texts[place],
      docs: with_lines(
        all: texts[place].docs,
        added: NodeLines { node: key.node, lines },
      ),
    }
    ()
  }
  for (key, lines) in _module.comments.items() {
    place := places.get(key.definition) or -1
    if place < 0
      || place >= texts.len()
      || place >= counts.len()
      || key.node >= counts[place] {
      return unknown
    }
    mut texts[place] = DefinitionTexts {
      ...texts[place],
      comments: with_lines(
        all: texts[place].comments,
        added: NodeLines { node: key.node, lines },
      ),
    }
    ()
  }
  texts
}

/// A sorted list of names with one more, at its place by node index.
fn with_name(names: List[NodeName], added: NodeName) -> List[NodeName] {
  mut at := names.len()
  while at > 0 && names[at - 1].node > added.node {
    at -= 1
  }
  names[0..at] + [added] + names[at..names.len()]
}

/// A sorted list of lines with one more, at its place by node index.
fn with_lines(all: List[NodeLines], added: NodeLines) -> List[NodeLines] {
  mut at := all.len()
  while at > 0 && all[at - 1].node > added.node {
    at -= 1
  }
  all[0..at] + [added] + all[at..all.len()]
}
