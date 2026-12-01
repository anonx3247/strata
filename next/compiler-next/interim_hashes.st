//! Stand-ins for `hashes.code_hash` and `hashes.interface_hash`, which the LLVM backend does not build yet (`bytes.write_all` states an `ensures` with `old`). Each is the SHA-256, kept to 16 bytes, of the definition's nodes as `dump` writes them without names. That text leaves out some of a node (a decimal's digits), so these are no keys for a kept verdict: while they stand in, `verify` neither reads nor writes `strata.proofs`.

use tree.{Module, ModulePath, Definition, TypeDefinition}

use dump.{definition_lines}

use sha256.{sha256_of, hexadecimal}

use bytes.{text_bytes}

/// A module with no name table: what `definition_lines` needs of one.
fn nameless() -> Module {
  Module { doc: [], imports: [], definitions: [], names: Dict {}, local_names: Dict {}, docs: Dict {}, comments: Dict {} }
}

/// The hash of a definition's nodes, as 32 hex digits.
pub fn interim_code_hash(_path: ModulePath, _definition: Definition) -> String {
  mut buffer: List[Int] = text_bytes(join(_path.path, "."))
  for line in definition_lines(Dict {}, _path, nameless(), _definition) {
    for byte in text_bytes(line) {
      mut buffer.push(byte)
    }
    mut buffer.push(10)
  }
  hexadecimal(sha256_of(buffer).take(16))
}

/// The hash of what other code relies on of a definition. Interim: the same as its code hash, but for a type, whose every node is its interface.
pub fn interim_interface_hash(_path: ModulePath, _definition: Definition) -> String {
  match _definition.form {
    TypeDefinition { .. } => interim_code_hash(_path, _definition),
    _ => interim_code_hash(_path, _definition),
  }
}

/// The stamp of a definition: the hash of its dependencies' hashes, in order.
pub fn interim_stamp(_dependencies: List[String]) -> String {
  hexadecimal(sha256_of(text_bytes(join(_dependencies, ","))).take(16))
}
