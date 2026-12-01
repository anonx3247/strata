//! The primitives of SPEC.md section 4.1: writers and readers over byte lists.
//! A buffer is a `List[Int]` here, since the lab checks a refined list's every
//! element at each call; readers refuse an element that is no byte.

/// One byte of a file.
pub type Byte = Int
  where it >= 0 && it < 256

/// A value a `uint` holds: at most 64 bits.
pub type Unsigned = Int
  where it >= 0 && it < 18446744073709551616

/// A value an `int` holds: 64 bits, signed.
pub type Signed = Int
  where it >= -9223372036854775808 && it < 9223372036854775808

/// Why bytes are refused, and the offset of the refused byte.
pub type DecodeError = { pub position: Int, pub message: String }

/// A value read and the offset after it.
pub type Read[T] = { pub value: T, pub next: Int }

/// A `uint`'s encoding has the length `unsigned_size` gives.
pub law unsigned_size_is_length(_value: Unsigned)
  holds len(unsigned_bytes(_value)) == unsigned_size(_value)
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
  _before: List[Int],
  _value: Unsigned,
  _after: List[Int],
)
  holds holds_unsigned(
    _before + unsigned_bytes(_value) + _after,
    len(_before),
    _value,
  )
  by ?proof_of_unsigned_written_holds

/// Whether a buffer holds a value's `uint` encoding from `at`.
pub fn holds_unsigned(_bytes: List[Int], _at: Int, _value: Unsigned) -> Bool
  decreases _value {
  if _value < 128 {
    get(_bytes, _at) == Some(_value)
  } else {
    get(_bytes, _at) == Some(_value % 128 + 128)
      && holds_unsigned(_bytes, _at + 1, _value / 128)
  }
}

/// Reading a written `uint` gives the value back, and the offset after it.
pub law unsigned_round_trip(
  _before: List[Int],
  _value: Unsigned,
  _after: List[Int],
)
  holds read_unsigned(_before + unsigned_bytes(_value) + _after, len(_before)) == Ok(Read { value: _value, next: len(_before) + len(unsigned_bytes(_value)) })
  by ?proof_of_unsigned_round_trip

/// Reads a `uint` at `at`: shortest form only, at most 64 bits.
pub fn read_unsigned(
  _bytes: List[Int],
  _at: Int,
) -> Result[Read[Unsigned], DecodeError] {
  read_unsigned_part(_bytes, _at, 18446744073709551616, true)
}

/// Reads the bytes of a `uint` below `bound` from `at`; `first` says the
/// byte at `at` is the number's first.
fn read_unsigned_part(
  _bytes: List[Int],
  _at: Int,
  _bound: Int where it >= 0 && it <= 18446744073709551616,
  _first: Bool,
) -> Result[Read[Unsigned], DecodeError]
  decreases _bound {
  match get(_bytes, _at) {
    None => DecodeError {
      position: _at,
      message: "a number runs past the end of the file",
    },
    Some(byte) => if byte < 0 || byte > 255 {
      DecodeError { position: _at, message: "a value is not a byte" }
    } else if byte < 128 {
      if byte == 0 && !_first {
        DecodeError {
          position: _at,
          message: "a number is not in its shortest form",
        }
      } else if byte >= _bound {
        DecodeError {
          position: _at,
          message: "a number is longer than 64 bits",
        }
      } else {
        Ok(Read { value: byte, next: _at + 1 })
      }
    } else if _bound <= 128 {
      DecodeError {
        position: _at,
        message: "a number is longer than 64 bits",
      }
    } else {
      match read_unsigned_part(_bytes, _at + 1, (_bound + 127) / 128, false) {
        Err(problem) => problem,
        Ok(rest) => if byte - 128 + 128 * rest.value >= _bound {
          DecodeError {
            position: _at,
            message: "a number is longer than 64 bits",
          }
        } else {
          Ok(Read {
            value: byte - 128 + 128 * rest.value,
            next: rest.next,
          })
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
pub fn write_signed(mut _out: List[Int], _value: Signed) {
  write_unsigned(mut _out, zigzag(_value))
}

/// Writes a `uint`: adds `unsigned_bytes(value)` to the buffer.
pub fn write_unsigned(mut _out: List[Int], _value: Unsigned) {
  if _value < 128 {
    mut _out.push(_value)
  } else {
    write_all(mut _out, unsigned_bytes(_value))
  }
}

/// Adds each element of `part` to the buffer. It states no contract on
/// the buffer's content: the lab's test builds run a contract at every
/// call, and one that reads the whole buffer makes writing quadratic.
pub fn write_all(mut _out: List[Int], _part: List[Int])
  ensures len(_out) == old len(_out) + len(_part) {
  start := len(_out)
  mut index := 0
  while index < len(_part)
    invariant index >= 0 && index <= len(_part) && len(_out) == start + index {
    mut _out.push(_part[index])
    index += 1
  }
}

/// A buffer that holds an `int` from `at` reads as its value.
pub law signed_read_back(_bytes: List[Int], _at: Int, _value: Signed)
  requires holds_unsigned(_bytes, _at, zigzag(_value))
  holds read_signed(_bytes, _at) == Ok(Read { value: _value, next: _at + unsigned_size(zigzag(_value)) })
  by {
  unsigned_read_back(_bytes, _at, zigzag(_value))
  zigzag_round_trip(_value)
}

/// Reads an `int` at `at`.
pub fn read_signed(_bytes: List[Int], _at: Int) -> Result[Read[Signed], DecodeError] {
  match read_unsigned(_bytes, _at) {
    Err(problem) => problem,
    Ok(read) => Ok(Read { value: unzigzag(read.value), next: read.next }),
  }
}

/// A buffer that holds a `uint` from `at` reads as its value, and the
/// offset after it.
pub law unsigned_read_back(_bytes: List[Int], _at: Int, _value: Unsigned)
  requires holds_unsigned(_bytes, _at, _value)
  holds read_unsigned(_bytes, _at) == Ok(Read { value: _value, next: _at + unsigned_size(_value) })
  by {
  unsigned_part_read_back(
    _bytes,
    _at,
    _value,
    18446744073709551616,
    true,
  )
}

/// `unsigned_read_back` for the bytes after a number's first.
law unsigned_part_read_back(
  _bytes: List[Int],
  _at: Int,
  _value: Unsigned,
  _bound: Int where it >= 0 && it <= 18446744073709551616,
  _first: Bool,
)
  requires (holds_unsigned(_bytes, _at, _value)) && (_value < _bound) && (_first || _value > 0)
  holds read_unsigned_part(_bytes, _at, _bound, _first) == Ok(Read { value: _value, next: _at + unsigned_size(_value) })
  by {
  if _value >= 128 {
    unsigned_part_read_back(
      _bytes,
      _at + 1,
      _value / 128,
      (_bound + 127) / 128,
      false,
    )
  } else {}
}

/// Zigzag loses nothing.
pub law zigzag_round_trip(_value: Signed)
  holds unzigzag(zigzag(_value)) == _value

/// Writes a `bool`: adds `bool_byte(value)` to the buffer.
pub fn write_bool(mut _out: List[Int], _value: Bool) {
  mut _out.push(bool_byte(_value))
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
pub law bool_read_back(_bytes: List[Int], _at: Int, _value: Bool)
  requires get(_bytes, _at) == Some(bool_byte(_value))
  holds read_bool(_bytes, _at) == Ok(Read { value: _value, next: _at + 1 })

/// Reads a `bool` at `at`: one byte, 0 or 1.
pub fn read_bool(_bytes: List[Int], _at: Int) -> Result[Read[Bool], DecodeError] {
  match get(_bytes, _at) {
    None => DecodeError {
      position: _at,
      message: "a yes-or-no value runs past the end of the file",
    },
    Some(byte) => if byte == 0 {
      Ok(Read { value: false, next: _at + 1 })
    } else if byte == 1 {
      Ok(Read { value: true, next: _at + 1 })
    } else {
      DecodeError {
        position: _at,
        message: "a yes-or-no value is neither 0 nor 1",
      }
    },
  }
}

/// Reading a written `bool` gives the value back.
pub law bool_round_trip(_before: List[Int], _value: Bool, _after: List[Int])
  holds read_bool(_before + [bool_byte(_value)] + _after, len(_before)) == Ok(Read { value: _value, next: len(_before) + 1 })

/// A buffer holds a fixed-width number where its bytes were written.
pub law fixed_written_holds(
  _before: List[Int],
  _value: Int where it >= 0,
  _width: Int where it >= 0,
  _after: List[Int],
)
  requires _value < fixed_limit(_width)
  holds holds_fixed(
    _before + fixed_bytes(_value, _width) + _after,
    len(_before),
    _value,
    _width,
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
  _bytes: List[Int],
  _at: Int,
  _value: Int where it >= 0,
  _width: Int where it >= 0,
) -> Bool
  decreases _width {
  if _width == 0 {
    _value == 0
  } else {
    get(_bytes, _at) == Some(_value % 256)
      && holds_fixed(_bytes, _at + 1, _value / 256, _width - 1)
  }
}

/// The `width` bytes of a number, least significant first; the bytes past
/// 256^width are left out.
pub fn fixed_bytes(
  _value: Int where it >= 0,
  _width: Int where it >= 0,
) -> List[Int]
  decreases _width {
  if _width == 0 {
    []
  } else {
    [_value % 256] + fixed_bytes(_value / 256, _width - 1)
  }
}

/// Writes an `id`: 4 bytes.
pub fn write_id(mut _out: List[Int], _id: Int where it > 0 && it < 4294967296) {
  write_fixed(mut _out, _id, 4)
}

/// Writes a number in `width` bytes, least significant first: adds
/// `fixed_bytes(value, width)` to the buffer.
pub fn write_fixed(
  mut _out: List[Int],
  _value: Int where it >= 0,
  _width: Int where it >= 0,
) {
  write_all(mut _out, fixed_bytes(_value, _width))
}

/// A buffer that holds an id's four bytes from `at` reads as the id.
pub law id_read_back(
  _bytes: List[Int],
  _at: Int,
  _id: Int where it > 0 && it < 4294967296,
)
  requires holds_fixed(_bytes, _at, _id, 4)
  holds read_id(_bytes, _at) == Ok(Read { value: _id, next: _at + 4 })
  by {
  fixed_read_back(_bytes, _at, _id, 4)
}

/// Reads an `id` at `at`: 4 bytes, never 0.
pub fn read_id(
  _bytes: List[Int],
  _at: Int,
) -> Result[Read[Int where it > 0 && it < 4294967296], DecodeError] {
  match read_fixed(_bytes, _at, 4) {
    Err(problem) => problem,
    Ok(read) => if read.value <= 0 || read.value >= 4294967296 {
      DecodeError { position: _at, message: "an id is 0" }
    } else {
      Ok(Read { value: read.value, next: read.next })
    },
  }
}

/// Reads a number of `width` bytes at `at`, least significant first.
pub fn read_fixed(
  _bytes: List[Int],
  _at: Int,
  _width: Int where it >= 0,
) -> Result[Read[Int where it >= 0], DecodeError]
  decreases _width {
  if _width == 0 {
    Ok(Read { value: 0, next: _at })
  } else {
    match get(_bytes, _at) {
      None => DecodeError {
        position: _at,
        message: "a fixed-width number runs past the end of the file",
      },
      Some(byte) => if byte < 0 || byte > 255 {
        DecodeError {
          position: _at,
          message: "a value is not a byte",
        }
      } else {
        match read_fixed(_bytes, _at + 1, _width - 1) {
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
  _bytes: List[Int],
  _at: Int,
  _value: Int where it >= 0,
  _width: Int where it >= 0,
)
  requires holds_fixed(_bytes, _at, _value, _width)
  holds read_fixed(_bytes, _at, _width) == Ok(Read { value: _value, next: _at + _width })
  by {
  if _width > 0 {
    fixed_read_back(_bytes, _at + 1, _value / 256, _width - 1)
  } else {}
}

/// `write_all` appends: the buffer after it is the buffer before, then
/// `part`.
pub law write_all_appends(_buffer: List[Int], _part: List[Int])
  holds with_all(_buffer, _part) == _buffer + _part
  by ?proof_of_write_all_appends

/// A buffer with `part` added, as `write_all` leaves it.
pub fn with_all(_buffer: List[Int], _part: List[Int]) -> List[Int] {
  mut out := _buffer
  write_all(mut out, _part)
  out
}

/// Writes `bytes`: a `uint` length, then the bytes.
pub fn write_bytes(mut _out: List[Int], _content: List[Int]) {
  if len(_content) < 18446744073709551616 {
    write_unsigned(mut _out, len(_content))
    write_all(mut _out, _content)
  }
}

/// Reading written `bytes` gives them back.
pub law bytes_round_trip(
  _before: List[Int],
  _content: List[Byte],
  _after: List[Int],
)
  holds read_bytes(_before + length_prefixed(_content) + _after, len(_before)) == Ok(Read {
    value: _content,
    next: len(_before) + len(length_prefixed(_content)),
  })
  by ?proof_of_bytes_round_trip

/// Reads `bytes` at `at`: the length is checked against the end of the file.
pub fn read_bytes(
  _bytes: List[Int],
  _at: Int,
) -> Result[Read[List[Int]], DecodeError] {
  length := read_unsigned(_bytes, _at)!
  if length.next < 0 || length.value > len(_bytes) - length.next {
    return DecodeError {
      position: _at,
      message: "a length runs past the end of the file",
    }
  }
  end := length.next + length.value
  mut content: List[Int] = []
  mut position := length.next
  while position < end
    invariant position >= 0
    decreases end - position {
    match get(_bytes, position) {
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
  if len(_content) < 18446744073709551616 {
    unsigned_bytes(len(_content)) + _content
  } else {
    []
  }
}

/// Writes a `text`: its UTF-8 bytes as `bytes`.
pub fn write_text(mut _out: List[Int], _text: String) {
  length := byte_len(_text)
  if length >= 0 && length < 18446744073709551616 {
    write_unsigned(mut _out, length)
    mut index := 0
    while index < byte_len(_text)
      invariant index >= 0 {
      mut _out.push(Int(byte_at(_text, index)) % 256)
      index += 1
    }
  }
}

/// Reading a written `text` gives it back.
pub law text_round_trip(_before: List[Int], _text: String, _after: List[Int])
  holds read_text(
    _before + length_prefixed(text_bytes(_text)) + _after,
    len(_before),
  ) == Ok(Read {
    value: _text,
    next: len(_before) + len(length_prefixed(text_bytes(_text))),
  })
  by ?proof_of_text_round_trip

/// Reads a `text` at `at`: `bytes` that are valid UTF-8.
pub fn read_text(_bytes: List[Int], _at: Int) -> Result[Read[String], DecodeError] {
  length := read_unsigned(_bytes, _at)!
  if length.next < 0 || length.value > len(_bytes) - length.next {
    return DecodeError {
      position: _at,
      message: "a length runs past the end of the file",
    }
  }
  end := length.next + length.value
  mut text := ""
  mut position := length.next
  while position < end
    decreases end - position {
    character := read_character(_bytes, position, end)!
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
  _bytes: List[Int],
  _at: Int,
  _end: Int,
) -> Result[Read[String], DecodeError] {
  invalid := DecodeError { position: _at, message: "a text is not valid UTF-8" }
  if _at >= _end {
    return invalid
  }
  first := get(_bytes, _at) or -1
  if first < 0 || first > 255 {
    return invalid
  }
  if first < 128 {
    return Ok(Read { value: String.from_code_point(first) or "", next: _at + 1 })
  }
  second := continuation(_bytes, _at + 1, _end)
  if first < 194 || second < 0 {
    return invalid
  }
  if first < 224 {
    return Ok(Read {
      value: scalar_text((first - 192) * 64 + second),
      next: _at + 2,
    })
  }
  third := continuation(_bytes, _at + 2, _end)
  if third < 0 {
    return invalid
  }
  if first < 240 {
    code := ((first - 224) * 64 + second) * 64 + third
    if code < 2048 || code >= 55296 && code <= 57343 {
      return invalid
    }
    return Ok(Read { value: scalar_text(code), next: _at + 3 })
  }
  fourth := continuation(_bytes, _at + 3, _end)
  if fourth < 0 || first > 244 {
    return invalid
  }
  code := (((first - 240) * 64 + second) * 64 + third) * 64 + fourth
  if code < 65536 || code > 1114111 {
    return invalid
  }
  Ok(Read { value: scalar_text(code), next: _at + 4 })
}

/// The byte at `at` before `end` when it continues a UTF-8 sequence, as its
/// six bits; -1 otherwise.
fn continuation(
  _bytes: List[Int],
  _at: Int,
  _end: Int,
) -> Int where it >= -1 && it < 64 {
  if _at >= _end {
    -1
  } else {
    match get(_bytes, _at) {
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
  while index < byte_len(_text)
    invariant index >= 0 {
    mut bytes.push(Int(byte_at(_text, index)) % 256)
    index += 1
  }
  bytes
}

/// A buffer as bytes: each element modulo 256.
pub fn as_bytes(_buffer: List[Int]) -> List[Byte]
  ensures len(it) == len(_buffer) {
  mut result: List[Byte] = []
  mut index := 0
  while index < len(_buffer)
    invariant index >= 0 && index <= len(_buffer) && len(result) == index {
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
  assert read_unsigned([172, 2], 0) == Ok(Read { value: 300, next: 2 })
}

/// a uint is refused out of its shortest form or past 64 bits
test a_uint_is_refused_out_of_its_shortest_form_or_past_64_bits {
  assert read_unsigned([172, 0], 0) is Err(_)
  assert read_unsigned([128, 128, 0], 0) is Err(_)
  assert read_unsigned([128], 0) is Err(_)
  assert read_unsigned([], 0) is Err(_)
  assert read_unsigned([0], 0) == Ok(Read { value: 0, next: 1 })
  assert unsigned_bytes(18446744073709551615) == [255, 255, 255, 255, 255, 255, 255, 255, 255, 1]
  assert read_unsigned([255, 255, 255, 255, 255, 255, 255, 255, 255, 1], 0) == Ok(Read { value: 18446744073709551615, next: 10 })
  assert read_unsigned([255, 255, 255, 255, 255, 255, 255, 255, 255, 2], 0) is Err(_)
  assert read_unsigned(
    [255, 255, 255, 255, 255, 255, 255, 255, 255, 129, 0],
    0,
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
    mut out: List[Int] = [7]
    write_unsigned(mut out, value)
    mut padded := out
    mut padded.push(9)
    assert read_unsigned(padded, 1) == Ok(Read { value, next: len(out) })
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
    assert read_signed(signed_bytes(value), 0) == Ok(Read { value, next: len(signed_bytes(value)) })
  }
}

/// fixed widths, ids and bools
test fixed_widths_ids_and_bools {
  assert fixed_bytes(258, 4) == [2, 1, 0, 0]
  assert holds_fixed([9, 2, 1, 0, 0], 1, 258, 4)
  mut written: List[Int] = [9]
  write_fixed(mut written, 258, 4)
  assert written == [9, 2, 1, 0, 0]
  assert read_fixed([9, 2, 1, 0, 0], 1, 4) == Ok(Read { value: 258, next: 5 })
  assert read_fixed([2, 1, 0], 0, 4) is Err(_)
  assert read_id([0, 0, 0, 0], 0) is Err(_)
  assert read_id([1, 0, 0, 0], 0) is Ok(_)
  assert read_bool([1], 0) == Ok(Read { value: true, next: 1 })
  assert read_bool([0], 0) == Ok(Read { value: false, next: 1 })
  assert read_bool([2], 0) is Err(_)
  assert read_bool([], 0) is Err(_)
}

/// texts round-trip and bad UTF-8 is refused
test texts_round_trip_and_bad_utf_8_is_refused {
  texts := ["", "a", "héllo", "日本語", "🙂 ok", "\u{7f}߿ࠀ￿𐀀􏿿"]
  for text in texts {
    mut out: List[Int] = []
    write_text(mut out, text)
    assert out == length_prefixed(text_bytes(text))
    assert read_text(out, 0) == Ok(Read { value: text, next: len(out) })
  }
  assert read_text([1, 128], 0) is Err(_)
  assert read_text([2, 192, 128], 0) is Err(_)
  assert read_text([2, 193, 191], 0) is Err(_)
  assert read_text([3, 224, 128, 128], 0) is Err(_)
  assert read_text([3, 237, 160, 128], 0) is Err(_)
  assert read_text([4, 240, 128, 128, 128], 0) is Err(_)
  assert read_text([4, 244, 144, 128, 128], 0) is Err(_)
  assert read_text([4, 245, 128, 128, 128], 0) is Err(_)
  assert read_text([2, 195], 0) is Err(_)
  assert read_text([1, 195, 169], 0) is Err(_)
  assert read_text([5, 97], 0) is Err(_)
}

/// bytes are checked against the end of the file
test bytes_are_checked_against_the_end_of_the_file {
  assert read_bytes([2, 5, 6, 7], 0) == Ok(Read { value: [5, 6], next: 3 })
  assert read_bytes([3, 5, 6], 0) is Err(_)
  assert read_bytes([255, 255, 255, 255, 255, 255, 255, 255, 255, 1], 0) is Err(_)
}

/// a value that is no byte is refused
test a_value_that_is_no_byte_is_refused {
  assert read_unsigned([300], 0) is Err(_)
  assert read_unsigned([-1], 0) is Err(_)
  assert read_bool([-1], 0) is Err(_)
  assert read_fixed([0, 256], 0, 2) is Err(_)
  assert read_bytes([1, 256], 0) is Err(_)
  assert read_text([1, 256], 0) is Err(_)
}

/// write_all appends
test test_write_all_appends {
  assert with_all([1, 2], [3, 4, 5]) == [1, 2, 3, 4, 5]
  assert with_all([], []) == []
  assert with_all([9], []) == [9]
  values: List[Unsigned] = [0, 127, 128, 300, 18446744073709551615]
  for value in values {
    mut out: List[Int] = [5]
    write_unsigned(mut out, value)
    assert out == [5] + unsigned_bytes(value)
  }
  signed_values: List[Signed] = [0, -1, 64, -9223372036854775808]
  for value in signed_values {
    mut out: List[Int] = [5]
    write_signed(mut out, value)
    assert out == [5] + signed_bytes(value)
  }
}

/// what is written holds, and what holds reads back
test what_is_written_holds_and_what_holds_reads_back {
  values: List[Unsigned] = [0, 1, 127, 128, 300, 16384, 4294967296, 18446744073709551615]
  for value in values {
    mut out: List[Int] = [7, 7]
    write_unsigned(mut out, value)
    mut out.push(9)
    assert holds_unsigned(out, 2, value)
    assert len(out) == 3 + unsigned_size(value)
    assert read_unsigned(out, 2) == Ok(Read { value, next: 2 + unsigned_size(value) })
    assert !holds_unsigned(out, 1, value) || value == 7
  }
}
