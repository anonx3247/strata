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
pub type PlacedComment = {
  pub before: Int,
  pub trailing: Bool,
  pub text: String,
}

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
          PlacedComment { before: kept.len() - 1, trailing: true, text },
        )
      } else {
        mut comments.push(
          PlacedComment {
            before: kept.len(),
            trailing: !last_opens_a_line,
            text,
          },
        )
      },
      Newline => {
        if only_before_comments(tokens: _tokens, index) {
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
fn only_before_comments(tokens: List[Token], index: Int) -> Bool {
  mut next := index + 1
  mut comments := 0
  while next < tokens.len() {
    match tokens[next].kind {
      CommentToken(_) => {
        comments += 1
      },
      Newline => {
        following := tokens.get(next + 1) or { return false }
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
pub fn identifier_ahead(p: Parser, offset: Int) -> Bool {
  peek_at(p, offset).kind is Identifier(_)
}

/// The token `offset` places after the current one; `End` past the last.
pub fn peek_at(p: Parser, offset: Int) -> Token {
  p.tokens.get(p.at + offset) or Token {
    kind: End,
    position: end_position(p),
    space_before: true,
  }
}

/// The byte offset of the last token, where a text that stops short is
/// reported.
fn end_position(_p: Parser) -> Int {
  if _p.tokens.len() == 0 {
    0
  } else {
    (_p.tokens.get(_p.tokens.len() - 1) or Token {
      kind: End,
      position: 0,
      space_before: true,
    }).position
  }
}

/// Whether the current token is the identifier `text`.
pub fn at_identifier(p: Parser, text: String) -> Bool {
  match peek(p).kind {
    Identifier(found) => found == text,
    _ => false,
  }
}

/// The current token.
pub fn peek(_p: Parser) -> Token {
  peek_at(p: _p, offset: 0)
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
pub fn expect_punctuation(
  mut p: Parser,
  text_: String,
) -> Result[Int, ParseError] {
  if at_punctuation(p, text: text_) {
    position := here(p)
    advance(mut p)
    position
  } else {
    unexpected(p, expected: f"`{text_}`")
  }
}

/// Whether the current token is the punctuation `text`.
pub fn at_punctuation(p: Parser, text: String) -> Bool {
  punctuation_ahead(p, offset: 0, text)
}

/// Whether the token `offset` places ahead is the punctuation `text`.
pub fn punctuation_ahead(p: Parser, offset: Int, text: String) -> Bool {
  match peek_at(p, offset).kind {
    Punctuation(found) => found == text,
    _ => false,
  }
}

/// The byte offset of the current token.
pub fn here(_p: Parser) -> Int {
  peek(_p).position
}

/// Moves past the current token.
pub fn advance(mut _p: Parser) {
  if _p.at < _p.tokens.len() {
    mut _p.at += 1
  }
}

/// The error at the current token: what was expected there, and what stands
/// there.
pub fn unexpected(p: Parser, expected: String) -> ParseError {
  ParseError {
    position: here(p),
    message: f"expected {expected}, found {describe(peek(p).kind)}",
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
pub fn expect_keyword(mut p: Parser, text_: String) -> Result[Int, ParseError] {
  if at_keyword(p, text: text_) {
    position := here(p)
    advance(mut p)
    position
  } else {
    unexpected(p, expected: f"`{text_}`")
  }
}

/// Whether the current token is the keyword `text`.
pub fn at_keyword(p: Parser, text: String) -> Bool {
  keyword_ahead(p, offset: 0, text)
}

/// Whether the token `offset` places ahead is the keyword `text`.
pub fn keyword_ahead(p: Parser, offset: Int, text: String) -> Bool {
  match peek_at(p, offset).kind {
    Keyword(found) => found == text,
    _ => false,
  }
}

/// Moves past an identifier and gives its name; `what` says what it names.
pub fn expect_identifier(
  mut p: Parser,
  what: String,
) -> Result[String, ParseError] {
  match peek(p).kind {
    Identifier(name) => {
      advance(mut p)
      name
    },
    Keyword(word) => ParseError {
      position: here(p),
      message: f"expected {what}, found the keyword `{word}`: a keyword is never a name, so this takes another one",
    },
    _ => unexpected(p, expected: what),
  }
}

/// Moves past the punctuation `text` when it is the current token, and says
/// whether it was.
pub fn accept_punctuation(mut p: Parser, text: String) -> Bool {
  if at_punctuation(p, text) {
    advance(mut p)
    true
  } else {
    false
  }
}

/// Moves past the keyword `text` when it is the current token, and says
/// whether it was.
pub fn accept_keyword(mut p: Parser, text: String) -> Bool {
  if at_keyword(p, text) {
    advance(mut p)
    true
  } else {
    false
  }
}

/// Whether a name starts with a lowercase letter or `_`, as bindings do.
pub fn is_lowercase(_name: String) -> Bool {
  if _name.byte_len() == 0 {
    false
  } else {
    first := Int(_name.byte_at(0))
    first >= 97 && first <= 122 || first == 95
  }
}

/// The index of the token that closes the bracket opened at token `open`,
/// or the number of tokens when nothing closes it.
pub fn matching_close(p: Parser, open: Int) -> Int {
  mut depth := 0
  mut index := open
  while index < p.tokens.len() {
    match (p.tokens.get(index) or Token {
      kind: End,
      position: 0,
      space_before: true,
    }).kind {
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
  p.tokens.len()
}

/// The comments above the node that starts at the current token.
pub fn comments_above(mut _p: Parser) -> List[String] {
  limit := _p.at + 1
  claim(p: mut _p, limit, with_trailing: false)
}

/// The comments not yet taken that stand before token `limit`, and with
/// `with_trailing` those at the end of the line before it too.
fn claim(mut p: Parser, limit: Int, with_trailing: Bool) -> List[String] {
  mut taken := p.orphans
  mut p.orphans = []
  mut index := p.claimed
  while index < p.comments.len() {
    comment := p.comments.get(index) or PlacedComment {
      before: limit + 1,
      trailing: false,
      text: "",
    }
    if comment.before < limit
      || with_trailing && comment.before == limit && comment.trailing {
      mut taken.push(comment.text)
      index += 1
    } else {
      break
    }
  }
  mut p.claimed = index
  taken
}

/// The comments inside the node that ends before the current token, and
/// the one at the end of its line.
pub fn comments_within(mut _p: Parser) -> List[String] {
  limit := _p.at
  claim(p: mut _p, limit, with_trailing: true)
}

/// Hands comments back, for the next node that takes comments.
pub fn leave_comments(mut p: Parser, comments: List[String]) {
  mut p.orphans += comments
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
  while at_newline(_p) && _p.at < _p.tokens.len() {
    mut _p.at += 1
  }
}

/// Whether the current token is a newline.
pub fn at_newline(_p: Parser) -> Bool {
  peek(_p).kind is Newline
}

/// Reads the first item after the bracket at token `open`, up to its `,`, its
/// line break or the closing bracket.
pub fn first_item(p: Parser, open: Int) -> FirstItem {
  mut depth := 0
  mut index := open + 1
  mut arrow := false
  mut assigns := false
  while index < p.tokens.len() {
    match (p.tokens.get(index) or Token {
      kind: End,
      position: 0,
      space_before: true,
    }).kind {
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
  while index < _p.tokens.len() {
    match (_p.tokens.get(index) or Token {
      kind: End,
      position: 0,
      space_before: true,
    }).kind {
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
pub fn punctuation_at(p: Parser, at: Int, text: String) -> Bool {
  punctuation_ahead(p, offset: at - p.at, text)
}

/// Moves past the punctuation `text`, which must be the current token.
pub fn pass_punctuation(
  mut p: Parser,
  text_: String,
) -> Result[(), ParseError] {
  if at_punctuation(p, text: text_) {
    advance(mut p)
    ()
  } else {
    unexpected(p, expected: f"`{text_}`")
  }
}

/// Moves past the keyword `text`, which must be the current token.
pub fn pass_keyword(mut p: Parser, text_: String) -> Result[(), ParseError] {
  if at_keyword(p, text: text_) {
    advance(mut p)
    ()
  } else {
    unexpected(p, expected: f"`{text_}`")
  }
}
