//! The proof cache, `strata.proofs` (SPEC.md 8.7): a package's verdicts, each found for a definition's code hash and stamp under one prover's version, with the rung, the solver's core and the stamps of the origins the facts came from.
//!
//! The file, in the primitives of SPEC.md 4.1: the bytes `STRATA`, the format's version `2`, the kind `2`; the prover's version as `text`; a `list` of verdicts, each the definition's key as `text`, its code hash and its stamp as `hash`, the node and the part as `uint`, the verdict and the rung as `uint`, the core as a `list` of `text`, and the origins as a `list` of `text` and `hash`.

use core.interim.{read_bytes, write_bytes}
use facts.{OriginStamp, is_hash}

/// The verdict kinds a cache keeps, in the order of their numbers in the file.
pub type CachedKind =
  | CachedProven
  | CachedProvenIfItEnds
  | CachedRefuted
  | CachedFuzzed
  | CachedUnknown
  | CachedFailedProof

/// One obligation's verdict as kept: for which definition, code hash, stamp and node, by which rung (1 to 3, 0 for none), with the names of the facts the solver used and the stamp each origin had.
pub type CachedVerdict = {
  pub definition: String,
  pub code_hash: String where is_hash(it),
  pub stamp: String where is_hash(it),
  pub node: Int where it >= 0,
  pub part: Int where it >= 0,
  pub what: Int where it >= 0,
  pub named: String,
  pub kind: CachedKind,
  pub rung: Int where 0 <= it <= 3,
  pub core: List[String],
  pub origins: List[OriginStamp],
}

/// What a definition's verdicts were found with: its code hash, its stamp, and each thing its proofs read (a callee's contract or body, a type) with the hash that had. Every hash the same again means every verdict stands.
pub type CachedDefinition = {
  pub definition: String,
  pub code_hash: String where is_hash(it),
  pub stamp: String where is_hash(it),
  pub depends: List[OriginStamp],
}

/// A package's proof cache.
pub type ProofCache = {
  pub prover: String,
  pub verdicts: List[CachedVerdict],
  pub definitions: List[CachedDefinition],
}

/// Why bytes are not a proof cache.
pub type CacheError =
  | NotAProofCache
  | CutShort { pub at: Int }
  | NotCanonical { pub at: Int }
  | NotText { pub at: Int }
  | BytesLeftOver { pub at: Int }

/// What a cache gives for an obligation: its verdict as it stands, a proven verdict whose core is worth asking again with the origins that changed, or nothing.
pub type Lookup =
  | Reuse { pub entry: CachedVerdict }
  | Replay { pub entry: CachedVerdict, pub changed: List[String] }
  | Fresh { pub reason: String }

/// Bytes being read, and the offset reached.
type Reader = { bytes: List[Int], at: Int }

/// The version of this prover: a cache made by another is not read.
pub fn prover_version() -> String {
  "next-prover 3"
}

/// A cache with no verdict.
pub fn empty_cache(_prover: String) -> ProofCache {
  ProofCache { prover: _prover, verdicts: [], definitions: [] }
}

/// The number a verdict kind has in the file.
pub fn kind_number(_kind: CachedKind) -> Int where 0 <= it <= 5 {
  match _kind {
    CachedProven => 0,
    CachedProvenIfItEnds => 1,
    CachedRefuted => 2,
    CachedFuzzed => 3,
    CachedUnknown => 4,
    CachedFailedProof => 5,
  }
}

/// The verdict kind of a number.
fn kind_of(_number: Int) -> Option[CachedKind] {
  if _number == 0 {
    CachedProven
  } else if _number == 1 {
    CachedProvenIfItEnds
  } else if _number == 2 {
    CachedRefuted
  } else if _number == 3 {
    CachedFuzzed
  } else if _number == 4 {
    CachedUnknown
  } else if _number == 5 {
    CachedFailedProof
  } else {
    None
  }
}

/// The bytes every proof cache starts with: `STRATA`, the format's version, the kind.
fn file_start() -> List[Int] {
  [83, 84, 82, 65, 84, 65, 2, 2]
}

/// Adds a `uint`: 7 bits a byte, the low bits first, the high bit set on every byte but the last.
fn write_unsigned(mut out: List[Int], value: Int where it >= 0) {
  mut rest := value
  while rest >= 128
    decreases rest {
    mut out.push(rest % 128 + 128)
    rest /= 128
  }
  mut out.push(rest)
}

/// Adds a `text`: its length in bytes, then its bytes.
fn write_text(mut out: List[Int], text: String) {
  write_unsigned(mut out, value: text.byte_len())
  for byte in text.bytes() {
    mut out.push(Int(byte))
  }
}

/// The value of a hex digit's byte, or -1.
fn hex_value(_byte: Int) -> Int where -1 <= it <= 15 {
  if 48 <= _byte <= 57 {
    _byte - 48
  } else if 97 <= _byte <= 102 {
    _byte - 87
  } else {
    -1
  }
}

/// Adds a `hash`: the 16 bytes its hex digits write.
fn write_hash(mut out: List[Int], hash: String where is_hash(it)) {
  digits := hash.bytes()
  for place in 0..16 {
    if 2 * place + 1 < digits.len() {
      mut out.push(
        hex_value(Int(digits[2 * place])).max(0) * 16
          + hex_value(Int(digits[2 * place + 1])).max(0),
      )
    }
  }
}

/// The bytes of a proof cache.
pub fn encode(_cache: ProofCache) -> List[Int] {
  mut out := file_start()
  write_text(mut out, text: _cache.prover)
  write_unsigned(mut out, value: _cache.verdicts.len())
  for cached in _cache.verdicts {
    write_text(mut out, text: cached.definition)
    write_hash(mut out, hash: cached.code_hash)
    write_hash(mut out, hash: cached.stamp)
    write_unsigned(mut out, value: cached.node)
    write_unsigned(mut out, value: cached.part)
    write_unsigned(mut out, value: cached.what)
    write_text(mut out, text: cached.named)
    write_unsigned(mut out, value: kind_number(cached.kind))
    write_unsigned(mut out, value: cached.rung)
    write_unsigned(mut out, value: cached.core.len())
    for name in cached.core {
      write_text(mut out, text: name)
    }
    write_unsigned(mut out, value: cached.origins.len())
    for origin in cached.origins {
      write_text(mut out, text: origin.origin)
      write_hash(mut out, hash: origin.stamp)
    }
  }
  write_unsigned(mut out, value: _cache.definitions.len())
  for cached in _cache.definitions {
    write_text(mut out, text: cached.definition)
    write_hash(mut out, hash: cached.code_hash)
    write_hash(mut out, hash: cached.stamp)
    write_unsigned(mut out, value: cached.depends.len())
    for origin in cached.depends {
      write_text(mut out, text: origin.origin)
      write_hash(mut out, hash: origin.stamp)
    }
  }
  out
}

/// Reads a `uint`, refusing one that is cut, longer than 64 bits, or not in its shortest form.
fn read_unsigned(mut _reader: Reader) -> Result[Int, CacheError] {
  start := _reader.at
  mut value := 0
  mut scale := 1
  for count in 0..10 {
    if _reader.at >= _reader.bytes.len() {
      return CutShort { at: _reader.at }
    }
    byte := _reader.bytes[_reader.at]
    mut _reader.at += 1
    if byte < 0 || byte > 255 {
      return NotCanonical { at: start }
    }
    if byte < 128 {
      if byte == 0 && count > 0 {
        return NotCanonical { at: start }
      }
      value += byte * scale
      if value >= 18446744073709551616 {
        return NotCanonical { at: start }
      }
      return value
    }
    value += (byte - 128) * scale
    scale *= 128
  }
  NotCanonical { at: start }
}

/// The number of bytes of the UTF-8 sequence a byte starts, or 0 when it starts none.
fn sequence_length(_first: Int) -> Int where 0 <= it <= 4 {
  if _first < 128 {
    1
  } else if 194 <= _first <= 223 {
    2
  } else if 224 <= _first <= 239 {
    3
  } else if 240 <= _first <= 244 {
    4
  } else {
    0
  }
}

/// The least code point a UTF-8 sequence of a length may write.
fn least_of_length(_length: Int) -> Int {
  if _length == 2 {
    128
  } else if _length == 3 {
    2048
  } else if _length == 4 {
    65536
  } else {
    0
  }
}

/// Reads a `text`, refusing bytes that are not UTF-8 in its shortest form.
fn read_text(mut _reader: Reader) -> Result[String, CacheError] {
  length := read_unsigned(mut _reader)!
  start := _reader.at
  end := start + length
  if end > _reader.bytes.len() {
    return CutShort { at: start }
  }
  mut parts: List[String] = []
  mut at := start
  while at < end
    decreases end - at {
    first := _reader.bytes[at]
    count := sequence_length(first)
    if count == 0 || at + count > end {
      return NotText { at }
    }
    mut point := if count == 1 {
      first
    } else if count == 2 {
      first - 192
    } else if count == 3 {
      first - 224
    } else {
      first - 240
    }
    for offset in 1..count {
      next := _reader.bytes[at + offset]
      if next < 128 || next > 191 {
        return NotText { at }
      }
      point = point * 64 + next - 128
    }
    if point < least_of_length(count) {
      return NotText { at }
    }
    part := String.from_code_point(point) or { return NotText { at } }
    mut parts.push(part)
    at += count
  }
  mut _reader.at = end
  concat(parts)
}

/// Reads a `hash`: 16 bytes, as their hex digits.
fn read_hash(mut _reader: Reader) -> Result[String, CacheError] {
  start := _reader.at
  if start + 16 > _reader.bytes.len() {
    return CutShort { at: start }
  }
  digits := "0123456789abcdef"
  mut text := ""
  for place in start..start + 16 {
    byte := _reader.bytes[place]
    if byte < 0 || byte > 255 {
      return NotCanonical { at: place }
    }
    text = text
      + digits.slice(from: byte / 16, to: byte / 16 + 1)
      + digits.slice(from: byte % 16, to: byte % 16 + 1)
  }
  mut _reader.at = start + 16
  text
}

/// The proof cache these bytes are, or why they are none. Total on any bytes.
pub fn decode(_bytes: List[Int]) -> Result[ProofCache, CacheError] {
  start := file_start()
  if _bytes.len() < start.len() {
    return NotAProofCache
  }
  for place in 0..start.len() {
    if _bytes[place] != start[place] {
      return NotAProofCache
    }
  }
  mut reader := Reader { bytes: _bytes, at: start.len() }
  prover := read_text(mut reader)!
  count := read_unsigned(mut reader)!
  mut verdicts: List[CachedVerdict] = []
  for position in 0..count {
    definition := read_text(mut reader)!
    code_hash := read_hash(mut reader)!
    stamp := read_hash(mut reader)!
    node := read_unsigned(mut reader)!
    part := read_unsigned(mut reader)!
    what := read_unsigned(mut reader)!
    named := read_text(mut reader)!
    kind_at := reader.at
    kind := kind_of(read_unsigned(mut reader)!) or {
      return NotCanonical { at: kind_at }
    }
    rung := read_unsigned(mut reader)!
    if rung > 3 {
      return NotCanonical { at: kind_at }
    }
    core_count := read_unsigned(mut reader)!
    mut core: List[String] = []
    for each in 0..core_count {
      name := read_text(mut reader)!
      mut core.push(name)
    }
    origin_count := read_unsigned(mut reader)!
    mut origins: List[OriginStamp] = []
    for each in 0..origin_count {
      origin := read_text(mut reader)!
      origin_stamp := read_hash(mut reader)!
      mut origins.push(OriginStamp { origin, stamp: origin_stamp })
    }
    mut verdicts.push(
      CachedVerdict {
        definition,
        code_hash,
        stamp,
        node,
        part,
        what,
        named,
        kind,
        rung,
        core,
        origins,
      },
    )
  }
  definition_count := read_unsigned(mut reader)!
  mut definitions: List[CachedDefinition] = []
  for position in 0..definition_count {
    definition := read_text(mut reader)!
    code_hash := read_hash(mut reader)!
    stamp := read_hash(mut reader)!
    depend_count := read_unsigned(mut reader)!
    mut depends: List[OriginStamp] = []
    for each in 0..depend_count {
      origin := read_text(mut reader)!
      origin_stamp := read_hash(mut reader)!
      mut depends.push(OriginStamp { origin, stamp: origin_stamp })
    }
    mut definitions.push(
      CachedDefinition { definition, code_hash, stamp, depends },
    )
  }
  if reader.at != _bytes.len() {
    return BytesLeftOver { at: reader.at }
  }
  ProofCache { prover, verdicts, definitions }
}

/// The proof cache of the package folder at `folder`: an empty one when the file is absent, unreadable, or another prover's.
pub fn load(folder, prover: String) -> ProofCache {
  stored := read_bytes(folder + "/strata.proofs") except {
    return empty_cache(prover)
  }
  match decode([Int(byte) for byte in stored]) {
    Ok(cache) => if cache.prover == prover {
      cache
    } else {
      empty_cache(prover)
    },
    Err(_) => empty_cache(prover),
  }
}

/// Writes a package's proof cache beside its `strata.toml`.
pub fn save(folder: String, cache: ProofCache) -> Result[(), String] {
  mut bytes: List[u8] = []
  for byte in encode(cache) {
    mut bytes.push(u8(byte) except 0)
  }
  write_bytes(path: folder + "/strata.proofs", contents: bytes)
}

/// The entry kept for a definition's node.
pub fn entry_for(
  cache: ProofCache,
  definition: String,
  node, part: Int,
) -> Option[CachedVerdict] {
  cache.verdicts.find(
    cached -> cached.definition == definition
      && cached.node == node
      && cached.part == part,
  )
}

/// What the cache gives for an obligation of a definition with this code hash and stamp, whose facts come from `origins`.
pub fn look_up(
  cache: ProofCache,
  prover, definition, code_hash, stamp: String,
  node, part: Int,
  origins: List[OriginStamp],
) -> Lookup {
  if cache.prover != prover {
    return Fresh { reason: "the prover's version changed" }
  }
  entry := entry_for(cache, definition, node, part) or {
    return Fresh { reason: "no verdict is kept" }
  }
  if entry.code_hash == code_hash && entry.stamp == stamp {
    return Reuse { entry }
  }
  if entry.kind == CachedProven && entry.rung == 2 {
    changed := [now.origin for now in origins where !entry.origins.any(
      before -> before.origin == now.origin && before.stamp == now.stamp,
    )]
    return Replay { entry, changed }
  }
  Fresh { reason: "a stamp changed" }
}

/// Keeps a verdict, in place of the one kept for its definition's node.
pub fn record(mut cache: ProofCache, entry: CachedVerdict) {
  mut verdicts: List[CachedVerdict] = []
  for cached in cache.verdicts {
    if !(cached.definition == entry.definition
      && cached.node == entry.node
      && cached.part == entry.part) {
      mut verdicts.push(cached)
    }
  }
  mut verdicts.push(entry)
  mut cache.verdicts = verdicts
}

/// A cached verdict is used only for the code it was found for (SPEC.md 8.11, `cache_exact`).
law cache_exact(
  cache: ProofCache,
  prover, definition, code_hash, stamp: String,
  node, part: Int,
  origins: List[OriginStamp],
)
  holds match look_up(
    cache,
    prover,
    definition,
    code_hash,
    stamp,
    node,
    part,
    origins,
  ) {
    Reuse { entry } => entry.code_hash == code_hash
      && entry.stamp == stamp
      && cache.prover == prover
      && entry.definition == definition
      && entry.node == node
      && entry.part == part,
    _ => true,
  }

/// Only a verdict the solver proved is asked again by its core.
law replay_only_solver_proofs(
  cache: ProofCache,
  prover, definition, code_hash, stamp: String,
  node, part: Int,
  origins: List[OriginStamp],
)
  holds match look_up(
    cache,
    prover,
    definition,
    code_hash,
    stamp,
    node,
    part,
    origins,
  ) {
    Replay { entry, .. } => entry.kind == CachedProven && entry.rung == 2,
    _ => true,
  }

/// Reading a written cache gives the cache back.
law cache_round_trip(cache: ProofCache)
  holds decode(encode(cache)) == Ok(cache)

/// One cache has one encoding: bytes that decode are the encoding of what they decode to.
law cache_encoding_is_canonical(bytes: List[Int])
  holds match decode(bytes) {
    Ok(cache) => encode(cache) == bytes,
    Err(_) => true,
  }

/// A verdict just kept is the one found for its definition's node.
law recorded_is_found(cache: ProofCache, entry: CachedVerdict)
  holds {
    mut changed := cache
    record(cache: mut changed, entry)
    entry_for(
      cache: changed,
      definition: entry.definition,
      node: entry.node,
      part: entry.part,
    )
      == Some(entry)
  }
