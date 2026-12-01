//! The tokens of SPEC.md section 1, as the lexer gives them to the parser.

use tree.LiteralNumber

/// The first error in a text, at its byte offset.
pub type LexError = { pub position: Int, pub message: String }

/// A token: what it is, the byte offset where it starts, and whether space, a
/// newline or a comment comes directly before it.
pub type Token = {
  pub kind: TokenKind,
  pub position: Int,
  pub space_before: Bool,
}

pub type TokenKind =
  | Identifier(String)
  | Keyword(String)
  | WildcardToken
  | HoleToken(String)
  | IntegerToken(LiteralNumber)
  | DecimalToken { pub digits: LiteralNumber, pub exponent: Int }
  | StringToken(String)
  | RawStringToken(String)
  | FormatStringToken(List[FormatPart])
  | ModuleDocToken(String)
  | DocCommentToken(String)
  | CommentToken(String)
  | Punctuation(String)
  | Newline
  | End

/// A part of an f-string: literal text, or the tokens of one interpolated
/// expression.
pub type FormatPart =
  | FormatText(String)
  | Interpolation(List[Token])
