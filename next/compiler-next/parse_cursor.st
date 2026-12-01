//! The parser's place in a token list: the tokens with plain comments set aside, and the comments kept for the nodes that take them.

use token.{
  Token,
  TokenKind,
  Identifier,
  Keyword,
  WildcardToken,
  HoleToken,
  IntegerToken,
  DecimalToken,
  StringToken,
  RawStringToken,
  FormatStringToken,
  ModuleDocToken,
  DocCommentToken,
  CommentToken,
  Punctuation,
  Newline,
  End,
}

use written.{ParseError, WrittenExpression}

/// The state of a parse. `head` is set between `if`, `while`, `match` or
/// `for` and its block, where `{` starts the block. `piped` is the value a
/// pipe step's `_` stands for. `mentions` collects the names read while
/// `tracking`, and `renamed` is the name read as `it`.
pub type Parser = {
  pub tokens: List[Token],
  pub at: Int,
  pub comments: List[PlacedComment],
  pub claimed: Int,
  pub orphans: List[String],
  pub head: Bool,
  pub piped: Option[WrittenExpression],
  pub piped_used: Bool,
  pub tracking: Bool,
  pub mentions: List[String],
  pub renamed: Option[String],
}

/// A plain comment set aside: the index of the token it stands before, and
/// whether a token comes before it with no line break kept between them.
pub type PlacedComment = { pub before: Int, pub trailing: Bool, pub text: String }

/// What the first item after an opening bracket holds at its own level:
/// `=>`, an assignment (`=` or `:=`), and whether a line break ends it.
pub type FirstItem = { pub arrow: Bool, pub assigns: Bool, pub newline: Bool }

/// A parser at the start of the tokens, with the plain comments set aside
/// and each run of newlines kept as one. A comment on the line of a `,`
/// belongs to the item before the comma.
pub fn start(_tokens: List[Token]) -> Parser {
  mut kept: List[Token] = []
  mut comments: List[PlacedComment] = []
  mut last_opens_a_line := true
  mut last_is_newline := false
  mut last_is_comma := false
  mut index := 0
  for token in _tokens {
    match token.kind {
      CommentToken(text) => if last_is_comma && !last_opens_a_line {
        mut comments.push(
          PlacedComment { before: len(kept) - 1, trailing: true, text },
        )
      } else {
        mut comments.push(
          PlacedComment {
            before: len(kept),
            trailing: !last_opens_a_line,
            text,
          },
        )
      },
      Newline => {
        if only_before_comments(_tokens, index) {
          last_opens_a_line = true
        } else {
          if !last_is_newline {
            mut kept.push(token)
          }
          last_is_newline = true
          last_opens_a_line = true
          last_is_comma = false
        }
      },
      _ => {
        mut kept.push(token)
        last_is_newline = false
        last_opens_a_line = opens_a_line(token.kind)
        last_is_comma = token.kind == Punctuation(",")
      },
    }
    index += 1
  }
  Parser {
    tokens: kept,
    at: 0,
    comments,
    claimed: 0,
    orphans: [],
    head: false,
    piped: None,
    piped_used: false,
    tracking: false,
    mentions: [],
    renamed: None,
  }
}

/// Whether the newline at `index` is kept by the lexer only to say that the
/// comment after it starts a line of its own: comment lines follow it, and
/// the newline after the last of them was dropped (section 1.10).
fn only_before_comments(_tokens: List[Token], _index: Int) -> Bool {
  mut next := _index + 1
  mut comments := 0
  while next < len(_tokens) {
    match _tokens[next].kind {
      CommentToken(_) => {
        comments += 1
      },
      Newline => {
        following := get(_tokens, next + 1) or { return false }
        if !(following.kind is CommentToken(_)) {
          return false
        }
      },
      _ => return comments > 0,
    }
    next += 1
  }
  false
}

/// Whether a comment after this token starts a line of its own.
fn opens_a_line(_kind: TokenKind) -> Bool {
  match _kind {
    Newline => true,
    Punctuation(text) => text == "{" || text == "(" || text == "[",
    _ => false,
  }
}

/// Whether the token `offset` places ahead is an identifier.
pub fn identifier_ahead(_p: Parser, _offset: Int) -> Bool {
  peek_at(_p, _offset).kind is Identifier(_)
}

/// The token `offset` places after the current one; `End` past the last.
pub fn peek_at(_p: Parser, _offset: Int) -> Token {
  get(_p.tokens, _p.at + _offset) or {
    Token {
      kind: End,
      position: end_position(_p),
      space_before: true,
    }
  }
}

/// The byte offset of the last token, where a text that stops short is
/// reported.
fn end_position(_p: Parser) -> Int {
  if len(_p.tokens) == 0 {
    0
  } else {
    (get(_p.tokens, len(_p.tokens) - 1) or {
      Token { kind: End, position: 0, space_before: true }
    }).position
  }
}

/// Whether the current token is the identifier `text`.
pub fn at_identifier(_p: Parser, _text: String) -> Bool {
  match peek(_p).kind {
    Identifier(found) => found == _text,
    _ => false,
  }
}

/// The current token.
pub fn peek(_p: Parser) -> Token {
  peek_at(_p, 0)
}

/// Whether the tokens are used up.
pub fn at_end(_p: Parser) -> Bool {
  peek(_p).kind is End
}

/// Whether the current token touches the one before it.
pub fn touching(_p: Parser) -> Bool {
  !peek(_p).space_before
}

/// Moves past the punctuation `text`, which must be the current token.
pub fn expect_punctuation(mut _p: Parser, _text: String) -> Result[Int, ParseError] {
  if at_punctuation(_p, _text) {
    position := here(_p)
    advance(mut _p)
    position
  } else {
    unexpected(_p, f"`{_text}`")
  }
}

/// Whether the current token is the punctuation `text`.
pub fn at_punctuation(_p: Parser, _text: String) -> Bool {
  punctuation_ahead(_p, 0, _text)
}

/// Whether the token `offset` places ahead is the punctuation `text`.
pub fn punctuation_ahead(_p: Parser, _offset: Int, _text: String) -> Bool {
  match peek_at(_p, _offset).kind {
    Punctuation(found) => found == _text,
    _ => false,
  }
}

/// The byte offset of the current token.
pub fn here(_p: Parser) -> Int {
  peek(_p).position
}

/// Moves past the current token.
pub fn advance(mut _p: Parser) {
  if _p.at < len(_p.tokens) {
    mut _p.at += 1
  }
}

/// The error at the current token: what was expected there, and what stands
/// there.
pub fn unexpected(_p: Parser, _expected: String) -> ParseError {
  ParseError {
    position: here(_p),
    message: f"expected {_expected}, found {describe(peek(_p).kind)}",
  }
}

/// What a token is, for a message.
pub fn describe(_kind: TokenKind) -> String {
  match _kind {
    Identifier(name) => f"the name `{name}`",
    Keyword(word) => f"the keyword `{word}`",
    WildcardToken => "`_`",
    HoleToken(name) => f"the hole `?{name}`",
    IntegerToken(_) => "a number",
    DecimalToken { .. } => "a number",
    StringToken(_) => "a string",
    RawStringToken(_) => "a string",
    FormatStringToken(_) => "an f-string",
    ModuleDocToken(_) => "a module doc comment `//!`",
    DocCommentToken(_) => "a doc comment `///`",
    CommentToken(_) => "a comment",
    Punctuation(text) => f"`{text}`",
    Newline => "the end of the line",
    End => "the end of the text",
  }
}

/// Moves past the keyword `text`, which must be the current token.
pub fn expect_keyword(mut _p: Parser, _text: String) -> Result[Int, ParseError] {
  if at_keyword(_p, _text) {
    position := here(_p)
    advance(mut _p)
    position
  } else {
    unexpected(_p, f"`{_text}`")
  }
}

/// Whether the current token is the keyword `text`.
pub fn at_keyword(_p: Parser, _text: String) -> Bool {
  keyword_ahead(_p, 0, _text)
}

/// Whether the token `offset` places ahead is the keyword `text`.
pub fn keyword_ahead(_p: Parser, _offset: Int, _text: String) -> Bool {
  match peek_at(_p, _offset).kind {
    Keyword(found) => found == _text,
    _ => false,
  }
}

/// Moves past an identifier and gives its name; `what` says what it names.
pub fn expect_identifier(
  mut _p: Parser,
  _what: String,
) -> Result[String, ParseError] {
  match peek(_p).kind {
    Identifier(name) => {
      advance(mut _p)
      name
    },
    Keyword(word) => ParseError {
      position: here(_p),
      message: f"expected {_what}, found the keyword `{word}`: a keyword is never a name, so this takes another one",
    },
    _ => unexpected(_p, _what),
  }
}

/// Moves past the punctuation `text` when it is the current token, and says
/// whether it was.
pub fn accept_punctuation(mut _p: Parser, _text: String) -> Bool {
  if at_punctuation(_p, _text) {
    advance(mut _p)
    true
  } else {
    false
  }
}

/// Moves past the keyword `text` when it is the current token, and says
/// whether it was.
pub fn accept_keyword(mut _p: Parser, _text: String) -> Bool {
  if at_keyword(_p, _text) {
    advance(mut _p)
    true
  } else {
    false
  }
}

/// Whether a name starts with a lowercase letter or `_`, as bindings do.
pub fn is_lowercase(_name: String) -> Bool {
  if byte_len(_name) == 0 {
    false
  } else {
    first := Int(byte_at(_name, 0))
    first >= 97 && first <= 122 || first == 95
  }
}

/// The index of the token that closes the bracket opened at token `open`,
/// or the number of tokens when nothing closes it.
pub fn matching_close(_p: Parser, _open: Int) -> Int {
  mut depth := 0
  mut index := _open
  while index < len(_p.tokens) {
    match ((get(_p.tokens, index) or {
      Token { kind: End, position: 0, space_before: true }
    }).kind) {
      Punctuation(text) => if text == "(" || text == "[" || text == "{" {
        depth += 1
      } else if text == ")" || text == "]" || text == "}" {
        depth -= 1
        if depth <= 0 {
          return index
        }
      },
      _ => (),
    }
    index += 1
  }
  len(_p.tokens)
}

/// The comments above the node that starts at the current token.
pub fn comments_above(mut _p: Parser) -> List[String] {
  limit := _p.at + 1
  claim(mut _p, limit, false)
}

/// The comments not yet taken that stand before token `limit`, and with
/// `with_trailing` those at the end of the line before it too.
fn claim(mut _p: Parser, _limit: Int, _with_trailing: Bool) -> List[String] {
  mut taken := _p.orphans
  mut _p.orphans = []
  mut index := _p.claimed
  while index < len(_p.comments) {
    comment := get(_p.comments, index) or {
      PlacedComment { before: _limit + 1, trailing: false, text: "" }
    }
    if comment.before < _limit
      || _with_trailing && comment.before == _limit && comment.trailing {
      mut taken.push(comment.text)
      index += 1
    } else {
      break
    }
  }
  mut _p.claimed = index
  taken
}

/// The comments inside the node that ends before the current token, and
/// the one at the end of its line.
pub fn comments_within(mut _p: Parser) -> List[String] {
  limit := _p.at
  claim(mut _p, limit, true)
}

/// Hands comments back, for the next node that takes comments.
pub fn leave_comments(mut _p: Parser, _comments: List[String]) {
  mut _p.orphans += _comments
}

/// The `///` lines at the current place.
pub fn documentation(mut _p: Parser) -> List[String] {
  mut lines: List[String] = []
  loop {
    match peek(_p).kind {
      DocCommentToken(text) => {
        mut lines.push(text)
        advance(mut _p)
        skip_newlines(mut _p)
      },
      _ => {
        break
      },
    }
  }
  lines
}

/// Moves past the newline at the current place, if there is one.
pub fn skip_newlines(mut _p: Parser) {
  while at_newline(_p) && _p.at < len(_p.tokens) {
    mut _p.at += 1
  }
}

/// Whether the current token is a newline.
pub fn at_newline(_p: Parser) -> Bool {
  peek(_p).kind is Newline
}

/// Reads the first item after the bracket at token `open`, up to its `,`, its
/// line break or the closing bracket.
pub fn first_item(_p: Parser, _open: Int) -> FirstItem {
  mut depth := 0
  mut index := _open + 1
  mut arrow := false
  mut assigns := false
  while index < len(_p.tokens) {
    match ((get(_p.tokens, index) or {
      Token { kind: End, position: 0, space_before: true }
    }).kind) {
      Punctuation(text) => if text == "(" || text == "[" || text == "{" {
        depth += 1
      } else if text == ")" || text == "]" || text == "}" {
        if depth == 0 {
          return FirstItem { arrow, assigns, newline: false }
        }
        depth -= 1
      } else if depth == 0 {
        if text == "," {
          return FirstItem { arrow, assigns, newline: false }
        } else if text == "=>" {
          arrow = true
        } else if text == "=" || text == ":=" {
          assigns = true
        }
      },
      Newline => if depth == 0 {
        return FirstItem { arrow, assigns, newline: true }
      },
      _ => (),
    }
    index += 1
  }
  FirstItem { arrow, assigns, newline: false }
}

/// The first `:=`, `=` or compound assignment at the statement's own level,
/// from the current token to the end of its line; empty when it has none.
pub fn statement_operator(_p: Parser) -> String {
  mut depth := 0
  mut index := _p.at
  while index < len(_p.tokens) {
    match ((get(_p.tokens, index) or {
      Token { kind: End, position: 0, space_before: true }
    }).kind) {
      Punctuation(text) => if text == "(" || text == "[" || text == "{" {
        depth += 1
      } else if text == ")" || text == "]" || text == "}" {
        if depth == 0 {
          return ""
        }
        depth -= 1
      } else if depth == 0
        && (text == ":="
          || text == "="
          || text == "+="
          || text == "-="
          || text == "*="
          || text == "/="
          || text == "%=") {
        return text
      },
      Newline => if depth == 0 {
        return ""
      },
      _ => (),
    }
    index += 1
  }
  ""
}

/// Leaves a head: inside brackets `{` reads as it does anywhere. Gives
/// what `head` was, to set back after the closing bracket.
pub fn enter(mut _p: Parser) -> Bool {
  was := _p.head
  mut _p.head = false
  was
}

/// Enters a head, where `{` starts the block. Gives what `head` was.
pub fn enter_head(mut _p: Parser) -> Bool {
  was := _p.head
  mut _p.head = true
  was
}

/// Whether the token at index `at` is the punctuation `text`.
pub fn punctuation_at(_p: Parser, _at: Int, _text: String) -> Bool {
  punctuation_ahead(_p, _at - _p.at, _text)
}

/// Moves past the punctuation `text`, which must be the current token.
pub fn pass_punctuation(mut _p: Parser, _text: String) -> Result[(), ParseError] {
  if at_punctuation(_p, _text) {
    advance(mut _p)
    ()
  } else {
    unexpected(_p, f"`{_text}`")
  }
}

/// Moves past the keyword `text`, which must be the current token.
pub fn pass_keyword(mut _p: Parser, _text: String) -> Result[(), ParseError] {
  if at_keyword(_p, _text) {
    advance(mut _p)
    ()
  } else {
    unexpected(_p, f"`{_text}`")
  }
}
