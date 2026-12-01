//! The laws of SPEC.md section 4.11, stated, and run over generated modules.

use core.interim.print_line
use tree.{
  Module,
  ModulePath,
  Definition,
  Function,
  Constant,
  Expression,
  Text,
  Global,
  Key,
  Id,
  NodeKey,
}
use bytes.{Byte, as_buffer}
use file_layout.{StoredModule, Check, ReferenceName, EntryHashes, Dependency}
use hashes.{
  interface_hash,
  code_hash,
  text_hash,
  entry_hashes,
  module_hashes,
  hash_text,
}
use encode.{encode_module, encode_buffer}
use decode.{decode_file, decode_module, read_header, stored_hashes}
use samples.{
  random_stored,
  sample_path,
  generator,
  generator_after,
  pick,
  random_definition,
  stored_with,
  type_of_types,
}
use walk.{Node, DefinitionNode, ExpressionNode}
use nodes.{interface_children, bodies, stored_type}
use node_writer.{definition_tag, node_tag}

/// Section 4.11, `decode_encode`: a module that can be written is read back
/// the same.
pub law decode_encode(_stored: StoredModule)
  holds match encode_module(_stored) {
    Ok(bytes) => decode_file(bytes, path: _stored.path) == Ok(_stored),
    Err(_) => true,
  }
  by ?proof_of_decode_encode

/// Section 4.11, `encode_decode`: a file the decoder accepts, with right
/// hashes, is exactly the file the encoder writes for its module.
pub law encode_decode(bytes: List[Byte], path: ModulePath)
  requires hashes_right(bytes, path)
  holds match decode_file(bytes, path) {
    Ok(stored) => encode_module(stored) == Ok(bytes),
    Err(_) => true,
  }
  by ?proof_of_encode_decode

/// Whether the hashes a file's entries hold are those of its definitions.
pub fn hashes_right(bytes: List[Byte], path: ModulePath) -> Bool {
  match decode_file(bytes, path) {
    Ok(stored) => stored_hashes(bytes, path)
      == module_hashes(own: path, definitions: stored.module.definitions),
    Err(_) => false,
  }
}

/// Section 4.11, `hashes_are_local`: the hashes a file's entry holds for
/// a definition are those of the definition and the module's path alone,
/// whatever else the file holds.
pub law hashes_are_local(stored: StoredModule, index: Int)
  holds match encode_module(stored) {
    Ok(bytes) => stored_hashes(bytes, path: stored.path).get(index)
      == module_hashes(
        own: stored.path,
        definitions: stored.module.definitions,
      ).get(index),
    Err(_) => true,
  }
  by ?proof_of_hashes_are_local

/// Section 4.11, `bodies_outside_interface`: two functions that differ in
/// their bodies alone have one interface hash.
pub law bodies_outside_interface(
  path: ModulePath,
  definition: Definition,
  other: Expression,
)
  holds interface_hash(own: path, definition)
    == interface_hash(own: path, definition: with_body(definition, body: other))
  by ?proof_of_bodies_outside_interface

/// A function with its body replaced; any other definition as it is.
pub fn with_body(definition: Definition, body: Expression) -> Definition {
  match definition.form {
    Function { type_parameters, parameters, result, contracts, body: Some(_) } => Definition {
      ...definition,
      form: Function {
        type_parameters,
        parameters,
        result,
        contracts,
        body: body,
      },
    },
    _ => definition,
  }
}

/// Section 4.11, `rename_changes_one_text_hash`, its first half: a module
/// with other names has the same interface and code hashes.
pub law names_outside_hashes(
  path: ModulePath,
  module: Module,
  names: Dict[Id, String],
)
  holds module_hashes(
    own: path,
    definitions: Module { ...module, names }.definitions,
  )
    == module_hashes(own: path, definitions: module.definitions)
  by ?proof_of_names_outside_hashes

/// Section 4.11, `decode_total`: every byte string gives a module or an
/// error.
pub law decode_total(bytes: List[Byte], path: ModulePath)
  holds decode_file(bytes, path) is Ok(_) || decode_file(bytes, path) is Err(_)
  by ?proof_of_decode_total

/// The buffer with the byte at `position` replaced.
fn with_byte(bytes: List[Byte], position: Int, byte: Byte) -> List[Byte] {
  mut changed: List[Byte] = []
  mut index := 0
  for old_ in bytes {
    if index == position {
      mut changed.push(byte)
    } else {
      mut changed.push(old_)
    }
    index += 1
  }
  changed
}

/// A module with every name, local name, doc, comment and reference name
/// changed.
fn renamed(_stored: StoredModule) -> StoredModule {
  module := _stored.module
  mut names: Dict[Id, String] = Dict {}
  for (id, name) in module.names.items() {
    mut names.insert(key: id, value: name + "_renamed")
  }
  mut local_names: Dict[NodeKey, String] = Dict {}
  for (key, name) in module.local_names.items() {
    mut local_names.insert(key, value: name + "_renamed")
  }
  mut reference_names: List[ReferenceName] = []
  for reference in _stored.references {
    mut reference_names.push(
      ReferenceName { key: reference.key, name: reference.name + "_renamed" },
    )
  }
  StoredModule {
    ..._stored,
    module: Module {
      ...module,
      doc: ["Renamed."],
      names,
      local_names,
      docs: Dict {},
    },
    references: reference_names,
  }
}

/// The hashes the entries of a module's file hold.
fn file_hashes(_stored: StoredModule) -> List[EntryHashes] {
  bytes := encode_module(_stored) except []
  stored_hashes(bytes, path: _stored.path)
}

/// Marks the tag of each node at and below `node`, and of their types.
fn mark_tags(mut seen: List[Bool], node: Node) {
  tag := node_tag(node)
  if tag >= 0 && tag < seen.len() {
    mut seen[tag] = true
    ()
  }
  match stored_type(node) {
    Some(stored) => mark_tags(mut seen, node: ExpressionNode(stored)),
    None => (),
  }
  for child in interface_children(node) {
    mark_tags(mut seen, node: child)
  }
}

/// an empty module is 52 bytes
test an_empty_module_is_52_bytes {
  empty := StoredModule {
    path: sample_path(),
    module: Module {
      doc: [],
      imports: [],
      definitions: [],
      names: Dict {},
      local_names: Dict {},
      docs: Dict {},
      comments: Dict {},
    },
    references: [],
    checks: [],
  }
  bytes := encode_module(empty) except []
  assert bytes
    == [
      83,
      84,
      82,
      65,
      84,
      65,
      2,
      0,
      46,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      48,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      50,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      51,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
    ]
  assert decode_file(bytes, path: sample_path()) == Ok(empty)
  assert decode_module(bytes, path: sample_path()) == Ok(empty.module)
}

/// decode(encode(m)) == Ok(m) over generated modules
test decode_encode_m_ok_m_over_generated_modules {
  mut seed := 1
  mut bytes_seen := 0
  while seed <= 300 {
    stored := random_stored(seed)
    match encode_module(stored) {
      Ok(bytes) => {
        bytes_seen += bytes.len()
        assert decode_file(bytes, path: sample_path()) == Ok(stored)
      },
      Err(problem) => {
        print_line(f"seed {seed}: {problem.message}")
        assert false
      },
    }
    seed += 1
  }
  assert bytes_seen > 100000
}

/// a module no file can hold is refused by the encoder
test a_module_no_file_can_hold_is_refused_by_the_encoder {
  good := random_stored(3)
  assert encode_module(good) is Ok(_)
  assert good.module.definitions.len() >= 2
  assert encode_module(StoredModule { ...good, checks: [] }) is Err(_)
  assert encode_module(StoredModule { ...good, references: [] }) is Err(_)
  assert encode_module(
    StoredModule { ...good, module: Module { ...good.module, names: Dict {} } },
  ) is Err(_)
  first := good.module.definitions[0]
  assert encode_module(
    StoredModule {
      ...good,
      module: Module {
        ...good.module,
        definitions: good.module.definitions + [first],
      },
    },
  ) is Err(_)
  mut stray := good.module.docs
  mut stray.insert(
    key: NodeKey { definition: first.id, node: 4000000 },
    value: ["of no node"],
  )
  assert encode_module(
    StoredModule { ...good, module: Module { ...good.module, docs: stray } },
  ) is Err(_)
  dangling := Definition {
    id: 4000001,
    public: false,
    form: Constant {
      type_: type_of_types(),
      value: Expression {
        type_: None,
        form: Global { key: Key { module: sample_path(), id: 4000002 } },
      },
    },
  }
  mut named := good.module.names
  mut named.insert(key: 4000001, value: "dangling")
  assert encode_module(
    StoredModule {
      ...good,
      module: Module {
        ...good.module,
        definitions: good.module.definitions + [dangling],
        names: named,
      },
      checks: good.checks + [good.checks[0]],
    },
  ) is Err(_)
}

/// a changed byte is refused or read as the file the encoder writes; none faults
test a_changed_byte_is_refused_or_read_as_the_file_the_encoder_writes_none_faults {
  mut seed := 1
  mut accepted := 0
  mut refused := 0
  mut wrong_hashes := 0
  while seed <= 40 {
    stored := random_stored(seed)
    bytes := encode_module(stored) except []
    mut source := generator(seed + 1000)
    mut round := 0
    while round < 300 && bytes.len() > 0 {
      position := pick(mut source, bound: bytes.len())
      changed := with_byte(
        bytes,
        position,
        byte: pick(mut source, bound: 256) % 256,
      )
      match decode_file(bytes: changed, path: sample_path()) {
        Ok(read) => {
          accepted += 1
          if hashes_right(bytes: changed, path: sample_path()) {
            assert encode_module(read) == Ok(changed)
          } else {
            wrong_hashes += 1
            assert encode_buffer(
              stored: read,
              hashes: stored_hashes(bytes: changed, path: sample_path()),
            )
              == Ok(as_buffer(changed))
          }
        },
        Err(_) => {
          refused += 1
        },
      }
      round += 1
    }
    seed += 1
  }
  assert refused > 5000
  assert accepted > wrong_hashes > 0
}

/// a file cut short, or with bytes after it, is refused
test a_file_cut_short_or_with_bytes_after_it_is_refused {
  mut seed := 3
  while seed <= 6 {
    bytes := encode_module(random_stored(seed)) except []
    assert bytes.len() >= 52
    mut length := 0
    while length < bytes.len() {
      assert decode_file(bytes: bytes[0..length], path: sample_path()) is Err(_)
      length += 1 + length / 40
    }
    assert decode_file(
      bytes: bytes[0..bytes.len() - 1],
      path: sample_path(),
    ) is Err(_)
    assert decode_file(bytes: bytes + [0], path: sample_path()) is Err(_)
    seed += 1
  }
}

/// bytes of no file are refused
test bytes_of_no_file_are_refused {
  assert decode_file(bytes: [], path: sample_path()) is Err(_)
  assert decode_file(
    bytes: [83, 84, 82, 65, 84, 65],
    path: sample_path(),
  ) is Err(_)
  assert decode_file(
    bytes: [83, 84, 82, 65, 84, 65, 1, 0],
    path: sample_path(),
  ) is Err(_)
  assert decode_file(
    bytes: [83, 84, 82, 65, 84, 65, 2, 1],
    path: sample_path(),
  ) is Err(_)
  mut source := generator(77)
  mut round := 0
  while round < 200 {
    mut noise: List[Byte] = [83, 84, 82, 65, 84, 65, 2, 0]
    count := pick(mut source, bound: 120)
    mut index := 0
    while index < count {
      mut noise.push(pick(mut source, bound: 256) % 256)
      index += 1
    }
    assert decode_file(bytes: noise, path: sample_path()) is Err(_)
    round += 1
  }
}

/// the header is read alone, whatever the interfaces and bodies hold
test the_header_is_read_alone_whatever_the_interfaces_and_bodies_hold {
  mut seed := 1
  while seed <= 10 {
    stored := random_stored(seed)
    bytes := encode_module(stored) except []
    match read_header(bytes) {
      Ok(header) => {
        definitions := stored.module.definitions
        assert header.entries.len() == definitions.len()
        assert header.doc == stored.module.doc
        assert header.refs.len() == stored.references.len()
        mut place := 0
        mut sizes := 0
        for entry in header.entries {
          definition := definitions[place]
          assert entry.public == definition.public
          assert entry.variant == definition_tag(definition)
          assert entry.interface_hash
            == interface_hash(own: sample_path(), definition)
          assert entry.code_hash == code_hash(own: sample_path(), definition)
          assert header.type_[entry.definition].id == definition.id
          assert entry.stamp == stored.checks[place].stamp
          sizes += entry.interface_size + entry.body_size + entry.text_size
          place += 1
        }
        assert sizes < bytes.len()
        mut source := generator(seed)
        mut round := 0
        while round < 20 && header.constants_start > header.interfaces_start {
          position := header.interfaces_start
            + pick(
              mut source,
              bound: header.constants_start - header.interfaces_start,
            )
          changed := with_byte(
            bytes,
            position,
            byte: pick(mut source, bound: 256) % 256,
          )
          assert read_header(changed) == Ok(header)
          round += 1
        }
      },
      Err(_) => {
        assert false
      },
    }
    seed += 1
  }
}

/// hashes hold no name: renaming everything changes no stored hash
test hashes_hold_no_name_renaming_everything_changes_no_stored_hash {
  mut seed := 1
  while seed <= 12 {
    stored := random_stored(seed)
    changed := renamed(stored)
    assert file_hashes(stored).len() == stored.module.definitions.len()
    assert file_hashes(changed) == file_hashes(stored)
    assert (encode_module(changed) except [])
      != (encode_module(stored) except [])
    assert decode_file(
      bytes: encode_module(changed) except [],
      path: sample_path(),
    )
      == Ok(changed)
    seed += 1
  }
}

/// a rename changes the text hash of the definition that declares the id, and no other
test a_rename_changes_the_text_hash_of_the_definition_that_declares_the_id_and_no_other {
  mut seed := 1
  mut changed_some := 0
  while seed <= 12 {
    stored := random_stored(seed)
    module := stored.module
    if module.definitions.len() >= 2 {
      renamed_id := module.definitions[0].id
      mut names := module.names
      mut names.insert(key: renamed_id, value: "a_new_name")
      after := Module { ...module, names }
      mut index := 0
      while index < module.definitions.len() {
        before_hash := text_hash(own: sample_path(), module, index)
        after_hash := text_hash(own: sample_path(), module: after, index)
        assert before_hash is Ok(_)
        if index == 0 {
          if module.names.contains(renamed_id) {
            assert after_hash != before_hash
            changed_some += 1
          }
        } else {
          assert after_hash == before_hash
        }
        index += 1
      }
    }
    seed += 1
  }
  assert changed_some > 0
}

/// a definition's hashes do not depend on the rest of its file
test a_definitions_hashes_do_not_depend_on_the_rest_of_its_file {
  mut source := generator(5)
  mut source_of_first := generator_after(seed: 6, last_id: 1000)
  mut source_of_second := generator_after(seed: 7, last_id: 2000)
  mut source_of_third := generator_after(seed: 8, last_id: 3000)
  first := random_definition(
    source: mut source_of_first,
    depth: 2,
    conflicts: true,
  )
  second := random_definition(
    source: mut source_of_second,
    depth: 2,
    conflicts: true,
  )
  third := random_definition(
    source: mut source_of_third,
    depth: 2,
    conflicts: true,
  )
  alone := stored_with(mut source, definitions: [second])
  among := stored_with(mut source, definitions: [first, second, third])
  swapped := stored_with(mut source, definitions: [third, second])
  assert file_hashes(alone).len() == 1
    && file_hashes(among).len() == 3
    && file_hashes(swapped).len() == 2
  assert file_hashes(alone)[0] == file_hashes(among)[1]
  assert file_hashes(alone)[0] == file_hashes(swapped)[1]
  assert file_hashes(alone)[0]
    == entry_hashes(own: sample_path(), definition: second)
}

/// a body is outside the interface hash, and inside the code hash
test a_body_is_outside_the_interface_hash_and_inside_the_code_hash {
  mut source := generator(9)
  mut seen := 0
  mut round := 0
  while round < 40 {
    definition := random_definition(mut source, depth: 2, conflicts: false)
    other := Expression {
      type_: type_of_types(),
      form: Text { value: "another body" },
    }
    changed := with_body(definition, body: other)
    if changed != definition {
      seen += 1
      assert interface_hash(own: sample_path(), definition: changed)
        == interface_hash(own: sample_path(), definition)
      assert code_hash(own: sample_path(), definition: changed)
        != code_hash(own: sample_path(), definition)
    }
    flipped := Definition { ...definition, public: !definition.public }
    assert interface_hash(own: sample_path(), definition: flipped)
      != interface_hash(own: sample_path(), definition)
    round += 1
  }
  assert seen > 0
}

/// a key of this module is hashed by its id alone, another module's with its path
test a_key_of_this_module_is_hashed_by_its_id_alone_another_modules_with_its_path {
  here := Expression {
    type_: None,
    form: Global { key: Key { module: sample_path(), id: 9 } },
  }
  there := Expression {
    type_: None,
    form: Global {
      key: Key {
        module: ModulePath { package: "sample", path: ["shapes"] },
        id: 9,
      },
    },
  }
  constant_here := Definition {
    id: 4,
    public: true,
    form: Constant { type_: type_of_types(), value: here },
  }
  constant_there := Definition {
    id: 4,
    public: true,
    form: Constant { type_: type_of_types(), value: there },
  }
  assert interface_hash(own: sample_path(), definition: constant_here)
    != interface_hash(own: sample_path(), definition: constant_there)
  elsewhere := ModulePath { package: "sample", path: ["shapes"] }
  assert interface_hash(own: elsewhere, definition: constant_there)
    == interface_hash(own: sample_path(), definition: constant_here)
  assert hash_text(
    interface_hash(own: sample_path(), definition: constant_here),
  ).byte_len()
    == 16
}

/// the generated modules hold every tag of sections 4.6 and 8.9
test the_generated_modules_hold_every_tag_of_sections_4_6_and_8_9 {
  mut seen: List[Bool] = []
  mut tag := 0
  while tag < 105 {
    mut seen.push(false)
    tag += 1
  }
  mut seed := 1
  while seed <= 60 {
    for definition in random_stored(seed).module.definitions {
      mark_tags(mut seen, node: DefinitionNode(definition))
      for body in bodies(definition) {
        mark_tags(mut seen, node: ExpressionNode(body))
      }
    }
    seed += 1
  }
  tag = 0
  while tag < 105 {
    is_tag := tag <= 8
      || tag >= 16 && tag <= 61
      || tag >= 64 && tag <= 78
      || tag >= 80 && tag <= 88
      || tag >= 96
    assert seen[tag] == is_tag
    tag += 1
  }
}

/// a constant's file, byte by byte
test a_constants_file_byte_by_byte {
  core := ModulePath { package: "core", path: [] }
  type_of_all := Expression {
    type_: None,
    form: Global { key: Key { module: core, id: 1 } },
  }
  text_type := Expression {
    type_: type_of_all,
    form: Global { key: Key { module: core, id: 2 } },
  }
  greeting := Definition {
    id: 5,
    public: true,
    form: Constant {
      type_: text_type,
      value: Expression { type_: text_type, form: Text { value: "hi" } },
    },
  }
  mut names: Dict[Id, String] = Dict {}
  mut names.insert(key: 5, value: "greeting")
  mut docs: Dict[NodeKey, List[String]] = Dict {}
  mut docs.insert(key: NodeKey { definition: 5, node: 2 }, value: ["Says hi."])
  stored := StoredModule {
    path: sample_path(),
    module: Module {
      doc: [],
      imports: [],
      definitions: [greeting],
      names,
      local_names: Dict {},
      docs,
      comments: Dict {},
    },
    references: [
      ReferenceName { key: Key { module: core, id: 1 }, name: "Type" },
      ReferenceName { key: Key { module: core, id: 2 }, name: "String" },
    ],
    checks: [
      Check {
        dependencies: [
          Dependency { key: Key { module: core, id: 2 }, on_body: false },
        ],
        stamp: interface_hash(own: sample_path(), definition: greeting),
      },
    ],
  }
  bytes := encode_module(stored) except []
  assert decode_file(bytes, path: sample_path()) == Ok(stored)
  hashes := entry_hashes(own: sample_path(), definition: greeting)
  mut expected: List[Byte] = [83, 84, 82, 65, 84, 65, 2, 0]
  // the four offsets: interfaces at 124, bodies at 145, constants at 149, the texts' constants at 208
  expected += [
    124,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    145,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    149,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    208,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
  ]
  // header: no doc, no import; modules: core (constant 0, no path)
  expected += [0, 0, 1, 0, 0]
  // declared: id 5, named by constant 1, its own owner
  expected += [1, 5, 0, 0, 0, 1, 1, 0]
  // refs: core's 1 named by constant 2, core's 2 named by constant 3
  expected += [2, 0, 1, 0, 0, 0, 2, 0, 2, 0, 0, 0, 3]
  // the entry: definition 0, public, variant 8, the two hashes, one dependency (key 2, on its interface), the stamp, the sizes 11, 2, 6
  expected = expected
    + [1, 0, 1, 8]
    + hashes.interface_hash
    + hashes.code_hash
    + [1, 2, 0]
    + interface_hash(own: sample_path(), definition: greeting)
    + [11, 2, 6]
  // interfaces: two shared types, `Type` (Global, no type, key 1) and `String` (Global, type 1, key 2)
  expected += [2, 1, 20, 0, 1, 1, 20, 1, 2]
  // one interface: no type of its own, three nodes: Global String, Text "hi" (constant 4), Constant (public, id 0)
  expected += [1, 0, 3, 20, 1, 2, 18, 2, 4, 8, 1, 0]
  // bodies: no further type; one part: no type of its own, no body
  expected += [0, 1, 0, 0]
  // constants: six, their offsets from 174, then each
  expected += [
    6,
    174,
    0,
    0,
    0,
    180,
    0,
    0,
    0,
    190,
    0,
    0,
    0,
    196,
    0,
    0,
    0,
    204,
    0,
    0,
    0,
    208,
    0,
    0,
    0,
  ]
  expected += [0, 4, 99, 111, 114, 101]
  expected += [0, 8, 103, 114, 101, 101, 116, 105, 110, 103]
  expected += [0, 4, 84, 121, 112, 101]
  expected += [0, 6, 83, 116, 114, 105, 110, 103]
  expected += [0, 2, 104, 105]
  expected += [0, 8, 83, 97, 121, 115, 32, 104, 105, 46]
  // texts: one definition: no local name, one doc (node 2, one line, constant 5), no comment
  expected += [1, 0, 1, 2, 1, 5, 0]
  assert bytes.len() == expected.len()
  mut index := 0
  while index < bytes.len() && index < expected.len() {
    if bytes[index] != expected[index] {
      print_line(f"byte {index}: {bytes[index]}, expected {expected[index]}")
    }
    assert bytes[index] == expected[index]
    index += 1
  }
}

/// a module of four hundred definitions is written and read back
test a_module_of_four_hundred_definitions_is_written_and_read_back {
  mut source := generator(31)
  mut definitions: List[Definition] = []
  mut index := 0
  while index < 400 {
    mut definitions.push(
      random_definition(mut source, depth: 2, conflicts: true),
    )
    index += 1
  }
  stored := stored_with(mut source, definitions)
  bytes := encode_module(stored) except []
  assert bytes.len() > 100000
  assert decode_file(bytes, path: sample_path()) == Ok(stored)
}
