//! The primitives of SPEC.md section 4.1: writers and readers over byte lists.
//! A buffer is a `List[Int]` here, since the lab checks a refined list's every
//! element at each call; readers refuse an element that is no byte.

/// One byte of a file.
pub type Byte = Int where it >= 0 && it < 256

/// A value a `uint` holds: at most 64 bits.
pub type Unsigned = Int where it >= 0 && it < 18446744073709551616

/// A value an `int` holds: 64 bits, signed.
pub type Signed = Int where it >= -9223372036854775808
  && it < 9223372036854775808

/// Why bytes are refused, and the offset of the refused byte.
pub type DecodeError = { pub position: Int, pub message: String }

/// A value read and the offset after it.
pub type Read[T] = { pub value: T, pub next: Int }

/// A `uint`'s encoding has the length `unsigned_size` gives.
pub law unsigned_size_is_length(_value: Unsigned)
  holds unsigned_bytes(_value).len() == unsigned_size(_value)
  by {
    if _value >= 128 {
      unsigned_size_is_length(_value / 128)
    } else {}
  }

/// The `uint` encoding of a value: 7 bits a byte, least significant first.
pub fn unsigned_bytes(_value: Unsigned) -> List[Int]
  decreases _value {
  if _value < 128 {
    [_value]
  } else {
    [_value % 128 + 128] + unsigned_bytes(_value / 128)
  }
}

/// The number of bytes of a value's `uint` encoding.
pub fn unsigned_size(_value: Unsigned) -> Int where it >= 1
  decreases _value {
  if _value < 128 {
    1
  } else {
    1 + unsigned_size(_value / 128)
  }
}

/// A buffer holds a `uint` where its encoding was written.
pub law unsigned_written_holds(
  before: List[Int],
  value: Unsigned,
  after: List[Int],
)
  holds holds_unsigned(
    bytes: before + unsigned_bytes(value) + after,
    at: before.len(),
    value,
  )
  by ?proof_of_unsigned_written_holds

/// Whether a buffer holds a value's `uint` encoding from `at`.
pub fn holds_unsigned(bytes: List[Int], at: Int, value: Unsigned) -> Bool
  decreases value {
  if value < 128 {
    bytes.get(at) == Some(value)
  } else {
    bytes.get(at) == Some(value % 128 + 128)
      && holds_unsigned(bytes, at: at + 1, value: value / 128)
  }
}

/// Reading a written `uint` gives the value back, and the offset after it.
pub law unsigned_round_trip(
  before: List[Int],
  value: Unsigned,
  after: List[Int],
)
  holds read_unsigned(
    bytes: before + unsigned_bytes(value) + after,
    at: before.len(),
  )
    == Ok(Read { value, next: before.len() + unsigned_bytes(value).len() })
  by ?proof_of_unsigned_round_trip

/// Reads a `uint` at `at`: shortest form only, at most 64 bits.
pub fn read_unsigned(
  bytes: List[Int],
  at: Int,
) -> Result[Read[Unsigned], DecodeError] {
  read_unsigned_part(bytes, at, bound: 18446744073709551616, first: true)
}

/// Reads the bytes of a `uint` below `bound` from `at`; `first` says the
/// byte at `at` is the number's first.
fn read_unsigned_part(
  bytes: List[Int],
  at: Int,
  bound: Int where it >= 0 && it <= 18446744073709551616,
  first: Bool,
) -> Result[Read[Unsigned], DecodeError]
  decreases bound {
  match bytes.get(at) {
    None => DecodeError {
      position: at,
      message: "a number runs past the end of the file",
    },
    Some(byte) => if byte < 0 || byte > 255 {
      DecodeError { position: at, message: "a value is not a byte" }
    } else if byte < 128 {
      if byte == 0 && !first {
        DecodeError {
          position: at,
          message: "a number is not in its shortest form",
        }
      } else if byte >= bound {
        DecodeError { position: at, message: "a number is longer than 64 bits" }
      } else {
        Ok(Read { value: byte, next: at + 1 })
      }
    } else if bound <= 128 {
      DecodeError { position: at, message: "a number is longer than 64 bits" }
    } else {
      match read_unsigned_part(
        bytes,
        at: at + 1,
        bound: (bound + 127) / 128,
        first: false,
      ) {
        Err(problem) => problem,
        Ok(rest) => if byte - 128 + 128 * rest.value >= bound {
          DecodeError {
            position: at,
            message: "a number is longer than 64 bits",
          }
        } else {
          Ok(Read { value: byte - 128 + 128 * rest.value, next: rest.next })
        },
      }
    },
  }
}

/// The `int` encoding of a value: zigzag, then a `uint`.
pub fn signed_bytes(_value: Signed) -> List[Int] {
  unsigned_bytes(zigzag(_value))
}

/// A signed value as an unsigned one: 0, -1, 1, -2 become 0, 1, 2, 3.
pub fn zigzag(_value: Signed) -> Unsigned {
  if _value >= 0 {
    2 * _value
  } else {
    -2 * _value - 1
  }
}

/// Zigzag gives each unsigned number once.
pub law unzigzag_round_trip(_value: Unsigned)
  holds zigzag(unzigzag(_value)) == _value

/// The signed value a zigzag number stands for.
pub fn unzigzag(_value: Unsigned) -> Signed {
  if _value % 2 == 0 {
    _value / 2
  } else {
    -(_value / 2) - 1
  }
}

/// Writes an `int`: adds `signed_bytes(value)` to the buffer.
pub fn write_signed(mut out: List[Int], value: Signed) {
  write_unsigned(mut out, value: zigzag(value))
}

/// Writes a `uint`: adds `unsigned_bytes(value)` to the buffer.
pub fn write_unsigned(mut out: List[Int], value: Unsigned) {
  if value < 128 {
    mut out.push(value)
  } else {
    write_all(mut out, part: unsigned_bytes(value))
  }
}

/// Adds each element of `part` to the buffer. It states no contract on
/// the buffer's content: the lab's test builds run a contract at every
/// call, and one that reads the whole buffer makes writing quadratic.
pub fn write_all(mut out: List[Int], part: List[Int])
  ensures out.len() == old out.len() + part.len() {
  start := out.len()
  mut index := 0
  while index < part.len()
    invariant index >= 0 && index <= part.len() && out.len() == start + index {
    mut out.push(part[index])
    index += 1
  }
}

/// A buffer that holds an `int` from `at` reads as its value.
pub law signed_read_back(bytes: List[Int], at: Int, value: Signed)
  requires holds_unsigned(bytes, at, value: zigzag(value))
  holds read_signed(bytes, at)
    == Ok(Read { value, next: at + unsigned_size(zigzag(value)) })
  by {
    unsigned_read_back(bytes, at, value: zigzag(value))
    zigzag_round_trip(value)
  }

/// Reads an `int` at `at`.
pub fn read_signed(
  bytes: List[Int],
  at: Int,
) -> Result[Read[Signed], DecodeError] {
  match read_unsigned(bytes, at) {
    Err(problem) => problem,
    Ok(read) => Ok(Read { value: unzigzag(read.value), next: read.next }),
  }
}

/// A buffer that holds a `uint` from `at` reads as its value, and the
/// offset after it.
pub law unsigned_read_back(bytes: List[Int], at: Int, value: Unsigned)
  requires holds_unsigned(bytes, at, value)
  holds read_unsigned(bytes, at)
    == Ok(Read { value, next: at + unsigned_size(value) })
  by unsigned_part_read_back(
    bytes,
    at,
    value,
    bound: 18446744073709551616,
    first: true,
  )

/// `unsigned_read_back` for the bytes after a number's first.
law unsigned_part_read_back(
  bytes: List[Int],
  at: Int,
  value: Unsigned,
  bound: Int where it >= 0 && it <= 18446744073709551616,
  first: Bool,
)
  requires holds_unsigned(bytes, at, value)
    && value < bound
    && (first || value > 0)
  holds read_unsigned_part(bytes, at, bound, first)
    == Ok(Read { value, next: at + unsigned_size(value) })
  by {
    if value >= 128 {
      unsigned_part_read_back(
        bytes,
        at: at + 1,
        value: value / 128,
        bound: (bound + 127) / 128,
        first: false,
      )
    } else {}
  }

/// Zigzag loses nothing.
pub law zigzag_round_trip(_value: Signed)
  holds unzigzag(zigzag(_value)) == _value

/// Writes a `bool`: adds `bool_byte(value)` to the buffer.
pub fn write_bool(mut out: List[Int], value: Bool) {
  mut out.push(bool_byte(value))
}

/// The byte of a `bool`.
pub fn bool_byte(_value: Bool) -> Byte {
  if _value {
    1
  } else {
    0
  }
}

/// A buffer that holds a `bool`'s byte at `at` reads as its value.
pub law bool_read_back(bytes: List[Int], at: Int, value: Bool)
  requires bytes.get(at) == Some(bool_byte(value))
  holds read_bool(bytes, at) == Ok(Read { value, next: at + 1 })

/// Reads a `bool` at `at`: one byte, 0 or 1.
pub fn read_bool(bytes: List[Int], at: Int) -> Result[Read[Bool], DecodeError] {
  match bytes.get(at) {
    None => DecodeError {
      position: at,
      message: "a yes-or-no value runs past the end of the file",
    },
    Some(byte) => if byte == 0 {
      Ok(Read { value: false, next: at + 1 })
    } else if byte == 1 {
      Ok(Read { value: true, next: at + 1 })
    } else {
      DecodeError {
        position: at,
        message: "a yes-or-no value is neither 0 nor 1",
      }
    },
  }
}

/// Reading a written `bool` gives the value back.
pub law bool_round_trip(before: List[Int], value: Bool, after: List[Int])
  holds read_bool(bytes: before + [bool_byte(value)] + after, at: before.len())
    == Ok(Read { value, next: before.len() + 1 })

/// A buffer holds a fixed-width number where its bytes were written.
pub law fixed_written_holds(
  before: List[Int],
  value, width: Int where it >= 0,
  after: List[Int],
)
  requires value < fixed_limit(width)
  holds holds_fixed(
    bytes: before + fixed_bytes(value, width) + after,
    at: before.len(),
    value,
    width,
  )
  by ?proof_of_fixed_written_holds

/// 256 to the power `width`.
pub fn fixed_limit(_width: Int where it >= 0) -> Int where it >= 1
  decreases _width {
  if _width == 0 {
    1
  } else {
    256 * fixed_limit(_width - 1)
  }
}

/// Whether a buffer holds a number in `width` bytes from `at`, least
/// significant first.
pub fn holds_fixed(
  bytes: List[Int],
  at: Int,
  value, width: Int where it >= 0,
) -> Bool
  decreases width {
  if width == 0 {
    value == 0
  } else {
    bytes.get(at) == Some(value % 256)
      && holds_fixed(bytes, at: at + 1, value: value / 256, width: width - 1)
  }
}

/// The `width` bytes of a number, least significant first; the bytes past
/// 256^width are left out.
pub fn fixed_bytes(value, width: Int where it >= 0) -> List[Int]
  decreases width {
  if width == 0 {
    []
  } else {
    [value % 256] + fixed_bytes(value: value / 256, width: width - 1)
  }
}

/// Writes an `id`: 4 bytes.
pub fn write_id(mut out: List[Int], id: Int where it > 0 && it < 4294967296) {
  write_fixed(mut out, value: id, width: 4)
}

/// Writes a number in `width` bytes, least significant first: adds
/// `fixed_bytes(value, width)` to the buffer.
pub fn write_fixed(mut out: List[Int], value, width: Int where it >= 0) {
  write_all(mut out, part: fixed_bytes(value, width))
}

/// A buffer that holds an id's four bytes from `at` reads as the id.
pub law id_read_back(
  bytes: List[Int],
  at: Int,
  id: Int where it > 0 && it < 4294967296,
)
  requires holds_fixed(bytes, at, value: id, width: 4)
  holds read_id(bytes, at) == Ok(Read { value: id, next: at + 4 })
  by fixed_read_back(bytes, at, value: id, width: 4)

/// Reads an `id` at `at`: 4 bytes, never 0.
pub fn read_id(bytes: List[Int], at: Int) -> Result[
  Read[Int where it > 0 && it < 4294967296],
  DecodeError,
] {
  match read_fixed(bytes, at, width: 4) {
    Err(problem) => problem,
    Ok(read) => if read.value <= 0 || read.value >= 4294967296 {
      DecodeError { position: at, message: "an id is 0" }
    } else {
      Ok(Read { value: read.value, next: read.next })
    },
  }
}

/// Reads a number of `width` bytes at `at`, least significant first.
pub fn read_fixed(
  bytes: List[Int],
  at: Int,
  width: Int where it >= 0,
) -> Result[Read[Int where it >= 0], DecodeError]
  decreases width {
  if width == 0 {
    Ok(Read { value: 0, next: at })
  } else {
    match bytes.get(at) {
      None => DecodeError {
        position: at,
        message: "a fixed-width number runs past the end of the file",
      },
      Some(byte) => if byte < 0 || byte > 255 {
        DecodeError { position: at, message: "a value is not a byte" }
      } else {
        match read_fixed(bytes, at: at + 1, width: width - 1) {
          Err(problem) => problem,
          Ok(rest) => Ok(
            Read { value: byte + 256 * rest.value, next: rest.next },
          ),
        }
      },
    }
  }
}

/// A buffer that holds a fixed-width number from `at` reads as its value.
pub law fixed_read_back(
  bytes: List[Int],
  at: Int,
  value, width: Int where it >= 0,
)
  requires holds_fixed(bytes, at, value, width)
  holds read_fixed(bytes, at, width) == Ok(Read { value, next: at + width })
  by {
    if width > 0 {
      fixed_read_back(bytes, at: at + 1, value: value / 256, width: width - 1)
    } else {}
  }

/// `write_all` appends: the buffer after it is the buffer before, then
/// `part`.
pub law write_all_appends(buffer, part: List[Int])
  holds with_all(buffer, part) == buffer + part
  by ?proof_of_write_all_appends

/// A buffer with `part` added, as `write_all` leaves it.
pub fn with_all(buffer, part: List[Int]) -> List[Int] {
  mut out := buffer
  write_all(mut out, part)
  out
}

/// Writes `bytes`: a `uint` length, then the bytes.
pub fn write_bytes(mut out: List[Int], content: List[Int]) {
  if content.len() < 18446744073709551616 {
    write_unsigned(mut out, value: content.len())
    write_all(mut out, part: content)
  }
}

/// Reading written `bytes` gives them back.
pub law bytes_round_trip(
  before: List[Int],
  content: List[Byte],
  after: List[Int],
)
  holds read_bytes(
    bytes: before + length_prefixed(content) + after,
    at: before.len(),
  )
    == Ok(
      Read {
        value: content,
        next: before.len() + length_prefixed(content).len(),
      },
    )
  by ?proof_of_bytes_round_trip

/// Reads `bytes` at `at`: the length is checked against the end of the file.
pub fn read_bytes(
  bytes: List[Int],
  at: Int,
) -> Result[Read[List[Int]], DecodeError] {
  length := read_unsigned(bytes, at)!
  if length.next < 0 || length.value > bytes.len() - length.next {
    return DecodeError {
      position: at,
      message: "a length runs past the end of the file",
    }
  }
  end := length.next + length.value
  mut content: List[Int] = []
  mut position := length.next
  while position < end
    invariant position >= 0
    decreases end - position {
    match bytes.get(position) {
      None => return DecodeError {
        position,
        message: "a length runs past the end of the file",
      },
      Some(byte) => {
        if byte < 0 || byte > 255 {
          return DecodeError { position, message: "a value is not a byte" }
        }
        mut content.push(byte)
      },
    }
    position += 1
  }
  Ok(Read { value: content, next: end })
}

/// The `bytes` encoding: a `uint` length, then the bytes.
pub fn length_prefixed(_content: List[Int]) -> List[Int] {
  if _content.len() < 18446744073709551616 {
    unsigned_bytes(_content.len()) + _content
  } else {
    []
  }
}

/// Writes a `text`: its UTF-8 bytes as `bytes`.
pub fn write_text(mut out: List[Int], text: String) {
  length := text.byte_len()
  if length >= 0 && length < 18446744073709551616 {
    write_unsigned(mut out, value: length)
    mut index := 0
    while index < text.byte_len()
      invariant index >= 0 {
      mut out.push(Int(text.byte_at(index)) % 256)
      index += 1
    }
  }
}

/// Reading a written `text` gives it back.
pub law text_round_trip(before: List[Int], text: String, after: List[Int])
  holds read_text(
    bytes: before + length_prefixed(text_bytes(text)) + after,
    at: before.len(),
  )
    == Ok(
      Read {
        value: text,
        next: before.len() + length_prefixed(text_bytes(text)).len(),
      },
    )
  by ?proof_of_text_round_trip

/// Reads a `text` at `at`: `bytes` that are valid UTF-8.
pub fn read_text(
  bytes: List[Int],
  at: Int,
) -> Result[Read[String], DecodeError] {
  length := read_unsigned(bytes, at)!
  if length.next < 0 || length.value > bytes.len() - length.next {
    return DecodeError {
      position: at,
      message: "a length runs past the end of the file",
    }
  }
  end := length.next + length.value
  mut text := ""
  mut position := length.next
  while position < end
    decreases end - position {
    character := read_character(bytes, at: position, end)!
    text += character.value
    if character.next <= position {
      return DecodeError { position, message: "a text is not valid UTF-8" }
    }
    position = character.next
  }
  Ok(Read { value: text, next: end })
}

/// Reads one UTF-8 character at `at`, before `end`: shortest form only, no
/// surrogate, at most U+10FFFF.
fn read_character(
  bytes: List[Int],
  at, end: Int,
) -> Result[Read[String], DecodeError] {
  invalid := DecodeError { position: at, message: "a text is not valid UTF-8" }
  if at >= end {
    return invalid
  }
  first := bytes.get(at) or -1
  if first < 0 || first > 255 {
    return invalid
  }
  if first < 128 {
    return Ok(Read { value: String.from_code_point(first) or "", next: at + 1 })
  }
  second := continuation(bytes, at: at + 1, end)
  if first < 194 || second < 0 {
    return invalid
  }
  if first < 224 {
    return Ok(
      Read { value: scalar_text((first - 192) * 64 + second), next: at + 2 },
    )
  }
  third := continuation(bytes, at: at + 2, end)
  if third < 0 {
    return invalid
  }
  if first < 240 {
    code := ((first - 224) * 64 + second) * 64 + third
    if code < 2048 || code >= 55296 && code <= 57343 {
      return invalid
    }
    return Ok(Read { value: scalar_text(code), next: at + 3 })
  }
  fourth := continuation(bytes, at: at + 3, end)
  if fourth < 0 || first > 244 {
    return invalid
  }
  code := (((first - 240) * 64 + second) * 64 + third) * 64 + fourth
  if code < 65536 || code > 1114111 {
    return invalid
  }
  Ok(Read { value: scalar_text(code), next: at + 4 })
}

/// The byte at `at` before `end` when it continues a UTF-8 sequence, as its
/// six bits; -1 otherwise.
fn continuation(
  bytes: List[Int],
  at, end: Int,
) -> Int where it >= -1 && it < 64 {
  if at >= end {
    -1
  } else {
    match bytes.get(at) {
      None => -1,
      Some(byte) => if byte >= 128 && byte < 192 {
        byte - 128
      } else {
        -1
      },
    }
  }
}

/// The text of one code point; empty for what is no scalar value.
fn scalar_text(_code: Int) -> String {
  if _code >= 0 && _code <= 1114111 && !(_code >= 55296 && _code <= 57343) {
    String.from_code_point(_code) or ""
  } else {
    ""
  }
}

/// The UTF-8 bytes of a text.
pub fn text_bytes(_text: String) -> List[Int] {
  mut bytes: List[Int] = []
  mut index := 0
  while index < _text.byte_len()
    invariant index >= 0 {
    mut bytes.push(Int(_text.byte_at(index)) % 256)
    index += 1
  }
  bytes
}

/// A buffer as bytes: each element modulo 256.
pub fn as_bytes(_buffer: List[Int]) -> List[Byte]
  ensures it.len() == _buffer.len() {
  mut result: List[Byte] = []
  mut index := 0
  while index < _buffer.len()
    invariant index >= 0 && index <= _buffer.len() && result.len() == index {
    mut result.push(_buffer[index] % 256)
    index += 1
  }
  result
}

/// Bytes as a buffer.
pub fn as_buffer(_content: List[Byte]) -> List[Int] {
  mut result: List[Int] = []
  for byte in _content {
    mut result.push(byte)
  }
  result
}

/// 300 is ac 02
test test_300_is_ac_02 {
  assert unsigned_bytes(300) == [172, 2]
  assert read_unsigned(bytes: [172, 2], at: 0)
    == Ok(Read { value: 300, next: 2 })
}

/// a uint is refused out of its shortest form or past 64 bits
test a_uint_is_refused_out_of_its_shortest_form_or_past_64_bits {
  assert read_unsigned(bytes: [172, 0], at: 0) is Err(_)
  assert read_unsigned(bytes: [128, 128, 0], at: 0) is Err(_)
  assert read_unsigned(bytes: [128], at: 0) is Err(_)
  assert read_unsigned(bytes: [], at: 0) is Err(_)
  assert read_unsigned(bytes: [0], at: 0) == Ok(Read { value: 0, next: 1 })
  assert unsigned_bytes(18446744073709551615)
    == [255, 255, 255, 255, 255, 255, 255, 255, 255, 1]
  assert read_unsigned(
    bytes: [255, 255, 255, 255, 255, 255, 255, 255, 255, 1],
    at: 0,
  )
    == Ok(Read { value: 18446744073709551615, next: 10 })
  assert read_unsigned(
    bytes: [255, 255, 255, 255, 255, 255, 255, 255, 255, 2],
    at: 0,
  ) is Err(_)
  assert read_unsigned(
    bytes: [255, 255, 255, 255, 255, 255, 255, 255, 255, 129, 0],
    at: 0,
  ) is Err(_)
}

/// uints round-trip
test uints_round_trip {
  values: List[Unsigned] = [
    0,
    1,
    127,
    128,
    255,
    256,
    16383,
    16384,
    4294967295,
    4294967296,
    9223372036854775807,
    9223372036854775808,
    18446744073709551615,
  ]
  for value in values {
    mut out := [7]
    write_unsigned(mut out, value)
    mut padded := out
    mut padded.push(9)
    assert read_unsigned(bytes: padded, at: 1)
      == Ok(Read { value, next: out.len() })
  }
}

/// ints are zigzag
test ints_are_zigzag {
  assert signed_bytes(0) == [0]
  assert signed_bytes(-1) == [1]
  assert signed_bytes(1) == [2]
  assert signed_bytes(-2) == [3]
  values := [
    0,
    1,
    -1,
    63,
    -64,
    64,
    -65,
    2147483647,
    -2147483648,
    9223372036854775807,
    -9223372036854775808,
  ]
  for value in values {
    assert read_signed(bytes: signed_bytes(value), at: 0)
      == Ok(Read { value, next: signed_bytes(value).len() })
  }
}

/// fixed widths, ids and bools
test fixed_widths_ids_and_bools {
  assert fixed_bytes(value: 258, width: 4) == [2, 1, 0, 0]
  assert holds_fixed(bytes: [9, 2, 1, 0, 0], at: 1, value: 258, width: 4)
  mut written := [9]
  write_fixed(out: mut written, value: 258, width: 4)
  assert written == [9, 2, 1, 0, 0]
  assert read_fixed(bytes: [9, 2, 1, 0, 0], at: 1, width: 4)
    == Ok(Read { value: 258, next: 5 })
  assert read_fixed(bytes: [2, 1, 0], at: 0, width: 4) is Err(_)
  assert read_id(bytes: [0, 0, 0, 0], at: 0) is Err(_)
  assert read_id(bytes: [1, 0, 0, 0], at: 0) is Ok(_)
  assert read_bool(bytes: [1], at: 0) == Ok(Read { value: true, next: 1 })
  assert read_bool(bytes: [0], at: 0) == Ok(Read { value: false, next: 1 })
  assert read_bool(bytes: [2], at: 0) is Err(_)
  assert read_bool(bytes: [], at: 0) is Err(_)
}

/// texts round-trip and bad UTF-8 is refused
test texts_round_trip_and_bad_utf_8_is_refused {
  texts := ["", "a", "héllo", "日本語", "🙂 ok", "\u{7f}߿ࠀ￿𐀀􏿿"]
  for text in texts {
    mut out: List[Int] = []
    write_text(mut out, text)
    assert out == length_prefixed(text_bytes(text))
    assert read_text(bytes: out, at: 0)
      == Ok(Read { value: text, next: out.len() })
  }
  assert read_text(bytes: [1, 128], at: 0) is Err(_)
  assert read_text(bytes: [2, 192, 128], at: 0) is Err(_)
  assert read_text(bytes: [2, 193, 191], at: 0) is Err(_)
  assert read_text(bytes: [3, 224, 128, 128], at: 0) is Err(_)
  assert read_text(bytes: [3, 237, 160, 128], at: 0) is Err(_)
  assert read_text(bytes: [4, 240, 128, 128, 128], at: 0) is Err(_)
  assert read_text(bytes: [4, 244, 144, 128, 128], at: 0) is Err(_)
  assert read_text(bytes: [4, 245, 128, 128, 128], at: 0) is Err(_)
  assert read_text(bytes: [2, 195], at: 0) is Err(_)
  assert read_text(bytes: [1, 195, 169], at: 0) is Err(_)
  assert read_text(bytes: [5, 97], at: 0) is Err(_)
}

/// bytes are checked against the end of the file
test bytes_are_checked_against_the_end_of_the_file {
  assert read_bytes(bytes: [2, 5, 6, 7], at: 0)
    == Ok(Read { value: [5, 6], next: 3 })
  assert read_bytes(bytes: [3, 5, 6], at: 0) is Err(_)
  assert read_bytes(
    bytes: [255, 255, 255, 255, 255, 255, 255, 255, 255, 1],
    at: 0,
  ) is Err(_)
}

/// a value that is no byte is refused
test a_value_that_is_no_byte_is_refused {
  assert read_unsigned(bytes: [300], at: 0) is Err(_)
  assert read_unsigned(bytes: [-1], at: 0) is Err(_)
  assert read_bool(bytes: [-1], at: 0) is Err(_)
  assert read_fixed(bytes: [0, 256], at: 0, width: 2) is Err(_)
  assert read_bytes(bytes: [1, 256], at: 0) is Err(_)
  assert read_text(bytes: [1, 256], at: 0) is Err(_)
}

/// write_all appends
test test_write_all_appends {
  assert with_all(buffer: [1, 2], part: [3, 4, 5]) == [1, 2, 3, 4, 5]
  assert with_all(buffer: [], part: []) == []
  assert with_all(buffer: [9], part: []) == [9]
  values: List[Unsigned] = [0, 127, 128, 300, 18446744073709551615]
  for value in values {
    mut out := [5]
    write_unsigned(mut out, value)
    assert out == [5] + unsigned_bytes(value)
  }
  signed_values: List[Signed] = [0, -1, 64, -9223372036854775808]
  for value in signed_values {
    mut out := [5]
    write_signed(mut out, value)
    assert out == [5] + signed_bytes(value)
  }
}

/// what is written holds, and what holds reads back
test what_is_written_holds_and_what_holds_reads_back {
  values: List[Unsigned] = [
    0,
    1,
    127,
    128,
    300,
    16384,
    4294967296,
    18446744073709551615,
  ]
  for value in values {
    mut out := [7, 7]
    write_unsigned(mut out, value)
    mut out.push(9)
    assert holds_unsigned(bytes: out, at: 2, value)
    assert out.len() == 3 + unsigned_size(value)
    assert read_unsigned(bytes: out, at: 2)
      == Ok(Read { value, next: 2 + unsigned_size(value) })
    assert !holds_unsigned(bytes: out, at: 1, value) || value == 7
  }
}
