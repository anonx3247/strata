//! Patterns: SPEC.md section 2.5.

use parse_cursor.{
  Parser,
  peek,
  here,
  advance,
  at_punctuation,
  punctuation_ahead,
  at_keyword,
  identifier_ahead,
  touching,
  unexpected,
  pass_punctuation,
  expect_identifier,
  accept_punctuation,
  enter,
}

use written.{
  ParseError,
  WrittenExpression,
  WrittenInteger,
  WrittenDecimal,
  WrittenText,
  WrittenMember,
  WrittenBracket,
  CoreTrue,
  CoreFalse,
  WrittenPattern,
  WrittenWildcard,
  WrittenBinding,
  WrittenLiteralPattern,
  WrittenNamedPattern,
  WrittenRecordPattern,
  WrittenListPattern,
  WrittenTuplePattern,
  WrittenTypeTest,
  WrittenAlternatives,
  WrittenFieldPattern,
}

use parse_types.{parse_type, parse_type_arguments}

use sugar.{expression, pattern, name, core, negated}

use token.{
  Token,
  Identifier,
  Keyword,
  WildcardToken,
  IntegerToken,
  DecimalToken,
  StringToken,
  RawStringToken,
  Punctuation,
}

/// The pattern with every binding in it mutable, as `mut` before a whole
/// pattern makes it.
pub fn mutable_pattern(_written: WrittenPattern) -> WrittenPattern {
  match _written.form {
    WrittenBinding { name: given, .. } => WrittenPattern {
      ..._written,
      form: WrittenBinding { name: given, mutable: true },
    },
    WrittenNamedPattern { named, arguments } => WrittenPattern { ..._written, form: WrittenNamedPattern {
      named,
      arguments: arguments.map(inner -> mutable_pattern(inner)),
    } },
    WrittenRecordPattern { named, fields, rest } => WrittenPattern {
      ..._written,
      form: WrittenRecordPattern { named, fields: fields.map(
        field -> match field.pattern {
          Some(inner) => WrittenFieldPattern {
            ...field,
            pattern: mutable_pattern(inner),
          },
          None => WrittenFieldPattern { ...field, pattern: pattern(
            field.position,
            WrittenBinding { name: field.name, mutable: true },
          ) },
        },
      ), rest },
    },
    WrittenListPattern { elements, rest } => WrittenPattern { ..._written, form: WrittenListPattern {
      elements: elements.map(inner -> mutable_pattern(inner)),
      rest: match rest {
        Some(inner) => mutable_pattern(inner),
        None => None,
      },
    } },
    WrittenTuplePattern { elements } => WrittenPattern { ..._written, form: WrittenTuplePattern {
      elements: elements.map(inner -> mutable_pattern(inner)),
    } },
    WrittenAlternatives { patterns } => WrittenPattern { ..._written, form: WrittenAlternatives {
      patterns: patterns.map(inner -> mutable_pattern(inner)),
    } },
    _ => _written,
  }
}

/// A pattern at the current token: alternatives separated by `|`.
pub fn parse_pattern(mut _p: Parser) -> Result[WrittenPattern, ParseError] {
  position := here(_p)
  first := parse_alternative(mut _p)!
  if !at_punctuation(_p, "|") {
    return first
  }
  mut patterns := [first]
  while accept_punctuation(mut _p, "|") {
    mut patterns.push(parse_alternative(mut _p)!)
  }
  pattern(position, WrittenAlternatives { patterns })
}

/// One alternative of a pattern.
fn parse_alternative(mut _p: Parser) -> Result[WrittenPattern, ParseError] {
  token := peek(_p)
  position := token.position
  match literal_of(token) {
    Some(value) => {
      advance(mut _p)
      return pattern(position, WrittenLiteralPattern { value })
    },
    None => (),
  }
  match token.kind {
    WildcardToken => {
      advance(mut _p)
      pattern(position, WrittenWildcard)
    },
    Identifier(given) => if punctuation_ahead(_p, 1, ":") {
      advance(mut _p)
      advance(mut _p)
      tested := parse_type(mut _p)!
      pattern(position, WrittenTypeTest { name: given, tested })
    } else {
      parse_named_pattern(mut _p)
    },
    Keyword(word) => if word == "mut" && identifier_ahead(_p, 1) {
      advance(mut _p)
      given := expect_identifier(mut _p, "a name")!
      pattern(
        position,
        WrittenBinding { name: given, mutable: true },
      )
    } else {
      unexpected(_p, "a pattern")
    },
    Punctuation(text) => if text == "-" {
      advance(mut _p)
      number := peek(_p)
      match literal_of(number) {
        Some(value) => if is_number(number) {
          advance(mut _p)
          pattern(
            position,
            WrittenLiteralPattern {
              value: negated(position, value),
            },
          )
        } else {
          unexpected(_p, "a number")
        },
        None => unexpected(_p, "a number"),
      }
    } else if text == "(" {
      parse_tuple_pattern(mut _p)
    } else if text == "[" {
      parse_list_pattern(mut _p)
    } else if text == "{" && !_p.head {
      (fields, rest) := parse_field_patterns(mut _p)!
      pattern(
        position,
        WrittenRecordPattern { named: None, fields, rest },
      )
    } else {
      unexpected(_p, "a pattern")
    },
    _ => unexpected(_p, "a pattern"),
  }
}

/// The literal a token writes: a number, a string, `true` or `false`.
pub fn literal_of(_token: Token) -> Option[WrittenExpression] {
  match _token.kind {
    IntegerToken(value) => expression(_token.position, WrittenInteger { value }),
    DecimalToken { digits, exponent } => expression(_token.position, WrittenDecimal { digits, exponent }),
    StringToken(value) => expression(_token.position, WrittenText { value }),
    RawStringToken(value) => expression(_token.position, WrittenText { value }),
    Keyword(word) => if word == "true" {
      core(_token.position, CoreTrue)
    } else if word == "false" {
      core(_token.position, CoreFalse)
    } else {
      None
    },
    _ => None,
  }
}

/// A pattern that starts with a name: a binding, a constant by its path, or
/// a named type with its contents in `( )` or `{ }`.
fn parse_named_pattern(mut _p: Parser) -> Result[WrittenPattern, ParseError] {
  position := here(_p)
  first := expect_identifier(mut _p, "a name")!
  mut named := name(position, first)
  mut plain := true
  while at_punctuation(_p, ".") && identifier_ahead(_p, 1) {
    advance(mut _p)
    member := expect_identifier(mut _p, "a name")!
    named = expression(
      position,
      WrittenMember { base: named, name: member },
    )
    plain = false
  }
  if at_punctuation(_p, "[") && touching(_p) {
    advance(mut _p)
    items := parse_type_arguments(mut _p)!
    named = expression(position, WrittenBracket { base: named, items })
    plain = false
  }
  if at_punctuation(_p, "(") && touching(_p) {
    advance(mut _p)
    arguments := parse_pattern_list(mut _p, ")")!
    pattern(position, WrittenNamedPattern { named, arguments })
  } else if at_punctuation(_p, "{") && !_p.head {
    (fields, rest) := parse_field_patterns(mut _p)!
    pattern(position, WrittenRecordPattern { named, fields, rest })
  } else if plain {
    pattern(
      position,
      WrittenBinding { name: first, mutable: false },
    )
  } else {
    pattern(position, WrittenLiteralPattern { value: named })
  }
}

/// Patterns separated by `,`, through the closing bracket `close`.
fn parse_pattern_list(
  mut _p: Parser,
  _close: String,
) -> Result[List[WrittenPattern], ParseError] {
  was := enter(mut _p)
  mut patterns: List[WrittenPattern] = []
  while !at_punctuation(_p, _close) {
    mut patterns.push(parse_pattern(mut _p)!)
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, _close)!
  mut _p.head = was
  patterns
}

/// `{ x, y: P, .. }`: the fields, and whether `..` leaves the rest out.
fn parse_field_patterns(
  mut _p: Parser,
) -> Result[(List[WrittenFieldPattern], Bool), ParseError] {
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  mut fields: List[WrittenFieldPattern] = []
  mut rest := false
  while !at_punctuation(_p, "}") {
    if accept_punctuation(mut _p, "..") {
      rest = true
      break
    }
    position := here(_p)
    given := expect_identifier(mut _p, "a field's name")!
    mut inner: Option[WrittenPattern] = None
    if accept_punctuation(mut _p, ":") {
      inner = Some(parse_pattern(mut _p)!)
    }
    mut fields.push(
      WrittenFieldPattern { position, name: given, pattern: inner },
    )
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, "}")!
  mut _p.head = was
  (fields, rest)
}

/// Whether a token writes a number.
pub fn is_number(_token: Token) -> Bool {
  _token.kind is IntegerToken(_) || _token.kind is (DecimalToken { .. })
}

/// `()`, a grouped pattern `(P)`, or a tuple pattern `(P, Q)`.
fn parse_tuple_pattern(mut _p: Parser) -> Result[WrittenPattern, ParseError] {
  position := here(_p)
  advance(mut _p)
  was := enter(mut _p)
  mut elements: List[WrittenPattern] = []
  mut commas := 0
  while !at_punctuation(_p, ")") {
    mut elements.push(parse_pattern(mut _p)!)
    if accept_punctuation(mut _p, ",") {
      commas += 1
    } else {
      break
    }
  }
  pass_punctuation(mut _p, ")")!
  mut _p.head = was
  if len(elements) == 1 && commas == 0 {
    return Ok(get(elements, 0) or pattern(position, WrittenWildcard))
  }
  pattern(position, WrittenTuplePattern { elements })
}

/// `[a, b]`, `[a, ..]`, `[a, ..rest]`.
fn parse_list_pattern(mut _p: Parser) -> Result[WrittenPattern, ParseError] {
  position := here(_p)
  advance(mut _p)
  was := enter(mut _p)
  mut elements: List[WrittenPattern] = []
  mut rest: Option[WrittenPattern] = None
  while !at_punctuation(_p, "]") {
    if at_punctuation(_p, "..") {
      at := here(_p)
      advance(mut _p)
      if identifier_ahead(_p, 0) {
        given := expect_identifier(mut _p, "a name")!
        rest = pattern(at, WrittenBinding { name: given, mutable: false })
      } else {
        rest = pattern(at, WrittenWildcard)
      }
      break
    }
    mut elements.push(parse_pattern(mut _p)!)
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, "]")!
  mut _p.head = was
  pattern(position, WrittenListPattern { elements, rest })
}
