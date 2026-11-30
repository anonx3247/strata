//! Canonical layout: a document of words and places where a line may break, written at a width.

/// Text with the places where its lines may break.
pub type Document =
  // text with no line break in it
  | Words(String)
  | Sequence(List[Document])
  // its breaks are all taken, or none is
  | Group(Document)
  // its lines are indented one step more
  | Nested(Document)
  // a line break, or this text when its group stays on one line
  | Line(String)
  // a line break always
  | Forced
  // an empty line, then a line break
  | Blank
  // this text when its group is broken
  | WhenBroken(String)
  // a line of its own that starts at the margin, whatever the nesting
  | AtMargin(String)

/// What has been written so far.
type Progress = {
  text: String,
  column: Int,
  // a line break is owed, with this indentation, written before the next words
  owed: Option[Int],
}

/// The width of text until the next place a line may break.
type Lead = { width: Int, ended: Bool }

/// The document as text: each group on one line when it fits in `width`
/// columns, its breaks taken otherwise, each step of nesting `indentation`
/// spaces.
pub fn render(_document: Document, _width: Int, _indentation: Int) -> String {
  start := Progress { text: "", column: 0, owed: None }
  written := render_part(_document, 0, false, 0, _width, _indentation, start)
  written.text
}

/// One part written after `progress`. `flat` says its group stays on one
/// line; `trailing` is the width of what follows it on its line.
fn render_part(
  _document: Document,
  _depth: Int,
  _flat: Bool,
  _trailing: Int,
  _width: Int,
  _indentation: Int,
  _progress: Progress,
) -> Progress {
  match _document {
    Words(text) => write_words(_progress, text),
    Sequence(parts) => {
      mut current := _progress
      mut index := 0
      for part in parts {
        lead := lead_of_rest(parts, index + 1, _flat)
        after := if lead.ended {
          lead.width
        } else {
          lead.width + _trailing
        }
        current = render_part(
          part,
          _depth,
          _flat,
          after,
          _width,
          _indentation,
          current,
        )
        index += 1
      }
      current
    },
    Group(inner) => {
      fits := _flat
        || match flat_width(inner) {
          Some(needed) => column_of(_progress) + needed + _trailing <= _width,
          None => false,
        }
      render_part(
        inner,
        _depth,
        fits,
        _trailing,
        _width,
        _indentation,
        _progress,
      )
    },
    Nested(inner) => render_part(
      inner,
      _depth + 1,
      _flat,
      _trailing,
      _width,
      _indentation,
      _progress,
    ),
    Line(text) => if _flat {
      write_words(_progress, text)
    } else {
      Progress {
        text: _progress.text,
        column: 0,
        owed: _depth * _indentation,
      }
    },
    Forced => Progress {
      text: _progress.text,
      column: 0,
      owed: _depth * _indentation,
    },
    Blank => Progress {
      text: _progress.text + "\n",
      column: 0,
      owed: _depth * _indentation,
    },
    WhenBroken(text) => if _flat {
      _progress
    } else {
      write_words(_progress, text)
    },
    AtMargin(text) => {
      line := write_words(
        Progress { text: _progress.text, column: 0, owed: 0 },
        text,
      )
      Progress {
        text: line.text,
        column: 0,
        owed: _depth * _indentation,
      }
    },
  }
}

/// Words written on the current line, after the line break owed.
fn write_words(_progress: Progress, _text: String) -> Progress {
  if _text == "" {
    return _progress
  }
  match _progress.owed {
    Some(spaces) => Progress {
      text: _progress.text + "\n" + spaces_of(spaces) + _text,
      column: spaces + text_width(_text),
      owed: None,
    },
    None => Progress {
      text: _progress.text + _text,
      column: _progress.column + text_width(_text),
      owed: None,
    },
  }
}

/// That many spaces.
pub fn spaces_of(_count: Int) -> String {
  mut text := ""
  mut left := _count
  while left > 0 {
    text += " "
    left -= 1
  }
  text
}

/// The columns a text takes: its code points.
pub fn text_width(_text: String) -> Int {
  mut count := 0
  for index in 0..byte_len(_text) {
    byte := Int(byte_at(_text, index))
    if byte < 128 || byte >= 192 {
      count += 1
    }
  }
  count
}

/// The lead of the parts from `index` on.
fn lead_of_rest(_parts: List[Document], _index: Int, _flat: Bool) -> Lead {
  mut total := 0
  mut position := _index
  while position < len(_parts) {
    lead := lead_of(_parts[position], _flat)
    total += lead.width
    if lead.ended {
      return Lead { width: total, ended: true }
    }
    position += 1
  }
  Lead { width: total, ended: false }
}

/// The width of a document's start, up to the first place its line may
/// break. A group not yet laid out is taken as broken.
fn lead_of(_document: Document, _flat: Bool) -> Lead {
  match _document {
    Words(text) => Lead { width: text_width(text), ended: false },
    Sequence(parts) => lead_of_rest(parts, 0, _flat),
    Group(inner) => lead_of(inner, _flat),
    Nested(inner) => lead_of(inner, _flat),
    Line(text) => if _flat {
      Lead { width: text_width(text), ended: false }
    } else {
      Lead { width: 0, ended: true }
    },
    Forced => Lead { width: 0, ended: true },
    Blank => Lead { width: 0, ended: true },
    WhenBroken(_) => Lead { width: 0, ended: false },
    AtMargin(_) => Lead { width: 0, ended: true },
  }
}

/// The width of a document on one line; None when it holds a forced break.
pub fn flat_width(_document: Document) -> Option[Int] {
  match _document {
    Words(text) => text_width(text),
    Sequence(parts) => {
      mut total := 0
      for part in parts {
        match flat_width(part) {
          Some(needed) => {
            total += needed
          },
          None => return None,
        }
      }
      total
    },
    Group(inner) => flat_width(inner),
    Nested(inner) => flat_width(inner),
    Line(text) => text_width(text),
    Forced => None,
    Blank => None,
    WhenBroken(_) => 0,
    AtMargin(_) => None,
  }
}

/// The column the next words start at.
fn column_of(_progress: Progress) -> Int {
  _progress.owed or _progress.column
}

/// The code points of a text.
pub fn code_points(_text: String) -> List[Int] {
  mut points: List[Int] = []
  mut current := 0
  mut started := false
  for index in 0..byte_len(_text) {
    byte := Int(byte_at(_text, index))
    if byte >= 128 && byte < 192 {
      current = current * 64 + (byte - 128)
    } else {
      if started {
        mut points.push(current)
      }
      started = true
      current = if byte < 128 {
        byte
      } else if byte < 224 {
        byte - 192
      } else if byte < 240 {
        byte - 224
      } else {
        byte - 240
      }
    }
  }
  if started {
    mut points.push(current)
  }
  points
}

/// The text of one code point; empty for what is no scalar value.
pub fn code_point_text(_code: Int) -> String {
  if _code >= 0 && _code <= 1114111 && !(_code >= 55296 && _code <= 57343) {
    String.from_code_point(_code) or ""
  } else {
    ""
  }
}

/// Items between brackets: `(a, b)` on one line, else one item per line
/// with a trailing comma.
pub fn listed(_opening: String, _items: List[Document], _closing: String) -> Document {
  if len(_items) == 0 {
    return Words(_opening + _closing)
  }
  Group(Sequence([
    Words(_opening),
    Nested(Sequence([Line("")] + separated(_items))),
    Line(""),
    Words(_closing),
  ]))
}

/// Items with a comma after each but the last, which has one when its
/// group is broken.
fn separated(_items: List[Document]) -> List[Document] {
  mut parts: List[Document] = []
  mut index := 0
  for item in _items {
    mut parts.push(item)
    if index + 1 < len(_items) {
      mut parts.push(Words(","))
      mut parts.push(Line(" "))
    } else {
      mut parts.push(WhenBroken(","))
    }
    index += 1
  }
  parts
}

/// Items between braces: `{ a, b }` on one line, else one item per line
/// with a trailing comma.
pub fn spaced_listed(
  _opening: String,
  _items: List[Document],
  _closing: String,
) -> Document {
  if len(_items) == 0 {
    return Words(_opening + _closing)
  }
  Group(Sequence([
    Words(_opening),
    Nested(Sequence([Line(" ")] + separated(_items))),
    Line(" "),
    Words(_closing),
  ]))
}

/// Lines between braces, each on a line of its own, one step in.
pub fn braced_lines(_lines: List[Document]) -> Document {
  if len(_lines) == 0 {
    return Words("{}")
  }
  mut parts: List[Document] = []
  for line in _lines {
    mut parts.push(Forced)
    mut parts.push(line)
  }
  Sequence(
    [Words("{"), Nested(Sequence(parts)), Forced, Words("}")],
  )
}

/// Documents one after another on one line.
pub fn beside(_parts: List[Document]) -> Document {
  Sequence(_parts)
}

/// Items with a separator's words between them.
pub fn joined(_items: List[Document], _separator: String) -> Document {
  mut parts: List[Document] = []
  mut index := 0
  for item in _items {
    if index > 0 {
      mut parts.push(Words(_separator))
    }
    mut parts.push(item)
    index += 1
  }
  Sequence(parts)
}

/// a group that fits stays on one line
test a_group_that_fits_stays_on_one_line {
  list := Group(Sequence([Words("f("), Nested(Sequence(
    [Line(""), Words("a,"), Line(" "), Words("b"), WhenBroken(",")],
  )), Line(""), Words(")")]))
  assert render(list, 80, 2) == "f(a, b)"
  assert render(list, 5, 2) == "f(\n  a,\n  b,\n)"
}
