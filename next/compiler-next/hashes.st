//! The hashes and stamps of SPEC.md section 4.7: SHA-256 kept to 16 bytes,
//! over a definition's hashed form, which holds ids and keys and no name.

use tree.{Module, ModulePath, Definition, Trait, Id}
use bytes.{Byte, write_unsigned, write_bool, write_text}
use sha256.{sha256_of, hexadecimal}
use walk.{Node, DefinitionNode, ExpressionNode}
use nodes.{interface_children, bodies, declared_ids}
use node_writer.{hashed_writer, write_nodes, definition_tag}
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
  own: ModulePath,
  definitions: List[Definition],
) -> List[EntryHashes] {
  mut hashes: List[EntryHashes] = []
  for definition in definitions {
    mut hashes.push(entry_hashes(own, definition))
  }
  hashes
}

/// The two hashes a definition's entry stores.
pub fn entry_hashes(own: ModulePath, definition: Definition) -> EntryHashes {
  interface := interface_hash(own, definition)
  EntryHashes {
    interface_hash: interface,
    code_hash: code_hash_after(own, definition, interface),
  }
}

/// The hash of what other code relies on: `public`, the variant's tag and
/// the hashed interface part, for a definition of the module at `own`.
pub fn interface_hash(own: ModulePath, definition: Definition) -> Hash {
  mut buffer: List[Int] = []
  write_bool(out: mut buffer, value: definition.public)
  write_unsigned(out: mut buffer, value: definition_tag(definition))
  for byte in hashed_interface(own, definition) {
    mut buffer.push(byte)
  }
  hash_of(buffer)
}

/// The hashed form of a definition's interface part: its nodes in
/// postorder, bodies left out, every index written out in full.
pub fn hashed_interface(own: ModulePath, definition: Definition) -> List[Int] {
  mut writer := hashed_writer(own)
  write_nodes(mut writer, root: DefinitionNode(definition))
  writer.out
}

/// The hash of a buffer: the first 16 bytes of its SHA-256 digest.
pub fn hash_of(_buffer: List[Int]) -> Hash {
  digest := sha256_of(_buffer)
  mut hash: List[Byte] = []
  mut index := 0
  while index < 16
    invariant index >= 0 && index <= 16 && hash.len() == index {
    mut hash.push(digest[index])
    index += 1
  }
  hash
}

/// The code hash from an interface hash: of it and the hashed body part.
fn code_hash_after(
  own: ModulePath,
  definition: Definition,
  interface: Hash,
) -> Hash {
  mut buffer: List[Int] = []
  write_hash(out: mut buffer, hash: interface)
  for byte in hashed_bodies(own, definition) {
    mut buffer.push(byte)
  }
  hash_of(buffer)
}

/// Adds a hash's bytes to a buffer.
pub fn write_hash(mut out: List[Int], hash: Hash) {
  for byte in hash {
    mut out.push(byte)
  }
}

/// The hashed form of a definition's body part: the list of its bodies,
/// each a list of nodes.
pub fn hashed_bodies(own: ModulePath, definition: Definition) -> List[Int] {
  mut writer := hashed_writer(own)
  found := bodies(definition)
  write_unsigned(out: mut writer.out, value: found.len())
  for body in found {
    write_nodes(mut writer, root: ExpressionNode(body))
  }
  writer.out
}

/// The hash of everything a reader of definition `index` sees: its code
/// hash, the names of the ids it declares, in `declared` order, and its
/// local names, docs and comments, each written out in full.
pub fn text_hash(
  own: ModulePath,
  module: Module,
  index: Int,
) -> Result[Hash, EncodeError] {
  texts := module_texts(module)!
  if index < 0 || index >= module.definitions.len() || index >= texts.len() {
    return EncodeError { message: "no definition has this index" }
  }
  definition := module.definitions[index]
  table := id_table(module.definitions)
  owner := table.positions.get(definition.id) or -1
  mut buffer: List[Int] = []
  write_hash(out: mut buffer, hash: code_hash(own, definition))
  mut named: List[Option[String]] = []
  mut place := 0
  while place < table.ids.len() && place < table.owners.len()
    invariant place >= 0 {
    id := table.ids[place]
    if table.owners[place] == owner && id > 0 && id < 4294967296 {
      mut named.push(module.names.get(id))
    }
    place += 1
  }
  write_unsigned(out: mut buffer, value: named.len())
  for name in named {
    match name {
      Some(text) => {
        write_bool(out: mut buffer, value: true)
        write_text(out: mut buffer, text)
      },
      None => write_bool(out: mut buffer, value: false),
    }
  }
  write_texts_in_full(mut buffer, texts: texts[index])
  hash_of(buffer)
}

/// The hash of everything a definition does: of its interface hash and its
/// hashed body part.
pub fn code_hash(own: ModulePath, definition: Definition) -> Hash {
  code_hash_after(own, definition, interface: interface_hash(own, definition))
}

/// Writes a definition's texts with each string written out.
fn write_texts_in_full(mut buffer: List[Int], texts: DefinitionTexts) {
  write_unsigned(out: mut buffer, value: texts.local_names.len())
  for named in texts.local_names {
    write_count(mut buffer, value: named.node)
    write_text(out: mut buffer, text: named.name)
  }
  write_unsigned(out: mut buffer, value: texts.docs.len())
  for doc in texts.docs {
    write_count(mut buffer, value: doc.node)
    write_unsigned(out: mut buffer, value: doc.lines.len())
    for line in doc.lines {
      write_text(out: mut buffer, text: line)
    }
  }
  write_unsigned(out: mut buffer, value: texts.comments.len())
  for comment in texts.comments {
    write_count(mut buffer, value: comment.node)
    write_unsigned(out: mut buffer, value: comment.lines.len())
    for line in comment.lines {
      write_text(out: mut buffer, text: line)
    }
  }
}

/// Writes a node index as a `uint`; 0 for one that fits none.
fn write_count(mut buffer: List[Int], value: Int) {
  if value >= 0 && value < 18446744073709551616 {
    write_unsigned(out: mut buffer, value)
  } else {
    mut buffer.push(0)
  }
}

/// A stamp: the hash of a definition's dependencies' hashes, one after
/// another, in their order.
pub fn stamp_of(_dependencies: List[Hash]) -> Hash {
  mut buffer: List[Int] = []
  for hash in _dependencies {
    write_hash(out: mut buffer, hash)
  }
  hash_of(buffer)
}

/// The hash of one part of a definition, for a dependency on that part
/// alone: of the hashed form of the node that declares `id` (a member, a
/// field, a parameter, a method), or of a trait's model. None when the
/// definition's interface declares no such id.
pub fn part_hash(
  own: ModulePath,
  definition: Definition,
  id: Id,
) -> Option[Hash] {
  match find_part(node: DefinitionNode(definition), id) {
    Some(part) => {
      mut writer := hashed_writer(own)
      write_nodes(mut writer, root: part)
      hash_of(writer.out)
    },
    None => None,
  }
}

/// The node at or below `node` that declares `id`: the first in postorder.
/// A trait's model is found as its type.
fn find_part(node: Node, id: Id) -> Option[Node] {
  for child in interface_children(node) {
    match find_part(node: child, id) {
      Some(found) => return found,
      None => (),
    }
  }
  match node {
    DefinitionNode(definition) => match definition.form {
      Trait { models, .. } => {
        for model in models {
          if model.id == id {
            return ExpressionNode(model.type_)
          }
        }
      },
      _ => (),
    },
    _ => (),
  }
  if declared_ids(node).contains(id) {
    node
  } else {
    None
  }
}
