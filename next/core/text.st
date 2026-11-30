//! `String`, `Display`, `concat` and the string functions (SPEC.md 12.5).
//! Interim: each built-in operation is a `?primitive`, which the backend gives.

/// Text, as valid UTF-8. Positions in it are byte offsets.
pub type String = ?primitive

/// Where bytes stop being UTF-8.
pub type InvalidUtf8 = { pub at: Natural }

/// What a user reads of a value. Every type has the structural impl; a type's own impl replaces it.
pub trait Display {
  fn text(self) -> String
}

/// What a programmer reads of a value: the value as code. Every type has the structural impl; a type's own impl replaces it.
pub trait Debug {
  fn debug(self) -> String
}

/// A text with at least one byte.
pub type NonEmptyString = String where byte_len(it) > 0

/// The texts one after the other: what an f-string is.
pub fn concat(_parts: List[String]) -> String {
  ?primitive
}

/// The texts one after the other, with a separator between each two.
pub fn join(_parts: List[String], _separator: String) -> String {
  ?primitive
}

/// The text these bytes are, when they are UTF-8.
pub fn text_of_bytes(_bytes: List[u8]) -> Result[String, InvalidUtf8] {
  ?primitive
}

impl String {
  /// The number of bytes.
  pub fn byte_len(self) -> Natural {
    ?primitive
  }
  /// The byte at an offset.
  pub fn byte_at(self, _offset: Int) -> u8 {
    ?primitive
  }
  /// The bytes.
  pub fn bytes(self) -> List[u8] {
    ?primitive
  }
  /// The text from byte `_from` up to byte `_to`, which is left out.
  pub fn slice(self, _from: Int, _to: Int) -> String {
    ?primitive
  }
  /// Whether `_part` is somewhere in the text.
  pub fn contains(self, _part: String) -> Bool {
    ?primitive
  }
  /// Whether the text starts with `_part`.
  pub fn starts_with(self, _part: String) -> Bool {
    ?primitive
  }
  /// Whether the text ends with `_part`.
  pub fn ends_with(self, _part: String) -> Bool {
    ?primitive
  }
  /// The parts between each two occurrences of a separator.
  pub fn split(self, _separator: String) -> List[String] {
    ?primitive
  }
  /// The text without the white space at its ends.
  pub fn trimmed(self) -> String {
    ?primitive
  }
  /// The text in lowercase.
  pub fn lowercase(self) -> String {
    ?primitive
  }
  /// The text in uppercase.
  pub fn uppercase(self) -> String {
    ?primitive
  }
  /// The text with each `_old` replaced by `_new`.
  pub fn replace(self, _old: String, _new: String) -> String {
    ?primitive
  }
  /// The text `_count` times over.
  pub fn repeat(self, _count: Int) -> String {
    ?primitive
  }
  /// Less than 0 when the text comes before `_other` by its bytes, 0 when they are equal, more than 0 when it comes after.
  pub fn compare(self, _other: String) -> Int {
    ?primitive
  }
  /// The text of one code point, when the number is one.
  pub fn from_code_point(_point: Int) -> Option[String] {
    ?primitive
  }
  /// The integer the text writes in decimal, when it writes one.
  pub fn parse_int(self) -> Option[Int] {
    ?primitive
  }
}

impl Add for String {
  fn add(self, other: String) -> String {
    ?primitive
  }
}

impl Ord for String {
  fn lt(self, other: String) -> Bool {
    ?primitive
  }
  fn le(self, other: String) -> Bool {
    ?primitive
  }
  fn gt(self, other: String) -> Bool {
    ?primitive
  }
  fn ge(self, other: String) -> Bool {
    ?primitive
  }
}
