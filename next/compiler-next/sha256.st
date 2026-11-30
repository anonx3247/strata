//! SHA-256 (FIPS 180-4) over byte lists, in whole-number arithmetic.

use bytes.{Byte, as_buffer}

/// The 32 bytes of a SHA-256 digest.
pub type Digest = List[Byte]
  where len(it) == 32

/// The eight working words of the hash.
type State = {
  a: Word,
  b: Word,
  c: Word,
  d: Word,
  e: Word,
  f: Word,
  g: Word,
  h: Word,
}

/// A 32-bit word.
pub type Word = Int
  where it >= 0 && it < 4294967296

/// The SHA-256 digest of a message.
pub fn sha256(_message: List[Byte]) -> Digest {
  sha256_of(as_buffer(_message))
}

/// The SHA-256 digest of a buffer, each element taken modulo 256.
pub fn sha256_of(_message: List[Int]) -> Digest {
  total := padded_length(len(_message))
  mut state := State {
    a: 1779033703,
    b: 3144134277,
    c: 1013904242,
    d: 2773480762,
    e: 1359893119,
    f: 2600822924,
    g: 528734635,
    h: 1541459225,
  }
  constants := round_constants()
  mut offset := 0
  while offset < total {
    state = compress(state, constants, _message, total, offset)
    offset += 64
  }
  word_bytes(state.a)
    + word_bytes(state.b)
    + word_bytes(state.c)
    + word_bytes(state.d)
    + word_bytes(state.e)
    + word_bytes(state.f)
    + word_bytes(state.g)
    + word_bytes(state.h)
}

/// The length of a message of `length` bytes once padded: the next multiple
/// of 64 that leaves room for the `80` byte and the 8 bytes of the length.
fn padded_length(_length: Int where it >= 0) -> Int where it >= 64 {
  ((_length + 8) / 64 + 1) * 64
}

/// The round constants: the first 32 bits of the fractional parts of the
/// cube roots of the first 64 primes.
fn round_constants() -> List[Word] where len(it) == 64 {
  [
    1116352408,
    1899447441,
    3049323471,
    3921009573,
    961987163,
    1508970993,
    2453635748,
    2870763221,
    3624381080,
    310598401,
    607225278,
    1426881987,
    1925078388,
    2162078206,
    2614888103,
    3248222580,
    3835390401,
    4022224774,
    264347078,
    604807628,
    770255983,
    1249150122,
    1555081692,
    1996064986,
    2554220882,
    2821834349,
    2952996808,
    3210313671,
    3336571891,
    3584528711,
    113926993,
    338241895,
    666307205,
    773529912,
    1294757372,
    1396182291,
    1695183700,
    1986661051,
    2177026350,
    2456956037,
    2730485921,
    2820302411,
    3259730800,
    3345764771,
    3516065817,
    3600352804,
    4094571909,
    275423344,
    430227734,
    506948616,
    659060556,
    883997877,
    958139571,
    1322822218,
    1537002063,
    1747873779,
    1955562222,
    2024104815,
    2227730452,
    2361852424,
    2428436474,
    2756734187,
    3204031479,
    3329325298,
  ]
}

/// The state after the 64-byte block at `offset` of the padded message.
fn compress(
  _state: State,
  _constants: List[Word] where len(it) == 64,
  _message: List[Int],
  _total: Int,
  _offset: Int,
) -> State {
  mut schedule: List[Word] = []
  mut index := 0
  while index < 16
    invariant index >= 0 && len(schedule) == index {
    mut schedule.push(block_word(_message, _total, _offset + 4 * index))
    index += 1
  }
  while index < 64
    invariant index >= 16 && len(schedule) == index {
    early := schedule[index - 15]
    late := schedule[index - 2]
    low := (rotate_right(early, 7) ^ rotate_right(early, 18) ^ early >> 3) % 4294967296
    high := (rotate_right(late, 17) ^ rotate_right(late, 19) ^ late >> 10) % 4294967296
    value := (schedule[index - 16] + low + schedule[index - 7] + high) % 4294967296
    mut schedule.push(
      value,
    )
    index += 1
  }
  mut a: Word = _state.a
  mut b: Word = _state.b
  mut c: Word = _state.c
  mut d: Word = _state.d
  mut e: Word = _state.e
  mut f: Word = _state.f
  mut g: Word = _state.g
  mut h: Word = _state.h
  mut round := 0
  while round < 64
    invariant round >= 0 && len(schedule) == 64 {
    mixed := (rotate_right(e, 6) ^ rotate_right(e, 11) ^ rotate_right(e, 25)) % 4294967296
    choice := (e & f ^ 4294967295 - e & g) % 4294967296
    first := (h + mixed + choice + _constants[round] + schedule[round]) % 4294967296
    turned := (rotate_right(a, 2) ^ rotate_right(a, 13) ^ rotate_right(a, 22)) % 4294967296
    majority := (a & b ^ a & c ^ b & c) % 4294967296
    second := (turned + majority) % 4294967296
    h = g
    g = f
    f = e
    e = (d + first) % 4294967296
    d = c
    c = b
    b = a
    a = (first + second) % 4294967296
    round += 1
  }
  State {
    a: (_state.a + a) % 4294967296,
    b: (_state.b + b) % 4294967296,
    c: (_state.c + c) % 4294967296,
    d: (_state.d + d) % 4294967296,
    e: (_state.e + e) % 4294967296,
    f: (_state.f + f) % 4294967296,
    g: (_state.g + g) % 4294967296,
    h: (_state.h + h) % 4294967296,
  }
}

/// The word at `at` of the padded message, most significant byte first.
fn block_word(_message: List[Int], _total: Int, _at: Int) -> Word {
  ((padded_byte(_message, _total, _at) * 256
        + padded_byte(_message, _total, _at + 1)) * 256
      + padded_byte(_message, _total, _at + 2)) * 256
    + padded_byte(_message, _total, _at + 3)
}

/// The byte at `index` of the padded message.
fn padded_byte(_message: List[Int], _total: Int, _index: Int) -> Byte {
  if _index < 0 {
    0
  } else if _index < len(_message) {
    _message[_index] % 256
  } else if _index == len(_message) {
    128
  } else if _index >= _total - 8 && _index < _total {
    length_byte(len(_message) * 8, _index - (_total - 8))
  } else {
    0
  }
}

/// Byte `index` of a 64-bit length, most significant first.
fn length_byte(_bits: Int, _index: Int) -> Byte {
  mut value := _bits
  mut step := 7
  while step > _index {
    value /= 256
    step -= 1
  }
  value % 256
}

/// A word turned right by `count` bits.
fn rotate_right(_word: Word, _count: Int where it > 0 && it < 32) -> Word {
  (_word >> _count | _word << 32 - _count) % 4294967296
}

/// The four bytes of a word, most significant first.
fn word_bytes(_word: Word) -> List[Byte]
  ensures len(it) == 4 {
  [
    _word / 16777216,
    _word / 65536 % 256,
    _word / 256 % 256,
    _word % 256,
  ]
}

/// Bytes as lowercase hexadecimal text.
pub fn hexadecimal(_bytes: List[Byte]) -> String {
  mut text := ""
  for byte in _bytes {
    text += hexadecimal_digit(byte / 16) + hexadecimal_digit(byte % 16)
  }
  text
}

/// One hexadecimal digit, lowercase.
fn hexadecimal_digit(_value: Int where it >= 0 && it < 16) -> String {
  if _value < 10 {
    String.from_code_point(_value + 48) or ""
  } else {
    String.from_code_point(_value + 87) or ""
  }
}

/// The bytes of an ASCII text repeated `count` times.
fn repeated(_text: String, _count: Int) -> List[Int] {
  mut bytes: List[Int] = []
  for _ in 0.._count {
    for index in 0..byte_len(_text) {
      mut bytes.push(Int(byte_at(_text, index)))
    }
  }
  bytes
}

/// the standard test vectors
test the_standard_test_vectors {
  assert hexadecimal(sha256([])) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
  assert hexadecimal(sha256_of(repeated("abc", 1))) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
  assert hexadecimal(sha256_of(repeated(
    "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",
    1,
  ))) == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
  assert hexadecimal(
    sha256_of(
      repeated(
        "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu",
        1,
      ),
    ),
  ) == "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1"
}

/// messages around the block boundary
test messages_around_the_block_boundary {
  assert hexadecimal(sha256_of(repeated("a", 55))) == "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318"
  assert hexadecimal(sha256_of(repeated("a", 56))) == "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a"
  assert hexadecimal(sha256_of(repeated("a", 64))) == "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb"
  assert hexadecimal(sha256_of(repeated("a", 119))) == "31eba51c313a5c08226adf18d4a359cfdfd8d2e816b13f4af952f7ea6584dcfb"
}

/// a million bytes
test a_million_bytes {
  assert hexadecimal(sha256_of(repeated("a", 1000000))) == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"
}
