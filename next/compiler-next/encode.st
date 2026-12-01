//! Writes a module as the bytes of its file (SPEC.md sections 4.2 to 4.5).

use tree.{Module, ModulePath, WholeModule, Names, ImportedDefinition, ImportedModule, Key, Definition, Expression}

use bytes.{
  Byte,
  write_unsigned,
  write_fixed,
  write_text,
  write_bytes,
  write_id,
  write_all,
  as_bytes,
}

use walk.{DefinitionNode, ExpressionNode}

use nodes.{bodies}

use node_writer.{
  Writer,
  TextConstant,
  NumberConstant,
  put,
  put_bool,
  put_text,
  put_key,
  write_type_entry,
  write_nodes,
  definition_tag,
}

use file_layout.{
  StoredModule,
  EntryHashes,
  EncodeError,
  IdTable,
  References,
  TypeLists,
  DefinitionTexts,
  NodeLines,
  impl_ids,
  references,
  keys_increase,
  type_lists,
  positions_of,
  module_texts,
  module_ids,
  dependency_keys,
}

use hashes.{module_hashes, write_hash}

/// The sizes in bytes of a definition's three parts.
type Sizes = { interface: Int, body: Int, text: Int }

/// What the header is written from.
type Plan = {
  stored: StoredModule,
  table: IdTable,
  _law: References,
  module_positions: Dict[ModulePath, Int],
  hashes: List[EntryHashes],
}

/// The bytes of a module's file, with each definition's hashes computed.
/// An error for a module no file can hold: an id declared twice or not at
/// all, a table entry for nothing, dependencies or references out of order,
/// a number out of its range.
pub fn encode_module(_stored: StoredModule) -> Result[List[Byte], EncodeError] {
  buffer := encode_buffer(
    _stored,
    module_hashes(_stored.path, _stored.module.definitions),
  )!
  as_bytes(buffer)
}

/// The bytes of a module's file with the given hashes in its entries, one
/// pair per definition.
pub fn encode_buffer(
  _stored: StoredModule,
  _hashes: List[EntryHashes],
) -> Result[List[Int], EncodeError] {
  module := _stored.module
  definitions := module.definitions
  if len(_stored.checks) != len(definitions)
    || len(_hashes) != len(definitions) {
    return EncodeError {
      message: "the checks or hashes are not one per definition",
    }
  }
  texts := module_texts(module)!
  table := module_ids(module)
  _ := check_ids(module, table)!
  used := references(_stored.path, module, _stored.checks, table.positions)!
  if len(_stored.references) != len(used.keys) {
    return EncodeError {
      message: "the names of other modules' keys are not one per key the module uses",
    }
  }
  mut reference_positions: Dict[Key, Int] = Dict {}
  mut index := 0
  for key in used.keys {
    if index >= len(_stored.references)
      || _stored.references[index].key != key {
      return EncodeError {
        message: "the names of other modules' keys are not in key order",
      }
    }
    mut reference_positions.insert(key, len(table.ids) + index)
    index += 1
  }
  for check in _stored.checks {
    if !keys_increase(dependency_keys(check.dependencies)) {
      return EncodeError {
        message: "a definition's dependencies are not sorted by key",
      }
    }
  }
  mut module_positions: Dict[ModulePath, Int] = Dict {}
  for path in used.modules {
    value := len(module_positions)
    mut module_positions.insert(path, value)
  }
  types := type_lists(definitions)
  mut writer := Writer {
    out: [],
    hashed: false,
    own: _stored.path,
    ids: table.positions,
    references: reference_positions,
    types: types.shared,
    shared_types: len(types.interfaces) + len(types.bodies),
    local_types: Dict {},
    constants: [],
    texts: Dict {},
    numbers: Dict {},
    problem: None,
  }
  plan := Plan { stored: _stored, table, _law: used, module_positions, hashes: _hashes }
  write_header(mut writer, plan, [])
  mut writer.out = []
  interface_sizes := write_interfaces(mut writer, definitions, types)
  interfaces := writer.out
  mut writer.out = []
  body_sizes := write_bodies(mut writer, definitions, types)
  of_bodies := writer.out
  mut writer.out = []
  first_of_texts := len(writer.constants)
  text_sizes := write_texts(mut writer, texts)
  of_texts := writer.out
  mut writer.out = []
  mut sizes: List[Sizes] = []
  mut place := 0
  while place < len(interface_sizes)
    && place < len(body_sizes)
    && place < len(text_sizes)
    invariant place >= 0 {
    mut sizes.push(
      Sizes {
        interface: interface_sizes[place],
        body: body_sizes[place],
        text: text_sizes[place],
      },
    )
    place += 1
  }
  write_header(mut writer, plan, sizes)
  header := writer.out
  mut writer.out = []
  match writer.problem {
    Some(message) => return EncodeError { message },
    None => (),
  }
  mut pool: List[Int] = []
  mut starts: List[Int] = []
  for constant in writer.constants {
    mut starts.push(len(pool))
    match constant {
      TextConstant(text) => {
        mut pool.push(0)
        write_text(mut pool, text)
      },
      NumberConstant(content) => {
        mut pool.push(1)
        write_bytes(mut pool, content)
      },
    }
  }
  interfaces_start := preamble_length() + len(header)
  bodies_start := interfaces_start + len(interfaces)
  constants_start := bodies_start + len(of_bodies)
  mut table_of_offsets: List[Int] = []
  write_unsigned(mut table_of_offsets, len(starts))
  pool_start := constants_start + len(table_of_offsets) + 4 * len(starts)
  if pool_start + len(pool) >= 4294967296 {
    return EncodeError {
      message: "the file is longer than a constant's offset can say",
    }
  }
  for start in starts {
    put_offset(mut table_of_offsets, pool_start + start, 4)
  }
  texts_start := if first_of_texts >= 0 && first_of_texts < len(starts) {
    pool_start + starts[first_of_texts]
  } else {
    pool_start + len(pool)
  }
  mut file: List[Int] = [83, 84, 82, 65, 84, 65, 2, 0]
  put_offset(mut file, interfaces_start, 8)
  put_offset(mut file, bodies_start, 8)
  put_offset(mut file, constants_start, 8)
  put_offset(mut file, texts_start, 8)
  write_all(mut file, header)
  write_all(mut file, interfaces)
  write_all(mut file, of_bodies)
  write_all(mut file, table_of_offsets)
  write_all(mut file, pool)
  write_all(mut file, of_texts)
  file
}

/// Checks the id table against the module: each definition is the first
/// to declare its own id, every id but an impl's has a name, and no name
/// is of an id nothing declares.
fn check_ids(_module: Module, _table: IdTable) -> Result[Bool, EncodeError] {
  for definition in _module.definitions {
    place := _table.positions.get(definition.id) or -1
    if place < 0
      || place >= len(_table.owners)
      || _table.owners[place] != place {
      return EncodeError {
        message: "a definition's id is declared before the definition",
      }
    }
  }
  impls := impl_ids(_module.definitions)
  mut named := 0
  for id in _table.ids {
    if impls.contains(id) {
      if id > 0 && id < 4294967296 && _module.names.contains(id) {
        return EncodeError { message: "an impl has a name" }
      }
    } else {
      if id <= 0 || id >= 4294967296 || !_module.names.contains(id) {
        return EncodeError { message: "an id has no name" }
      }
      named += 1
    }
  }
  if len(_module.names) != named {
    return EncodeError { message: "a name is of an id nothing declares" }
  }
  true
}

/// Writes the header (section 4.3). With no `sizes`, each size is 0: the
/// pass that enters the header's constants in the pool first.
fn write_header(mut _writer: Writer, _plan: Plan, _sizes: List[Sizes]) {
  module := _plan.stored.module
  put(mut _writer, len(module.doc))
  for line in module.doc {
    put_text(mut _writer, line)
  }
  put(mut _writer, len(module.imports))
  for imported in module.imports {
    match imported {
      WholeModule { module: path, alias } => {
        put(mut _writer, 0)
        put(mut _writer, _plan.module_positions.get(path) or 0)
        put_optional_text(mut _writer, alias)
      },
      Names { module: path, names } => {
        put(mut _writer, 1)
        put(mut _writer, _plan.module_positions.get(path) or 0)
        put(mut _writer, len(names))
        for name in names {
          match name {
            ImportedDefinition { key, alias } => {
              put(mut _writer, 0)
              put_key(mut _writer, key)
              put_optional_text(mut _writer, alias)
            },
            ImportedModule { name: below, alias } => {
              put(mut _writer, 1)
              put_text(mut _writer, below)
              put_optional_text(mut _writer, alias)
            },
          }
        }
      },
    }
  }
  put(mut _writer, len(_plan._law.modules))
  for path in _plan._law.modules {
    put_text(mut _writer, path.package)
    put(mut _writer, len(path.path))
    for part in path.path {
      put_text(mut _writer, part)
    }
  }
  put(mut _writer, len(_plan.table.ids))
  mut place := 0
  for id in _plan.table.ids {
    if id > 0 && id < 4294967296 {
      write_id(mut _writer.out, id)
      put_optional_text(mut _writer, module.names.get(id))
    }
    put(mut _writer, if place < len(_plan.table.owners) {
      _plan.table.owners[place]
    } else {
      0
    })
    place += 1
  }
  put(mut _writer, len(_plan._law.keys))
  place = 0
  for key in _plan._law.keys {
    put(mut _writer, _plan.module_positions.get(key.module) or 0)
    write_id(mut _writer.out, key.id)
    if place < len(_plan.stored.references) {
      put_text(mut _writer, _plan.stored.references[place].name)
    }
    place += 1
  }
  put(mut _writer, len(module.definitions))
  place = 0
  for definition in module.definitions {
    put(mut _writer, _plan.table.positions.get(definition.id) or 0)
    put_bool(mut _writer, definition.public)
    put(mut _writer, definition_tag(definition))
    if place < len(_plan.hashes) {
      write_hash(mut _writer.out, _plan.hashes[place].interface_hash)
      write_hash(mut _writer.out, _plan.hashes[place].code_hash)
    }
    if place < len(_plan.stored.checks) {
      check := _plan.stored.checks[place]
      put(mut _writer, len(check.dependencies))
      for dependency in check.dependencies {
        put_key(mut _writer, dependency.key)
        put_bool(mut _writer, dependency.on_body)
      }
      write_hash(mut _writer.out, check.stamp)
    }
    if place < len(_sizes) {
      put(mut _writer, _sizes[place].interface)
      put(mut _writer, _sizes[place].body)
      put(mut _writer, _sizes[place].text)
    } else {
      put(mut _writer, 0)
      put(mut _writer, 0)
      put(mut _writer, 0)
    }
    place += 1
  }
}

/// Writes a text that may be absent, as an `option` of its constant's index.
fn put_optional_text(mut _writer: Writer, _text: Option[String]) {
  match _text {
    Some(present) => {
      put_bool(mut _writer, true)
      put_text(mut _writer, present)
    },
    None => put_bool(mut _writer, false),
  }
}

/// Writes the interfaces section (section 4.4): the types every interface
/// uses, then each definition's own types and its nodes. Gives each
/// interface's size.
fn write_interfaces(
  mut _writer: Writer,
  _definitions: List[Definition],
  _types: TypeLists,
) -> List[Int] {
  put(mut _writer, len(_types.interfaces))
  for stored in _types.interfaces {
    write_type_entry(mut _writer, stored)
  }
  put(mut _writer, len(_definitions))
  mut sizes: List[Int] = []
  mut place := 0
  for definition in _definitions {
    start := len(_writer.out)
    own_types := if place < len(_types.locals) {
      _types.locals[place].interface
    } else {
      []
    }
    mut _writer.local_types = positions_of(own_types)
    put(mut _writer, len(own_types))
    for stored in own_types {
      write_type_entry(mut _writer, stored)
    }
    write_nodes(mut _writer, DefinitionNode(definition))
    mut sizes.push(len(_writer.out) - start)
    place += 1
  }
  sizes
}

/// Writes the bodies section: the further types the bodies use, then each
/// definition's further own types and its bodies. Gives each part's size.
fn write_bodies(
  mut _writer: Writer,
  _definitions: List[Definition],
  _types: TypeLists,
) -> List[Int] {
  put(mut _writer, len(_types.bodies))
  for stored in _types.bodies {
    write_type_entry(mut _writer, stored)
  }
  put(mut _writer, len(_definitions))
  mut sizes: List[Int] = []
  mut place := 0
  for definition in _definitions {
    start := len(_writer.out)
    mut of_interface: List[Expression] = []
    mut of_bodies: List[Expression] = []
    if place < len(_types.locals) {
      of_interface = _types.locals[place].interface
      of_bodies = _types.locals[place].bodies
    }
    mut _writer.local_types = positions_of(of_interface + of_bodies)
    put(mut _writer, len(of_bodies))
    for stored in of_bodies {
      write_type_entry(mut _writer, stored)
    }
    found := bodies(definition)
    put(mut _writer, len(found))
    for body in found {
      write_nodes(mut _writer, ExpressionNode(body))
    }
    mut sizes.push(len(_writer.out) - start)
    place += 1
  }
  sizes
}

/// Writes the texts of the constants section (section 4.5): each
/// definition's local names, docs and comments. Gives each one's size.
fn write_texts(mut _writer: Writer, _texts: List[DefinitionTexts]) -> List[Int] {
  put(mut _writer, len(_texts))
  mut sizes: List[Int] = []
  for of_definition in _texts {
    start := len(_writer.out)
    put(mut _writer, len(of_definition.local_names))
    for named in of_definition.local_names {
      put(mut _writer, named.node)
      put_text(mut _writer, named.name)
    }
    put_lines(mut _writer, of_definition.docs)
    put_lines(mut _writer, of_definition.comments)
    mut sizes.push(len(_writer.out) - start)
  }
  sizes
}

/// Writes the lines of each node of a list.
fn put_lines(mut _writer: Writer, _all: List[NodeLines]) {
  put(mut _writer, len(_all))
  for of_node in _all {
    put(mut _writer, of_node.node)
    put(mut _writer, len(of_node.lines))
    for line in of_node.lines {
      put_text(mut _writer, line)
    }
  }
}

/// The length of the file's start: the magic, the version, the kind and
/// the four offsets.
pub fn preamble_length() -> Int {
  40
}

/// Writes an offset in `width` bytes; 0 for one below 0, which no file has.
fn put_offset(mut _out: List[Int], _offset: Int, _width: Int where it >= 0) {
  if _offset >= 0 {
    write_fixed(mut _out, _offset, _width)
  } else {
    write_fixed(mut _out, 0, _width)
  }
}
