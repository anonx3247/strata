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

use bytes.{Byte}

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
  for (id, _) in items(_module.names) {
    if !table.positions.contains(id) {
      mut at := len(others)
      while at > 0 && (get(others, at - 1) or 0) > id {
        at -= 1
      }
      mut others.insert(at, id)
    }
  }
  for id in others {
    mut table.positions.insert(id, len(table.ids))
    mut table.owners.push(len(table.ids))
    mut table.ids.push(id)
  }
  table
}

/// The first 16 bytes of a SHA-256 digest.
pub type Hash = List[Byte]
  where len(it) == 16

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
  _type: Dict[Int, Int],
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
pub type LocalTypes = { pub interface: List[Expression], pub bodies: List[Expression] }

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
  while index < len(_keys)
    invariant index >= 1 {
    if key_order(_keys[index - 1], _keys[index]) >= 0 {
      return false
    }
    index += 1
  }
  true
}

/// The order of keys: by module path, then by id.
pub fn key_order(_left: Key, _right: Key) -> Int {
  by_path := path_order(_left.module, _right.module)
  if by_path != 0 {
    by_path
  } else if _left.id < _right.id {
    -1
  } else if _left.id > _right.id {
    1
  } else {
    0
  }
}

/// The order of module paths: by package, then by path, part by part, a
/// path before the longer ones it starts.
pub fn path_order(_left: ModulePath, _right: ModulePath) -> Int {
  by_package := text_order(_left.package, _right.package)
  if by_package != 0 {
    return by_package
  }
  mut index := 0
  while index < len(_left.path) && index < len(_right.path)
    invariant index >= 0 {
    by_part := text_order(_left.path[index], _right.path[index])
    if by_part != 0 {
      return by_part
    }
    index += 1
  }
  if len(_left.path) < len(_right.path) {
    -1
  } else if len(_left.path) > len(_right.path) {
    1
  } else {
    0
  }
}

/// -1, 0 or 1 as `left` sorts before, with or after `right`, comparing bytes.
pub fn text_order(_left: String, _right: String) -> Int {
  mut index := 0
  while index < byte_len(_left) && index < byte_len(_right)
    invariant index >= 0 {
    if Int(byte_at(_left, index)) < Int(byte_at(_right, index)) {
      return -1
    }
    if Int(byte_at(_left, index)) > Int(byte_at(_right, index)) {
      return 1
    }
    index += 1
  }
  if byte_len(_left) < byte_len(_right) {
    -1
  } else if byte_len(_left) > byte_len(_right) {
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
    owner := table.positions.get(definition.id) or len(table.ids)
    add_id(mut table, definition.id, owner)
    add_ids(mut table, DefinitionNode(definition), owner)
    for body in bodies(definition) {
      add_ids(mut table, ExpressionNode(body), owner)
    }
  }
  table
}

/// Adds an id at its first declaration.
fn add_id(mut _table: IdTable, _id: Int, _owner: Int) {
  if !_table.positions.contains(_id) {
    value := len(_table.ids)
    mut _table.positions.insert(_id, value)
    mut _table.ids.push(_id)
    mut _table.owners.push(_owner)
  }
}

/// Adds the ids declared at and below a node, and in their types.
fn add_ids(mut _table: IdTable, _node: Node, _owner: Int) {
  for child in interface_children(_node) {
    add_ids(mut _table, child, _owner)
  }
  match stored_type(_node) {
    Some(stored) => if !_table.seen_types.contains(stored) {
      mut _table.seen_types.insert(stored, true)
      add_ids(mut _table, ExpressionNode(stored), _owner)
    },
    None => (),
  }
  for id in declared_ids(_node) {
    add_id(mut _table, id, _owner)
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
fn add_impl_ids(mut _found: Dict[Int, Bool], _definition: Definition) {
  match _definition.form {
    Impl { .. } => mut _found.insert(_definition.id, true),
    Conflict { ours, theirs } => {
      add_impl_ids(mut _found, ours)
      add_impl_ids(mut _found, theirs)
    },
    _ => (),
  }
}

/// The references of a module at `own`: every key of another module its
/// imports, nodes, types and checks use. An error when a key of this module
/// names an id outside `declared`, or an import names this module.
pub fn references(
  _own: ModulePath,
  _module: Module,
  _checks: List[Check],
  _declared: Dict[Int, Int],
) -> Result[References, EncodeError] {
  mut collector := KeyCollector {
    own: _own,
    _type: _declared,
    found: Dict {},
    keys: [],
    seen_types: Dict {},
    dangling: false,
  }
  mut paths: List[ModulePath] = []
  for imported in _module.imports {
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
  for definition in _module.definitions {
    add_keys(mut collector, DefinitionNode(definition))
    for body in bodies(definition) {
      add_keys(mut collector, ExpressionNode(body))
    }
  }
  for check in _checks {
    for dependency in check.dependencies {
      add_key(mut collector, dependency.key)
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
    if path == _own {
      return EncodeError { message: "the module imports itself" }
    }
  }
  References { modules, keys: sorted_keys(collector.keys) }
}

/// Adds a key the file uses.
fn add_key(mut _collector: KeyCollector, _key: Key) {
  if _key.module == _collector.own {
    if !_collector._type.contains(_key.id) {
      mut _collector.dangling = true
    }
  } else if !_collector.found.contains(_key) {
    mut _collector.found.insert(_key, true)
    mut _collector.keys.push(_key)
  }
}

/// Adds the keys used at and below a node, and in their types.
fn add_keys(mut _collector: KeyCollector, _node: Node) {
  for child in interface_children(_node) {
    add_keys(mut _collector, child)
  }
  match stored_type(_node) {
    Some(stored) => if !_collector.seen_types.contains(stored) {
      mut _collector.seen_types.insert(stored, true)
      add_keys(mut _collector, ExpressionNode(stored))
    },
    None => (),
  }
  for key in own_keys(_node) {
    add_key(mut _collector, key)
  }
}

/// Module paths sorted by `path_order`, each once.
fn sorted_paths(_paths: List[ModulePath]) -> List[ModulePath] {
  mut sorted: List[ModulePath] = []
  for path in _paths {
    mut at := len(sorted)
    mut found := false
    mut index := 0
    while index < len(sorted)
      invariant index >= 0 {
      order := path_order(path, sorted[index])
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
    if !found && at >= 0 && at <= len(sorted) {
      mut sorted.insert(at, path)
    }
  }
  sorted
}

/// Keys sorted by `key_order`.
pub fn sorted_keys(_keys: List[Key]) -> List[Key]
  decreases len(_keys) {
  if len(_keys) < 2 {
    return _keys
  }
  middle := len(_keys) / 2
  left := sorted_keys(_keys[0..middle])
  right := sorted_keys(_keys[middle..len(_keys)])
  mut merged: List[Key] = []
  mut from_left := 0
  mut from_right := 0
  while from_left < len(left) || from_right < len(right)
    invariant from_left >= 0 && from_right >= 0
    decreases len(left) - from_left + len(right) - from_right {
    if from_right >= len(right)
      || from_left < len(left)
        && key_order(left[from_left], right[from_right]) <= 0 {
      if from_left < len(left) {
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
    collect_types(mut collector, DefinitionNode(definition))
    mut of_interfaces.push(collector.local)
  }
  interfaces := collector.shared
  mut locals: List[LocalTypes] = []
  mut index := 0
  for definition in _definitions {
    interface := if index < len(of_interfaces) {
      of_interfaces[index]
    } else {
      []
    }
    mut collector.local = interface
    mut collector.local_index = positions_of(interface)
    for body in bodies(definition) {
      collect_types(mut collector, ExpressionNode(body))
    }
    mut locals.push(
      LocalTypes {
        interface,
        bodies: collector.local[len(interface)..len(collector.local)],
      },
    )
    index += 1
  }
  TypeLists {
    interfaces,
    bodies: collector.shared[len(interfaces)..len(collector.shared)],
    locals,
    shared: collector.shared_index,
  }
}

/// Enters the types the nodes at and below `node` need, in postorder.
fn collect_types(mut _collector: TypeCollector, _node: Node) {
  for child in interface_children(_node) {
    collect_types(mut _collector, child)
  }
  match stored_type(_node) {
    Some(stored) => need_type(mut _collector, stored),
    None => (),
  }
}

/// Enters a type at its first need, after the types its own nodes need.
fn need_type(mut _collector: TypeCollector, _stored: Expression) {
  if _collector.shared_index.contains(_stored)
    || _collector.local_index.contains(_stored) {
    return
  }
  collect_types(mut _collector, ExpressionNode(_stored))
  if is_local_type(_stored) {
    value := len(_collector.local)
    mut _collector.local_index.insert(_stored, value)
    mut _collector.local.push(_stored)
  } else {
    value_2 := len(_collector.shared)
    mut _collector.shared_index.insert(_stored, value_2)
    mut _collector.shared.push(_stored)
  }
}

/// Each type's position in a list.
pub fn positions_of(_types: List[Expression]) -> Dict[Expression, Int] {
  mut positions: Dict[Expression, Int] = Dict {}
  mut index := 0
  for stored in _types {
    mut positions.insert(stored, index)
    index += 1
  }
  positions
}

/// Each definition's texts, from the module's tables. An error when a table
/// names a node no definition has, or two definitions have one id.
pub fn module_texts(_module: Module) -> Result[List[DefinitionTexts], EncodeError] {
  mut places: Dict[Int, Int] = Dict {}
  mut counts: List[Int] = []
  mut texts: List[DefinitionTexts] = []
  for definition in _module.definitions {
    if places.contains(definition.id) {
      return EncodeError { message: "two definitions have one id" }
    }
    mut places.insert(definition.id, len(texts))
    mut counts.push(definition_node_count(definition))
    mut texts.push(
      DefinitionTexts { local_names: [], docs: [], comments: [] },
    )
  }
  unknown := EncodeError {
    message: "a name, doc or comment is of a node no definition has",
  }
  for (key, name) in items(_module.local_names) {
    place := places.get(key.definition) or -1
    if place < 0
      || place >= len(texts)
      || place >= len(counts)
      || key.node >= counts[place] {
      return unknown
    }
    mut texts[place] = DefinitionTexts { ...texts[place], local_names: with_name(
      texts[place].local_names,
      NodeName { node: key.node, name },
    ) }
  }
  for (key, lines) in items(_module.docs) {
    place := places.get(key.definition) or -1
    if place < 0
      || place >= len(texts)
      || place >= len(counts)
      || key.node >= counts[place] {
      return unknown
    }
    mut texts[place] = DefinitionTexts { ...texts[place], docs: with_lines(
      texts[place].docs,
      NodeLines { node: key.node, lines },
    ) }
  }
  for (key, lines) in items(_module.comments) {
    place := places.get(key.definition) or -1
    if place < 0
      || place >= len(texts)
      || place >= len(counts)
      || key.node >= counts[place] {
      return unknown
    }
    mut texts[place] = DefinitionTexts { ...texts[place], comments: with_lines(
      texts[place].comments,
      NodeLines { node: key.node, lines },
    ) }
  }
  texts
}

/// A sorted list of names with one more, at its place by node index.
fn with_name(_names: List[NodeName], _added: NodeName) -> List[NodeName] {
  mut at := len(_names)
  while at > 0 && _names[at - 1].node > _added.node {
    at -= 1
  }
  _names[0..at] + [_added] + _names[at..len(_names)]
}

/// A sorted list of lines with one more, at its place by node index.
fn with_lines(_all: List[NodeLines], _added: NodeLines) -> List[NodeLines] {
  mut at := len(_all)
  while at > 0 && _all[at - 1].node > _added.node {
    at -= 1
  }
  _all[0..at] + [_added] + _all[at..len(_all)]
}
