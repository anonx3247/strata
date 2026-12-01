//! Expressions: SPEC.md section 2.5, with the sugar of sections 2.6, 2.7 and 2.9 built as it is read.
//! Types in type positions, fields, parameters and type parameters: SPEC.md sections 2.3 and 2.4.
//! Patterns: SPEC.md section 2.5.
//! Statements, blocks and proofs: SPEC.md sections 2.8 and 8.4.

use parse_cursor.{
  Parser,
  start,
  peek,
  peek_at,
  here,
  advance,
  at_punctuation,
  punctuation_ahead,
  punctuation_at,
  at_keyword,
  keyword_ahead,
  identifier_ahead,
  at_identifier,
  at_end,
  touching,
  skip_newlines,
  unexpected,
  pass_punctuation,
  pass_keyword,
  expect_identifier,
  accept_punctuation,
  accept_keyword,
  is_lowercase,
  matching_close,
  first_item,
  comments_above,
  comments_within,
  enter,
  enter_head,
  at_newline,
  expect_punctuation,
  leave_comments,
  documentation,
  statement_operator,
}
use written.{
  ParseError,
  WrittenExpression,
  WrittenName,
  WrittenSelfType,
  WrittenIt,
  WrittenMember,
  WrittenApply,
  WrittenBracket,
  WrittenMarked,
  WrittenLambda,
  WrittenRecord,
  WrittenTuple,
  WrittenList,
  WrittenTupleElement,
  WrittenIf,
  WrittenMatch,
  WrittenReturn,
  WrittenBreak,
  WrittenContinue,
  WrittenAnd,
  WrittenOr,
  WrittenImplies,
  WrittenIff,
  WrittenNot,
  WrittenIs,
  WrittenScope,
  WrittenSpawn,
  WrittenAwait,
  WrittenSelect,
  WrittenRace,
  WrittenArena,
  WrittenFrozen,
  WrittenMock,
  WrittenOld,
  WrittenComptime,
  WrittenHole,
  WrittenArgument,
  ArgumentMark,
  Unmarked,
  MarkedMutable,
  MarkedCapability,
  MarkedMove,
  Operator,
  OperatorAdd,
  OperatorSubtract,
  OperatorMultiply,
  OperatorDivide,
  OperatorRemainder,
  OperatorPower,
  OperatorEqual,
  OperatorLess,
  OperatorLessOrEqual,
  OperatorGreater,
  OperatorGreaterOrEqual,
  OperatorBitAnd,
  OperatorBitOr,
  OperatorBitXor,
  OperatorShiftLeft,
  OperatorShiftRight,
  OperatorRange,
  OperatorRangeInclusive,
  OperatorRangeTo,
  OperatorRangeFrom,
  WrittenParameter,
  WrittenFieldValue,
  WrittenFieldGiven,
  WrittenFieldSpread,
  WrittenArm,
  WrittenSelectArm,
  WrittenRaceArm,
  WrittenPattern,
  WrittenRecordType,
  WrittenTupleType,
  WrittenSumType,
  WrittenDeclared,
  WrittenFunctionType,
  WrittenField,
  WrittenTypeParameter,
  WrittenInteger,
  WrittenDecimal,
  WrittenText,
  CoreTrue,
  CoreFalse,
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
  WrittenBlock,
  WrittenStatement,
  WrittenStatementForm,
  WrittenBind,
  WrittenAssign,
  WrittenWhile,
  WrittenFor,
  WrittenAssert,
  WrittenDebug,
  WrittenEvaluate,
  WrittenSimplify,
  WrittenFact,
  WrittenUnfold,
  WrittenWitness,
  WrittenAssume,
  WrittenLemma,
  WrittenCalc,
  WrittenDecide,
  WrittenCalcStep,
}
use sugar.{
  expression,
  name,
  core,
  negated,
  operator,
  not_equal,
  comparison_chain,
  propagate_error,
  propagate_none,
  handle_error,
  handle_error_arms,
  handle_none,
  fallback_block,
  list_comprehension,
  dict_literal,
  dict_comprehension,
  set_literal,
  format_text,
  pipe_into,
  ForClause,
  Entry,
  FormatPiece,
  TextPiece,
  ValuePiece,
  option_type,
  list_type,
  result_type,
  unit_type,
  refined,
  grouped_parameters,
  GroupedName,
  pattern,
  compound_assignment,
  endless_loop,
  step_proof,
}
use token.{
  Token,
  Identifier,
  Keyword,
  WildcardToken,
  HoleToken,
  IntegerToken,
  DecimalToken,
  StringToken,
  RawStringToken,
  FormatStringToken,
  DocCommentToken,
  Punctuation,
  Newline,
  FormatText,
  Interpolation,
  End,
}
use tree.{
  Small,
  Large,
  Plain,
  Mutable,
  Capability,
  DoesNothing,
  Ghost,
  Generated,
  ParameterMode,
  AtComptime,
  Procedure,
  Arithmetic,
  Nonlinear,
  Bits,
  Compute,
  Auto,
}

/// An expression at the current token.
pub fn parse_expression_here(
  mut _p: Parser,
) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  left := parse_implies(mut _p)!
  if accept_punctuation(p: mut _p, text: "<=>") {
    right := parse_implies(mut _p)!
    expression(position, form: WrittenIff { left, right })
  } else {
    left
  }
}

/// `a ==> b`, which groups to the right.
fn parse_implies(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  left := parse_disjunction(mut _p)!
  if accept_punctuation(p: mut _p, text: "==>") {
    right := parse_implies(mut _p)!
    expression(position, form: WrittenImplies { left, right })
  } else {
    left
  }
}

/// `a || b`.
fn parse_disjunction(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  mut left := parse_conjunction(mut _p)!
  while accept_punctuation(p: mut _p, text: "||") {
    right := parse_conjunction(mut _p)!
    left = expression(position, form: WrittenOr { left, right })
  }
  left
}

/// `a && b`.
fn parse_conjunction(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  mut left := parse_comparison(mut _p)!
  while accept_punctuation(p: mut _p, text: "&&") {
    right := parse_comparison(mut _p)!
    left = expression(position, form: WrittenAnd { left, right })
  }
  left
}

/// A comparison, a chain of one family of comparisons, or `e is pattern`.
pub fn parse_comparison(
  mut _p: Parser,
) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  first := parse_piped(mut _p)!
  mut result := first
  if accept_keyword(p: mut _p, text: "is") {
    tested := parse_pattern(mut _p)!
    result = expression(
      position,
      form: WrittenIs { subject: first, pattern: tested },
    )
  } else {
    match comparison_at(_p) {
      None => return first,
      Some((_, family)) => if family == 4 {
        advance(mut _p)
        right := parse_piped(mut _p)!
        result = not_equal(position, left: first, right)
      } else {
        mut operands := [first]
        mut operators: List[Operator] = []
        loop {
          match comparison_at(_p) {
            Some((applied, next)) => if next == family {
              advance(mut _p)
              mut operators.push(applied)
              mut operands.push(parse_piped(mut _p)!)
            } else {
              break
            },
            None => {
              break
            },
          }
        }
        if operands.len() != operators.len() + 1 {
          return unexpected(p: _p, expected: "an operand")
        }
        result = comparison_chain(position, operands, operators)
      },
    }
  }
  if at_keyword(p: _p, text: "is") || comparison_at(_p) is Some(_) {
    return ParseError {
      position: here(_p),
      message: "comparisons do not chain here: a chain uses `<` and `<=` only, `>` and `>=` only, or `==` only; put the inner comparison in parentheses",
    }
  }
  result
}

/// An operand of a comparison: `a |> f |> g(_)`, each step taking the value
/// before it.
pub fn parse_piped(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  mut left := parse_range(mut _p)!
  while accept_punctuation(p: mut _p, text: "|>") {
    outer := _p.piped
    outer_used := _p.piped_used
    mut _p.piped = Some(left)
    mut _p.piped_used = false
    first := _p.at
    step := parse_range(mut _p)!
    if _p.piped_used {
      left = step
    } else {
      left = pipe_into(
        value: left,
        step,
        parenthesized: parenthesized(p: _p, first),
      )
    }
    mut _p.piped = outer
    mut _p.piped_used = outer_used
  }
  left
}

/// `a..b`, `a..=b`, `..b`, `a..`.
fn parse_range(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  if accept_punctuation(p: mut _p, text: "..") {
    end := parse_binary(p: mut _p, level: 0)!
    return operator(position, applied: OperatorRangeTo, operands: [end])
  }
  left := parse_binary(p: mut _p, level: 0)!
  if accept_punctuation(p: mut _p, text: "..") {
    if starts_expression(_p) {
      right := parse_binary(p: mut _p, level: 0)!
      operator(position, applied: OperatorRange, operands: [left, right])
    } else {
      operator(position, applied: OperatorRangeFrom, operands: [left])
    }
  } else if accept_punctuation(p: mut _p, text: "..=") {
    right := parse_binary(p: mut _p, level: 0)!
    operator(position, applied: OperatorRangeInclusive, operands: [left, right])
  } else {
    left
  }
}

/// The binary operators of one level, grouping to the left, over the next
/// level.
fn parse_binary(
  mut p: Parser,
  level: Int,
) -> Result[WrittenExpression, ParseError] {
  if level > 5 {
    return parse_prefix(mut p)
  }
  position := here(p)
  mut left := parse_binary(mut p, level: level + 1)!
  loop {
    match binary_at(p, level) {
      Some(applied) => {
        advance(mut p)
        right := parse_binary(mut p, level: level + 1)!
        left = operator(position, applied, operands: [left, right])
      },
      None => {
        break
      },
    }
  }
  left
}

/// Prefix `-`, `!`, `mut` and `move`, over `**`.
fn parse_prefix(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  if accept_punctuation(p: mut _p, text: "-") {
    operand := parse_prefix(mut _p)!
    negated(position, value: operand)
  } else if accept_punctuation(p: mut _p, text: "!") {
    operand := parse_prefix(mut _p)!
    expression(position, form: WrittenNot { value: operand })
  } else if at_keyword(p: _p, text: "mut") || at_keyword(p: _p, text: "move") {
    mark := mark_at(_p)
    advance(mut _p)
    if at_punctuation(p: _p, text: "-")
      || at_punctuation(p: _p, text: "!")
      || at_keyword(p: _p, text: "mut")
      || at_keyword(p: _p, text: "move") {
      operand := parse_prefix(mut _p)!
      expression(position, form: WrittenMarked { mark, value: operand })
    } else {
      parse_power(p: mut _p, mark)
    }
  } else {
    parse_power(p: mut _p, mark: Unmarked)
  }
}

/// The mark a keyword before an expression or an argument writes.
fn mark_at(_p: Parser) -> ArgumentMark {
  if at_keyword(p: _p, text: "mut") {
    MarkedMutable
  } else if at_keyword(p: _p, text: "move") {
    MarkedMove
  } else if at_keyword(p: _p, text: "cap") {
    MarkedCapability
  } else {
    Unmarked
  }
}

/// `a ** b`, which groups to the right and takes a prefix operator on its
/// right.
fn parse_power(
  mut p: Parser,
  mark: ArgumentMark,
) -> Result[WrittenExpression, ParseError] {
  position := here(p)
  base := parse_postfix(mut p, mark)!
  if accept_punctuation(mut p, text: "**") {
    exponent := parse_prefix(mut p)!
    operator(position, applied: OperatorPower, operands: [base, exponent])
  } else {
    base
  }
}

/// A postfix chain: a primary with its calls, indices, members and handlers.
/// A `mark` written before it marks its last call: the chain up to its
/// first handler, or all of it.
pub fn parse_postfix(
  mut p: Parser,
  mark: ArgumentMark,
) -> Result[WrittenExpression, ParseError] {
  position := here(p)
  grouped := at_punctuation(p, text: "(")
  mut value := parse_primary(mut p, with_lambda: true)!
  mut pending := mark
  mut links := 0
  loop {
    if at_punctuation(p, text: "(") && touching(p) {
      arguments := parse_arguments(mut p)!
      value = expression(
        position,
        form: WrittenApply { function: value, arguments },
      )
    } else if at_punctuation(p, text: "[") && touching(p) {
      value = parse_bracket(mut p, position, base: value)!
    } else if at_punctuation(p, text: ".") {
      value = parse_member(mut p, position, base: value)!
    } else if at_punctuation(p, text: "!") && touching(p) {
      advance(mut p)
      value = propagate_error(
        position,
        subject: marked(position, mark: pending, value),
      )
      pending = Unmarked
    } else if at_punctuation(p, text: "?") && touching(p) {
      advance(mut p)
      value = propagate_none(
        position,
        subject: marked(position, mark: pending, value),
      )
      pending = Unmarked
    } else if at_keyword(p, text: "except") || at_keyword(p, text: "or") {
      value = parse_handler(
        mut p,
        position,
        subject: marked(position, mark: pending, value),
      )!
      pending = Unmarked
    } else if at_punctuation(p, text: "{")
      && !p.head
      && names_a_type(value)
      && !(grouped && links == 0) {
      fields := parse_field_values(mut p)!
      value = expression(position, form: WrittenRecord { named: value, fields })
    } else {
      break
    }
    links += 1
  }
  marked(position, mark: pending, value)
}

/// A primary expression. A handler's tight operand takes no lambda.
fn parse_primary(
  mut p: Parser,
  with_lambda: Bool,
) -> Result[WrittenExpression, ParseError] {
  token := peek(p)
  position := token.position
  match literal_of(token) {
    Some(value) => {
      advance(mut p)
      return value
    },
    None => (),
  }
  match token.kind {
    FormatStringToken(parts) => {
      advance(mut p)
      mut pieces: List[FormatPiece] = []
      for part in parts {
        match part {
          FormatText(text) => mut pieces.push(TextPiece(text)),
          Interpolation(tokens) => mut pieces.push(
            ValuePiece(parse_interpolation(mut p, tokens)!),
          ),
        }
      }
      format_text(position, pieces)
    },
    HoleToken(given) => {
      advance(mut p)
      expression(position, form: WrittenHole { name: given })
    },
    WildcardToken => match p.piped {
      Some(value) => if p.piped_used {
        ParseError { position, message: "a pipe step holds at most one `_`" }
      } else {
        advance(mut p)
        mut p.piped_used = true
        value
      },
      None => ParseError {
        position,
        message: "`_` stands for a value only in a pipe step, outside any lambda",
      },
    },
    DocCommentToken(_) => ParseError {
      position,
      message: "a doc comment `///` must come before a definition, a field, a parameter or a member",
    },
    Identifier(given) => if with_lambda
      && punctuation_ahead(p, offset: 1, text: "->") {
      parse_lambda(mut p)
    } else if (given == "Dict" || given == "Set")
      && punctuation_ahead(p, offset: 1, text: "{")
      && !p.head {
      parse_collection(mut p)
    } else {
      advance(mut p)
      if p.renamed == Some(given) {
        expression(position, form: WrittenIt)
      } else {
        mention(mut p, given)
        name(position, text: given)
      }
    },
    Keyword(word) => parse_keyword_form(mut p, word),
    Punctuation(text) => if text == "(" {
      if with_lambda
        && punctuation_at(
          p,
          at: matching_close(p, open: p.at) + 1,
          text: "->",
        ) {
        parse_lambda(mut p)
      } else {
        parse_parenthesized(mut p)
      }
    } else if text == "[" {
      parse_list(mut p)
    } else if text == "{" && !p.head {
      parse_braces(mut p)
    } else {
      unexpected(p, expected: "an expression")
    },
    _ => unexpected(p, expected: "an expression"),
  }
}

/// The expression of an f-string's interpolation, from its own tokens.
fn parse_interpolation(
  mut p: Parser,
  tokens: List[Token],
) -> Result[WrittenExpression, ParseError] {
  mut inner := start(tokens)
  mut inner.tracking = p.tracking
  mut inner.renamed = p.renamed
  value := parse_expression_here(mut inner)!
  skip_newlines(mut inner)
  if !at_end(inner) {
    return unexpected(p: inner, expected: "the end of the interpolation")
  }
  mut p.mentions += inner.mentions
  value
}

/// `x -> e`, `(a, b) -> e`. A lambda's body holds no `_` of a pipe.
fn parse_lambda(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  mut parameters: List[WrittenParameter] = []
  if accept_punctuation(p: mut _p, text: "(") {
    was := enter(mut _p)
    while !at_punctuation(p: _p, text: ")") {
      mut parameters.push(parse_lambda_parameter(mut _p)!)
      if !accept_punctuation(p: mut _p, text: ",") {
        break
      }
    }
    pass_punctuation(p: mut _p, text_: ")")!
    mut _p.head = was
  } else {
    mut parameters.push(parse_lambda_parameter(mut _p)!)
  }
  pass_punctuation(p: mut _p, text_: "->")!
  outer := _p.piped
  mut _p.piped = None
  body := parse_expression_here(mut _p)!
  mut _p.piped = outer
  expression(position, form: WrittenLambda { parameters, body })
}

/// A lambda's parameter: `x`, `mut x`, `x: T`.
fn parse_lambda_parameter(
  mut _p: Parser,
) -> Result[WrittenParameter, ParseError] {
  position := here(_p)
  mut mode := Plain
  if accept_keyword(p: mut _p, text: "mut") {
    mode = Mutable
  } else if accept_keyword(p: mut _p, text: "cap") {
    mode = Capability
  }
  given := expect_identifier(p: mut _p, what: "a parameter's name")!
  mut declared: Option[WrittenExpression] = None
  if accept_punctuation(p: mut _p, text: ":") {
    declared = Some(parse_type(mut _p)!)
  }
  WrittenParameter {
    position,
    name: given,
    doc: [],
    comments: [],
    type_: declared,
    mode,
    default: None,
  }
}

/// `Dict { k: v, … }`, `Dict { k: v for x in xs }`, `Set { a, b }`.
fn parse_collection(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  is_dict := at_identifier(p: _p, text: "Dict")
  advance(mut _p)
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  if !is_dict {
    elements := parse_expression_list(p: mut _p, close: "}")!
    mut _p.head = was
    return set_literal(position, elements)
  }
  mut entries: List[Entry] = []
  while !at_punctuation(p: _p, text: "}") {
    key := parse_expression_here(mut _p)!
    pass_punctuation(p: mut _p, text_: ":")!
    value := parse_expression_here(mut _p)!
    if at_keyword(p: _p, text: "for") && entries.len() == 0 {
      (clauses, condition) := parse_for_clauses(mut _p)!
      pass_punctuation(p: mut _p, text_: "}")!
      mut _p.head = was
      return dict_comprehension(
        position,
        entry: Entry { key, value },
        clauses,
        condition,
      )
    }
    mut entries.push(Entry { key, value })
    if !accept_punctuation(p: mut _p, text: ",") {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: "}")!
  mut _p.head = was
  dict_literal(position, entries)
}

/// Expressions separated by `,`, through the closing bracket `close`.
fn parse_expression_list(
  mut p: Parser,
  close: String,
) -> Result[List[WrittenExpression], ParseError] {
  was := enter(mut p)
  mut items: List[WrittenExpression] = []
  while !at_punctuation(p, text: close) {
    mut items.push(parse_expression_here(mut p)!)
    if !accept_punctuation(mut p, text: ",") {
      break
    }
  }
  pass_punctuation(mut p, text_: close)!
  mut p.head = was
  items
}

/// The `for` clauses of a comprehension and its `where`.
fn parse_for_clauses(mut _p: Parser) -> Result[
  (List[ForClause], Option[WrittenExpression]),
  ParseError,
] {
  mut clauses: List[ForClause] = []
  while accept_keyword(p: mut _p, text: "for") {
    taken := parse_pattern(mut _p)!
    pass_keyword(p: mut _p, text_: "in")!
    iterable := parse_expression_here(mut _p)!
    mut clauses.push(ForClause { pattern: taken, iterable })
  }
  mut condition: Option[WrittenExpression] = None
  if accept_keyword(p: mut _p, text: "where") {
    condition = Some(parse_expression_here(mut _p)!)
  }
  (clauses, condition)
}

/// Notes a name read, while a contract's names are tracked.
fn mention(mut p: Parser, given: String) {
  if p.tracking {
    mut p.mentions.push(given)
  }
}

/// A form that starts with a keyword.
fn parse_keyword_form(
  mut p: Parser,
  word: String,
) -> Result[WrittenExpression, ParseError] {
  position := here(p)
  if word == "self" {
    advance(mut p)
    if p.renamed == Some("self") {
      return expression(position, form: WrittenIt)
    }
    mention(mut p, given: "self")
    name(position, text: "self")
  } else if word == "Self" {
    advance(mut p)
    expression(position, form: WrittenSelfType)
  } else if word == "it" {
    advance(mut p)
    mention(mut p, given: "it")
    expression(position, form: WrittenIt)
  } else if word == "true" || word == "false" {
    value := literal_of(peek(p)) or name(position, text: word)
    advance(mut p)
    value
  } else if word == "if" {
    parse_if(mut p)
  } else if word == "match" {
    parse_match(mut p)
  } else if word == "return" {
    advance(mut p)
    if starts_expression(p) {
      value := parse_expression_here(mut p)!
      expression(position, form: WrittenReturn { value: value })
    } else {
      expression(position, form: WrittenReturn { value: None })
    }
  } else if word == "break" || word == "continue" {
    parse_jump(mut p)
  } else if word == "comptime" {
    advance(mut p)
    value := parse_postfix(mut p, mark: Unmarked)!
    expression(position, form: WrittenComptime { value })
  } else if word == "old" {
    advance(mut p)
    value := parse_postfix(mut p, mark: Unmarked)!
    expression(position, form: WrittenOld { value })
  } else if word == "await" {
    advance(mut p)
    tasks := parse_postfix(mut p, mark: Unmarked)!
    expression(position, form: WrittenAwait { tasks })
  } else if word == "spawn"
    || word == "supervised" && keyword_ahead(p, offset: 1, text: "spawn") {
    parse_spawn(mut p)
  } else if word == "scope" {
    advance(mut p)
    body := parse_block(mut p)!
    expression(position, form: WrittenScope { body })
  } else if word == "arena" {
    advance(mut p)
    body := parse_block(mut p)!
    expression(position, form: WrittenArena { body })
  } else if word == "frozen" {
    advance(mut p)
    value := parse_head(mut p)!
    pass_keyword(mut p, text_: "as")!
    given := expect_identifier(mut p, what: "a name for the frozen value")!
    body := parse_block(mut p)!
    expression(position, form: WrittenFrozen { value, name: given, body })
  } else if word == "select" {
    parse_select(mut p)
  } else if word == "race" {
    parse_race(mut p)
  } else if word == "mock" {
    parse_mock(mut p)
  } else {
    unexpected(p, expected: "an expression")
  }
}

/// `if c { a } else if d { b } else { e }`.
fn parse_if(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  condition := parse_head(mut _p)!
  then := parse_block(mut _p)!
  mut otherwise: Option[WrittenExpression] = None
  if accept_keyword(p: mut _p, text: "else") {
    if at_keyword(p: _p, text: "if") {
      otherwise = Some(parse_if(mut _p)!)
    } else {
      otherwise = Some(parse_block(mut _p)!)
    }
  }
  expression(position, form: WrittenIf { condition, then, otherwise })
}

/// An expression in a head, where `{` starts the block that follows.
pub fn parse_head(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  was := enter_head(mut _p)
  value := parse_expression_here(mut _p)!
  mut _p.head = was
  value
}

/// `match e as name { arms }`.
fn parse_match(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  subject := parse_head(mut _p)!
  mut given: Option[String] = None
  if accept_keyword(p: mut _p, text: "as") {
    given = Some(
      expect_identifier(p: mut _p, what: "a name for the matched value")!,
    )
  }
  arms := parse_arms(mut _p)!
  expression(position, form: WrittenMatch { subject, name: given, arms })
}

/// The arms of a match, from its `{` through its `}`.
pub fn parse_arms(mut _p: Parser) -> Result[List[WrittenArm], ParseError] {
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  mut arms: List[WrittenArm] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(p: _p, text: "}") {
      break
    }
    above := comments_above(mut _p)
    position := here(_p)
    mut matched: Option[WrittenPattern] = None
    mut condition: Option[WrittenExpression] = None
    if !at_keyword(p: _p, text: "where") {
      matched = Some(parse_pattern(mut _p)!)
    }
    if accept_keyword(p: mut _p, text: "where") {
      condition = Some(parse_expression_here(mut _p)!)
    }
    pass_punctuation(p: mut _p, text_: "=>")!
    body := parse_expression_here(mut _p)!
    comments := above + comments_within(mut _p)
    mut arms.push(
      WrittenArm { position, comments, pattern: matched, condition, body },
    )
    if !accept_punctuation(p: mut _p, text: ",")
      && !at_punctuation(p: _p, text: "}")
      && !(peek(_p).kind is Newline) {
      return unexpected(p: _p, expected: "`,` after the arm")
    }
  }
  pass_punctuation(p: mut _p, text_: "}")!
  mut _p.head = was
  arms
}

/// Whether an expression can start at the current token.
pub fn starts_expression(_p: Parser) -> Bool {
  match peek(_p).kind {
    Identifier(_) => true,
    WildcardToken => true,
    HoleToken(_) => true,
    IntegerToken(_) => true,
    DecimalToken { .. } => true,
    StringToken(_) => true,
    RawStringToken(_) => true,
    FormatStringToken(_) => true,
    Keyword(word) => [
      "self",
      "Self",
      "it",
      "true",
      "false",
      "if",
      "match",
      "return",
      "break",
      "continue",
      "comptime",
      "old",
      "await",
      "spawn",
      "supervised",
      "scope",
      "select",
      "race",
      "arena",
      "frozen",
      "mock",
      "mut",
      "move",
    ].contains(word),
    Punctuation(text) => text == "("
      || text == "["
      || text == "-"
      || text == "!"
      || text == "{" && !_p.head,
    _ => false,
  }
}

/// A bare jump: `break`, `continue`, or `return` with no value.
fn parse_jump(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  if accept_keyword(p: mut _p, text: "continue") {
    expression(position, form: WrittenContinue)
  } else if accept_keyword(p: mut _p, text: "return") {
    expression(position, form: WrittenReturn { value: None })
  } else {
    pass_keyword(p: mut _p, text_: "break")!
    mut loops := 1
    while accept_keyword(p: mut _p, text: "break") {
      loops += 1
    }
    expression(position, form: WrittenBreak { loops })
  }
}

/// `spawn e`, `supervised spawn e`, `spawn(stack: s, on: p) e`. A `(` starts the options when `stack:` or `on:` follows it; else it starts the task.
fn parse_spawn(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  supervised_ := accept_keyword(p: mut _p, text: "supervised")
  pass_keyword(p: mut _p, text_: "spawn")!
  mut stack: Option[WrittenExpression] = None
  mut on: Option[WrittenExpression] = None
  options_follow := at_punctuation(p: _p, text: "(")
    && punctuation_ahead(p: _p, offset: 2, text: ":")
    && match peek_at(p: _p, offset: 1).kind {
      Identifier(word) => word == "stack" || word == "on",
      _ => false,
    }
  if options_follow && accept_punctuation(p: mut _p, text: "(") {
    was := enter(mut _p)
    while !at_punctuation(p: _p, text: ")") {
      at := here(_p)
      option := expect_identifier(p: mut _p, what: "`stack` or `on`")!
      pass_punctuation(p: mut _p, text_: ":")!
      value := parse_expression_here(mut _p)!
      if option == "stack" && stack is None {
        stack = Some(value)
      } else if option == "on" && on is None {
        on = Some(value)
      } else {
        return ParseError {
          position: at,
          message: f"expected the spawn option `stack` or `on`, each once, found `{option}`",
        }
      }
      if !accept_punctuation(p: mut _p, text: ",") {
        break
      }
    }
    pass_punctuation(p: mut _p, text_: ")")!
    mut _p.head = was
  }
  task := parse_expression_here(mut _p)!
  expression(position, form: WrittenSpawn { supervised_, stack, on, task })
}

/// `select { operation as pattern => body, }`.
fn parse_select(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  mut arms: List[WrittenSelectArm] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(p: _p, text: "}") {
      break
    }
    at := here(_p)
    operation := parse_expression_here(mut _p)!
    mut bound: Option[WrittenPattern] = None
    if accept_keyword(p: mut _p, text: "as") {
      bound = Some(parse_pattern(mut _p)!)
    }
    pass_punctuation(p: mut _p, text_: "=>")!
    body := parse_expression_here(mut _p)!
    mut arms.push(
      WrittenSelectArm { position: at, operation, binding: bound, body },
    )
    if !accept_punctuation(p: mut _p, text: ",")
      && !at_punctuation(p: _p, text: "}")
      && !(peek(_p).kind is Newline) {
      return unexpected(p: _p, expected: "`,` after the arm")
    }
  }
  pass_punctuation(p: mut _p, text_: "}")!
  mut _p.head = was
  expression(position, form: WrittenSelect { arms })
}

/// `race { supervised task as pattern => body, }`.
fn parse_race(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  mut arms: List[WrittenRaceArm] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(p: _p, text: "}") {
      break
    }
    at := here(_p)
    supervised_ := accept_keyword(p: mut _p, text: "supervised")
    task := parse_expression_here(mut _p)!
    mut bound: Option[WrittenPattern] = None
    if accept_keyword(p: mut _p, text: "as") {
      bound = Some(parse_pattern(mut _p)!)
    }
    pass_punctuation(p: mut _p, text_: "=>")!
    body := parse_expression_here(mut _p)!
    mut arms.push(
      WrittenRaceArm { position: at, supervised_, task, binding: bound, body },
    )
    if !accept_punctuation(p: mut _p, text: ",")
      && !at_punctuation(p: _p, text: "}")
      && !(peek(_p).kind is Newline) {
      return unexpected(p: _p, expected: "`,` after the arm")
    }
  }
  pass_punctuation(p: mut _p, text_: "}")!
  mut _p.head = was
  expression(position, form: WrittenRace { arms })
}

/// `mock T`, `mock T with Ghost`, `mock T with Generated`.
fn parse_mock(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  mocked := parse_type(mut _p)!
  mut behaviour := DoesNothing
  if accept_keyword(p: mut _p, text: "with") {
    if at_identifier(p: _p, text: "Ghost") {
      behaviour = Ghost
    } else if at_identifier(p: _p, text: "Generated") {
      behaviour = Generated
    } else {
      return unexpected(p: _p, expected: "`Ghost` or `Generated`")
    }
    advance(mut _p)
  }
  expression(position, form: WrittenMock { mocked, behaviour })
}

/// `( )`, `(e)`, `(e: T)`, a tuple.
fn parse_parenthesized(
  mut _p: Parser,
) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  was := enter(mut _p)
  if accept_punctuation(p: mut _p, text: ")") {
    mut _p.head = was
    return expression(position, form: WrittenTuple { elements: [] })
  }
  first := parse_expression_here(mut _p)!
  if accept_punctuation(p: mut _p, text: ":") {
    annotation := parse_type(mut _p)!
    pass_punctuation(p: mut _p, text_: ")")!
    mut _p.head = was
    if first.annotation is Some(_) {
      return ParseError {
        position,
        message: "this expression already has a type written for it",
      }
    }
    return WrittenExpression { ...first, annotation: annotation }
  }
  if at_punctuation(p: _p, text: ")") {
    advance(mut _p)
    mut _p.head = was
    return first
  }
  mut elements := [first]
  while accept_punctuation(p: mut _p, text: ",") {
    if at_punctuation(p: _p, text: ")") {
      break
    }
    mut elements.push(parse_expression_here(mut _p)!)
  }
  pass_punctuation(p: mut _p, text_: ")")!
  mut _p.head = was
  expression(position, form: WrittenTuple { elements })
}

/// `[a, b]`, or the comprehension `[e for x in xs where c]`.
fn parse_list(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  was := enter(mut _p)
  mut elements: List[WrittenExpression] = []
  if !at_punctuation(p: _p, text: "]") {
    first := parse_expression_here(mut _p)!
    if at_keyword(p: _p, text: "for") {
      (clauses, condition) := parse_for_clauses(mut _p)!
      pass_punctuation(p: mut _p, text_: "]")!
      mut _p.head = was
      return list_comprehension(position, element: first, clauses, condition)
    }
    mut elements.push(first)
    while accept_punctuation(p: mut _p, text: ",") {
      if at_punctuation(p: _p, text: "]") {
        break
      }
      mut elements.push(parse_expression_here(mut _p)!)
    }
  }
  pass_punctuation(p: mut _p, text_: "]")!
  mut _p.head = was
  expression(position, form: WrittenList { elements })
}

/// A block, or the structural record `{ x: 1, y: 2 }`: a record when its
/// first item is `name: value` up to a `,` or the `}`, or a spread.
fn parse_braces(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  item := first_item(p: _p, open: _p.at)
  named_first := identifier_ahead(p: _p, offset: 1)
    && punctuation_ahead(p: _p, offset: 2, text: ":")
    && !item.assigns
    && !item.newline
  if named_first || punctuation_ahead(p: _p, offset: 1, text: "...") {
    fields := parse_field_values(mut _p)!
    expression(position, form: WrittenRecord { named: None, fields })
  } else {
    parse_block(mut _p)
  }
}

/// The fields of a record literal, from its `{` through its `}`.
fn parse_field_values(
  mut _p: Parser,
) -> Result[List[WrittenFieldValue], ParseError] {
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  mut fields: List[WrittenFieldValue] = []
  while !at_punctuation(p: _p, text: "}") {
    position := here(_p)
    if accept_punctuation(p: mut _p, text: "...") {
      value := parse_expression_here(mut _p)!
      mut fields.push(WrittenFieldSpread { position, value })
    } else {
      given := expect_identifier(p: mut _p, what: "a field's name")!
      if accept_punctuation(p: mut _p, text: ":") {
        value := parse_expression_here(mut _p)!
        mut fields.push(
          WrittenFieldGiven { position, name: given, value: value },
        )
      } else {
        mention(p: mut _p, given)
        mut fields.push(
          WrittenFieldGiven { position, name: given, value: None },
        )
      }
    }
    if !accept_punctuation(p: mut _p, text: ",") {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: "}")!
  mut _p.head = was
  fields
}

/// The arguments of a call, from its `(` through its `)`.
fn parse_arguments(
  mut _p: Parser,
) -> Result[List[WrittenArgument], ParseError] {
  pass_punctuation(p: mut _p, text_: "(")!
  was := enter(mut _p)
  mut arguments: List[WrittenArgument] = []
  while !at_punctuation(p: _p, text: ")") {
    position := here(_p)
    if accept_punctuation(p: mut _p, text: "...") {
      value := parse_expression_here(mut _p)!
      mut arguments.push(
        WrittenArgument {
          position,
          name: None,
          mark: Unmarked,
          spread: true,
          value,
        },
      )
    } else {
      mut given: Option[String] = None
      if identifier_ahead(p: _p, offset: 0)
        && punctuation_ahead(p: _p, offset: 1, text: ":") {
        given = Some(expect_identifier(p: mut _p, what: "an argument's name")!)
        advance(mut _p)
      }
      mark := mark_at(_p)
      if mark != Unmarked {
        advance(mut _p)
      }
      value := parse_expression_here(mut _p)!
      mut arguments.push(
        WrittenArgument { position, name: given, mark, spread: false, value },
      )
    }
    if !accept_punctuation(p: mut _p, text: ",") {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: ")")!
  mut _p.head = was
  arguments
}

/// `base[items]`. After a type's name the items may be types, and they are
/// read as types first when a record's `{` follows the `]`.
fn parse_bracket(
  mut p: Parser,
  position: Int,
  base: WrittenExpression,
) -> Result[WrittenExpression, ParseError] {
  advance(mut p)
  mut as_values := p
  values := parse_expression_list(p: mut as_values, close: "]")
  if !names_a_type(base) {
    p = as_values
    return expression(position, form: WrittenBracket { base, items: values! })
  }
  record_follows := values is Ok(_)
    && at_punctuation(p: as_values, text: "{")
    && !p.head
  if values is Ok(_) && !record_follows {
    p = as_values
    return expression(position, form: WrittenBracket { base, items: values! })
  }
  mut as_types := p
  types := parse_type_arguments(mut as_types)
  match types {
    Ok(items) => {
      p = as_types
      expression(position, form: WrittenBracket { base, items })
    },
    Err(_) => {
      p = as_values
      expression(position, form: WrittenBracket { base, items: values! })
    },
  }
}

/// Whether an expression is written as a type's name: a name, a path of
/// names, or either with type arguments.
fn names_a_type(_written: WrittenExpression) -> Bool {
  match _written.form {
    WrittenName { .. } => true,
    WrittenMember { base, .. } => names_a_type(base),
    WrittenBracket { base, .. } => names_a_type(base),
    _ => false,
  }
}

/// `.name` or `.0` after a value.
fn parse_member(
  mut p: Parser,
  position: Int,
  base: WrittenExpression,
) -> Result[WrittenExpression, ParseError] {
  advance(mut p)
  match element_index(p) {
    Some(index) => {
      advance(mut p)
      expression(position, form: WrittenTupleElement { tuple: base, index })
    },
    None => {
      member := expect_identifier(
        mut p,
        what: "a name or a tuple index after `.`",
      )!
      expression(position, form: WrittenMember { base, name: member })
    },
  }
}

/// The index after `.`: a tuple's element.
fn element_index(_p: Parser) -> Option[Int] {
  match peek(_p).kind {
    IntegerToken(value) => match value {
      Small(index) => index,
      Large(_) => None,
    },
    _ => None,
  }
}

/// The value under a mark written before its chain.
fn marked(
  position: Int,
  mark: ArgumentMark,
  value: WrittenExpression,
) -> WrittenExpression {
  if mark == Unmarked {
    value
  } else {
    expression(position, form: WrittenMarked { mark, value })
  }
}

/// What stands after `except` or `or`: a block, arms, a binder with a
/// block, a bare jump, or one tight operand.
fn parse_handler(
  mut p: Parser,
  position: Int,
  subject: WrittenExpression,
) -> Result[WrittenExpression, ParseError] {
  catches := at_keyword(p, text: "except")
  advance(mut p)
  if at_punctuation(p, text: "{") && !p.head {
    if first_item(p, open: p.at).arrow {
      if !catches {
        return unexpected(
          p,
          expected: "a block or a value after `or`, which has no error to match",
        )
      }
      arms := parse_arms(mut p)!
      handle_error_arms(position, subject, arms)
    } else {
      fallback := parse_block(mut p)!
      if catches {
        handle_error(position, subject, binder: None, fallback)
      } else {
        handle_none(position, subject, fallback)
      }
    }
  } else if catches && binder_ahead(p) {
    binder := expect_identifier(mut p, what: "a name")!
    fallback := parse_block(mut p)!
    handle_error(position, subject, binder: binder, fallback)
  } else {
    mut fallback := subject
    if at_keyword(p, text: "break")
      || at_keyword(p, text: "continue")
      || at_keyword(p, text: "return") {
      fallback = parse_jump(mut p)!
    } else {
      fallback = parse_tight(mut p)!
    }
    if starts_expression(p) && fallback.form is (WrittenReturn { .. }) {
      return unexpected(
        p,
        expected: "the end of the handler: a jump with a value goes in a block, `{ return … }`",
      )
    }
    if operator_follows(p) {
      return unexpected(
        p,
        expected: "the end of the handler: a fallback with an operator goes in a block, `{ … }`",
      )
    }
    if catches {
      handle_error(
        position,
        subject,
        binder: None,
        fallback: fallback_block(fallback),
      )
    } else {
      handle_none(position, subject, fallback: fallback_block(fallback))
    }
  }
}

/// Whether a handler's binder stands here: a lowercase name before a block's
/// `{`.
fn binder_ahead(_p: Parser) -> Bool {
  match peek(_p).kind {
    Identifier(given) => is_lowercase(given)
      && punctuation_ahead(p: _p, offset: 1, text: "{")
      && !_p.head,
    _ => false,
  }
}

/// A handler's operand without braces: a primary with calls, indices and
/// members, a record of a named type, or a negative number.
fn parse_tight(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  if at_punctuation(p: _p, text: "-") && is_number(peek_at(p: _p, offset: 1)) {
    advance(mut _p)
    number := parse_primary(p: mut _p, with_lambda: false)!
    return negated(position, value: number)
  }
  grouped := at_punctuation(p: _p, text: "(")
  mut value := parse_primary(p: mut _p, with_lambda: false)!
  mut links := 0
  loop {
    if at_punctuation(p: _p, text: "(") && touching(_p) {
      arguments := parse_arguments(mut _p)!
      value = expression(
        position,
        form: WrittenApply { function: value, arguments },
      )
    } else if at_punctuation(p: _p, text: "[") && touching(_p) {
      value = parse_bracket(p: mut _p, position, base: value)!
    } else if at_punctuation(p: _p, text: ".") {
      value = parse_member(p: mut _p, position, base: value)!
    } else if at_punctuation(p: _p, text: "{")
      && !_p.head
      && names_a_type(value)
      && !(grouped && links == 0) {
      fields := parse_field_values(mut _p)!
      value = expression(position, form: WrittenRecord { named: value, fields })
    } else {
      break
    }
    links += 1
  }
  value
}

/// Whether a binary operator of arithmetic or of bits stands at the current
/// token.
fn operator_follows(_p: Parser) -> Bool {
  match peek(_p).kind {
    Punctuation(text) => [
      "**",
      "*",
      "/",
      "%",
      "+",
      "-",
      "<<",
      ">>",
      "&",
      "^",
      "|",
    ].contains(text),
    _ => false,
  }
}

/// The operator the current token writes at a level of the binary
/// operators: 0 `|`, 1 `^`, 2 `&`, 3 the shifts, 4 `+` `-`, 5 `*` `/` `%`.
fn binary_at(p: Parser, level: Int) -> Option[Operator] {
  match peek(p).kind {
    Punctuation(text) => if level == 0 && text == "|" {
      OperatorBitOr
    } else if level == 1 && text == "^" {
      OperatorBitXor
    } else if level == 2 && text == "&" {
      OperatorBitAnd
    } else if level == 3 && text == "<<" {
      OperatorShiftLeft
    } else if level == 3 && text == ">>" {
      OperatorShiftRight
    } else if level == 4 && text == "+" {
      OperatorAdd
    } else if level == 4 && text == "-" {
      OperatorSubtract
    } else if level == 5 && text == "*" {
      OperatorMultiply
    } else if level == 5 && text == "/" {
      OperatorDivide
    } else if level == 5 && text == "%" {
      OperatorRemainder
    } else {
      None
    },
    _ => None,
  }
}

/// Whether the tokens from index `first` to before the current one are one
/// parenthesized form.
fn parenthesized(p: Parser, first: Int) -> Bool {
  punctuation_at(p, at: first, text: "(")
    && matching_close(p, open: first) == p.at - 1
}

/// The comparison a token writes, and the family its chains stay in:
/// 1 for `==`, 2 for `<` and `<=`, 3 for `>` and `>=`, 4 for `!=`.
fn comparison_at(_p: Parser) -> Option[(Operator, Int)] {
  match peek(_p).kind {
    Punctuation(text) => if text == "==" {
      (OperatorEqual, 1)
    } else if text == "<" {
      (OperatorLess, 2)
    } else if text == "<=" {
      (OperatorLessOrEqual, 2)
    } else if text == ">" {
      (OperatorGreater, 3)
    } else if text == ">=" {
      (OperatorGreaterOrEqual, 3)
    } else if text == "!=" {
      (OperatorEqual, 4)
    } else {
      None
    },
    _ => None,
  }
}

/// `[T: Eq + Hash = Default, N: s64]`, or nothing when no `[` stands here.
pub fn parse_type_parameters(
  mut _p: Parser,
) -> Result[List[WrittenTypeParameter], ParseError] {
  mut parameters: List[WrittenTypeParameter] = []
  if !at_punctuation(p: _p, text: "[") {
    return parameters
  }
  advance(mut _p)
  was := enter(mut _p)
  while !at_punctuation(p: _p, text: "]") {
    position := here(_p)
    given := expect_identifier(p: mut _p, what: "a type parameter's name")!
    mut bounds: List[WrittenExpression] = []
    if accept_punctuation(p: mut _p, text: ":") {
      mut bounds.push(parse_bound(mut _p)!)
      while accept_punctuation(p: mut _p, text: "+") {
        mut bounds.push(parse_bound(mut _p)!)
      }
    }
    mut default: Option[WrittenExpression] = None
    if accept_punctuation(p: mut _p, text: "=") {
      default = Some(parse_type(mut _p)!)
    }
    mut parameters.push(
      WrittenTypeParameter { position, name: given, bounds, default },
    )
    if !accept_punctuation(p: mut _p, text: ",") {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: "]")!
  mut _p.head = was
  parameters
}

/// A type parameter's bound: a trait with its type arguments, or an open
/// record, `{ total: Cents, .. }` (SPEC.md 6.7).
fn parse_bound(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  if at_punctuation(p: _p, text: "{") {
    parse_type(mut _p)
  } else {
    parse_named_type(mut _p)
  }
}

/// A type: sums, with `A ! E` splitting the whole at most once.
pub fn parse_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  value := parse_sum_type(mut _p)!
  if at_punctuation(p: _p, text: "!") {
    advance(mut _p)
    error := parse_sum_type(mut _p)!
    result_type(position, value, error)
  } else {
    value
  }
}

/// `A | B`, with a `|` allowed before the first member.
fn parse_sum_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  leading := accept_punctuation(p: mut _p, text: "|")
  first := parse_list_type(mut _p)!
  if !leading && !at_punctuation(p: _p, text: "|") {
    return first
  }
  mut members := [first]
  while accept_punctuation(p: mut _p, text: "|") {
    mut members.push(parse_list_type(mut _p)!)
  }
  expression(position, form: WrittenSumType { members, shared: [] })
}

/// `[]T`, the prefix binding looser than `?`.
fn parse_list_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  if at_punctuation(p: _p, text: "[")
    && punctuation_ahead(p: _p, offset: 1, text: "]") {
    advance(mut _p)
    advance(mut _p)
    inner := parse_list_type(mut _p)!
    list_type(position, inner)
  } else {
    parse_option_type(mut _p)
  }
}

/// A type atom with each `?` that touches it, then its `where`.
fn parse_option_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  mut value := parse_type_atom(mut _p)!
  while at_punctuation(p: _p, text: "?") && touching(_p) {
    advance(mut _p)
    value = option_type(position, inner: value)
  }
  if accept_keyword(p: mut _p, text: "where") {
    predicate := parse_expression_here(mut _p)!
    value = refined(base: value, predicate)
  }
  value
}

/// A named type, a tuple or grouped type, a record type or a function type.
fn parse_type_atom(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  match peek(_p).kind {
    Identifier(_) => parse_named_type(mut _p),
    Keyword(word) => if word == "Self" {
      advance(mut _p)
      expression(position, form: WrittenSelfType)
    } else {
      unexpected(p: _p, expected: "a type")
    },
    Punctuation(text) => if text == "(" {
      if punctuation_at(
        p: _p,
        at: matching_close(p: _p, open: _p.at) + 1,
        text: "->",
      ) {
        parse_function_type(mut _p)
      } else {
        parse_tuple_type(mut _p)
      }
    } else if text == "{" && !_p.head {
      (fields, open) := parse_fields(mut _p)!
      expression(position, form: WrittenRecordType { fields, open })
    } else {
      unexpected(p: _p, expected: "a type")
    },
    _ => unexpected(p: _p, expected: "a type"),
  }
}

/// `Name`, `module.Name`, each with type arguments in brackets that touch it.
pub fn parse_named_type(
  mut _p: Parser,
) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  first := expect_identifier(p: mut _p, what: "a type's name")!
  mut value := name(position, text: first)
  while at_punctuation(p: _p, text: ".") && identifier_ahead(p: _p, offset: 1) {
    advance(mut _p)
    member := expect_identifier(p: mut _p, what: "a name")!
    value = expression(
      position,
      form: WrittenMember { base: value, name: member },
    )
  }
  if at_punctuation(p: _p, text: "[") && touching(_p) {
    advance(mut _p)
    items := parse_type_arguments(mut _p)!
    value = expression(position, form: WrittenBracket { base: value, items })
  }
  value
}

/// The arguments of a type application, after its `[` and through its `]`:
/// each a type, or a value where its tokens are no whole type.
pub fn parse_type_arguments(
  mut _p: Parser,
) -> Result[List[WrittenExpression], ParseError] {
  was := enter(mut _p)
  mut items: List[WrittenExpression] = []
  while !at_punctuation(p: _p, text: "]") {
    mut attempt := _p
    read := parse_type(mut attempt)
    match read {
      Ok(item) => if at_punctuation(p: attempt, text: ",")
        || at_punctuation(p: attempt, text: "]") {
        _p = attempt
        mut items.push(item)
      } else {
        mut items.push(parse_expression_here(mut _p)!)
      },
      Err(_) => mut items.push(parse_expression_here(mut _p)!),
    }
    if !accept_punctuation(p: mut _p, text: ",") {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: "]")!
  mut _p.head = was
  items
}

/// `(mut a: A, B) -> C`: an unnamed parameter is named by its place, `_0`,
/// `_1`.
fn parse_function_type(
  mut _p: Parser,
) -> Result[WrittenExpression, ParseError] {
  position := expect_punctuation(p: mut _p, text_: "(")!
  was := enter(mut _p)
  mut parameters: List[WrittenParameter] = []
  while !at_punctuation(p: _p, text: ")") {
    at := here(_p)
    mode := parse_mode(p: mut _p, with_comptime: false)
    mut given := f"_{parameters.len()}"
    if identifier_ahead(p: _p, offset: 0)
      && punctuation_ahead(p: _p, offset: 1, text: ":") {
      given = expect_identifier(p: mut _p, what: "a parameter's name")!
      advance(mut _p)
    }
    declared := parse_type(mut _p)!
    mut parameters.push(
      WrittenParameter {
        position: at,
        name: given,
        doc: [],
        comments: [],
        type_: declared,
        mode,
        default: None,
      },
    )
    if !accept_punctuation(p: mut _p, text: ",") {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: ")")!
  mut _p.head = was
  pass_punctuation(p: mut _p, text_: "->")!
  result := parse_type(mut _p)!
  expression(position, form: WrittenFunctionType { parameters, result })
}

/// The mode a keyword before a parameter gives it.
fn parse_mode(mut p: Parser, with_comptime: Bool) -> ParameterMode {
  if accept_keyword(mut p, text: "mut") {
    Mutable
  } else if accept_keyword(mut p, text: "cap") {
    Capability
  } else if with_comptime && accept_keyword(mut p, text: "comptime") {
    AtComptime
  } else {
    Plain
  }
}

/// `()`, a grouped type `(T)`, or a tuple type `(A, B)`.
fn parse_tuple_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := expect_punctuation(p: mut _p, text_: "(")!
  was := enter(mut _p)
  mut elements: List[WrittenExpression] = []
  mut commas := 0
  while !at_punctuation(p: _p, text: ")") {
    mut elements.push(parse_type(mut _p)!)
    if accept_punctuation(p: mut _p, text: ",") {
      commas += 1
    } else {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: ")")!
  mut _p.head = was
  if elements.len() == 1 && commas == 0 {
    return Ok(elements.get(0) or unit_type(position))
  }
  expression(position, form: WrittenTupleType { elements })
}

/// The fields of a record type, from its `{` through its `}`, and whether it
/// ends with `..`.
pub fn parse_fields(
  mut _p: Parser,
) -> Result[(List[WrittenField], Bool), ParseError] {
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  mut fields: List[WrittenField] = []
  mut open := false
  loop {
    skip_newlines(mut _p)
    if at_punctuation(p: _p, text: "}") {
      break
    }
    if accept_punctuation(p: mut _p, text: "..") {
      open = true
      skip_newlines(mut _p)
      break
    }
    above := comments_above(mut _p)
    doc := documentation(mut _p)
    position := here(_p)
    public := accept_keyword(p: mut _p, text: "pub")
    given := expect_identifier(p: mut _p, what: "a field's name")!
    pass_punctuation(p: mut _p, text_: ":")!
    declared := parse_type(mut _p)!
    mut default: Option[WrittenExpression] = None
    if accept_punctuation(p: mut _p, text: "=") {
      default = Some(parse_expression_here(mut _p)!)
    }
    more := accept_punctuation(p: mut _p, text: ",")
    comments := above + comments_within(mut _p)
    mut fields.push(
      WrittenField {
        position,
        name: given,
        doc,
        comments,
        public,
        type_: declared,
        default,
      },
    )
    if !more {
      skip_newlines(mut _p)
      break
    }
  }
  pass_punctuation(p: mut _p, text_: "}")!
  mut _p.head = was
  (fields, open)
}

/// The parameters of a function, from its `(` through its `)`: `self`, and
/// groups of names sharing a type.
pub fn parse_parameters(
  mut _p: Parser,
) -> Result[List[WrittenParameter], ParseError] {
  pass_punctuation(p: mut _p, text_: "(")!
  was := enter(mut _p)
  mut parameters: List[WrittenParameter] = []
  while !at_punctuation(p: _p, text: ")") {
    above := comments_above(mut _p)
    doc := documentation(mut _p)
    position := here(_p)
    mut group: List[WrittenParameter] = []
    if at_keyword(p: _p, text: "self")
      || at_keyword(p: _p, text: "mut")
        && keyword_ahead(p: _p, offset: 1, text: "self") {
      mode := parse_mode(p: mut _p, with_comptime: false)
      advance(mut _p)
      group = grouped_parameters(
        names: [GroupedName { position, name: "self" }],
        doc,
        comments: [],
        declared: None,
        mode,
        default: None,
      )
    } else {
      mode := parse_mode(p: mut _p, with_comptime: true)
      mut names: List[GroupedName] = []
      loop {
        at := here(_p)
        given := expect_identifier(p: mut _p, what: "a parameter's name")!
        mut names.push(GroupedName { position: at, name: given })
        if !accept_punctuation(p: mut _p, text: ",") {
          break
        }
      }
      pass_punctuation(p: mut _p, text_: ":")!
      declared := parse_type(mut _p)!
      mut default: Option[WrittenExpression] = None
      if accept_punctuation(p: mut _p, text: "=") {
        default = Some(parse_expression_here(mut _p)!)
      }
      group = grouped_parameters(
        names,
        doc,
        comments: [],
        declared: declared,
        mode,
        default,
      )
    }
    more := accept_punctuation(p: mut _p, text: ",")
    comments := above + comments_within(mut _p)
    for parameter in group {
      if parameter.position == position {
        mut parameters.push(WrittenParameter { ...parameter, comments })
      } else {
        mut parameters.push(parameter)
      }
    }
    if !more {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: ")")!
  mut _p.head = was
  parameters
}

/// The value of a type definition: members after `|` with shared fields
/// after `with`, a type when its tokens form one whole type, or an
/// expression.
pub fn parse_type_value(
  mut _p: Parser,
) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  skip_newlines(mut _p)
  first_doc := documentation(mut _p)
  if at_punctuation(p: _p, text: "|") {
    mut members: List[WrittenExpression] = []
    mut doc := first_doc
    while accept_punctuation(p: mut _p, text: "|") {
      after := documentation(mut _p)
      mut members.push(parse_type_member(p: mut _p, doc: doc + after)!)
      mut ahead := _p
      skip_newlines(mut ahead)
      doc = documentation(mut ahead)
      if at_punctuation(p: ahead, text: "|") {
        _p = ahead
      } else {
        doc = []
      }
    }
    mut shared: List[WrittenField] = []
    if accept_keyword(p: mut _p, text: "with") {
      (fields, _) := parse_fields(mut _p)!
      shared = fields
    }
    return expression(position, form: WrittenSumType { members, shared })
  }
  if first_doc.len() > 0 {
    return unexpected(p: _p, expected: "`|` and a member, after a doc comment")
  }
  mut attempt := _p
  read := parse_type(mut attempt)
  match read {
    Ok(value) => if at_newline(attempt) || at_end(attempt) {
      _p = attempt
      value
    } else {
      parse_expression_here(mut _p)
    },
    Err(_) => parse_expression_here(mut _p),
  }
}

/// One member after the `|` of a sum that declares its members: a name with
/// a record, a tuple or one type, a name alone, or any other type.
fn parse_type_member(
  mut p: Parser,
  doc: List[String],
) -> Result[WrittenExpression, ParseError] {
  above := comments_above(mut p)
  position := here(p)
  declares := identifier_ahead(p, offset: 0)
    && !punctuation_ahead(p, offset: 1, text: ".")
    && !(punctuation_ahead(p, offset: 1, text: "[")
      && !peek_at(p, offset: 1).space_before)
  if !declares {
    if doc.len() > 0 {
      return unexpected(
        p,
        expected: "the name of a member the sum declares, after its doc comment",
      )
    }
    member := parse_list_type(mut p)!
    leave_comments(mut p, comments: above)
    return member
  }
  given := expect_identifier(mut p, what: "a member's name")!
  mut payload: Option[WrittenExpression] = None
  if at_punctuation(p, text: "(") {
    payload = Some(parse_tuple_type(mut p)!)
  } else if at_punctuation(p, text: "{") {
    at := here(p)
    (fields, open) := parse_fields(mut p)!
    payload = Some(
      expression(position: at, form: WrittenRecordType { fields, open }),
    )
  }
  comments := above + comments_within(mut p)
  expression(
    position,
    form: WrittenDeclared { name: given, doc, comments, payload },
  )
}

/// The pattern with every binding in it mutable, as `mut` before a whole
/// pattern makes it.
pub fn mutable_pattern(_written: WrittenPattern) -> WrittenPattern {
  match _written.form {
    WrittenBinding { name: given, .. } => WrittenPattern {
      ..._written,
      form: WrittenBinding { name: given, mutable: true },
    },
    WrittenNamedPattern { named, arguments } => WrittenPattern {
      ..._written,
      form: WrittenNamedPattern {
        named,
        arguments: [mutable_pattern(inner) for inner in arguments],
      },
    },
    WrittenRecordPattern { named, fields, rest } => WrittenPattern {
      ..._written,
      form: WrittenRecordPattern {
        named,
        fields: [match field.pattern {
          Some(inner) => WrittenFieldPattern {
            ...field,
            pattern: mutable_pattern(inner),
          },
          None => WrittenFieldPattern {
            ...field,
            pattern: pattern(
              position: field.position,
              form: WrittenBinding { name: field.name, mutable: true },
            ),
          },
        } for field in fields],
        rest,
      },
    },
    WrittenListPattern { elements, rest } => WrittenPattern {
      ..._written,
      form: WrittenListPattern {
        elements: [mutable_pattern(inner) for inner in elements],
        rest: match rest {
          Some(inner) => mutable_pattern(inner),
          None => None,
        },
      },
    },
    WrittenTuplePattern { elements } => WrittenPattern {
      ..._written,
      form: WrittenTuplePattern {
        elements: [mutable_pattern(inner) for inner in elements],
      },
    },
    WrittenAlternatives { patterns } => WrittenPattern {
      ..._written,
      form: WrittenAlternatives {
        patterns: [mutable_pattern(inner) for inner in patterns],
      },
    },
    _ => _written,
  }
}

/// A pattern at the current token: alternatives separated by `|`.
pub fn parse_pattern(mut _p: Parser) -> Result[WrittenPattern, ParseError] {
  position := here(_p)
  first := parse_alternative(mut _p)!
  if !at_punctuation(p: _p, text: "|") {
    return first
  }
  mut patterns := [first]
  while accept_punctuation(p: mut _p, text: "|") {
    mut patterns.push(parse_alternative(mut _p)!)
  }
  pattern(position, form: WrittenAlternatives { patterns })
}

/// One alternative of a pattern.
fn parse_alternative(mut _p: Parser) -> Result[WrittenPattern, ParseError] {
  token := peek(_p)
  position := token.position
  match literal_of(token) {
    Some(value) => {
      advance(mut _p)
      return pattern(position, form: WrittenLiteralPattern { value })
    },
    None => (),
  }
  match token.kind {
    WildcardToken => {
      advance(mut _p)
      pattern(position, form: WrittenWildcard)
    },
    Identifier(given) => if punctuation_ahead(p: _p, offset: 1, text: ":") {
      advance(mut _p)
      advance(mut _p)
      tested := parse_type(mut _p)!
      pattern(position, form: WrittenTypeTest { name: given, tested })
    } else {
      parse_named_pattern(mut _p)
    },
    Keyword(word) => if word == "mut" && identifier_ahead(p: _p, offset: 1) {
      advance(mut _p)
      given := expect_identifier(p: mut _p, what: "a name")!
      pattern(position, form: WrittenBinding { name: given, mutable: true })
    } else {
      unexpected(p: _p, expected: "a pattern")
    },
    Punctuation(text) => if text == "-" {
      advance(mut _p)
      number := peek(_p)
      match literal_of(number) {
        Some(value) => if is_number(number) {
          advance(mut _p)
          pattern(
            position,
            form: WrittenLiteralPattern { value: negated(position, value) },
          )
        } else {
          unexpected(p: _p, expected: "a number")
        },
        None => unexpected(p: _p, expected: "a number"),
      }
    } else if text == "(" {
      parse_tuple_pattern(mut _p)
    } else if text == "[" {
      parse_list_pattern(mut _p)
    } else if text == "{" && !_p.head {
      (fields, rest) := parse_field_patterns(mut _p)!
      pattern(
        position,
        form: WrittenRecordPattern { named: None, fields, rest },
      )
    } else {
      unexpected(p: _p, expected: "a pattern")
    },
    _ => unexpected(p: _p, expected: "a pattern"),
  }
}

/// The literal a token writes: a number, a string, `true` or `false`.
pub fn literal_of(_token: Token) -> Option[WrittenExpression] {
  match _token.kind {
    IntegerToken(value) => expression(
      position: _token.position,
      form: WrittenInteger { value },
    ),
    DecimalToken { digits, exponent } => expression(
      position: _token.position,
      form: WrittenDecimal { digits, exponent },
    ),
    StringToken(value) => expression(
      position: _token.position,
      form: WrittenText { value },
    ),
    RawStringToken(value) => expression(
      position: _token.position,
      form: WrittenText { value },
    ),
    Keyword(word) => if word == "true" {
      core(position: _token.position, item: CoreTrue)
    } else if word == "false" {
      core(position: _token.position, item: CoreFalse)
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
  first := expect_identifier(p: mut _p, what: "a name")!
  mut named := name(position, text: first)
  mut plain := true
  while at_punctuation(p: _p, text: ".") && identifier_ahead(p: _p, offset: 1) {
    advance(mut _p)
    member := expect_identifier(p: mut _p, what: "a name")!
    named = expression(
      position,
      form: WrittenMember { base: named, name: member },
    )
    plain = false
  }
  if at_punctuation(p: _p, text: "[") && touching(_p) {
    advance(mut _p)
    items := parse_type_arguments(mut _p)!
    named = expression(position, form: WrittenBracket { base: named, items })
    plain = false
  }
  if at_punctuation(p: _p, text: "(") && touching(_p) {
    advance(mut _p)
    arguments := parse_pattern_list(p: mut _p, close: ")")!
    pattern(position, form: WrittenNamedPattern { named, arguments })
  } else if at_punctuation(p: _p, text: "{") && !_p.head {
    (fields, rest) := parse_field_patterns(mut _p)!
    pattern(position, form: WrittenRecordPattern { named: named, fields, rest })
  } else if plain {
    pattern(position, form: WrittenBinding { name: first, mutable: false })
  } else {
    pattern(position, form: WrittenLiteralPattern { value: named })
  }
}

/// Patterns separated by `,`, through the closing bracket `close`.
fn parse_pattern_list(
  mut p: Parser,
  close: String,
) -> Result[List[WrittenPattern], ParseError] {
  was := enter(mut p)
  mut patterns: List[WrittenPattern] = []
  while !at_punctuation(p, text: close) {
    mut patterns.push(parse_pattern(mut p)!)
    if !accept_punctuation(mut p, text: ",") {
      break
    }
  }
  pass_punctuation(mut p, text_: close)!
  mut p.head = was
  patterns
}

/// `{ x, y: P, .. }`: the fields, and whether `..` leaves the rest out.
fn parse_field_patterns(
  mut _p: Parser,
) -> Result[(List[WrittenFieldPattern], Bool), ParseError] {
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  mut fields: List[WrittenFieldPattern] = []
  mut rest := false
  while !at_punctuation(p: _p, text: "}") {
    if accept_punctuation(p: mut _p, text: "..") {
      rest = true
      break
    }
    position := here(_p)
    given := expect_identifier(p: mut _p, what: "a field's name")!
    mut inner: Option[WrittenPattern] = None
    if accept_punctuation(p: mut _p, text: ":") {
      inner = Some(parse_pattern(mut _p)!)
    }
    mut fields.push(
      WrittenFieldPattern { position, name: given, pattern: inner },
    )
    if !accept_punctuation(p: mut _p, text: ",") {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: "}")!
  mut _p.head = was
  (fields, rest)
}

/// Whether a token writes a number.
pub fn is_number(_token: Token) -> Bool {
  _token.kind is IntegerToken(_) || _token.kind is DecimalToken { .. }
}

/// `()`, a grouped pattern `(P)`, or a tuple pattern `(P, Q)`.
fn parse_tuple_pattern(mut _p: Parser) -> Result[WrittenPattern, ParseError] {
  position := here(_p)
  advance(mut _p)
  was := enter(mut _p)
  mut elements: List[WrittenPattern] = []
  mut commas := 0
  while !at_punctuation(p: _p, text: ")") {
    mut elements.push(parse_pattern(mut _p)!)
    if accept_punctuation(p: mut _p, text: ",") {
      commas += 1
    } else {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: ")")!
  mut _p.head = was
  if elements.len() == 1 && commas == 0 {
    return Ok(elements.get(0) or pattern(position, form: WrittenWildcard))
  }
  pattern(position, form: WrittenTuplePattern { elements })
}

/// `[a, b]`, `[a, ..]`, `[a, ..rest]`.
fn parse_list_pattern(mut _p: Parser) -> Result[WrittenPattern, ParseError] {
  position := here(_p)
  advance(mut _p)
  was := enter(mut _p)
  mut elements: List[WrittenPattern] = []
  mut rest: Option[WrittenPattern] = None
  while !at_punctuation(p: _p, text: "]") {
    if at_punctuation(p: _p, text: "..") {
      at := here(_p)
      advance(mut _p)
      if identifier_ahead(p: _p, offset: 0) {
        given := expect_identifier(p: mut _p, what: "a name")!
        rest = Some(
          pattern(
            position: at,
            form: WrittenBinding { name: given, mutable: false },
          ),
        )
      } else {
        rest = Some(pattern(position: at, form: WrittenWildcard))
      }
      break
    }
    mut elements.push(parse_pattern(mut _p)!)
    if !accept_punctuation(p: mut _p, text: ",") {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: "]")!
  mut _p.head = was
  pattern(position, form: WrittenListPattern { elements, rest })
}

/// A block at the current `{`: statements one to a line; its value is its
/// last statement when that is an expression.
pub fn parse_block(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  mut statements: List[WrittenStatement] = []
  mut last: Option[WrittenStatement] = None
  loop {
    skip_newlines(mut _p)
    if at_punctuation(p: _p, text: "}") {
      break
    }
    match last {
      Some(earlier) => mut statements.push(earlier),
      None => (),
    }
    last = Some(parse_statement(mut _p)!)
    if !at_punctuation(p: _p, text: "}") && !at_newline(_p) {
      return unexpected(p: _p, expected: "the end of the statement")
    }
  }
  advance(mut _p)
  mut _p.head = was
  mut result: Option[WrittenExpression] = None
  match last {
    Some(final) => match final.form {
      WrittenEvaluate { value } => {
        result = Some(value)
        leave_comments(p: mut _p, comments: final.comments)
      },
      _ => mut statements.push(final),
    },
    None => (),
  }
  expression(position, form: WrittenBlock { statements, result })
}

/// A statement, with the comments above it, inside it and at the end of its
/// line.
fn parse_statement(mut _p: Parser) -> Result[WrittenStatement, ParseError] {
  above := comments_above(mut _p)
  position := here(_p)
  form := parse_statement_form(mut _p)!
  comments := above + comments_within(mut _p)
  WrittenStatement { position, comments, form }
}

/// The form of the statement at the current token.
fn parse_statement_form(
  mut _p: Parser,
) -> Result[WrittenStatementForm, ParseError] {
  position := here(_p)
  if accept_keyword(p: mut _p, text: "while") {
    condition := parse_head(mut _p)!
    (invariants, decreasing) := parse_loop_clauses(mut _p)!
    body := parse_block(mut _p)!
    return WrittenWhile { condition, invariants, decreases_: decreasing, body }
  }
  if at_keyword(p: _p, text: "for")
    || at_keyword(p: _p, text: "comptime")
      && keyword_ahead(p: _p, offset: 1, text: "for") {
    unrolled := accept_keyword(p: mut _p, text: "comptime")
    advance(mut _p)
    was := _p.head
    mut _p.head = true
    taken := parse_pattern(mut _p)!
    mut _p.head = was
    pass_keyword(p: mut _p, text_: "in")!
    iterable := parse_head(mut _p)!
    (invariants, decreasing) := parse_loop_clauses(mut _p)!
    body := parse_block(mut _p)!
    return WrittenFor {
      pattern: taken,
      iterable,
      invariants,
      decreases_: decreasing,
      unrolled,
      body,
    }
  }
  if accept_keyword(p: mut _p, text: "loop") {
    body := parse_block(mut _p)!
    return endless_loop(position, body)
  }
  if accept_keyword(p: mut _p, text: "assert") {
    condition := parse_expression_here(mut _p)!
    mut proof: Option[WrittenExpression] = None
    if accept_keyword(p: mut _p, text: "by") {
      proof = Some(parse_proof(p: mut _p, in_calc: false)!)
    }
    return WrittenAssert { condition, proof }
  }
  if accept_keyword(p: mut _p, text: "dbg") {
    value := parse_expression_here(mut _p)!
    return WrittenDebug { value }
  }
  mutable := at_keyword(p: _p, text: "mut")
  offset := if mutable {
    1
  } else {
    0
  }
  match peek_at(p: _p, offset).kind {
    Keyword(word) => if word != "self"
      && (punctuation_ahead(p: _p, offset: offset + 1, text: ":")
        || punctuation_ahead(p: _p, offset: offset + 1, text: ":=")) {
      return ParseError {
        position: peek_at(p: _p, offset).position,
        message: f"`{word}` is a keyword: a variable takes another name",
      }
    },
    _ => (),
  }
  if identifier_ahead(p: _p, offset)
    && punctuation_ahead(p: _p, offset: offset + 1, text: ":") {
    if mutable {
      advance(mut _p)
    }
    given := expect_identifier(p: mut _p, what: "a name")!
    advance(mut _p)
    declared := parse_type(mut _p)!
    pass_punctuation(p: mut _p, text_: "=")!
    value := parse_expression_here(mut _p)!
    bound := WrittenPattern {
      position,
      annotation: declared,
      form: WrittenBinding { name: given, mutable },
    }
    return WrittenBind { pattern: bound, value }
  }
  sign := statement_operator(_p)
  if sign == ":=" {
    if mutable {
      advance(mut _p)
    }
    read := parse_pattern(mut _p)!
    taken := if mutable {
      mutable_pattern(read)
    } else {
      read
    }
    pass_punctuation(p: mut _p, text_: ":=")!
    value := parse_expression_here(mut _p)!
    return WrittenBind { pattern: taken, value }
  }
  if sign != "" {
    if mutable {
      advance(mut _p)
    }
    place := parse_postfix(p: mut _p, mark: Unmarked)!
    if !is_place(place) {
      return ParseError {
        position,
        message: "expected a place to assign to: a name with its fields and indices",
      }
    }
    pass_punctuation(p: mut _p, text_: sign)!
    value := parse_expression_here(mut _p)!
    return match compound_operator(sign) {
      Some(applied) => compound_assignment(
        marked: mutable,
        place,
        applied,
        value,
      ),
      None => WrittenAssign { marked: mutable, place, value },
    }
  }
  value := parse_expression_here(mut _p)!
  WrittenEvaluate { value }
}

/// The clauses of a loop: its invariants and what decreases.
fn parse_loop_clauses(mut _p: Parser) -> Result[
  (List[WrittenExpression], List[WrittenExpression]),
  ParseError,
] {
  mut invariants: List[WrittenExpression] = []
  mut decreasing: List[WrittenExpression] = []
  loop {
    if accept_keyword(p: mut _p, text: "invariant") {
      mut invariants.push(parse_head(mut _p)!)
    } else if accept_keyword(p: mut _p, text: "decreases") {
      mut decreasing.push(parse_head(mut _p)!)
      while accept_punctuation(p: mut _p, text: ",") {
        mut decreasing.push(parse_head(mut _p)!)
      }
    } else {
      break
    }
  }
  (invariants, decreasing)
}

/// A proof after `by`: one step, or a block of them. In a `calc`, a
/// step's expression stops before a comparison.
pub fn parse_proof(
  mut p: Parser,
  in_calc: Bool,
) -> Result[WrittenExpression, ParseError] {
  if at_punctuation(p, text: "{") {
    parse_proof_block(mut p)
  } else {
    line := parse_proof_line(mut p, in_calc)!
    step_proof(line)
  }
}

/// A block of proof lines.
fn parse_proof_block(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  mut statements: List[WrittenStatement] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(p: _p, text: "}") {
      break
    }
    mut statements.push(parse_proof_line(p: mut _p, in_calc: false)!)
    if !at_punctuation(p: _p, text: "}") && !at_newline(_p) {
      return unexpected(p: _p, expected: "the end of the proof step")
    }
  }
  advance(mut _p)
  mut _p.head = was
  expression(position, form: WrittenBlock { statements, result: None })
}

/// A line of a proof, with its comments.
fn parse_proof_line(
  mut p: Parser,
  in_calc: Bool,
) -> Result[WrittenStatement, ParseError] {
  above := comments_above(mut p)
  position := here(p)
  form := parse_proof_form(mut p, in_calc)!
  comments := above + comments_within(mut p)
  WrittenStatement { position, comments, form }
}

/// Whether the `,` the parser is at goes on a step's list of laws, and doesn't end a match arm whose body the step is: after it comes no `}` and no arm (no `=>` before the next `,`, newline or `}` outside brackets).
fn law_follows_comma(_p: Parser) -> Bool {
  mut offset := 1
  mut depth := 0
  mut answer := false
  mut going := true
  while going {
    ahead := peek_at(p: _p, offset)
    if ahead.kind == Newline || ahead.kind == End {
      if depth == 0 || ahead.kind == End {
        answer = offset > 1
        going = false
      }
    } else {
      match ahead.kind {
        Punctuation(found) => {
          if found == "(" || found == "[" || found == "{" {
            depth += 1
          } else if found == ")" || found == "]" {
            depth -= 1
          } else if found == "}" {
            if depth == 0 {
              answer = offset > 1
              going = false
            }
            depth -= 1
          } else if depth == 0 && found == "=>" {
            going = false
          } else if depth == 0 && found == "," {
            answer = true
            going = false
          }
        },
        _ => {},
      }
    }
    offset += 1
  }
  answer
}

/// The form of the proof line at the current token.
fn parse_proof_form(
  mut p: Parser,
  in_calc: Bool,
) -> Result[WrittenStatementForm, ParseError] {
  position := here(p)
  if at_keyword(p, text: "match") {
    value := parse_proof_match(mut p)!
    return WrittenEvaluate { value }
  }
  if accept_keyword(mut p, text: "if") {
    condition := parse_head(mut p)!
    then := parse_proof(mut p, in_calc: false)!
    pass_keyword(mut p, text_: "else")!
    otherwise := parse_proof(mut p, in_calc: false)!
    return WrittenEvaluate {
      value: expression(
        position,
        form: WrittenIf { condition, then, otherwise: otherwise },
      ),
    }
  }
  if accept_keyword(mut p, text: "assert") {
    condition := parse_expression_here(mut p)!
    mut proof: Option[WrittenExpression] = None
    if accept_keyword(mut p, text: "by") {
      proof = Some(parse_proof(mut p, in_calc)!)
    }
    return WrittenAssert { condition, proof }
  }
  if accept_keyword(mut p, text: "simplify") {
    once_ := accept_keyword(mut p, text: "once")
    mut laws: List[WrittenExpression] = []
    if accept_keyword(mut p, text: "by") {
      mut laws.push(parse_step_expression(mut p, in_calc)!)
      while at_punctuation(p, text: ",") && law_follows_comma(p) {
        advance(mut p)
        mut laws.push(parse_step_expression(mut p, in_calc)!)
      }
    }
    return WrittenSimplify { laws, once_ }
  }
  if accept_keyword(mut p, text: "unfold") {
    mut functions: List[WrittenExpression] = []
    loop {
      at := here(p)
      mut function := name(
        position: at,
        text: expect_identifier(mut p, what: "a function's name")!,
      )
      while at_punctuation(p, text: ".") && identifier_ahead(p, offset: 1) {
        advance(mut p)
        function = expression(
          position: at,
          form: WrittenMember {
            base: function,
            name: expect_identifier(mut p, what: "a name")!,
          },
        )
      }
      mut functions.push(function)
      if !accept_punctuation(mut p, text: ",") {
        break
      }
    }
    return WrittenUnfold { functions }
  }
  if accept_keyword(mut p, text: "witness") {
    value := parse_step_expression(mut p, in_calc)!
    return WrittenWitness { value }
  }
  if accept_keyword(mut p, text: "assume") {
    if starts_expression(p) {
      condition := parse_step_expression(mut p, in_calc)!
      return WrittenAssume { condition: condition }
    }
    return WrittenAssume { condition: None }
  }
  if accept_keyword(mut p, text: "lemma") {
    given := expect_identifier(mut p, what: "a name for the lemma")!
    pass_punctuation(mut p, text_: ":")!
    condition := parse_expression_here(mut p)!
    pass_keyword(mut p, text_: "by")!
    proof := parse_proof(mut p, in_calc)!
    return WrittenLemma { name: given, condition, proof }
  }
  if accept_keyword(mut p, text: "calc") {
    return parse_calc(mut p)
  }
  match peek(p).kind {
    Keyword(word) => match procedure_named(word) {
      Some(procedure) => {
        advance(mut p)
        return WrittenDecide { procedure }
      },
      None => (),
    },
    _ => (),
  }
  used := parse_step_expression(mut p, in_calc)!
  WrittenFact { law_: used }
}

/// `match e { pattern => proof, }` in a proof.
fn parse_proof_match(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  subject := parse_head(mut _p)!
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  mut arms: List[WrittenArm] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(p: _p, text: "}") {
      break
    }
    above := comments_above(mut _p)
    at := here(_p)
    matched := parse_pattern(mut _p)!
    pass_punctuation(p: mut _p, text_: "=>")!
    body := parse_proof(p: mut _p, in_calc: false)!
    comments := above + comments_within(mut _p)
    mut arms.push(
      WrittenArm {
        position: at,
        comments,
        pattern: matched,
        condition: None,
        body,
      },
    )
    if !accept_punctuation(p: mut _p, text: ",")
      && !at_punctuation(p: _p, text: "}")
      && !at_newline(_p) {
      return unexpected(p: _p, expected: "`,` after the arm")
    }
  }
  advance(mut _p)
  mut _p.head = was
  expression(position, form: WrittenMatch { subject, name: None, arms })
}

/// The expression of a proof step.
fn parse_step_expression(
  mut p: Parser,
  in_calc: Bool,
) -> Result[WrittenExpression, ParseError] {
  if in_calc {
    parse_piped(mut p)
  } else {
    parse_expression_here(mut p)
  }
}

/// `calc { a == b by … < c }`.
fn parse_calc(mut _p: Parser) -> Result[WrittenStatementForm, ParseError] {
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  skip_newlines(mut _p)
  first := parse_piped(mut _p)!
  mut steps: List[WrittenCalcStep] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(p: _p, text: "}") {
      break
    }
    match relation_at(_p) {
      Some(relation) => {
        advance(mut _p)
        value := parse_piped(mut _p)!
        mut proof: Option[WrittenExpression] = None
        if accept_keyword(p: mut _p, text: "by") {
          proof = Some(parse_proof(p: mut _p, in_calc: true)!)
        }
        mut steps.push(WrittenCalcStep { relation, value, proof })
      },
      None => return unexpected(
        p: _p,
        expected: "`==`, `<`, `<=`, `>` or `>=` and the next value of the chain",
      ),
    }
  }
  advance(mut _p)
  mut _p.head = was
  WrittenCalc { first, steps }
}

/// The relation a `calc` line starts with.
fn relation_at(_p: Parser) -> Option[Operator] {
  match peek(_p).kind {
    Punctuation(text) => if text == "==" {
      OperatorEqual
    } else if text == "<" {
      OperatorLess
    } else if text == "<=" {
      OperatorLessOrEqual
    } else if text == ">" {
      OperatorGreater
    } else if text == ">=" {
      OperatorGreaterOrEqual
    } else {
      None
    },
    _ => None,
  }
}

/// The decision procedure a keyword names.
fn procedure_named(_word: String) -> Option[Procedure] {
  if _word == "arithmetic" {
    Arithmetic
  } else if _word == "nonlinear" {
    Nonlinear
  } else if _word == "bits" {
    Bits
  } else if _word == "compute" {
    Compute
  } else if _word == "auto" {
    Auto
  } else {
    None
  }
}

/// Whether an expression is a place: a name with fields, tuple elements and
/// indices.
fn is_place(_written: WrittenExpression) -> Bool {
  match _written.form {
    WrittenName { .. } => true,
    WrittenMember { base, .. } => is_place(base),
    WrittenTupleElement { tuple, .. } => is_place(tuple),
    WrittenBracket { base, .. } => is_place(base),
    _ => false,
  }
}

/// The operator a compound assignment applies.
fn compound_operator(_text: String) -> Option[Operator] {
  if _text == "+=" {
    OperatorAdd
  } else if _text == "-=" {
    OperatorSubtract
  } else if _text == "*=" {
    OperatorMultiply
  } else if _text == "/=" {
    OperatorDivide
  } else if _text == "%=" {
    OperatorRemainder
  } else {
    None
  }
}
