//! Writes a module as the bytes of its file (SPEC.md sections 4.2 to 4.5).

use tree.{
  Module,
  ModulePath,
  WholeModule,
  Names,
  ImportedDefinition,
  ImportedModule,
  Key,
  Definition,
  Expression,
}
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
use nodes.bodies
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
  law_: References,
  module_positions: Dict[ModulePath, Int],
  hashes: List[EntryHashes],
}

/// The bytes of a module's file, with each definition's hashes computed.
/// An error for a module no file can hold: an id declared twice or not at
/// all, a table entry for nothing, dependencies or references out of order,
/// a number out of its range.
pub fn encode_module(_stored: StoredModule) -> Result[List[Byte], EncodeError] {
  buffer := encode_buffer(
    stored: _stored,
    hashes: module_hashes(
      own: _stored.path,
      definitions: _stored.module.definitions,
    ),
  )!
  as_bytes(buffer)
}

/// The bytes of a module's file with the given hashes in its entries, one
/// pair per definition.
pub fn encode_buffer(
  stored: StoredModule,
  hashes: List[EntryHashes],
) -> Result[List[Int], EncodeError] {
  module := stored.module
  definitions := module.definitions
  if stored.checks.len() != definitions.len()
    || hashes.len() != definitions.len() {
    return EncodeError {
      message: "the checks or hashes are not one per definition",
    }
  }
  texts := module_texts(module)!
  table := module_ids(module)
  _ := check_ids(module, table)!
  used := references(
    own: stored.path,
    module,
    checks: stored.checks,
    declared: table.positions,
  )!
  if stored.references.len() != used.keys.len() {
    return EncodeError {
      message: "the names of other modules' keys are not one per key the module uses",
    }
  }
  mut reference_positions: Dict[Key, Int] = Dict {}
  mut index := 0
  for key in used.keys {
    if index >= stored.references.len() || stored.references[index].key != key {
      return EncodeError {
        message: "the names of other modules' keys are not in key order",
      }
    }
    mut reference_positions.insert(key, value: table.ids.len() + index)
    index += 1
  }
  for check in stored.checks {
    if !keys_increase(dependency_keys(check.dependencies)) {
      return EncodeError {
        message: "a definition's dependencies are not sorted by key",
      }
    }
  }
  mut module_positions: Dict[ModulePath, Int] = Dict {}
  for path in used.modules {
    value := module_positions.len()
    mut module_positions.insert(key: path, value)
  }
  types := type_lists(definitions)
  mut writer := Writer {
    out: [],
    hashed: false,
    own: stored.path,
    ids: table.positions,
    references: reference_positions,
    types: types.shared,
    shared_types: types.interfaces.len() + types.bodies.len(),
    local_types: Dict {},
    constants: [],
    texts: Dict {},
    numbers: Dict {},
    problem: None,
  }
  plan := Plan { stored, table, law_: used, module_positions, hashes }
  write_header(mut writer, plan, sizes: [])
  mut writer.out = []
  interface_sizes := write_interfaces(mut writer, definitions, types)
  interfaces := writer.out
  mut writer.out = []
  body_sizes := write_bodies(mut writer, definitions, types)
  of_bodies := writer.out
  mut writer.out = []
  first_of_texts := writer.constants.len()
  text_sizes := write_texts(mut writer, texts)
  of_texts := writer.out
  mut writer.out = []
  mut sizes: List[Sizes] = []
  mut place := 0
  while place < interface_sizes.len()
    && place < body_sizes.len()
    && place < text_sizes.len()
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
    mut starts.push(pool.len())
    match constant {
      TextConstant(text) => {
        mut pool.push(0)
        write_text(out: mut pool, text)
      },
      NumberConstant(content) => {
        mut pool.push(1)
        write_bytes(out: mut pool, content)
      },
    }
  }
  interfaces_start := preamble_length() + header.len()
  bodies_start := interfaces_start + interfaces.len()
  constants_start := bodies_start + of_bodies.len()
  mut table_of_offsets: List[Int] = []
  write_unsigned(out: mut table_of_offsets, value: starts.len())
  pool_start := constants_start + table_of_offsets.len() + 4 * starts.len()
  if pool_start + pool.len() >= 4294967296 {
    return EncodeError {
      message: "the file is longer than a constant's offset can say",
    }
  }
  for start in starts {
    put_offset(out: mut table_of_offsets, offset: pool_start + start, width: 4)
  }
  texts_start := if first_of_texts >= 0 && first_of_texts < starts.len() {
    pool_start + starts[first_of_texts]
  } else {
    pool_start + pool.len()
  }
  mut file := [83, 84, 82, 65, 84, 65, 2, 0]
  put_offset(out: mut file, offset: interfaces_start, width: 8)
  put_offset(out: mut file, offset: bodies_start, width: 8)
  put_offset(out: mut file, offset: constants_start, width: 8)
  put_offset(out: mut file, offset: texts_start, width: 8)
  write_all(out: mut file, part: header)
  write_all(out: mut file, part: interfaces)
  write_all(out: mut file, part: of_bodies)
  write_all(out: mut file, part: table_of_offsets)
  write_all(out: mut file, part: pool)
  write_all(out: mut file, part: of_texts)
  file
}

/// Checks the id table against the module: each definition is the first
/// to declare its own id, every id but an impl's has a name, and no name
/// is of an id nothing declares.
fn check_ids(module: Module, table: IdTable) -> Result[Bool, EncodeError] {
  for definition in module.definitions {
    place := table.positions.get(definition.id) or -1
    if place < 0
      || place >= table.owners.len()
      || table.owners[place] != place {
      return EncodeError {
        message: "a definition's id is declared before the definition",
      }
    }
  }
  impls := impl_ids(module.definitions)
  mut named := 0
  for id in table.ids {
    if impls.contains(id) {
      if id > 0 && id < 4294967296 && module.names.contains(id) {
        return EncodeError { message: "an impl has a name" }
      }
    } else {
      if id <= 0 || id >= 4294967296 || !module.names.contains(id) {
        return EncodeError { message: "an id has no name" }
      }
      named += 1
    }
  }
  if module.names.len() != named {
    return EncodeError { message: "a name is of an id nothing declares" }
  }
  true
}

/// Writes the header (section 4.3). With no `sizes`, each size is 0: the
/// pass that enters the header's constants in the pool first.
fn write_header(mut writer: Writer, plan: Plan, sizes: List[Sizes]) {
  module := plan.stored.module
  put(mut writer, value: module.doc.len())
  for line in module.doc {
    put_text(mut writer, text: line)
  }
  put(mut writer, value: module.imports.len())
  for imported in module.imports {
    match imported {
      WholeModule { module: path, alias } => {
        put(mut writer, value: 0)
        put(mut writer, value: plan.module_positions.get(path) or 0)
        put_optional_text(mut writer, text: alias)
      },
      Names { module: path, names } => {
        put(mut writer, value: 1)
        put(mut writer, value: plan.module_positions.get(path) or 0)
        put(mut writer, value: names.len())
        for name in names {
          match name {
            ImportedDefinition { key, alias } => {
              put(mut writer, value: 0)
              put_key(mut writer, key)
              put_optional_text(mut writer, text: alias)
            },
            ImportedModule { name: below, alias } => {
              put(mut writer, value: 1)
              put_text(mut writer, text: below)
              put_optional_text(mut writer, text: alias)
            },
          }
        }
      },
    }
  }
  put(mut writer, value: plan.law_.modules.len())
  for path in plan.law_.modules {
    put_text(mut writer, text: path.package)
    put(mut writer, value: path.path.len())
    for part in path.path {
      put_text(mut writer, text: part)
    }
  }
  put(mut writer, value: plan.table.ids.len())
  mut place := 0
  for id in plan.table.ids {
    if id > 0 && id < 4294967296 {
      write_id(out: mut writer.out, id)
      put_optional_text(mut writer, text: module.names.get(id))
    }
    put(
      mut writer,
      value: if place < plan.table.owners.len() {
        plan.table.owners[place]
      } else {
        0
      },
    )
    place += 1
  }
  put(mut writer, value: plan.law_.keys.len())
  place = 0
  for key in plan.law_.keys {
    put(mut writer, value: plan.module_positions.get(key.module) or 0)
    write_id(out: mut writer.out, id: key.id)
    if place < plan.stored.references.len() {
      put_text(mut writer, text: plan.stored.references[place].name)
    }
    place += 1
  }
  put(mut writer, value: module.definitions.len())
  place = 0
  for definition in module.definitions {
    put(mut writer, value: plan.table.positions.get(definition.id) or 0)
    put_bool(mut writer, value: definition.public)
    put(mut writer, value: definition_tag(definition))
    if place < plan.hashes.len() {
      write_hash(out: mut writer.out, hash: plan.hashes[place].interface_hash)
      write_hash(out: mut writer.out, hash: plan.hashes[place].code_hash)
    }
    if place < plan.stored.checks.len() {
      check := plan.stored.checks[place]
      put(mut writer, value: check.dependencies.len())
      for dependency in check.dependencies {
        put_key(mut writer, key: dependency.key)
        put_bool(mut writer, value: dependency.on_body)
      }
      write_hash(out: mut writer.out, hash: check.stamp)
    }
    if place < sizes.len() {
      put(mut writer, value: sizes[place].interface)
      put(mut writer, value: sizes[place].body)
      put(mut writer, value: sizes[place].text)
    } else {
      put(mut writer, value: 0)
      put(mut writer, value: 0)
      put(mut writer, value: 0)
    }
    place += 1
  }
}

/// Writes a text that may be absent, as an `option` of its constant's index.
fn put_optional_text(mut writer: Writer, text: Option[String]) {
  match text {
    Some(present) => {
      put_bool(mut writer, value: true)
      put_text(mut writer, text: present)
    },
    None => put_bool(mut writer, value: false),
  }
}

/// Writes the interfaces section (section 4.4): the types every interface
/// uses, then each definition's own types and its nodes. Gives each
/// interface's size.
fn write_interfaces(
  mut writer: Writer,
  definitions: List[Definition],
  types: TypeLists,
) -> List[Int] {
  put(mut writer, value: types.interfaces.len())
  for stored in types.interfaces {
    write_type_entry(mut writer, stored)
  }
  put(mut writer, value: definitions.len())
  mut sizes: List[Int] = []
  mut place := 0
  for definition in definitions {
    start := writer.out.len()
    own_types := if place < types.locals.len() {
      types.locals[place].interface
    } else {
      []
    }
    mut writer.local_types = positions_of(own_types)
    put(mut writer, value: own_types.len())
    for stored in own_types {
      write_type_entry(mut writer, stored)
    }
    write_nodes(mut writer, root: DefinitionNode(definition))
    mut sizes.push(writer.out.len() - start)
    place += 1
  }
  sizes
}

/// Writes the bodies section: the further types the bodies use, then each
/// definition's further own types and its bodies. Gives each part's size.
fn write_bodies(
  mut writer: Writer,
  definitions: List[Definition],
  types: TypeLists,
) -> List[Int] {
  put(mut writer, value: types.bodies.len())
  for stored in types.bodies {
    write_type_entry(mut writer, stored)
  }
  put(mut writer, value: definitions.len())
  mut sizes: List[Int] = []
  mut place := 0
  for definition in definitions {
    start := writer.out.len()
    mut of_interface: List[Expression] = []
    mut of_bodies: List[Expression] = []
    if place < types.locals.len() {
      of_interface = types.locals[place].interface
      of_bodies = types.locals[place].bodies
    }
    mut writer.local_types = positions_of(of_interface + of_bodies)
    put(mut writer, value: of_bodies.len())
    for stored in of_bodies {
      write_type_entry(mut writer, stored)
    }
    found := bodies(definition)
    put(mut writer, value: found.len())
    for body in found {
      write_nodes(mut writer, root: ExpressionNode(body))
    }
    mut sizes.push(writer.out.len() - start)
    place += 1
  }
  sizes
}

/// Writes the texts of the constants section (section 4.5): each
/// definition's local names, docs and comments. Gives each one's size.
fn write_texts(mut writer: Writer, texts: List[DefinitionTexts]) -> List[Int] {
  put(mut writer, value: texts.len())
  mut sizes: List[Int] = []
  for of_definition in texts {
    start := writer.out.len()
    put(mut writer, value: of_definition.local_names.len())
    for named in of_definition.local_names {
      put(mut writer, value: named.node)
      put_text(mut writer, text: named.name)
    }
    put_lines(mut writer, all: of_definition.docs)
    put_lines(mut writer, all: of_definition.comments)
    mut sizes.push(writer.out.len() - start)
  }
  sizes
}

/// Writes the lines of each node of a list.
fn put_lines(mut writer: Writer, all: List[NodeLines]) {
  put(mut writer, value: all.len())
  for of_node in all {
    put(mut writer, value: of_node.node)
    put(mut writer, value: of_node.lines.len())
    for line in of_node.lines {
      put_text(mut writer, text: line)
    }
  }
}

/// The length of the file's start: the magic, the version, the kind and
/// the four offsets.
pub fn preamble_length() -> Int {
  40
}

/// Writes an offset in `width` bytes; 0 for one below 0, which no file has.
fn put_offset(mut out: List[Int], offset: Int, width: Int where it >= 0) {
  if offset >= 0 {
    write_fixed(mut out, value: offset, width)
  } else {
    write_fixed(mut out, value: 0, width)
  }
}
