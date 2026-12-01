//! The lexer of SPEC.md section 1: a text's tokens, and the printer that writes tokens back as text.

use core.interim.{list_folder, read_bytes}
use token.{
  Token,
  TokenKind,
  LexError,
  FormatPart,
  CommentToken,
  DecimalToken,
  DocCommentToken,
  End,
  FormatStringToken,
  FormatText,
  HoleToken,
  Identifier,
  IntegerToken,
  Interpolation,
  Keyword,
  ModuleDocToken,
  Newline,
  Punctuation,
  RawStringToken,
  StringToken,
  WildcardToken,
}
use tree.{LiteralNumber, Large, Small}

/// A place in a text for messages: both from 1, the column in code points.
pub type LineColumn = {
  pub line: Int where it >= 1,
  pub column: Int where it >= 1,
}

/// A code point read from a text and the bytes it took. `code` is -1 for
/// bytes that are no UTF-8 sequence.
type Character = { code: Int, size: Int where it >= 1 }

/// One token read: its kind and the offset after it.
type Read = { kind: TokenKind, end: Int }

/// The tokens of a text as read, before layout, with the offsets where
/// each starts and ends: no token ends before its start or after the next
/// one's start.
pub type Scan = {
  pub tokens: List[Token],
  pub starts: List[Int],
  pub ends: List[Int],
  pub end: Int,
} where it.ends.len() == it.starts.len()
  && it.tokens.len() == it.starts.len()
  && (0..it.starts.len()).all(i -> it.starts[i] <= it.ends[i])
  && (1..it.starts.len()).all(i -> it.ends[i - 1] <= it.starts[i])

/// A run of digits, each as its value, and the offset after the run.
type Digits = { values: List[Int], end: Int }

/// A quotient and remainder of a natural number by a small divisor.
type Division = { quotient: List[Int], remainder: Int }

/// A value from 0 to 15.
pub type HexDigit = Int where it >= 0 && it < 16

/// A run of an f-string's text, and what ends it at `end`: the closing
/// quote, or the `{` of an interpolation.
type TextRun = { text: String, end: Int, closes: Bool }

/// The line and column of a byte offset of `text`.
pub fn line_column(text: String, position: Int) -> LineColumn {
  mut line := 1
  mut column := 1
  mut index := 0
  limit: Int = if position < text.byte_len() {
    position
  } else {
    text.byte_len()
  }
  while index < limit {
    byte := Int(text.byte_at(index))
    if byte == 10 {
      line += 1
      column = 1
    } else if !is_continuation(byte) {
      column += 1
    }
    index += 1
  }
  LineColumn { line, column }
}

fn is_continuation(_byte: Int) -> Bool {
  _byte >= 128 && _byte < 192
}

/// Reading a written hexadecimal digit gives its value back.
pub law hex_digits_round_trip(_value: HexDigit)
  holds hex_digit_value(hex_digit_byte(_value)) == Some(_value)
  by {
    if _value < 10 {
      simplify
      arithmetic
    } else {
      simplify
      arithmetic
    }
  }

/// The value of a hexadecimal digit.
fn hex_digit_value(_byte: Int) -> Option[HexDigit] {
  if _byte >= 48 && _byte <= 57 {
    _byte - 48
  } else if _byte >= 97 && _byte <= 102 {
    _byte - 87
  } else if _byte >= 65 && _byte <= 70 {
    _byte - 55
  } else {
    None
  }
}

/// The lowercase hexadecimal digit of a value, as a byte.
fn hex_digit_byte(_value: HexDigit) -> Int {
  if _value < 10 {
    _value + 48
  } else {
    _value + 87
  }
}

/// Section 1.11: `lex(render(ts)) == Ok(ts)` for the tokens of any text,
/// but where `render` must part two tokens that the text wrote together.
pub law lex_render(_text: String)
  holds match lex(_text) {
    Ok(tokens) => forces_some_space(tokens) || renders_back(text_bytes(_text)),
    Err(_) => true,
  }
  by ?proof_of_lex_render

/// The tokens of `text`, ending with `End`, or the first error.
pub fn lex(_text: String) -> Result[List[Token], LexError] {
  lex_bytes(text_bytes(_text))
}

/// `lex` on a text given as its bytes, which need not be valid UTF-8.
pub fn lex_bytes(_bytes: List[Int]) -> Result[List[Token], LexError] {
  scanned := scan_text(_bytes)!
  keep_marked(tokens: scanned.tokens, keeps: layout_keeps(scanned.tokens))
}

/// The tokens of a text before layout drops newlines, with each token's end.
pub fn scan_text(_bytes: List[Int]) -> Result[Scan, LexError] {
  start := if byte_or_end(bytes: _bytes, position: 0) == 239
    && byte_or_end(bytes: _bytes, position: 1) == 187
    && byte_or_end(bytes: _bytes, position: 2) == 191 {
    3
  } else {
    0
  }
  scan(bytes: _bytes, start, opening: -1)
}

/// The byte at a position, or -1 outside the text.
fn byte_or_end(bytes: List[Int], position: Int) -> Int {
  if position >= 0 && position < bytes.len() {
    bytes[position]
  } else {
    -1
  }
}

/// Reads tokens from `start`. With `opening` negative, to the end of the
/// text, and adds `End`. Else `opening` is the `{` of an interpolation, and
/// the tokens end before the `}` that matches it.
fn scan(
  bytes: List[Int],
  start: Int where it >= 0,
  opening: Int,
) -> Result[Scan, LexError]
  decreases bytes.len() - start {
  mut tokens: List[Token] = []
  mut starts: List[Int] = []
  mut ends: List[Int] = []
  mut position := start
  mut space := opening < 0
  mut depth := 0
  mut module_doc_allowed := true
  mut after_dot := false
  while position < bytes.len()
    invariant position >= start
    invariant ends.len() == starts.len()
    invariant tokens.len() == starts.len()
    invariant (0..starts.len()).all(i -> starts[i] <= ends[i])
    invariant (1..starts.len()).all(i -> ends[i - 1] <= starts[i])
    invariant starts.len() > 0 ==> ends[starts.len() - 1] <= position {
    byte := byte_or_end(bytes, position)
    if byte == 32 || byte == 9 {
      position += 1
      space = true
      continue
    }
    if byte == 10
      || byte == 13 && byte_or_end(bytes, position: position + 1) == 10 {
      if opening >= 0 {
        return failure(position: opening, message: "an unclosed interpolation")
      }
      size := if byte == 10 {
        1
      } else {
        2
      }
      mut tokens.push(Token { kind: Newline, position, space_before: space })
      mut starts.push(position)
      mut ends.push(position + size)
      position += size
      space = true
      after_dot = false
      continue
    }
    if opening >= 0 && byte == 125 && depth == 0 {
      if tokens.len() == 0 {
        return failure(position: opening, message: "an empty interpolation")
      }
      return Scan { tokens, starts, ends, end: position + 1 }
    }
    mut kind := End
    mut end := position
    if byte == 102 && byte_or_end(bytes, position: position + 1) == 34 {
      mut parts: List[FormatPart] = []
      mut cursor := position + 2
      mut closed := false
      while cursor < bytes.len()
        invariant cursor >= position + 2 {
        run := read_format_text(
          bytes,
          start: position,
          position: cursor,
        ) except error { return within(opening, error) }
        if run.end < cursor || run.end >= bytes.len() {
          return within(
            opening,
            error: failure(position, message: unclosed_string()),
          )
        }
        if run.text != "" {
          mut parts.push(FormatText(run.text))
        }
        if run.closes {
          closed = true
          cursor = run.end + 1
          break
        }
        inner := scan(bytes, start: run.end + 1, opening: run.end)!
        if inner.end <= run.end {
          return failure(
            position: run.end,
            message: "an unclosed interpolation",
          )
        }
        mut parts.push(Interpolation(inner.tokens))
        cursor = inner.end
      }
      if !closed {
        return within(
          opening,
          error: failure(position, message: unclosed_string()),
        )
      }
      kind = FormatStringToken(parts)
      end = cursor
    } else {
      read := read_token(bytes, position, after_dot) except error {
        return within(opening, error)
      }
      kind = read.kind
      end = read.end
    }
    if end <= position {
      return failure(
        position,
        message: "a character not allowed outside strings and comments",
      )
    }
    if is_comment(kind) {
      if opening >= 0 {
        return failure(position, message: "a comment in an interpolation")
      }
      if kind is ModuleDocToken(_) && !module_doc_allowed {
        return failure(position, message: "`//!` after the first token")
      }
    } else {
      module_doc_allowed = false
    }
    if kind == Punctuation("{") {
      if opening >= 0 && position == opening + 1 {
        return failure(position: opening, message: "`{{` in an f-string")
      }
      depth += 1
    }
    if kind == Punctuation("}") {
      depth -= 1
    }
    mut tokens.push(Token { kind, position, space_before: space })
    mut starts.push(position)
    mut ends.push(end)
    space = is_comment(kind)
    after_dot = kind == Punctuation(".")
    position = end
  }
  if opening >= 0 {
    return failure(position: opening, message: "an unclosed interpolation")
  }
  mut tokens.push(Token { kind: End, position, space_before: space })
  mut starts.push(position)
  mut ends.push(position)
  Scan { tokens, starts, ends, end: position }
}

fn failure(position: Int, message: String) -> LexError {
  LexError { position, message }
}

/// Reads an f-string's text from `position` up to its closing quote or its
/// next interpolation. `start` is the f-string's.
fn read_format_text(
  bytes: List[Int],
  start, position: Int,
) -> Result[TextRun, LexError] {
  mut text := ""
  mut index := position
  while index < bytes.len() {
    byte := byte_or_end(bytes, position: index)
    if byte == 34 || byte == 123 {
      return TextRun { text, end: index, closes: byte == 34 }
    }
    if byte == 125 {
      return failure(
        position: index,
        message: "`}` alone in an f-string's text",
      )
    }
    if byte == 92 {
      escape := read_escape(bytes, position: index)!
      text += character_text(escape.code)
      index += escape.size
      continue
    }
    character := read_character(bytes, position: index)!
    if character.code == 10 {
      return failure(position: start, message: unclosed_string())
    }
    if is_control(character.code) {
      return failure(
        position: index,
        message: "a control character in a string",
      )
    }
    text += character_text(character.code)
    index += character.size
  }
  failure(position: start, message: unclosed_string())
}

/// Reads an escape from its `\`: the code point it stands for and its size.
fn read_escape(bytes: List[Int], position: Int) -> Result[Character, LexError] {
  next := byte_or_end(bytes, position: position + 1)
  simple := if next == 110 {
    10
  } else if next == 116 {
    9
  } else if next == 114 {
    13
  } else if next == 48 {
    0
  } else if next == 92 || next == 34 || next == 123 || next == 125 {
    next
  } else {
    -1
  }
  if simple >= 0 {
    return Character { code: simple, size: 2 }
  }
  if next != 117 || byte_or_end(bytes, position: position + 2) != 123 {
    return failure(position, message: "an unknown escape")
  }
  mut code := 0
  mut count := 0
  mut index := position + 3
  while index < bytes.len() && count < 7 {
    match hex_digit_value(byte_or_end(bytes, position: index)) {
      Some(value) => {
        code = code * 16 + value
        count += 1
        index += 1
      },
      None => {
        break
      },
    }
  }
  if count == 0 || byte_or_end(bytes, position: index) != 125 {
    return failure(position, message: "an unknown escape")
  }
  if count > 6 || !is_scalar_value(code) {
    return failure(
      position,
      message: "an escape `\\u{…}` out of range or a surrogate",
    )
  }
  Character { code, size: index + 1 - position }
}

fn is_scalar_value(_code: Int) -> Bool {
  _code >= 0 && _code <= 1114111 && !(_code >= 55296 && _code <= 57343)
}

/// The text of one code point; empty for what is no scalar value.
fn character_text(_code: Int) -> String {
  if _code >= 0 && _code <= 1114111 && !(_code >= 55296 && _code <= 57343) {
    String.from_code_point(_code) or ""
  } else {
    ""
  }
}

/// The character at a position under the rules of section 1.1: a CR LF pair
/// reads as one LF.
fn read_character(
  bytes: List[Int],
  position: Int,
) -> Result[Character, LexError] {
  character := decode(bytes, position)
  if character.code < 0 {
    return failure(position, message: "invalid UTF-8")
  }
  if character.code == 65279 {
    return failure(position, message: "a byte order mark not at the start")
  }
  if character.code == 13 {
    if byte_or_end(bytes, position: position + 1) == 10 {
      return Character { code: 10, size: 2 }
    }
    return failure(position, message: "a CR not followed by LF")
  }
  character
}

/// The UTF-8 sequence at a position, decoded.
fn decode(bytes: List[Int], position: Int) -> Character {
  first := byte_or_end(bytes, position)
  second := byte_or_end(bytes, position: position + 1)
  third := byte_or_end(bytes, position: position + 2)
  fourth := byte_or_end(bytes, position: position + 3)
  invalid := Character { code: -1, size: 1 }
  if first < 128 {
    return Character { code: first, size: 1 }
  }
  if first < 194 {
    return invalid
  }
  if first < 224 {
    if !is_continuation(second) {
      return invalid
    }
    return Character { code: (first - 192) * 64 + (second - 128), size: 2 }
  }
  if first < 240 {
    if !is_continuation(second) || !is_continuation(third) {
      return invalid
    }
    code := (first - 224) * 4096 + (second - 128) * 64 + (third - 128)
    if code < 2048 || code >= 55296 && code <= 57343 {
      return invalid
    }
    return Character { code, size: 3 }
  }
  if first < 245 {
    if !is_continuation(second)
      || !is_continuation(third)
      || !is_continuation(fourth) {
      return invalid
    }
    code := (first - 240) * 262144
      + (second - 128) * 4096
      + (third - 128) * 64
      + (fourth - 128)
    if code < 65536 || code > 1114111 {
      return invalid
    }
    return Character { code, size: 4 }
  }
  invalid
}

/// The message for a string that its line doesn't close.
fn unclosed_string() -> String {
  "a string not closed on its line"
}

/// A control character of section 1.6.
fn is_control(_code: Int) -> Bool {
  _code >= 0 && _code < 32 || _code == 127
}

/// An error found inside the interpolation that opens at `opening` (none
/// when negative): a string its line doesn't close leaves the interpolation
/// unclosed.
fn within(opening: Int, error: LexError) -> LexError {
  if opening >= 0 && error.message == unclosed_string() {
    failure(position: opening, message: "an unclosed interpolation")
  } else {
    error
  }
}

/// Reads the token that starts at `position`, which holds no space, no
/// line end and no f-string. `after_dot` says the token before is the
/// punctuation `.`.
fn read_token(
  bytes: List[Int],
  position: Int,
  after_dot: Bool,
) -> Result[Read, LexError] {
  byte := byte_or_end(bytes, position)
  next := byte_or_end(bytes, position: position + 1)
  if byte == 34 {
    return read_string(bytes, start: position)
  }
  if byte == 114 && next == 34 {
    return read_raw_string(bytes, start: position)
  }
  if is_word_start(byte) {
    end := word_end(bytes, start: position)
    return Read {
      kind: word_kind(ascii_text(bytes, start: position, end)),
      end,
    }
  }
  if is_decimal_digit(byte) {
    return read_number(bytes, start: position, integer_only: after_dot)
  }
  if byte == 47 && next == 47 {
    return read_comment(bytes, start: position)
  }
  if byte == 63 && is_word_start(next) {
    end := word_end(bytes, start: position + 1)
    name := ascii_text(bytes, start: position + 1, end)
    if word_kind(name) is Identifier(_) {
      return Read { kind: HoleToken(name), end }
    }
  }
  punctuation := punctuation_at(bytes, position)
  if punctuation != "" {
    return Read {
      kind: Punctuation(punctuation),
      end: position + punctuation.byte_len(),
    }
  }
  _ := read_character(bytes, position)!
  failure(
    position,
    message: "a character not allowed outside strings and comments",
  )
}

/// Reads a string literal from its opening quote.
fn read_string(bytes: List[Int], start: Int) -> Result[Read, LexError] {
  mut value := ""
  mut position := start + 1
  while position < bytes.len() {
    byte := byte_or_end(bytes, position)
    if byte == 34 {
      return Read { kind: StringToken(value), end: position + 1 }
    }
    if byte == 92 {
      escape := read_escape(bytes, position)!
      value += character_text(escape.code)
      position += escape.size
      continue
    }
    character := read_character(bytes, position)!
    if character.code == 10 {
      return failure(position: start, message: unclosed_string())
    }
    if is_control(character.code) {
      return failure(position, message: "a control character in a string")
    }
    value += character_text(character.code)
    position += character.size
  }
  failure(position: start, message: unclosed_string())
}

/// Reads a raw string from its `r`.
fn read_raw_string(bytes: List[Int], start: Int) -> Result[Read, LexError] {
  mut value := ""
  mut position := start + 2
  while position < bytes.len() {
    if byte_or_end(bytes, position) == 34 {
      return Read { kind: RawStringToken(value), end: position + 1 }
    }
    character := read_character(bytes, position)!
    if character.code == 10 {
      return failure(position: start, message: unclosed_string())
    }
    if is_control(character.code) {
      return failure(position, message: "a control character in a string")
    }
    value += character_text(character.code)
    position += character.size
  }
  failure(position: start, message: unclosed_string())
}

/// A byte that can start an identifier.
fn is_word_start(_byte: Int) -> Bool {
  is_letter(_byte) || _byte == 95
}

fn is_letter(_byte: Int) -> Bool {
  _byte >= 97 && _byte <= 122 || _byte >= 65 && _byte <= 90
}

/// The offset after the word that starts at `start`.
fn word_end(bytes: List[Int], start: Int) -> Int
  ensures it >= start {
  mut end := start
  while end < bytes.len() && is_word_byte(byte_or_end(bytes, position: end)) {
    end += 1
  }
  end
}

/// A byte that can continue an identifier.
fn is_word_byte(_byte: Int) -> Bool {
  is_letter(_byte) || is_decimal_digit(_byte) || _byte == 95
}

fn is_decimal_digit(_byte: Int) -> Bool {
  _byte >= 48 && _byte <= 57
}

/// The token a word is: the wildcard, a keyword or an identifier.
fn word_kind(_text: String) -> TokenKind
  ensures it is Identifier(_)
    ==> it == Identifier(_text) && !is_keyword(_text) {
  if _text == "_" {
    WildcardToken
  } else if is_keyword(_text) {
    Keyword(_text)
  } else {
    Identifier(_text)
  }
}

pub fn is_keyword(_text: String) -> Bool {
  keywords().contains(_text)
}

/// The keywords of section 1.3.
pub fn keywords() -> List[String] {
  [
    "fn",
    "type",
    "distinct",
    "trait",
    "impl",
    "test",
    "law",
    "lemma",
    "extern",
    "pub",
    "use",
    "as",
    "mock",
    "derive",
    "with",
    "blocking",
    "pure",
    "ghost",
    "let",
    "mut",
    "cap",
    "comptime",
    "move",
    "if",
    "else",
    "match",
    "while",
    "for",
    "in",
    "loop",
    "return",
    "break",
    "continue",
    "assert",
    "dbg",
    "except",
    "or",
    "true",
    "false",
    "is",
    "self",
    "Self",
    "it",
    "old",
    "spawn",
    "scope",
    "await",
    "select",
    "race",
    "supervised",
    "arena",
    "frozen",
    "requires",
    "ensures",
    "holds",
    "invariant",
    "decreases",
    "where",
    "assumed",
    "by",
    "assume",
    "calc",
    "simplify",
    "once",
    "unfold",
    "witness",
    "arithmetic",
    "nonlinear",
    "bits",
    "compute",
    "auto",
  ]
}

/// The text of the ASCII bytes from `start` to `end`.
fn ascii_text(bytes: List[Int], start, end: Int) -> String {
  mut text := ""
  mut index := start
  while index < end && index < bytes.len() {
    text += character_text(byte_or_end(bytes, position: index))
    index += 1
  }
  text
}

/// Reads a number literal from its first digit. With `integer_only`, the
/// literal has no fraction and no exponent.
fn read_number(
  bytes: List[Int],
  start: Int,
  integer_only: Bool,
) -> Result[Read, LexError] {
  malformed := failure(position: start, message: "a malformed number")
  second := byte_or_end(bytes, position: start + 1)
  if byte_or_end(bytes, position: start) == 48
    && (second == 120 || second == 98) {
    base := if second == 120 {
      16
    } else {
      2
    }
    digits := read_digits(bytes, start: start + 2, base)
    if digits.values.len() == 0
      || is_word_byte(byte_or_end(bytes, position: digits.end)) {
      return malformed
    }
    return Read {
      kind: IntegerToken(
        number_of_bytes(natural_of_digits(digits: digits.values, base)),
      ),
      end: digits.end,
    }
  }
  whole := read_digits(bytes, start, base: 10)
  if byte_or_end(bytes, position: start) == 48 && whole.values.len() > 1 {
    return malformed
  }
  mut position := whole.end
  mut values := whole.values
  mut exponent := 0
  mut is_decimal := false
  if !integer_only {
    if byte_or_end(bytes, position) == 46
      && is_decimal_digit(byte_or_end(bytes, position: position + 1)) {
      fraction := read_digits(bytes, start: position + 1, base: 10)
      values += fraction.values
      exponent = 0 - fraction.values.len()
      position = fraction.end
      is_decimal = true
    }
    mark := byte_or_end(bytes, position)
    if mark == 101 || mark == 69 {
      sign := byte_or_end(bytes, position: position + 1)
      mut index := if sign == 43 || sign == 45 {
        position + 2
      } else {
        position + 1
      }
      if is_decimal_digit(byte_or_end(bytes, position: index)) {
        mut written := 0
        while index < bytes.len()
          && is_decimal_digit(byte_or_end(bytes, position: index)) {
          written = written * 10 + (byte_or_end(bytes, position: index) - 48)
          if written > exponent_limit() {
            return malformed
          }
          index += 1
        }
        exponent = if sign == 45 {
          exponent - written
        } else {
          exponent + written
        }
        position = index
        is_decimal = true
      }
    }
  }
  if is_word_byte(byte_or_end(bytes, position)) {
    return malformed
  }
  if !is_decimal {
    return Read {
      kind: IntegerToken(
        number_of_bytes(natural_of_digits(digits: values, base: 10)),
      ),
      end: position,
    }
  }
  mut count := values.len()
  while count > 0 && values[count - 1] == 0 {
    count -= 1
    exponent += 1
  }
  if count == 0 {
    return Read {
      kind: DecimalToken { digits: Small(0), exponent: 0 },
      end: position,
    }
  }
  if exponent > exponent_limit() || exponent < 0 - exponent_limit() {
    return malformed
  }
  Read {
    kind: DecimalToken {
      digits: number_of_bytes(
        natural_of_digits(digits: values[0..count], base: 10),
      ),
      exponent,
    },
    end: position,
  }
}

/// Reads `digit { [ "_" ] digit }` in a base; no digits when none starts
/// at `start`.
fn read_digits(bytes: List[Int], start, base: Int) -> Digits {
  mut values: List[Int] = []
  mut position := start
  while position < bytes.len() {
    value := digit_value(byte: byte_or_end(bytes, position), base)
    if value >= 0 {
      mut values.push(value)
      position += 1
    } else if byte_or_end(bytes, position) == 95
      && values.len() > 0
      && digit_value(byte: byte_or_end(bytes, position: position + 1), base)
        >= 0 {
      position += 1
    } else {
      break
    }
  }
  Digits { values, end: position }
}

/// The value of a digit in a base (2, 10 or 16), or -1 for a byte that is
/// no digit of it.
fn digit_value(byte, base: Int) -> Int where it >= -1 && it < 16 {
  match hex_digit_value(byte) {
    Some(value) => if value < base {
      value
    } else {
      -1
    },
    None => -1,
  }
}

/// A natural number given as bytes, as a literal's value. The one place
/// that builds an integer of up to 64 bits.
fn number_of_bytes(_natural: List[Int]) -> LiteralNumber {
  bytes := without_high_zeros(_natural)
  if bytes.len() > 8 {
    return Large(bytes)
  }
  mut value := 0
  mut index := bytes.len()
  while index > 0 {
    index -= 1
    value = value * 256 + bytes[index]
  }
  Small(value)
}

/// A natural number's bytes without zero bytes at the most significant end.
fn without_high_zeros(_natural: List[Int]) -> List[Int] {
  mut count := _natural.len()
  while count > 0 && _natural[count - 1] == 0 {
    count -= 1
  }
  _natural[0..count]
}

/// The natural number that digits write in a base, most significant first,
/// as bytes.
fn natural_of_digits(digits: List[Int], base: Int) -> List[Int] {
  mut natural: List[Int] = []
  for digit in digits {
    natural = multiply_add(natural, factor: base, addend: digit)
  }
  natural
}

/// `natural * factor + addend` on a natural number written as bytes, least
/// significant first, with no zero byte at the end.
fn multiply_add(natural: List[Int], factor, addend: Int) -> List[Int] {
  mut result: List[Int] = []
  mut carry := addend
  for byte in natural {
    total := byte * factor + carry
    mut result.push(total % 256)
    carry = total / 256
  }
  while carry > 0 {
    mut result.push(carry % 256)
    carry /= 256
  }
  result
}

/// The largest exponent a decimal literal may end with, either way.
fn exponent_limit() -> Int {
  1000000000
}

/// Reads a comment of any kind from its `//`, up to the end of its line.
fn read_comment(bytes: List[Int], start: Int) -> Result[Read, LexError] {
  third := byte_or_end(bytes, position: start + 2)
  fourth := byte_or_end(bytes, position: start + 3)
  is_module_doc := third == 33
  is_doc := third == 47 && fourth != 47
  mut position := if is_module_doc || is_doc {
    start + 3
  } else {
    start + 2
  }
  if byte_or_end(bytes, position) == 32 {
    position += 1
  }
  mut text := ""
  mut blanks := ""
  while position < bytes.len() {
    character := read_character(bytes, position)!
    if character.code == 10 {
      break
    }
    if character.code == 32 || character.code == 9 {
      blanks += character_text(character.code)
    } else {
      text += blanks + character_text(character.code)
      blanks = ""
    }
    position += character.size
  }
  kind: TokenKind = if is_module_doc {
    ModuleDocToken(text)
  } else if is_doc {
    DocCommentToken(text)
  } else {
    CommentToken(text)
  }
  Read { kind, end: position }
}

/// The longest punctuation that starts at a position; empty when none does.
fn punctuation_at(bytes: List[Int], position: Int) -> String {
  three := ascii_text(bytes, start: position, end: position + 3)
  if punctuation_of_three().contains(three) {
    return three
  }
  two := ascii_text(bytes, start: position, end: position + 2)
  if punctuation_of_two().contains(two) {
    return two
  }
  one := ascii_text(bytes, start: position, end: position + 1)
  if punctuation_of_one().contains(one) {
    return one
  }
  ""
}

fn punctuation_of_three() -> List[String] {
  ["<=>", "==>", "...", "..="]
}

fn punctuation_of_two() -> List[String] {
  [
    "..",
    "|>",
    "**",
    "<<",
    ">>",
    ":=",
    "->",
    "=>",
    "==",
    "!=",
    "<=",
    ">=",
    "&&",
    "||",
    "+=",
    "-=",
    "*=",
    "/=",
    "%=",
  ]
}

fn punctuation_of_one() -> List[String] {
  [
    "(",
    ")",
    "[",
    "]",
    "{",
    "}",
    ",",
    ":",
    ".",
    "=",
    "<",
    ">",
    "+",
    "-",
    "*",
    "/",
    "%",
    "!",
    "?",
    "|",
    "&",
    "^",
  ]
}

/// Whether a token is a comment of any of the three kinds.
fn is_comment(_kind: TokenKind) -> Bool {
  match _kind {
    CommentToken(_) => true,
    DocCommentToken(_) => true,
    ModuleDocToken(_) => true,
    _ => false,
  }
}

/// The tokens whose mark is true.
fn keep_marked(tokens: List[Token], keeps: List[Bool]) -> List[Token] {
  mut kept: List[Token] = []
  mut index := 0
  while index < tokens.len() && index < keeps.len() {
    if keeps[index] {
      mut kept.push(tokens[index])
    }
    index += 1
  }
  kept
}

/// For each token, whether layout keeps it: false for the newlines that
/// section 1.10 drops. A newline right before a comment is always kept: it
/// says the comment starts a line of its own, and the parser sets it aside
/// with the comment when the newline after the comment was dropped.
fn layout_keeps(_tokens: List[Token]) -> List[Bool]
  ensures it.len() == _tokens.len() {
  mut keeps: List[Bool] = []
  mut brackets: List[String] = []
  mut previous := -1
  mut index := 0
  while index < _tokens.len()
    invariant previous <= index
    invariant keeps.len() == index {
    match _tokens[index].kind {
      Newline => {
        innermost := if brackets.len() > 0 {
          brackets[brackets.len() - 1]
        } else {
          ""
        }
        next := next_significant(tokens: _tokens, index)
        dropped := innermost == "("
          || innermost == "["
          || previous >= 0
            && previous < _tokens.len()
            && continues_after(tokens: _tokens, index: previous)
          || next < _tokens.len() && continues_before(_tokens[next].kind)
        before_comment := index + 1 < _tokens.len()
          && _tokens[index + 1].kind is CommentToken(_)
        mut keeps.push(!dropped || before_comment)
      },
      CommentToken(_) => mut keeps.push(true),
      Punctuation(text) => {
        if text == "(" || text == "[" || text == "{" {
          mut brackets.push(text)
        }
        if (text == ")" || text == "]" || text == "}") && brackets.len() > 0 {
          brackets = brackets[0..brackets.len() - 1]
        }
        previous = index
        mut keeps.push(true)
      },
      _ => {
        previous = index
        mut keeps.push(true)
      },
    }
    index += 1
  }
  keeps
}

/// The index of the first token after `index` that is no newline and no
/// plain comment; the list's length when there is none.
fn next_significant(tokens: List[Token], index: Int where it >= -1) -> Int
  ensures it > index {
  mut next := index + 1
  while next < tokens.len() {
    match tokens[next].kind {
      Newline => (),
      CommentToken(_) => (),
      _ => return next,
    }
    next += 1
  }
  next
}

/// Whether a newline after the token at `index` is dropped (rule 2).
fn continues_after(tokens: List[Token], index: Int where 0 <= it) -> Bool
  requires index < tokens.len() {
  match tokens[index].kind {
    Punctuation(text) => text == "{"
      || text == ","
      || is_continuing_operator(text),
    Keyword(text) => text == "for" && ends_derive_line(tokens, index),
    _ => false,
  }
}

/// The operators that continue a line across a newline (section 1.10).
fn is_continuing_operator(_text: String) -> Bool {
  [
    "<=>",
    "==>",
    "|>",
    "**",
    "<<",
    ">>",
    ":=",
    "->",
    "=>",
    "==",
    "!=",
    "<=",
    ">=",
    "&&",
    "||",
    "+=",
    "-=",
    "*=",
    "/=",
    "%=",
    ":",
    "=",
    "<",
    ">",
    "+",
    "-",
    "*",
    "/",
    "%",
    "|",
    "&",
    "^",
  ].contains(_text)
}

/// Whether the line that ends with the `for` at `index` holds a `derive`
/// before it.
fn ends_derive_line(tokens: List[Token], index: Int) -> Bool
  requires index <= tokens.len() {
  mut before := index
  while before > 0 {
    before -= 1
    kind := tokens[before].kind
    if kind is Newline {
      return false
    }
    if kind == Keyword("derive") {
      return true
    }
  }
  false
}

/// Whether a newline before a token of this kind is dropped (rule 3).
fn continues_before(_kind: TokenKind) -> Bool {
  match _kind {
    Punctuation(text) => text == "}"
      || text == ")"
      || text == "]"
      || text == "."
      || text != "-" && is_continuing_operator(text),
    Keyword(text) => is_continuing_keyword(text),
    _ => false,
  }
}

/// The keywords that continue the line before them (section 1.10).
fn is_continuing_keyword(_text: String) -> Bool {
  [
    "else",
    "or",
    "except",
    "with",
    "where",
    "requires",
    "ensures",
    "holds",
    "decreases",
    "invariant",
    "by",
    "as",
  ].contains(_text)
}

/// The bytes of a text.
fn text_bytes(_text: String) -> List[Int] {
  mut bytes: List[Int] = []
  mut index := 0
  while index < _text.byte_len() {
    mut bytes.push(Int(_text.byte_at(index)))
    index += 1
  }
  bytes
}

/// Whether `render` writes a space somewhere in these tokens that no
/// `space_before` asks for, inside f-strings too.
pub fn forces_some_space(_tokens: List[Token]) -> Bool {
  mut index := 0
  for token in _tokens {
    if forces_space(tokens: _tokens, index) {
      return true
    }
    match token.kind {
      FormatStringToken(parts) => {
        for part in parts {
          match part {
            FormatText(_) => (),
            Interpolation(inner) => if forces_some_space(inner) {
              return true
            },
          }
        }
      },
      _ => (),
    }
    index += 1
  }
  false
}

/// Whether `render` must write a space before the token at `index` that
/// its `space_before` doesn't ask for.
fn forces_space(tokens: List[Token], index: Int) -> Bool {
  if index < 1 || index >= tokens.len() {
    return false
  }
  previous := tokens[index - 1].kind
  kind := tokens[index].kind
  if is_comment(previous) || previous is Newline || tokens[index].space_before {
    return false
  }
  reads_as_fraction(tokens, index)
    || would_join(
      previous,
      previous_text: render_token(previous),
      kind,
      text: render_token(kind),
    )
}

/// Whether the `.` at `index` stands between an integer and a number that
/// touch it, and would read with them as one decimal number: `render` writes
/// a space before it. After a `.` a number is digits only, so the integer
/// that follows one (`t.0.1`) starts no decimal.
fn reads_as_fraction(tokens: List[Token], index: Int) -> Bool {
  if index < 1 || index + 1 >= tokens.len() {
    return false
  }
  if tokens[index].kind != Punctuation(".") {
    return false
  }
  if !(tokens[index - 1].kind is IntegerToken(_)) {
    return false
  }
  if !(tokens[index + 1].kind is IntegerToken(_))
    && !(tokens[index + 1].kind is DecimalToken { .. }) {
    return false
  }
  if tokens[index + 1].space_before {
    return false
  }
  !(index >= 2 && tokens[index - 2].kind == Punctuation("."))
}

/// Whether two tokens written with nothing between them would read as
/// other tokens, given their texts.
fn would_join(
  previous: TokenKind,
  previous_text: String,
  kind: TokenKind,
  text: String,
) -> Bool {
  if previous_text == "" || text == "" {
    return false
  }
  last := Int(previous_text.byte_at(previous_text.byte_len() - 1))
  first := Int(text.byte_at(0))
  if is_word_byte(last) && is_word_byte(first) {
    return true
  }
  if (previous_text == "r" || previous_text == "f") && first == 34 {
    return true
  }
  if last == 47 && first == 47 {
    return true
  }
  if previous is Punctuation(_) {
    if last == 63
      && is_word_start(first)
      && !(kind is Keyword(_))
      && !(kind is WildcardToken) {
      return true
    }
    if kind is Punctuation(_)
      && punctuation_at(bytes: text_bytes(previous_text + text), position: 0)
        != previous_text {
      return true
    }
  }
  false
}

/// One token in its canonical form.
fn render_token(_kind: TokenKind) -> String {
  render_tokens(
    tokens: [Token { kind: _kind, position: 0, space_before: false }],
    leading: false,
  )
}

/// Tokens as text. With `leading`, a space is written before the first
/// token when it has one.
fn render_tokens(tokens: List[Token], leading: Bool) -> String {
  mut text := ""
  mut previous_text := ""
  mut previous := Newline
  mut index := 0
  for token in tokens {
    piece := match token.kind {
      FormatStringToken(parts) => {
        mut written := "f\""
        for part in parts {
          match part {
            FormatText(value) => {
              written += render_text(value, escape_braces: true)
            },
            Interpolation(inner) => {
              written += character_text(123)
                + render_tokens(tokens: inner, leading: true)
                + character_text(125)
            },
          }
        }
        written + "\""
      },
      other => render_plain(other),
    }
    if index == 0 {
      if leading && (token.space_before || token.kind == Punctuation("{")) {
        text += " "
      }
    } else if is_comment(previous) {
      if !(token.kind is Newline) && !(token.kind is End) {
        text += "\n"
      }
    } else if !(previous is Newline)
      && (token.space_before
        || reads_as_fraction(tokens, index)
        || would_join(previous, previous_text, kind: token.kind, text: piece)) {
      text += " "
    }
    text += piece
    previous_text = piece
    previous = token.kind
    index += 1
  }
  text
}

/// The characters of a string value as written between quotes.
fn render_text(value: String, escape_braces: Bool) -> String {
  bytes := text_bytes(value)
  mut text := ""
  mut position := 0
  while position < bytes.len() {
    character := decode(bytes, position)
    text += render_character(code: character.code, escape_braces)
    position += character.size
  }
  text
}

/// A code point as it is written inside a string literal. With
/// `escape_braces`, as inside an f-string's text.
fn render_character(code: Int, escape_braces: Bool) -> String {
  if code == 34 {
    return "\\\""
  }
  if code == 92 {
    return "\\\\"
  }
  if code == 10 {
    return "\\n"
  }
  if code == 9 {
    return "\\t"
  }
  if code == 13 {
    return "\\r"
  }
  if code == 0 {
    return "\\0"
  }
  if is_control(code) || code == 65279 {
    return "\\u" + character_text(123) + hexadecimal(code) + character_text(125)
  }
  if escape_braces && (code == 123 || code == 125) {
    return "\\" + character_text(code)
  }
  character_text(code)
}

/// A code point as lowercase hexadecimal.
fn hexadecimal(_code: Int) -> String {
  mut low_first := [_code % 16]
  mut rest := _code / 16
  while rest > 0 {
    mut low_first.push(rest % 16)
    rest /= 16
  }
  mut text := ""
  mut count := low_first.len()
  while count > 0 {
    count -= 1
    text += character_text(hex_digit_byte(low_first[count] % 16))
  }
  text
}

/// A token that is no f-string, in its canonical form.
fn render_plain(_kind: TokenKind) -> String {
  match _kind {
    Identifier(name) => name,
    Keyword(name) => name,
    WildcardToken => "_",
    HoleToken(name) => "?" + name,
    IntegerToken(number) => render_number(number),
    DecimalToken { digits, exponent } => render_decimal(digits, exponent),
    StringToken(value) => render_string(value),
    RawStringToken(value) => "r\"" + value + "\"",
    FormatStringToken(_) => "",
    ModuleDocToken(text) => render_comment(marker: "//!", text),
    DocCommentToken(text) => render_comment(marker: "///", text),
    CommentToken(text) => render_comment(marker: "//", text),
    Punctuation(text) => text,
    Newline => "\n",
    End => "",
  }
}

/// An integer literal in its canonical form: decimal, without `_`.
pub fn render_number(_number: LiteralNumber) -> String {
  number_bytes(_number) |> decimal_digits |> digits_text
}

/// The text of digits, each a value below 10.
fn digits_text(_digits: List[Int]) -> String {
  mut text := ""
  for digit in _digits {
    text += character_text(48 + digit)
  }
  text
}

/// The decimal digits of a natural number, most significant first.
fn decimal_digits(_natural: List[Int]) -> List[Int] {
  mut low_first: List[Int] = []
  mut rest := without_high_zeros(_natural)
  mut bound := 3 * rest.len()
  while rest.len() > 0 && bound > 0 {
    division := divide(natural: rest, divisor: 10)
    mut low_first.push(division.remainder)
    rest = division.quotient
    bound -= 1
  }
  if low_first.len() == 0 {
    return [0]
  }
  mut digits: List[Int] = []
  mut count := low_first.len()
  while count > 0 {
    count -= 1
    mut digits.push(low_first[count])
  }
  digits
}

/// A natural number divided by a small divisor.
fn divide(natural: List[Int], divisor: Int where it > 0) -> Division {
  mut high_first: List[Int] = []
  mut remainder := 0
  mut index := natural.len()
  while index > 0 {
    index -= 1
    current := remainder * 256 + natural[index]
    mut high_first.push(current / divisor)
    remainder = current % divisor
  }
  mut quotient: List[Int] = []
  mut count := high_first.len()
  while count > 0 {
    count -= 1
    mut quotient.push(high_first[count])
  }
  Division { quotient: without_high_zeros(quotient), remainder }
}

/// A literal's value as bytes, least significant first. The one place that
/// reads an integer of up to 64 bits.
fn number_bytes(_number: LiteralNumber) -> List[Int] {
  match _number {
    Small(value) => {
      mut bytes: List[Int] = []
      mut rest := value
      while rest > 0 {
        mut bytes.push(rest % 256)
        rest /= 256
      }
      bytes
    },
    Large(bytes) => without_high_zeros(bytes),
  }
}

/// A decimal literal in its canonical form: the shortest text that writes
/// `digits * 10 ** exponent`, without an exponent on a tie.
pub fn render_decimal(digits: LiteralNumber, exponent: Int) -> String {
  written := decimal_digits(number_bytes(digits))
  mut count := written.len()
  mut scale := exponent
  while count > 1 && written[count - 1] == 0 {
    count -= 1
    scale += 1
  }
  if count == 1 && written[0] == 0 {
    return "0.0"
  }
  mut best_length := if scale >= 0 {
    count + scale + 2
  } else if 0 - scale < count {
    count + 1
  } else {
    2 - scale
  }
  mut best_split := 0
  mut split := count
  while split >= 1 {
    point := if split < count {
      1
    } else {
      0
    }
    length := count + point + 1 + integer_text(scale + count - split).byte_len()
    if length < best_length {
      best_length = length
      best_split = split
    }
    split -= 1
  }
  if best_split > 0 {
    whole := digits_text(written[0..best_split])
    fraction := if best_split < count {
      "." + digits_text(written[best_split..count])
    } else {
      ""
    }
    return whole + fraction + "e" + integer_text(scale + count - best_split)
  }
  if scale >= 0 {
    return digits_text(written[0..count])
      + repeated(text: "0", count: scale)
      + ".0"
  }
  if 0 - scale < count {
    return digits_text(written[0..count + scale])
      + "."
      + digits_text(written[count + scale..count])
  }
  "0."
    + repeated(text: "0", count: 0 - scale - count)
    + digits_text(written[0..count])
}

/// A small integer in decimal, with `-` when negative.
fn integer_text(_value: Int) -> String {
  if _value < 0 {
    return "-" + integer_text(0 - _value)
  }
  mut low_first := [_value % 10]
  mut rest := _value / 10
  while rest > 0 {
    mut low_first.push(rest % 10)
    rest /= 10
  }
  mut text := ""
  mut count := low_first.len()
  while count > 0 {
    count -= 1
    text += character_text(48 + low_first[count])
  }
  text
}

/// `text` written `count` times.
fn repeated(text: String, count: Int) -> String {
  mut result := ""
  mut index := 0
  while index < count {
    result += text
    index += 1
  }
  result
}

/// A string literal in its canonical form.
pub fn render_string(_value: String) -> String {
  "\"" + render_text(value: _value, escape_braces: false) + "\""
}

/// A comment's text after its marker.
fn render_comment(marker, text: String) -> String {
  if text == "" {
    marker
  } else {
    marker + " " + text
  }
}

/// Whether the tokens of a text, rendered and read again, are the same
/// tokens. True for a text that doesn't lex.
pub fn renders_back(_bytes: List[Int]) -> Bool {
  match lex_bytes(_bytes) {
    Err(_) => true,
    Ok(tokens) => match lex(render(tokens)) {
      Ok(again) => without_positions(again) == without_positions(tokens),
      Err(_) => false,
    },
  }
}

/// The canonical text of tokens (section 1.11).
pub fn render(_tokens: List[Token]) -> String {
  render_tokens(tokens: _tokens, leading: false)
}

/// Tokens with every position set to 0, inside f-strings too: equal lists
/// are equal token lists in the sense of section 1.11.
pub fn without_positions(_tokens: List[Token]) -> List[Token] {
  mut result: List[Token] = []
  for token in _tokens {
    kind: TokenKind = match token.kind {
      FormatStringToken(parts) => {
        mut cleared: List[FormatPart] = []
        for part in parts {
          match part {
            FormatText(text) => mut cleared.push(FormatText(text)),
            Interpolation(inner) => mut cleared.push(
              Interpolation(without_positions(inner)),
            ),
          }
        }
        FormatStringToken(cleared)
      },
      other => other,
    }
    mut result.push(
      Token { kind, position: 0, space_before: token.space_before },
    )
  }
  result
}

/// Section 1.11: tokens come in the order of the text, and never overlap.
pub law tokens_in_order(bytes: List[Int], index: Int where it >= 0)
  holds match scan_text(bytes) {
    Ok(scanned) => index + 1 < scanned.starts.len()
      ==> scanned.starts[index] <= scanned.ends[index]
        && scanned.ends[index] <= scanned.starts[index + 1],
    Err(_) => true,
  }

/// Section 1.11: an identifier is never a keyword.
pub law identifiers_are_not_keywords(_text: String)
  holds match word_kind(_text) {
    Identifier(name) => !is_keyword(name),
    _ => true,
  }
  by {
    if _text == "_" {
      simplify
    } else {
      if is_keyword(_text) {
        simplify
      } else {
        simplify
      }
    }
  }

/// Section 1.11: a string's value survives rendering.
pub law strings_round_trip(_value: String)
  holds string_value(render_string(_value)) == Some(_value)
  by ?proof_of_strings_round_trip

/// The value of a string literal's text; `None` when the text is no string
/// literal.
pub fn string_value(_text: String) -> Option[String] {
  bytes := text_bytes(_text)
  if byte_or_end(bytes, position: 0) != 34 {
    return None
  }
  match read_string(bytes, start: 0) {
    Ok(read) => match read.kind {
      StringToken(value) => if read.end == bytes.len() {
        value
      } else {
        None
      },
      _ => None,
    },
    Err(_) => None,
  }
}

/// Section 1.11: a number literal's value survives rendering.
pub law numbers_round_trip(_number: LiteralNumber)
  requires is_canonical_number(_number)
  holds literal_value(render_number(_number)) == Some(_number)
  by ?proof_of_numbers_round_trip

/// A literal's value in the one form `lex` gives: `Small` below 2^64, else
/// `Large` bytes with no zero byte at the most significant end.
pub fn is_canonical_number(_number: LiteralNumber) -> Bool {
  match _number {
    Small(value) => value >= 0 && value < 18446744073709551616,
    Large(bytes) => bytes.len() > 8
      && bytes[bytes.len() - 1] != 0
      && bytes.all(byte -> byte >= 0 && byte < 256),
  }
}

/// The value of an integer literal's text; `None` when the text is no
/// integer literal.
pub fn literal_value(_text: String) -> Option[LiteralNumber] {
  bytes := text_bytes(_text)
  if !is_decimal_digit(byte_or_end(bytes, position: 0)) {
    return None
  }
  match read_number(bytes, start: 0, integer_only: true) {
    Ok(read) => match read.kind {
      IntegerToken(number) => if read.end == bytes.len() {
        number
      } else {
        None
      },
      _ => None,
    },
    Err(_) => None,
  }
}

/// Section 1.11: the layout rules only ever drop newlines.
pub law layout_drops_only_newlines(_tokens: List[Token])
  holds without_newlines(layout(_tokens)) == without_newlines(_tokens)
  by ?proof_of_layout_drops_only_newlines

/// Tokens without their newlines.
pub fn without_newlines(_tokens: List[Token]) -> List[Token] {
  mut kept: List[Token] = []
  for token in _tokens {
    if !(token.kind is Newline) {
      mut kept.push(token)
    }
  }
  kept
}

/// Tokens after the newline rules of section 1.10.
pub fn layout(_tokens: List[Token]) -> List[Token] {
  keep_marked(tokens: _tokens, keeps: layout_keeps(_tokens))
}

/// How many newline tokens `lex` keeps in a text.
fn newlines_kept(_text: String) -> Int {
  mut count := 0
  for kind in kinds_of(_text) {
    if kind is Newline {
      count += 1
    }
  }
  count
}

/// The kinds of a text's tokens; empty for a text that doesn't lex.
fn kinds_of(_text: String) -> List[TokenKind] {
  mut kinds: List[TokenKind] = []
  for token in lex(_text) except [] {
    mut kinds.push(token.kind)
  }
  kinds
}

/// The error `lex` gives for a text, as `position: message`; empty when it
/// lexes.
fn error_of(_bytes: List[Int]) -> String {
  match lex_bytes(_bytes) {
    Ok(_) => "",
    Err(error) => integer_text(error.position) + ": " + error.message,
  }
}

/// Whether the laws of section 1.11 hold for one text that lexes.
fn laws_hold(_bytes: List[Int]) -> Bool {
  match lex_bytes(_bytes) {
    Err(_) => false,
    Ok(tokens) => renders_back(_bytes)
      && in_order(_bytes)
      && layout_only_drops_newlines(_bytes)
      && no_identifier_is_keyword(tokens),
  }
}

/// Whether the offsets a scan records are its tokens' positions, and each
/// token but `End` ends after its start. True for a text that doesn't lex.
pub fn in_order(_bytes: List[Int]) -> Bool {
  match scan_text(_bytes) {
    Err(_) => true,
    Ok(scanned) => {
      mut index := 0
      while index < scanned.tokens.len()
        && index < scanned.starts.len()
        && index < scanned.ends.len() {
        if scanned.tokens[index].position != scanned.starts[index] {
          return false
        }
        if index + 1 < scanned.tokens.len()
          && scanned.ends[index] <= scanned.starts[index] {
          return false
        }
        index += 1
      }
      true
    },
  }
}

/// Whether layout leaves every token of a text but newlines.
fn layout_only_drops_newlines(_bytes: List[Int]) -> Bool {
  match scan_text(_bytes) {
    Err(_) => true,
    Ok(scanned) => without_newlines(layout(scanned.tokens))
      == without_newlines(scanned.tokens),
  }
}

/// Whether no identifier among tokens is a keyword, inside f-strings too.
fn no_identifier_is_keyword(_tokens: List[Token]) -> Bool {
  for token in _tokens {
    match token.kind {
      Identifier(name) => if is_keyword(name) {
        return false
      },
      FormatStringToken(parts) => {
        for part in parts {
          match part {
            FormatText(_) => (),
            Interpolation(inner) => if !no_identifier_is_keyword(inner) {
              return false
            },
          }
        }
      },
      _ => (),
    }
  }
  true
}

/// the laws of section 1.11 hold over the examples
test the_laws_of_section_1_11_hold_over_the_examples {
  names := list_folder("../examples") except []
  assert names.len() >= 6
  for name in names {
    if name.ends_with(".st") {
      bytes := [Int(byte) for byte in read_bytes(
        "../examples/" + name,
      ) except []]
      assert bytes.len() > 0
      assert lex_bytes(bytes) is Ok(_)
      assert renders_back(bytes)
      assert in_order(bytes)
      assert layout_only_drops_newlines(bytes)
      assert laws_hold(bytes)
    }
  }
}

/// the laws of section 1.11 hold over short texts
test the_laws_of_section_1_11_hold_over_short_texts {
  texts := [
    "",
    "\n\n",
    "a!=b",
    "x..=y",
    "pair.0.1",
    "1..n",
    "x**2 |> f",
    "total := price\n  * quantity          // continues\nok := a &&\n  b\n",
    "f(a, // first\n  b)\n",
    "/// doc\nfn f(_x: s64) -> s64 { // note\n  _x + 0x1F - 1_000 * 0b11\n}\n",
    "//! module\n//!\n//   spaced  \n////four\nx",
    "f\"{name} has {len(xs)} items\"",
    "f\"\\{literal\\} {f\"{ {a} }\"} {\"}\"} {x.y(1, [2])}\"",
    "r\"\\d+\\.\\d+\" \"tab\\there \\u{e9} \\u{feff} \\0\" r \"a\" f \"b\"",
    "1.5 0.000_1 6.02e23 1e-3 100.0 1e0 0.0 12345e-104 1.50e+2",
    "18446744073709551615 18446744073709551616 0xffff_ffff_ffff_ffff_ff",
    "x? ?hole ?if a ? b _ _x",
    "a.b\r\n  .c\r\n",
    "derive Json for\ntype T = { x: s64 }",
    "a \n b\t\n",
    "x // trailing",
    "a - b\n-c\n!d\n",
    "\u{feff}x",
    "// café 😀\n\"café 😀\"",
  ]
  for text in texts {
    assert laws_hold(text_bytes(text))
  }
}

/// punctuation is read by longest match
test punctuation_is_read_by_longest_match {
  assert kinds_of("a!=b")
    == [Identifier("a"), Punctuation("!="), Identifier("b"), End]
  assert kinds_of("x..=y")
    == [Identifier("x"), Punctuation("..="), Identifier("y"), End]
  assert kinds_of("x**2")
    == [Identifier("x"), Punctuation("**"), IntegerToken(Small(2)), End]
  assert kinds_of("a<=>b==>c...d")
    == [
      Identifier("a"),
      Punctuation("<=>"),
      Identifier("b"),
      Punctuation("==>"),
      Identifier("c"),
      Punctuation("..."),
      Identifier("d"),
      End,
    ]
  assert kinds_of("a|>f")
    == [Identifier("a"), Punctuation("|>"), Identifier("f"), End]
}

/// words are identifiers, keywords, the wildcard or holes
test words_are_identifiers_keywords_the_wildcard_or_holes {
  assert kinds_of("total Point _x s12 _")
    == [
      Identifier("total"),
      Identifier("Point"),
      Identifier("_x"),
      Identifier("s12"),
      WildcardToken,
      End,
    ]
  assert kinds_of("fn Self self debug dbg")
    == [
      Keyword("fn"),
      Keyword("Self"),
      Keyword("self"),
      Identifier("debug"),
      Keyword("dbg"),
      End,
    ]
  assert kinds_of("?body ?conflict_1 x?")
    == [
      HoleToken("body"),
      HoleToken("conflict_1"),
      Identifier("x"),
      Punctuation("?"),
      End,
    ]
  assert kinds_of("x ?or y")
    == [Identifier("x"), Punctuation("?"), Keyword("or"), Identifier("y"), End]
  assert kinds_of("for\"x\"") == [Keyword("for"), StringToken("x"), End]
  assert keywords().len() == 71
}

/// number literals have their values
test number_literals_have_their_values {
  assert kinds_of("0 1_000 0xff 0b1010")
    == [
      IntegerToken(Small(0)),
      IntegerToken(Small(1000)),
      IntegerToken(Small(255)),
      IntegerToken(Small(10)),
      End,
    ]
  assert kinds_of("1.5 0.000_1 6.02e23 1e-3")
    == [
      DecimalToken { digits: Small(15), exponent: -1 },
      DecimalToken { digits: Small(1), exponent: -4 },
      DecimalToken { digits: Small(602), exponent: 21 },
      DecimalToken { digits: Small(1), exponent: -3 },
      End,
    ]
  assert kinds_of("1.50 0.0 100e0 1E+2")
    == [
      DecimalToken { digits: Small(15), exponent: -1 },
      DecimalToken { digits: Small(0), exponent: 0 },
      DecimalToken { digits: Small(1), exponent: 2 },
      DecimalToken { digits: Small(1), exponent: 2 },
      End,
    ]
  assert kinds_of("18446744073709551615")
    == [IntegerToken(Small(18446744073709551615)), End]
  assert kinds_of("18446744073709551616")
    == [IntegerToken(Large([0, 0, 0, 0, 0, 0, 0, 0, 1])), End]
  assert kinds_of("0x1_0000_0000_0000_00ff")
    == [IntegerToken(Large([255, 0, 0, 0, 0, 0, 0, 0, 1])), End]
  assert kinds_of("pair.0.1")
    == [
      Identifier("pair"),
      Punctuation("."),
      IntegerToken(Small(0)),
      Punctuation("."),
      IntegerToken(Small(1)),
      End,
    ]
  assert kinds_of("1..n")
    == [IntegerToken(Small(1)), Punctuation(".."), Identifier("n"), End]
  assert kinds_of("1.x")
    == [IntegerToken(Small(1)), Punctuation("."), Identifier("x"), End]
}

/// string literals have their values
test string_literals_have_their_values {
  assert kinds_of("\"total: 3\\n\"") == [StringToken("total: 3\n"), End]
  assert kinds_of("\"tab\\there\" \"\\u{e9}\" \"\\{x\\}\" \"\\0\\r\\\\\\\"\"")
    == [
      StringToken("tab\there"),
      StringToken("é"),
      StringToken("{x}"),
      StringToken("\0\r\\\""),
      End,
    ]
  assert kinds_of("r\"\\d+\\.\\d+\"") == [RawStringToken("\\d+\\.\\d+"), End]
  assert kinds_of("r \"a\"") == [Identifier("r"), StringToken("a"), End]
}

/// an f-string is its texts and the tokens of its interpolations
test an_f_string_is_its_texts_and_the_tokens_of_its_interpolations {
  name := Token { kind: Identifier("name"), position: 0, space_before: false }
  call := [
    Token { kind: Identifier("len"), position: 0, space_before: false },
    Token { kind: Punctuation("("), position: 0, space_before: false },
    Token { kind: Identifier("xs"), position: 0, space_before: false },
    Token { kind: Punctuation(")"), position: 0, space_before: false },
  ]
  expected := [
    Token {
      kind: FormatStringToken(
        [
          Interpolation([name]),
          FormatText(" has "),
          Interpolation(call),
          FormatText(" items"),
        ],
      ),
      position: 0,
      space_before: true,
    },
    Token { kind: End, position: 0, space_before: false },
  ]
  assert without_positions(lex("f\"{name} has {len(xs)} items\"") except [])
    == expected
  assert kinds_of("f\"\\{literal braces\\}\"")
    == [FormatStringToken([FormatText("{literal braces}")]), End]
  assert kinds_of("f\"\"") == [FormatStringToken([]), End]
  assert render(lex("f\"a{ {x} }{\"}\"}\\{\"") except [])
    == "f\"a{ {x}}{\"}\"}\\{\""
}

/// comments keep their text
test comments_keep_their_text {
  assert kinds_of(
    "//! Totals.\n/// The sum.\nx // note  \n////four\n//  two\n//",
  )
    == [
      ModuleDocToken("Totals."),
      Newline,
      DocCommentToken("The sum."),
      Newline,
      Identifier("x"),
      CommentToken("note"),
      Newline,
      CommentToken("//four"),
      Newline,
      CommentToken(" two"),
      Newline,
      CommentToken(""),
      End,
    ]
}

/// space_before marks space, newlines and comments
test space_before_marks_space_newlines_and_comments {
  spaced := lex("f (x)\ny") except []
  assert spaced.len() == 7
  assert spaced[0].space_before
    && spaced[1].space_before
    && !spaced[2].space_before
    && !spaced[3].space_before
  assert !spaced[4].space_before
    && spaced[5].space_before
    && !spaced[6].space_before
  assert spaced[5].position == 6
  after_comment := lex("x// c") except []
  assert after_comment.len() == 3
    && !after_comment[1].space_before
    && after_comment[2].space_before
}

/// newlines are dropped by the rules of section 1.10
test newlines_are_dropped_by_the_rules_of_section_1_10 {
  assert newlines_kept("total := price\n  * quantity") == 0
  assert newlines_kept("ok := a &&\n  b") == 0
  assert newlines_kept("xs.map(f)\n  .sum()") == 0
  assert newlines_kept("print(t, view)\n  |> parse\n  |> desugar") == 0
  assert newlines_kept("f(a,\n  b)") == 0
  assert newlines_kept("f(a\n  b)") == 0
  assert newlines_kept("print(x)\n(y)") == 1
  assert newlines_kept("a\n-b") == 1
  assert newlines_kept("a\n!b\n?c") == 2
  assert newlines_kept("if a {\n  b\n}\nelse {\n  c\n}") == 0
  assert newlines_kept("derive Json for\ntype T = s64") == 0
  assert newlines_kept("for x in xs\ny") == 1
  assert newlines_kept("xs[2..]\ny") == 1
  assert newlines_kept("a..\nb") == 1
  assert newlines_kept("a + // why\n\n  b") == 0
  assert newlines_kept("{ (a) \n b \n\n c }") == 3
  assert newlines_kept("[ { a\n b } ]") == 1
  assert newlines_kept("fn f()\n  requires x\n  ensures y\n{\n}") == 1
  assert kinds_of("a + // why\n  b")
    == [
      Identifier("a"),
      Punctuation("+"),
      CommentToken("why"),
      Identifier("b"),
      End,
    ]
}

/// render writes each token in its canonical form
test render_writes_each_token_in_its_canonical_form {
  assert render(lex("x  :=  0x1F+1_000 // hi") except [])
    == "x := 31+1000 // hi"
  assert render(lex("f(a, // c\n b)\n///x") except []) == "f(a, // c\nb)\n/// x"
  assert render(lex("\"a\\u{41}\\u{7F}\\u{FEFF}\\{\"") except [])
    == "\"aA\\u{7f}\\u{feff}{\""
  assert render_decimal(digits: Small(15), exponent: -1) == "1.5"
  assert render_decimal(digits: Small(1), exponent: 2) == "1e2"
  assert render_decimal(digits: Small(1), exponent: 0) == "1.0"
  assert render_decimal(digits: Small(0), exponent: 0) == "0.0"
  assert render_decimal(digits: Small(5), exponent: -1) == "0.5"
  assert render_decimal(digits: Small(1), exponent: -4) == "1e-4"
  assert render_decimal(digits: Small(602), exponent: 21) == "602e21"
  assert render_decimal(digits: Small(12345), exponent: -2) == "123.45"
  assert render_decimal(digits: Small(12), exponent: -3) == "0.012"
  assert render_decimal(digits: Small(12), exponent: -4) == "12e-4"
}

/// render parts an integer from a fraction it never had
test render_parts_an_integer_from_a_fraction_it_never_had {
  tokens := lex("0x1.5") except []
  assert kinds_of("0x1.5")
    == [IntegerToken(Small(1)), Punctuation("."), IntegerToken(Small(5)), End]
  assert forces_some_space(tokens)
  assert render(tokens) == "1 .5"
}

/// a string's value survives rendering
test a_strings_value_survives_rendering {
  values := [
    "",
    "plain",
    "quote \" backslash \\",
    "\n\t\r\0",
    "\u{1}\u{1f}\u{7f}",
    "café ∀ 😀",
    "{braces}",
    "\u{feff}",
    "",
    "\\n",
  ]
  for value in values {
    assert string_value(render_string(value)) == Some(value)
  }
}

/// a number literal's value survives rendering
test a_number_literals_value_survives_rendering {
  numbers: List[LiteralNumber] = [
    Small(0),
    Small(1),
    Small(255),
    Small(256),
    Small(4294967296),
    Small(4611686018427387904),
    Small(18446744073709551615),
    Large([0, 0, 0, 0, 0, 0, 0, 0, 1]),
    Large(
      [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20],
    ),
    Large(
      [
        255,
        255,
        255,
        255,
        255,
        255,
        255,
        255,
        255,
        255,
        255,
        255,
        255,
        255,
        255,
        255,
      ],
    ),
  ]
  for number in numbers {
    assert is_canonical_number(number)
    assert literal_value(render_number(number)) == Some(number)
  }
  assert render_number(Large([0, 0, 0, 0, 0, 0, 0, 0, 1]))
    == "18446744073709551616"
  decimals := [
    "1.5",
    "1e2",
    "0.0",
    "1e-4",
    "123.45",
    "602e21",
    "0.012",
    "12345e-104",
    "1234567890123456.7890123",
    "1.0",
  ]
  for text in decimals {
    assert render(lex(text) except []) == text
  }
}

/// line_column counts lines and code points from 1
test line_column_counts_lines_and_code_points_from_1 {
  assert line_column(text: "ab\ncé d", position: 0)
    == LineColumn { line: 1, column: 1 }
  assert line_column(text: "ab\ncé d", position: 7)
    == LineColumn { line: 2, column: 4 }
  assert line_column(text: "ab\ncé d", position: 3)
    == LineColumn { line: 2, column: 1 }
}

/// each error of section 1.12 is reported at its position
test each_error_of_section_1_12_is_reported_at_its_position {
  assert error_of([120, 32, 255]) == "2: invalid UTF-8"
  assert error_of([226, 130]) == "0: invalid UTF-8"
  assert error_of([192, 128]) == "0: invalid UTF-8"
  assert error_of([237, 160, 128]) == "0: invalid UTF-8"
  assert error_of([47, 47, 32, 255]) == "3: invalid UTF-8"
  assert error_of([34, 255, 34]) == "1: invalid UTF-8"
  assert error_of(text_bytes("x\u{feff}"))
    == "1: a byte order mark not at the start"
  assert error_of(text_bytes("\"\u{feff}\""))
    == "1: a byte order mark not at the start"
  assert error_of(text_bytes("// \u{feff}"))
    == "3: a byte order mark not at the start"
  assert error_of(text_bytes("\u{feff}x")) == ""
  assert error_of(text_bytes("a\rb")) == "1: a CR not followed by LF"
  assert error_of(text_bytes("// a\rb")) == "4: a CR not followed by LF"
  assert error_of(text_bytes("a\r\nb")) == ""
  for text in [
    "é",
    "$",
    ";",
    "@",
    "#",
    "~",
    "`",
    "'",
    "\\",
    "\u{1}",
    "\u{7f}",
  ] {
    assert error_of(text_bytes("ab " + text))
      == "3: a character not allowed outside strings and comments"
  }
  for text in [
    "007",
    "1_",
    "0x",
    "12abc",
    "5u8",
    "0xfg",
    "1__0",
    "0b12",
    "0b",
    "1e5x",
    "1.5_",
    "1e",
    "1.5e+",
    "0_1",
    "1e9999999999",
    "0X1f",
    "1_.5",
  ] {
    assert error_of(text_bytes("x = " + text)) == "4: a malformed number"
  }
  assert error_of(text_bytes("\"\\d\"")) == "1: an unknown escape"
  assert error_of(text_bytes("\"\\u{}\"")) == "1: an unknown escape"
  assert error_of(text_bytes("\"a\\u{d800}\""))
    == "2: an escape `\\u{…}` out of range or a surrogate"
  assert error_of(text_bytes("\"\\u{110000}\""))
    == "1: an escape `\\u{…}` out of range or a surrogate"
  assert error_of(text_bytes("\"\\u{0000041}\""))
    == "1: an escape `\\u{…}` out of range or a surrogate"
  assert error_of(text_bytes("\"a\tb\""))
    == "2: a control character in a string"
  assert error_of(text_bytes("r\"a\u{7f}b\""))
    == "3: a control character in a string"
  assert error_of(text_bytes("x \"abc")) == "2: a string not closed on its line"
  assert error_of(text_bytes("\"abc\nd\""))
    == "0: a string not closed on its line"
  assert error_of(text_bytes("r\"abc")) == "0: a string not closed on its line"
  assert error_of(text_bytes("f\"abc")) == "0: a string not closed on its line"
  assert error_of(text_bytes("f\"a}b\""))
    == "3: `}` alone in an f-string's text"
  assert error_of(text_bytes("f\"{}\"")) == "2: an empty interpolation"
  assert error_of(text_bytes("f\"{ }\"")) == "2: an empty interpolation"
  assert error_of(text_bytes("f\"{x\"")) == "2: an unclosed interpolation"
  assert error_of(text_bytes("f\"{x")) == "2: an unclosed interpolation"
  assert error_of(text_bytes("f\"{x\n}\"")) == "2: an unclosed interpolation"
  assert error_of(text_bytes("f\"a{{x}}\"")) == "3: `{{` in an f-string"
  assert error_of(text_bytes("f\"{x // c}\""))
    == "5: a comment in an interpolation"
  assert error_of(text_bytes("x\n//! doc")) == "2: `//!` after the first token"
  assert error_of(text_bytes("// c\n//! doc\nx")) == ""
}
