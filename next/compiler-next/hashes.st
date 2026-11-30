//! The hashes and stamps of SPEC.md section 4.7: SHA-256 kept to 16 bytes,
//! over a definition's hashed form, which holds ids and keys and no name.

use tree.{Module, ModulePath, Definition, DefinitionForm, Trait, Id, Expression}

use bytes.{Byte, write_unsigned, write_bool, write_text, write_id}

use sha256.{sha256_of, hexadecimal}

use walk.{Node, DefinitionNode, ExpressionNode}

use nodes.{interface_children, bodies, declared_ids}

use node_writer.{Writer, hashed_writer, write_nodes, definition_tag}

use file_layout.{
  Hash,
  EntryHashes,
  EncodeError,
  DefinitionTexts,
  id_table,
  module_texts,
}

/// A hash as `strata` shows it: the hex of its first 8 bytes.
pub fn hash_text(_hash: Hash) -> String {
  hexadecimal(_hash[0..8])
}

/// The entry hashes of each definition of a module at `own`.
pub fn module_hashes(
  _own: ModulePath,
  _definitions: List[Definition],
) -> List[EntryHashes] {
  mut hashes: List[EntryHashes] = []
  for definition in _definitions {
    mut hashes.push(entry_hashes(_own, definition))
  }
  hashes
}

/// The two hashes a definition's entry stores.
pub fn entry_hashes(_own: ModulePath, _definition: Definition) -> EntryHashes {
  interface := interface_hash(_own, _definition)
  EntryHashes {
    interface_hash: interface,
    code_hash: code_hash_after(_own, _definition, interface),
  }
}

/// The hash of what other code relies on: `public`, the variant's tag and
/// the hashed interface part, for a definition of the module at `own`.
pub fn interface_hash(_own: ModulePath, _definition: Definition) -> Hash {
  mut buffer: List[Int] = []
  write_bool(mut buffer, _definition.public)
  write_unsigned(mut buffer, definition_tag(_definition))
  for byte in hashed_interface(_own, _definition) {
    mut buffer.push(byte)
  }
  hash_of(buffer)
}

/// The hashed form of a definition's interface part: its nodes in
/// postorder, bodies left out, every index written out in full.
pub fn hashed_interface(_own: ModulePath, _definition: Definition) -> List[Int] {
  mut writer := hashed_writer(_own)
  write_nodes(mut writer, DefinitionNode(_definition))
  writer.out
}

/// The hash of a buffer: the first 16 bytes of its SHA-256 digest.
pub fn hash_of(_buffer: List[Int]) -> Hash {
  digest := sha256_of(_buffer)
  mut hash: List[Byte] = []
  mut index := 0
  while index < 16
    invariant index >= 0 && index <= 16 && len(hash) == index {
    mut hash.push(digest[index])
    index += 1
  }
  hash
}

/// The code hash from an interface hash: of it and the hashed body part.
fn code_hash_after(
  _own: ModulePath,
  _definition: Definition,
  _interface: Hash,
) -> Hash {
  mut buffer: List[Int] = []
  write_hash(mut buffer, _interface)
  for byte in hashed_bodies(_own, _definition) {
    mut buffer.push(byte)
  }
  hash_of(buffer)
}

/// Adds a hash's bytes to a buffer.
pub fn write_hash(mut _out: List[Int], _hash: Hash) {
  for byte in _hash {
    mut _out.push(byte)
  }
}

/// The hashed form of a definition's body part: the list of its bodies,
/// each a list of nodes.
pub fn hashed_bodies(_own: ModulePath, _definition: Definition) -> List[Int] {
  mut writer := hashed_writer(_own)
  found := bodies(_definition)
  write_unsigned(mut writer.out, len(found))
  for body in found {
    write_nodes(mut writer, ExpressionNode(body))
  }
  writer.out
}

/// The hash of everything a reader of definition `index` sees: its code
/// hash, the names of the ids it declares, in `declared` order, and its
/// local names, docs and comments, each written out in full.
pub fn text_hash(
  _own: ModulePath,
  _module: Module,
  _index: Int,
) -> Result[Hash, EncodeError] {
  texts := module_texts(_module)!
  if _index < 0
    || _index >= len(_module.definitions)
    || _index >= len(texts) {
    return EncodeError { message: "no definition has this index" }
  }
  definition := _module.definitions[_index]
  table := id_table(_module.definitions)
  owner := table.positions.get(definition.id) or -1
  mut buffer: List[Int] = []
  write_hash(mut buffer, code_hash(_own, definition))
  mut named: List[Option[String]] = []
  mut place := 0
  while place < len(table.ids) && place < len(table.owners)
    invariant place >= 0 {
    id := table.ids[place]
    if table.owners[place] == owner && id > 0 && id < 4294967296 {
      mut named.push(_module.names.get(id))
    }
    place += 1
  }
  write_unsigned(mut buffer, len(named))
  for name in named {
    match name {
      Some(text) => {
        write_bool(mut buffer, true)
        write_text(mut buffer, text)
      },
      None => write_bool(mut buffer, false),
    }
  }
  write_texts_in_full(mut buffer, texts[_index])
  hash_of(buffer)
}

/// The hash of everything a definition does: of its interface hash and its
/// hashed body part.
pub fn code_hash(_own: ModulePath, _definition: Definition) -> Hash {
  code_hash_after(_own, _definition, interface_hash(_own, _definition))
}

/// Writes a definition's texts with each string written out.
fn write_texts_in_full(mut _buffer: List[Int], _texts: DefinitionTexts) {
  write_unsigned(mut _buffer, len(_texts.local_names))
  for named in _texts.local_names {
    write_count(mut _buffer, named.node)
    write_text(mut _buffer, named.name)
  }
  write_unsigned(mut _buffer, len(_texts.docs))
  for doc in _texts.docs {
    write_count(mut _buffer, doc.node)
    write_unsigned(mut _buffer, len(doc.lines))
    for line in doc.lines {
      write_text(mut _buffer, line)
    }
  }
  write_unsigned(mut _buffer, len(_texts.comments))
  for comment in _texts.comments {
    write_count(mut _buffer, comment.node)
    write_unsigned(mut _buffer, len(comment.lines))
    for line in comment.lines {
      write_text(mut _buffer, line)
    }
  }
}

/// Writes a node index as a `uint`; 0 for one that fits none.
fn write_count(mut _buffer: List[Int], _value: Int) {
  if _value >= 0 && _value < 18446744073709551616 {
    write_unsigned(mut _buffer, _value)
  } else {
    mut _buffer.push(0)
  }
}

/// A stamp: the hash of a definition's dependencies' hashes, one after
/// another, in their order.
pub fn stamp_of(_dependencies: List[Hash]) -> Hash {
  mut buffer: List[Int] = []
  for hash in _dependencies {
    write_hash(mut buffer, hash)
  }
  hash_of(buffer)
}

/// The hash of one part of a definition, for a dependency on that part
/// alone: of the hashed form of the node that declares `id` (a member, a
/// field, a parameter, a method), or of a trait's model. None when the
/// definition's interface declares no such id.
pub fn part_hash(_own: ModulePath, _definition: Definition, _id: Id) -> Option[Hash] {
  match find_part(DefinitionNode(_definition), _id) {
    Some(part) => {
      mut writer := hashed_writer(_own)
      write_nodes(mut writer, part)
      hash_of(writer.out)
    },
    None => None,
  }
}

/// The node at or below `node` that declares `id`: the first in postorder.
/// A trait's model is found as its type.
fn find_part(_node: Node, _id: Id) -> Option[Node] {
  for child in interface_children(_node) {
    match find_part(child, _id) {
      Some(found) => return found,
      None => (),
    }
  }
  match _node {
    DefinitionNode(definition) => match definition.form {
      Trait { models, .. } => {
        for model in models {
          if model.id == _id {
            return ExpressionNode(model._type)
          }
        }
      },
      _ => (),
    },
    _ => (),
  }
  if declared_ids(_node).contains(_id) {
    _node
  } else {
    None
  }
}
