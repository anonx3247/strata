//! The files beside a module file (SPEC.md section 4.8): the proof cache
//! `strata.proofs` (section 8.7) and a certificate (section 8.8). Their
//! layout only: neither enters any hash.

use tree.{Key, ModulePath, NodeIndex}
use bytes.{
  Byte,
  DecodeError,
  write_unsigned,
  write_text,
  write_id,
  read_unsigned,
  read_text,
  read_id,
  as_bytes,
  as_buffer,
}
use file_layout.Hash

/// A package's proof cache: the prover's version and its verdicts.
pub type ProofCache = { pub prover: String, pub verdicts: List[CachedVerdict] }

/// One obligation's verdict in the proof cache: found for a definition's
/// code hash and stamp, at a node, with the names of the facts the solver
/// used.
pub type CachedVerdict = {
  pub code_hash: Hash,
  pub stamp: Hash,
  pub node: NodeIndex,
  pub verdict: Verdict,
  pub rung: Rung,
  pub facts: List[String],
}

/// What `verify` found for one obligation (section 8.2).
pub type Verdict =
  | Proven
  | ProvenIfItEnds
  | Refuted
  | Fuzzed
  | Unknown
  | FailedProof

/// The rung that gave a verdict: 1 to 3, or 0 for none.
pub type Rung = Int where it >= 0 && it <= 3

/// A certificate: the executable's SHA-256, the compiler's version and
/// hash, the code hash of every definition compiled, and the proofs.
pub type Certificate = {
  pub executable: List[Byte] where it.len() == 32,
  pub compiler_version: String,
  pub compiler_hash: Hash,
  pub definitions: List[Hash],
  pub proofs: List[CertifiedProof],
}

/// One obligation's proof: the definition's code hash, the node, the
/// evidence.
pub type CertifiedProof = {
  pub code_hash: Hash,
  pub node: NodeIndex,
  pub evidence: Evidence,
}

/// What a certificate holds for a proven obligation, by the rung that
/// proved it: nothing, the facts the solver used, or the kernel's term.
pub type Evidence =
  | Static
  | Solver { pub facts: List[Fact] }
  | Kernel { pub term: List[Byte] }

/// A fact the solver used: where it comes from, the stamp it had, and the
/// hash of its term.
pub type Fact = { pub origin: Key, pub stamp: Hash, pub term: Hash }

/// A buffer being read and the offset reached.
type Cursor = { bytes: List[Int], at: Int }

/// The bytes of a proof cache.
pub fn encode_proof_cache(_cache: ProofCache) -> List[Byte] {
  as_bytes(proof_cache_buffer(_cache))
}

/// A proof cache as a buffer.
fn proof_cache_buffer(_cache: ProofCache) -> List[Int] {
  mut out := file_start(proof_cache_kind())
  write_text(mut out, text: _cache.prover)
  write_unsigned(mut out, value: _cache.verdicts.len())
  for cached in _cache.verdicts {
    write_raw(mut out, content: cached.code_hash)
    write_raw(mut out, content: cached.stamp)
    write_unsigned(mut out, value: cached.node)
    write_unsigned(mut out, value: verdict_position(cached.verdict))
    write_unsigned(mut out, value: cached.rung)
    write_unsigned(mut out, value: cached.facts.len())
    for fact in cached.facts {
      write_text(mut out, text: fact)
    }
  }
  out
}

/// The start of a file of a kind: `STRATA`, version 2, the kind.
fn file_start(_kind: Int where it >= 0 && it < 128) -> List[Int] {
  [83, 84, 82, 65, 84, 65, 2, _kind]
}

/// The kind of a proof cache's file.
pub fn proof_cache_kind() -> Int {
  2
}

/// Adds fixed bytes to a buffer.
fn write_raw(mut out: List[Int], content: List[Byte]) {
  for byte in content {
    mut out.push(byte)
  }
}

/// A verdict's position among its type's members.
fn verdict_position(_verdict: Verdict) -> Int where it >= 0 && it <= 5 {
  match _verdict {
    Proven => 0,
    ProvenIfItEnds => 1,
    Refuted => 2,
    Fuzzed => 3,
    Unknown => 4,
    FailedProof => 5,
  }
}

/// The bytes of a certificate.
pub fn encode_certificate(_certificate: Certificate) -> List[Byte] {
  as_bytes(certificate_buffer(_certificate))
}

/// A certificate as a buffer.
fn certificate_buffer(_certificate: Certificate) -> List[Int] {
  mut out := file_start(certificate_kind())
  write_raw(mut out, content: _certificate.executable)
  write_text(mut out, text: _certificate.compiler_version)
  write_raw(mut out, content: _certificate.compiler_hash)
  write_unsigned(mut out, value: _certificate.definitions.len())
  for hash in _certificate.definitions {
    write_raw(mut out, content: hash)
  }
  write_unsigned(mut out, value: _certificate.proofs.len())
  for proof in _certificate.proofs {
    write_raw(mut out, content: proof.code_hash)
    write_unsigned(mut out, value: proof.node)
    match proof.evidence {
      Static => write_unsigned(mut out, value: 0),
      Solver { facts } => {
        write_unsigned(mut out, value: 1)
        write_unsigned(mut out, value: facts.len())
        for fact in facts {
          write_text(mut out, text: fact.origin.module.package)
          write_unsigned(mut out, value: fact.origin.module.path.len())
          for part in fact.origin.module.path {
            write_text(mut out, text: part)
          }
          write_id(mut out, id: fact.origin.id)
          write_raw(mut out, content: fact.stamp)
          write_raw(mut out, content: fact.term)
        }
      },
      Kernel { term } => {
        write_unsigned(mut out, value: 2)
        write_unsigned(mut out, value: term.len())
        write_raw(mut out, content: term)
      },
    }
  }
  out
}

/// The kind of a certificate's file, after the magic and the version.
pub fn certificate_kind() -> Int {
  1
}

/// The proof cache a file holds. Total; a file is accepted only when it is
/// what `encode_proof_cache` writes for its cache.
pub fn decode_proof_cache(_bytes: List[Byte]) -> Result[ProofCache, DecodeError]
  ensures match it {
    Ok(cache) => proof_cache_buffer(cache) == as_buffer(_bytes),
    Err(_) => true,
  } {
  buffer := as_buffer(_bytes)
  match parse_proof_cache(buffer) {
    Err(problem) => problem,
    Ok(cache) => if proof_cache_buffer(cache) == buffer {
      cache
    } else {
      DecodeError { position: 0, message: "the file is not in its one form" }
    },
  }
}

/// Reads a proof cache without checking its form.
fn parse_proof_cache(_bytes: List[Int]) -> Result[ProofCache, DecodeError] {
  mut cursor := open_file(bytes: _bytes, kind: proof_cache_kind())!
  prover := take_text(mut cursor)!
  count := take(mut cursor)!
  mut verdicts: List[CachedVerdict] = []
  mut index := 0
  while index < count {
    code_hash := take_hash(mut cursor)!
    stamp := take_hash(mut cursor)!
    node := take_node(mut cursor)!
    position := take(mut cursor)!
    verdict: Verdict = if position == 0 {
      Proven
    } else if position == 1 {
      ProvenIfItEnds
    } else if position == 2 {
      Refuted
    } else if position == 3 {
      Fuzzed
    } else if position == 4 {
      Unknown
    } else if position == 5 {
      FailedProof
    } else {
      return DecodeError {
        position: cursor.at,
        message: "a verdict is past its type's members",
      }
    }
    rung := take(mut cursor)!
    if rung < 0 || rung > 3 {
      return DecodeError { position: cursor.at, message: "a rung is past 3" }
    }
    fact_count := take(mut cursor)!
    mut facts: List[String] = []
    mut place := 0
    while place < fact_count {
      mut facts.push(take_text(mut cursor)!)
      place += 1
    }
    mut verdicts.push(
      CachedVerdict { code_hash, stamp, node, verdict, rung, facts },
    )
    index += 1
  }
  if cursor.at != _bytes.len() {
    return DecodeError {
      position: cursor.at,
      message: "the file does not end after its last verdict",
    }
  }
  ProofCache { prover, verdicts }
}

/// Checks the start of a file of a kind and gives a cursor after it.
fn open_file(bytes: List[Int], kind: Int) -> Result[Cursor, DecodeError] {
  start := [83, 84, 82, 65, 84, 65, 2, kind]
  mut index := 0
  while index < 8
    invariant index >= 0 {
    if index >= bytes.len() || bytes[index] != start[index] {
      return DecodeError {
        position: index,
        message: "the file does not start as a file of its kind",
      }
    }
    index += 1
  }
  Cursor { bytes, at: 8 }
}

/// Reads a `text`.
fn take_text(mut _cursor: Cursor) -> Result[String, DecodeError] {
  read := read_text(bytes: _cursor.bytes, at: _cursor.at)!
  mut _cursor.at = read.next
  read.value
}

/// Reads a `uint`.
fn take(mut _cursor: Cursor) -> Result[Int, DecodeError] {
  read := read_unsigned(bytes: _cursor.bytes, at: _cursor.at)!
  mut _cursor.at = read.next
  read.value
}

/// Reads a hash.
fn take_hash(mut _cursor: Cursor) -> Result[Hash, DecodeError] {
  content := take_raw(cursor: mut _cursor, count: 16)!
  if content.len() != 16 {
    return DecodeError {
      position: _cursor.at,
      message: "a hash is not 16 bytes",
    }
  }
  content
}

/// Reads `count` bytes.
fn take_raw(
  mut cursor: Cursor,
  count: Int where it >= 0,
) -> Result[List[Byte], DecodeError] {
  mut content: List[Byte] = []
  mut index := 0
  while index < count
    invariant index >= 0 && index <= count && content.len() == index {
    place := cursor.at + index
    if place < 0 || place >= cursor.bytes.len() {
      return DecodeError {
        position: cursor.at,
        message: "bytes run past the end of the file",
      }
    }
    byte := cursor.bytes[place]
    if byte < 0 || byte > 255 {
      return DecodeError { position: place, message: "a value is not a byte" }
    }
    mut content.push(byte)
    index += 1
  }
  mut cursor.at += count
  content
}

/// Reads a node index.
fn take_node(mut _cursor: Cursor) -> Result[NodeIndex, DecodeError] {
  node := take(mut _cursor)!
  if node < 0 || node >= 4294967296 {
    return DecodeError {
      position: _cursor.at,
      message: "a node index does not fit 32 bits",
    }
  }
  node
}

/// The certificate a file holds. Total; a file is accepted only when it is
/// what `encode_certificate` writes for its certificate.
pub fn decode_certificate(
  _bytes: List[Byte],
) -> Result[Certificate, DecodeError]
  ensures match it {
    Ok(certificate) => certificate_buffer(certificate) == as_buffer(_bytes),
    Err(_) => true,
  } {
  buffer := as_buffer(_bytes)
  match parse_certificate(buffer) {
    Err(problem) => problem,
    Ok(certificate) => if certificate_buffer(certificate) == buffer {
      certificate
    } else {
      DecodeError { position: 0, message: "the file is not in its one form" }
    },
  }
}

/// Reads a certificate without checking its form.
fn parse_certificate(_bytes: List[Int]) -> Result[Certificate, DecodeError] {
  mut cursor := open_file(bytes: _bytes, kind: certificate_kind())!
  executable := take_raw(mut cursor, count: 32)!
  if executable.len() != 32 {
    return DecodeError {
      position: cursor.at,
      message: "the executable's hash is not 32 bytes",
    }
  }
  compiler_version := take_text(mut cursor)!
  compiler_hash := take_hash(mut cursor)!
  definition_count := take(mut cursor)!
  mut definitions: List[Hash] = []
  mut index := 0
  while index < definition_count {
    mut definitions.push(take_hash(mut cursor)!)
    index += 1
  }
  proof_count := take(mut cursor)!
  mut proofs: List[CertifiedProof] = []
  index = 0
  while index < proof_count {
    code_hash := take_hash(mut cursor)!
    node := take_node(mut cursor)!
    tag := take(mut cursor)!
    mut evidence := Static
    if tag == 1 {
      fact_count := take(mut cursor)!
      mut facts: List[Fact] = []
      mut place := 0
      while place < fact_count {
        package := take_text(mut cursor)!
        part_count := take(mut cursor)!
        mut path: List[String] = []
        mut part := 0
        while part < part_count {
          mut path.push(take_text(mut cursor)!)
          part += 1
        }
        id := read_id(bytes: cursor.bytes, at: cursor.at)!
        mut cursor.at = id.next
        stamp := take_hash(mut cursor)!
        term := take_hash(mut cursor)!
        mut facts.push(
          Fact {
            origin: Key { module: ModulePath { package, path }, id: id.value },
            stamp,
            term,
          },
        )
        place += 1
      }
      evidence = Solver { facts }
    } else if tag == 2 {
      length := take(mut cursor)!
      if length < 0 || length > _bytes.len() - cursor.at {
        return DecodeError {
          position: cursor.at,
          message: "a length runs past the end of the file",
        }
      }
      term := take_raw(mut cursor, count: length)!
      evidence = Kernel { term }
    } else if tag != 0 {
      return DecodeError {
        position: cursor.at,
        message: "a proof's evidence is past its type's members",
      }
    }
    mut proofs.push(CertifiedProof { code_hash, node, evidence })
    index += 1
  }
  if cursor.at != _bytes.len() {
    return DecodeError {
      position: cursor.at,
      message: "the file does not end after its last proof",
    }
  }
  Certificate {
    executable,
    compiler_version,
    compiler_hash,
    definitions,
    proofs,
  }
}

/// Sixteen bytes that follow from a number.
fn sample_hash(_seed: Int where it >= 0) -> Hash {
  mut hash: List[Byte] = []
  mut index := 0
  while index < 16
    invariant index >= 0 && index <= 16 && hash.len() == index {
    mut hash.push((_seed * 31 + index * 7) % 256)
    index += 1
  }
  hash
}

/// a proof cache is read back the same
test a_proof_cache_is_read_back_the_same {
  cache := ProofCache {
    prover: "z3 4.13",
    verdicts: [
      CachedVerdict {
        code_hash: sample_hash(1),
        stamp: sample_hash(2),
        node: 14,
        verdict: Proven,
        rung: 2,
        facts: ["requires of area", "len grows"],
      },
      CachedVerdict {
        code_hash: sample_hash(3),
        stamp: sample_hash(4),
        node: 0,
        verdict: Refuted,
        rung: 0,
        facts: [],
      },
      CachedVerdict {
        code_hash: sample_hash(3),
        stamp: sample_hash(4),
        node: 900,
        verdict: ProvenIfItEnds,
        rung: 3,
        facts: [],
      },
    ],
  }
  bytes := encode_proof_cache(cache)
  assert decode_proof_cache(bytes) == Ok(cache)
  assert decode_proof_cache(bytes[0..bytes.len() - 1]) is Err(_)
  assert decode_proof_cache(bytes + [0]) is Err(_)
  assert decode_certificate(bytes) is Err(_)
  assert decode_proof_cache(
    encode_proof_cache(ProofCache { prover: "", verdicts: [] }),
  )
    == Ok(ProofCache { prover: "", verdicts: [] })
}

/// a certificate is read back the same
test a_certificate_is_read_back_the_same {
  certificate := Certificate {
    executable: sample_hash(5) + sample_hash(6),
    compiler_version: "0.1.0",
    compiler_hash: sample_hash(7),
    definitions: [sample_hash(8), sample_hash(9)],
    proofs: [
      CertifiedProof { code_hash: sample_hash(8), node: 3, evidence: Static },
      CertifiedProof {
        code_hash: sample_hash(8),
        node: 5,
        evidence: Solver {
          facts: [
            Fact {
              origin: Key {
                module: ModulePath { package: "core", path: ["ops"] },
                id: 77,
              },
              stamp: sample_hash(10),
              term: sample_hash(11),
            },
          ],
        },
      },
      CertifiedProof {
        code_hash: sample_hash(9),
        node: 1,
        evidence: Kernel { term: [1, 2, 3, 255] },
      },
    ],
  }
  bytes := encode_certificate(certificate)
  assert bytes[0..8] == [83, 84, 82, 65, 84, 65, 2, 1]
  assert decode_certificate(bytes) == Ok(certificate)
  assert decode_certificate(bytes[0..bytes.len() - 1]) is Err(_)
  assert decode_certificate(bytes + [0]) is Err(_)
  assert decode_proof_cache(bytes) is Err(_)
}
