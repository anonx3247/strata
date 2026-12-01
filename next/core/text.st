//! `String`, `Display`, `concat` and the string functions (SPEC.md 12.5), written over the runtime's bytes. A `String` is the address of a block the runtime knows: its length in bytes, then the bytes.
//! Interim: case changes only ASCII letters.

use runtime.{word_of, value_of, owned_of, runtime_fail, runtime_load_byte, runtime_store_byte, runtime_copy_bytes, runtime_integer_text, runtime_text_address, runtime_text_length, runtime_text_new, runtime_text_equal, runtime_text_compare, runtime_text_find, int_word, int_of, runtime_int_text, runtime_utf8_fault}

pub type String = ?primitive

/// Where bytes stop being UTF-8.
pub type InvalidUtf8 = { pub at: Int }

/// What a user reads.
pub trait Display {
  fn text(self) -> String
}

/// What a programmer reads.
pub trait Debug {
  fn debug(self) -> String
}

impl Display for String {
  fn text(self) -> String {
    self
  }
}

/// A text as its string literal: quoted, with `"`, `\\` and control characters escaped.
impl Debug for String {
  fn debug(self) -> String {
    mut out := "\""
    mut start := 0
    mut at := 0
    count := self.byte_len()
    while at < count {
      byte := Int(self.byte_at(at))
      escape := if byte == 34 {
        "\\\""
      } else if byte == 92 {
        "\\\\"
      } else if byte == 10 {
        "\\n"
      } else if byte == 9 {
        "\\t"
      } else if byte == 13 {
        "\\r"
      } else if byte == 0 {
        "\\0"
      } else if byte < 32 || byte == 127 {
        "\\u\{" + hexadecimal(byte) + "\}"
      } else {
        ""
      }
      if escape != "" {
        out = out + self.slice(start, at) + escape
        start = at + 1
      }
      at += 1
    }
    out + self.slice(start, count) + "\""
  }
}

/// A number below 256 in lowercase hexadecimal, without a leading zero.
fn hexadecimal(_value: Int) -> String {
  digits := "0123456789abcdef"
  low := digits.slice(_value % 16, _value % 16 + 1)
  if _value < 16 {
    low
  } else {
    digits.slice(_value / 16, _value / 16 + 1) + low
  }
}

/// A list as its literal, `[a, b]`, each element shown by `show`.
pub fn shown_list[T](_items: List[T], _show: (T) -> String) -> String {
  mut out := "["
  mut first := true
  for item in _items {
    if !first {
      out = out + ", "
    }
    out = out + _show(item)
    first = false
  }
  out + "]"
}

/// A dict as its literal, `Dict { key: value }` or `Dict {}`.
pub fn shown_dict[K, V](_entries: Dict[K, V], _show_key: (K) -> String, _show_value: (V) -> String) -> String {
  mut out := "Dict {"
  mut first := true
  for entry in _entries.items() {
    if first {
      out = out + " "
    } else {
      out = out + ", "
    }
    out = out + _show_key(entry.0) + ": " + _show_value(entry.1)
    first = false
  }
  if first {
    out + "}"
  } else {
    out + " }"
  }
}

/// A set as its literal, `Set { a, b }` or `Set {}`.
pub fn shown_set[T](_items: Set[T], _show: (T) -> String) -> String {
  mut out := "Set {"
  mut first := true
  for item in _items.to_list() {
    if first {
      out = out + " "
    } else {
      out = out + ", "
    }
    out = out + _show(item)
    first = false
  }
  if first {
    out + "}"
  } else {
    out + " }"
  }
}

impl Display for Bool {
  fn text(self) -> String {
    if self {
      "true"
    } else {
      "false"
    }
  }
}

impl Eq for String {
  fn eq(self, other: String) -> Bool {
    value_of(runtime_text_equal(word_of(self), word_of(other)))
  }
}

/// The length of a text in bytes, as a word.
fn length_of(_text: String) -> s64 {
  runtime_text_length(word_of(_text))
}

/// The address of a text's first byte.
fn bytes_of(_text: String) -> s64 {
  runtime_text_address(word_of(_text))
}

/// The bytes of `text` from `from` up to `to`, as a new text.
fn part(_text: String, _from: s64, _to: s64) -> String
  requires 0 <= _from && _from <= _to && _to <= length_of(_text) {
  copy := runtime_text_new(_to - _from)
  _ := runtime_copy_bytes(runtime_text_address(copy), bytes_of(_text) + _from, _to - _from)
  owned_of(copy)
}

/// A text with at least one byte.
pub type NonEmptyString = String where byte_len(it) > 0

/// Two texts, one after the other: what the backend builds a value's structural text with.
pub fn joined_pair(_first: String, _second: String) -> String {
  first := length_of(_first)
  second := length_of(_second)
  joined := runtime_text_new(first + second)
  _ := runtime_copy_bytes(runtime_text_address(joined), bytes_of(_first), first)
  _ := runtime_copy_bytes(runtime_text_address(joined) + first, bytes_of(_second), second)
  owned_of(joined)
}

/// Every part, one after the other.
pub fn concat(_parts: List[String]) -> String {
  join(_parts, "")
}

/// The parts with `separator` between each two.
pub fn join(_parts: List[String], _separator: String) -> String {
  between := length_of(_separator)
  mut total: s64 = 0
  mut first := true
  for item in _parts {
    if !first {
      total += between
    }
    total += length_of(item)
    first = false
  }
  joined := runtime_text_new(total)
  mut at := runtime_text_address(joined)
  first = true
  for item in _parts {
    if !first {
      _ := runtime_copy_bytes(at, bytes_of(_separator), between)
      at += between
    }
    _ := runtime_copy_bytes(at, bytes_of(item), length_of(item))
    at += length_of(item)
    first = false
  }
  owned_of(joined)
}

/// The text these bytes are.
pub fn text_of_bytes(_bytes: List[u8]) -> Result[String, InvalidUtf8] {
  count: s64 = int_word(_bytes.len())
  made := runtime_text_new(count)
  mut at: s64 = 0
  for byte in _bytes {
    _ := runtime_store_byte(runtime_text_address(made), at, word_of(byte))
    at += 1
  }
  text: String = owned_of(made)
  bad := runtime_utf8_fault(made)
  if bad >= 0 {
    Err(InvalidUtf8 { at: int_of(bad) })
  } else {
    Ok(text)
  }
}

impl String {
  /// The length in bytes.
  pub fn byte_len(self) -> Natural {
    int_of(length_of(self))
  }
  /// The byte at an offset inside the text.
  pub fn byte_at(self, _offset: Int) -> u8 {
    offset: s64 = int_word(_offset)
    if offset < 0 || offset >= length_of(self) {
      _ := runtime_fail(2)
    }
    value_of(runtime_load_byte(bytes_of(self), offset))
  }
  pub fn bytes(self) -> List[u8] {
    mut found: List[u8] = []
    mut at: s64 = 0
    while at < length_of(self) {
      mut found.push(value_of(runtime_load_byte(bytes_of(self), at)))
      at += 1
    }
    found
  }
  /// The bytes from `from` up to `to`.
  pub fn slice(self, _from: Int, _to: Int) -> String {
    from: s64 = int_word(_from)
    to: s64 = int_word(_to)
    if from < 0 || to < from || to > length_of(self) {
      _ := runtime_fail(3)
    }
    part(self, from, to)
  }
  pub fn contains(self, _part: String) -> Bool {
    runtime_text_find(word_of(self), word_of(_part), 0) >= 0
  }
  pub fn starts_with(self, _part: String) -> Bool {
    length_of(_part) <= length_of(self) && part(self, 0, length_of(_part)) == _part
  }
  pub fn ends_with(self, _part: String) -> Bool {
    length_of(_part) <= length_of(self) && part(self, length_of(self) - length_of(_part), length_of(self)) == _part
  }
  /// The parts between each two `separator`s.
  pub fn split(self, _separator: String) -> List[String] {
    mut parts: List[String] = []
    if length_of(_separator) == 0 {
      mut parts.push(self)
      return parts
    }
    mut from: s64 = 0
    mut found := runtime_text_find(word_of(self), word_of(_separator), from)
    while found >= 0 {
      mut parts.push(part(self, from, found))
      from = found + length_of(_separator)
      found = runtime_text_find(word_of(self), word_of(_separator), from)
    }
    mut parts.push(part(self, from, length_of(self)))
    parts
  }
  /// Without the spaces, tabs and line ends around it.
  pub fn trimmed(self) -> String {
    mut from: s64 = 0
    mut to := length_of(self)
    while from < to && is_space(runtime_load_byte(bytes_of(self), from)) {
      from += 1
    }
    while to > from && is_space(runtime_load_byte(bytes_of(self), to - 1)) {
      to -= 1
    }
    part(self, from, to)
  }
  pub fn lowercase(self) -> String {
    shifted(self, 65, 90, 32)
  }
  pub fn uppercase(self) -> String {
    shifted(self, 97, 122, -32)
  }
  pub fn replace(self, _old: String, _new: String) -> String {
    join(self.split(_old), _new)
  }
  /// The text `_count` times over.
  pub fn repeat(self, _count: Int) -> String {
    mut parts: List[String] = []
    for _ in 0.._count {
      mut parts.push(self)
    }
    join(parts, "")
  }
  /// -1, 0 or 1: the order of two texts by their bytes.
  pub fn compare(self, _other: String) -> Int {
    int_of(runtime_text_compare(word_of(self), word_of(_other)))
  }
  /// The text of one code point.
  pub fn from_code_point(_point: Int) -> Option[String] {
    point: s64 = int_word(_point)
    if point < 0 || point > 1114111 || (point >= 55296 && point <= 57343) {
      return None
    }
    mut bytes: List[u8] = []
    if point < 128 {
      mut bytes.push(value_of(point))
    } else if point < 2048 {
      mut bytes.push(value_of(192 + point / 64))
      mut bytes.push(value_of(128 + point % 64))
    } else if point < 65536 {
      mut bytes.push(value_of(224 + point / 4096))
      mut bytes.push(value_of(128 + point / 64 % 64))
      mut bytes.push(value_of(128 + point % 64))
    } else {
      mut bytes.push(value_of(240 + point / 262144))
      mut bytes.push(value_of(128 + point / 4096 % 64))
      mut bytes.push(value_of(128 + point / 64 % 64))
      mut bytes.push(value_of(128 + point % 64))
    }
    match text_of_bytes(bytes) {
      Ok(made) => Some(made),
      Err(_) => None,
    }
  }
  /// The integer a decimal text writes, with `-` before a negative one.
  pub fn parse_int(self) -> Option[Int] {
    count := length_of(self)
    mut at: s64 = 0
    mut negative := false
    if count > 0 && runtime_load_byte(bytes_of(self), 0) == 45 {
      negative = true
      at = 1
    }
    if at >= count {
      return None
    }
    mut total: s64 = 0
    while at < count {
      digit := runtime_load_byte(bytes_of(self), at) - 48
      if digit < 0 || digit > 9 {
        return None
      }
      total = total * 10 + digit
      at += 1
    }
    if negative {
      Some(int_of(-total))
    } else {
      Some(int_of(total))
    }
  }
}

fn is_space(_byte: s64) -> Bool {
  _byte == 32 || _byte == 9 || _byte == 10 || _byte == 13
}

/// `text` with each byte from `low` to `high` moved by `shift`.
fn shifted(_text: String, _low: s64, _high: s64, _shift: s64) -> String {
  count := length_of(_text)
  copy := runtime_text_new(count)
  mut at: s64 = 0
  while at < count {
    byte := runtime_load_byte(bytes_of(_text), at)
    if byte >= _low && byte <= _high {
      _ := runtime_store_byte(runtime_text_address(copy), at, byte + _shift)
    } else {
      _ := runtime_store_byte(runtime_text_address(copy), at, byte)
    }
    at += 1
  }
  owned_of(copy)
}

impl Add for String {
  fn add(self, other: String) -> String {
    joined_pair(self, other)
  }
}

impl Ord for String {
  fn lt(self, other: String) -> Bool {
    runtime_text_compare(word_of(self), word_of(other)) < 0
  }
  fn le(self, other: String) -> Bool {
    runtime_text_compare(word_of(self), word_of(other)) <= 0
  }
  fn gt(self, other: String) -> Bool {
    runtime_text_compare(word_of(self), word_of(other)) > 0
  }
  fn ge(self, other: String) -> Bool {
    runtime_text_compare(word_of(self), word_of(other)) >= 0
  }
}

impl Display for Int {
  fn text(self) -> String {
    owned_of(runtime_int_text(word_of(self)))
  }
}

impl Display for s8 {
  fn text(self) -> String {
    owned_of(runtime_integer_text(word_of(self), 1))
  }
}

impl Display for u8 {
  fn text(self) -> String {
    owned_of(runtime_integer_text(word_of(self), 0))
  }
}

impl Display for s16 {
  fn text(self) -> String {
    owned_of(runtime_integer_text(word_of(self), 1))
  }
}

impl Display for u16 {
  fn text(self) -> String {
    owned_of(runtime_integer_text(word_of(self), 0))
  }
}

impl Display for s32 {
  fn text(self) -> String {
    owned_of(runtime_integer_text(word_of(self), 1))
  }
}

impl Display for u32 {
  fn text(self) -> String {
    owned_of(runtime_integer_text(word_of(self), 0))
  }
}

impl Display for s64 {
  fn text(self) -> String {
    owned_of(runtime_integer_text(word_of(self), 1))
  }
}

impl Display for u64 {
  fn text(self) -> String {
    owned_of(runtime_integer_text(word_of(self), 0))
  }
}
