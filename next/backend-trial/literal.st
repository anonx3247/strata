//! Values as the lab's `debug` prints them, read back: the bridge that brings stored packages from the lab-built front end to this trial until the front end runs in the new language.
//! A text's `\` is printed as it is, so a `\` before `n`, `t`, `r`, `"` or `0` is read back as the escape.

pub type Literal =
  | NumberLiteral(Int)
  | TextLiteral(String)
  /// A list, a tuple or a set.
  | SequenceLiteral(List[Literal])
  | DictLiteral(List[(Literal, Literal)])
  /// A record with its fields' values in order, a member with its contents, or an atom.
  | NamedLiteral { pub name: String, pub parts: List[Literal] }

/// A place in the bytes being read.
type Reader = { bytes: List[u8], at: Int }

fn peek(_reader: Reader) -> Int {
  match _reader.bytes.get(_reader.at) {
    Some(byte) => Int(byte),
    None => 0,
  }
}

fn skip_spaces(mut _reader: Reader) {
  while peek(_reader) == 32 || peek(_reader) == 10 {
    mut _reader.at = _reader.at + 1
  }
}

/// Reads `byte` if it is next, after spaces.
fn accept(mut _reader: Reader, _byte: Int) -> Bool {
  skip_spaces(mut _reader)
  if peek(_reader) == _byte {
    mut _reader.at = _reader.at + 1
    true
  } else {
    false
  }
}

fn is_name_byte(_byte: Int) -> Bool {
  (_byte >= 97 && _byte <= 122) || (_byte >= 65 && _byte <= 90) || (_byte >= 48 && _byte <= 57) || _byte == 95
}

fn text_of_range(_reader: Reader, _from: Int, _to: Int) -> String {
  match text_of_bytes(_reader.bytes.slice(_from, _to)) {
    Ok(text) => text,
    Err(_) => "",
  }
}

fn read_text(mut _reader: Reader) -> Literal {
  mut bytes: List[u8] = []
  while peek(_reader) != 34 && _reader.at < _reader.bytes.len() {
    byte := peek(_reader)
    mut _reader.at = _reader.at + 1
    if byte == 92 {
      next := peek(_reader)
      if next == 110 {
        mut bytes.push(10)
        mut _reader.at = _reader.at + 1
      } else if next == 116 {
        mut bytes.push(9)
        mut _reader.at = _reader.at + 1
      } else if next == 114 {
        mut bytes.push(13)
        mut _reader.at = _reader.at + 1
      } else if next == 48 {
        mut bytes.push(0)
        mut _reader.at = _reader.at + 1
      } else if next == 34 {
        mut bytes.push(34)
        mut _reader.at = _reader.at + 1
      } else {
        mut bytes.push(92)
      }
    } else {
      mut bytes.push(_reader.bytes.get(_reader.at - 1) or 0)
    }
  }
  mut _reader.at = _reader.at + 1
  match text_of_bytes(bytes) {
    Ok(text) => TextLiteral(text),
    Err(_) => TextLiteral(""),
  }
}

/// Values separated by commas, up to the closing byte.
fn read_sequence(mut _reader: Reader, _close: Int) -> List[Literal] {
  mut items: List[Literal] = []
  while !accept(mut _reader, _close) && _reader.at < _reader.bytes.len() {
    mut items.push(read_value(mut _reader))
    _ := accept(mut _reader, 44)
  }
  items
}

fn read_value(mut _reader: Reader) -> Literal {
  skip_spaces(mut _reader)
  byte := peek(_reader)
  if byte == 34 {
    mut _reader.at = _reader.at + 1
    return read_text(mut _reader)
  }
  if byte == 91 {
    mut _reader.at = _reader.at + 1
    return SequenceLiteral(read_sequence(mut _reader, 93))
  }
  if byte == 40 {
    mut _reader.at = _reader.at + 1
    return SequenceLiteral(read_sequence(mut _reader, 41))
  }
  if byte == 45 || (byte >= 48 && byte <= 57) {
    start := _reader.at
    mut _reader.at = _reader.at + 1
    while peek(_reader) >= 48 && peek(_reader) <= 57 {
      mut _reader.at = _reader.at + 1
    }
    return NumberLiteral(text_of_range(_reader, start, _reader.at).parse_int() or 0)
  }
  start := _reader.at
  while is_name_byte(peek(_reader)) {
    mut _reader.at = _reader.at + 1
  }
  name := text_of_range(_reader, start, _reader.at)
  if name == "" {
    mut _reader.at = _reader.at + 1
    return NamedLiteral { name: "", parts: [] }
  }
  if name == "Dict" {
    mut pairs: List[(Literal, Literal)] = []
    _ := accept(mut _reader, 123)
    while !accept(mut _reader, 125) && _reader.at < _reader.bytes.len() {
      key := read_value(mut _reader)
      _ := accept(mut _reader, 58)
      value := read_value(mut _reader)
      mut pairs.push((key, value))
      _ := accept(mut _reader, 44)
    }
    return DictLiteral(pairs)
  }
  if name == "Set" {
    _ := accept(mut _reader, 123)
    return SequenceLiteral(read_sequence(mut _reader, 125))
  }
  if accept(mut _reader, 40) {
    return NamedLiteral { name, parts: read_sequence(mut _reader, 41) }
  }
  if accept(mut _reader, 123) {
    mut parts: List[Literal] = []
    while !accept(mut _reader, 125) && _reader.at < _reader.bytes.len() {
      skip_spaces(mut _reader)
      while is_name_byte(peek(_reader)) {
        mut _reader.at = _reader.at + 1
      }
      _ := accept(mut _reader, 58)
      mut parts.push(read_value(mut _reader))
      _ := accept(mut _reader, 44)
    }
    return NamedLiteral { name, parts }
  }
  NamedLiteral { name, parts: [] }
}

/// The value a text writes.
pub fn read_literal(_text: String) -> Literal {
  mut reader := Reader { bytes: _text.bytes(), at: 0 }
  read_value(mut reader)
}

pub fn number_of(_literal: Literal) -> Int {
  match _literal {
    NumberLiteral(value) => value,
    _ => 0,
  }
}

pub fn text_of(_literal: Literal) -> String {
  match _literal {
    TextLiteral(value) => value,
    _ => "",
  }
}

pub fn truth_of(_literal: Literal) -> Bool {
  match _literal {
    NamedLiteral { name, .. } => name == "true",
    _ => false,
  }
}

pub fn items_of(_literal: Literal) -> List[Literal] {
  match _literal {
    SequenceLiteral(items) => items,
    _ => [],
  }
}

pub fn pairs_of(_literal: Literal) -> List[(Literal, Literal)] {
  match _literal {
    DictLiteral(pairs) => pairs,
    _ => [],
  }
}

pub fn name_of_literal(_literal: Literal) -> String {
  match _literal {
    NamedLiteral { name, .. } => name,
    _ => "",
  }
}

/// The part at `index` of a record's or a member's contents.
pub fn part_of(_literal: Literal, _index: Int) -> Literal {
  match _literal {
    NamedLiteral { parts, .. } => parts.get(_index) or NumberLiteral(0),
    _ => NumberLiteral(0),
  }
}
