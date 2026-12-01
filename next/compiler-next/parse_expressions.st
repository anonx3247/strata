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
  if accept_punctuation(mut _p, "<=>") {
    right := parse_implies(mut _p)!
    expression(position, WrittenIff { left, right })
  } else {
    left
  }
}

/// `a ==> b`, which groups to the right.
fn parse_implies(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  left := parse_disjunction(mut _p)!
  if accept_punctuation(mut _p, "==>") {
    right := parse_implies(mut _p)!
    expression(position, WrittenImplies { left, right })
  } else {
    left
  }
}

/// `a || b`.
fn parse_disjunction(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  mut left := parse_conjunction(mut _p)!
  while accept_punctuation(mut _p, "||") {
    right := parse_conjunction(mut _p)!
    left = expression(position, WrittenOr { left, right })
  }
  left
}

/// `a && b`.
fn parse_conjunction(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  mut left := parse_comparison(mut _p)!
  while accept_punctuation(mut _p, "&&") {
    right := parse_comparison(mut _p)!
    left = expression(position, WrittenAnd { left, right })
  }
  left
}

/// A comparison, a chain of one family of comparisons, or `e is pattern`.
pub fn parse_comparison(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  first := parse_piped(mut _p)!
  mut result := first
  if accept_keyword(mut _p, "is") {
    tested := parse_pattern(mut _p)!
    result = expression(
      position,
      WrittenIs { subject: first, pattern: tested },
    )
  } else {
    match comparison_at(_p) {
      None => return first,
      Some((_, family)) => if family == 4 {
        advance(mut _p)
        right := parse_piped(mut _p)!
        result = not_equal(position, first, right)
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
        if len(operands) != len(operators) + 1 {
          return unexpected(_p, "an operand")
        }
        result = comparison_chain(position, operands, operators)
      },
    }
  }
  if at_keyword(_p, "is") || comparison_at(_p) is Some(_) {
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
  while accept_punctuation(mut _p, "|>") {
    outer := _p.piped
    outer_used := _p.piped_used
    mut _p.piped = Some(left)
    mut _p.piped_used = false
    first := _p.at
    step := parse_range(mut _p)!
    if _p.piped_used {
      left = step
    } else {
      left = pipe_into(left, step, parenthesized(_p, first))
    }
    mut _p.piped = outer
    mut _p.piped_used = outer_used
  }
  left
}

/// `a..b`, `a..=b`, `..b`, `a..`.
fn parse_range(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  if accept_punctuation(mut _p, "..") {
    end := parse_binary(mut _p, 0)!
    return operator(position, OperatorRangeTo, [end])
  }
  left := parse_binary(mut _p, 0)!
  if accept_punctuation(mut _p, "..") {
    if starts_expression(_p) {
      right := parse_binary(mut _p, 0)!
      operator(position, OperatorRange, [left, right])
    } else {
      operator(position, OperatorRangeFrom, [left])
    }
  } else if accept_punctuation(mut _p, "..=") {
    right := parse_binary(mut _p, 0)!
    operator(position, OperatorRangeInclusive, [left, right])
  } else {
    left
  }
}

/// The binary operators of one level, grouping to the left, over the next
/// level.
fn parse_binary(
  mut _p: Parser,
  _level: Int,
) -> Result[WrittenExpression, ParseError] {
  if _level > 5 {
    return parse_prefix(mut _p)
  }
  position := here(_p)
  mut left := parse_binary(mut _p, _level + 1)!
  loop {
    match binary_at(_p, _level) {
      Some(applied) => {
        advance(mut _p)
        right := parse_binary(mut _p, _level + 1)!
        left = operator(position, applied, [left, right])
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
  if accept_punctuation(mut _p, "-") {
    operand := parse_prefix(mut _p)!
    negated(position, operand)
  } else if accept_punctuation(mut _p, "!") {
    operand := parse_prefix(mut _p)!
    expression(position, WrittenNot { value: operand })
  } else if at_keyword(_p, "mut") || at_keyword(_p, "move") {
    mark := mark_at(_p)
    advance(mut _p)
    if at_punctuation(_p, "-")
      || at_punctuation(_p, "!")
      || at_keyword(_p, "mut")
      || at_keyword(_p, "move") {
      operand := parse_prefix(mut _p)!
      expression(position, WrittenMarked { mark, value: operand })
    } else {
      parse_power(mut _p, mark)
    }
  } else {
    parse_power(mut _p, Unmarked)
  }
}

/// The mark a keyword before an expression or an argument writes.
fn mark_at(_p: Parser) -> ArgumentMark {
  if at_keyword(_p, "mut") {
    MarkedMutable
  } else if at_keyword(_p, "move") {
    MarkedMove
  } else if at_keyword(_p, "cap") {
    MarkedCapability
  } else {
    Unmarked
  }
}

/// `a ** b`, which groups to the right and takes a prefix operator on its
/// right.
fn parse_power(
  mut _p: Parser,
  _mark: ArgumentMark,
) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  base := parse_postfix(mut _p, _mark)!
  if accept_punctuation(mut _p, "**") {
    exponent := parse_prefix(mut _p)!
    operator(position, OperatorPower, [base, exponent])
  } else {
    base
  }
}

/// A postfix chain: a primary with its calls, indices, members and handlers.
/// A `mark` written before it marks its last call: the chain up to its
/// first handler, or all of it.
pub fn parse_postfix(
  mut _p: Parser,
  _mark: ArgumentMark,
) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  grouped := at_punctuation(_p, "(")
  mut value := parse_primary(mut _p, true)!
  mut pending := _mark
  mut links := 0
  loop {
    if at_punctuation(_p, "(") && touching(_p) {
      arguments := parse_arguments(mut _p)!
      value = expression(
        position,
        WrittenApply { function: value, arguments },
      )
    } else if at_punctuation(_p, "[") && touching(_p) {
      value = parse_bracket(mut _p, position, value)!
    } else if at_punctuation(_p, ".") {
      value = parse_member(mut _p, position, value)!
    } else if at_punctuation(_p, "!") && touching(_p) {
      advance(mut _p)
      value = propagate_error(position, marked(position, pending, value))
      pending = Unmarked
    } else if at_punctuation(_p, "?") && touching(_p) {
      advance(mut _p)
      value = propagate_none(position, marked(position, pending, value))
      pending = Unmarked
    } else if at_keyword(_p, "except") || at_keyword(_p, "or") {
      value = parse_handler(
        mut _p,
        position,
        marked(position, pending, value),
      )!
      pending = Unmarked
    } else if at_punctuation(_p, "{")
      && !_p.head
      && names_a_type(value)
      && !(grouped && links == 0) {
      fields := parse_field_values(mut _p)!
      value = expression(position, WrittenRecord { named: value, fields })
    } else {
      break
    }
    links += 1
  }
  marked(position, pending, value)
}

/// A primary expression. A handler's tight operand takes no lambda.
fn parse_primary(
  mut _p: Parser,
  _with_lambda: Bool,
) -> Result[WrittenExpression, ParseError] {
  token := peek(_p)
  position := token.position
  match literal_of(token) {
    Some(value) => {
      advance(mut _p)
      return value
    },
    None => (),
  }
  match token.kind {
    FormatStringToken(parts) => {
      advance(mut _p)
      mut pieces: List[FormatPiece] = []
      for part in parts {
        match part {
          FormatText(text) => mut pieces.push(TextPiece(text)),
          Interpolation(tokens) => mut pieces.push(
            ValuePiece(parse_interpolation(mut _p, tokens)!),
          ),
        }
      }
      format_text(position, pieces)
    },
    HoleToken(given) => {
      advance(mut _p)
      expression(position, WrittenHole { name: given })
    },
    WildcardToken => match _p.piped {
      Some(value) => if _p.piped_used {
        ParseError {
          position,
          message: "a pipe step holds at most one `_`",
        }
      } else {
        advance(mut _p)
        mut _p.piped_used = true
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
    Identifier(given) => if _with_lambda && punctuation_ahead(_p, 1, "->") {
      parse_lambda(mut _p)
    } else if (given == "Dict" || given == "Set")
      && punctuation_ahead(_p, 1, "{")
      && !_p.head {
      parse_collection(mut _p)
    } else {
      advance(mut _p)
      if _p.renamed == Some(given) {
        expression(position, WrittenIt)
      } else {
        mention(mut _p, given)
        name(position, given)
      }
    },
    Keyword(word) => parse_keyword_form(mut _p, word),
    Punctuation(text) => if text == "(" {
      if _with_lambda
        && punctuation_at(_p, matching_close(_p, _p.at) + 1, "->") {
        parse_lambda(mut _p)
      } else {
        parse_parenthesized(mut _p)
      }
    } else if text == "[" {
      parse_list(mut _p)
    } else if text == "{" && !_p.head {
      parse_braces(mut _p)
    } else {
      unexpected(_p, "an expression")
    },
    _ => unexpected(_p, "an expression"),
  }
}

/// The expression of an f-string's interpolation, from its own tokens.
fn parse_interpolation(
  mut _p: Parser,
  _tokens: List[Token],
) -> Result[WrittenExpression, ParseError] {
  mut inner := start(_tokens)
  mut inner.tracking = _p.tracking
  mut inner.renamed = _p.renamed
  value := parse_expression_here(mut inner)!
  skip_newlines(mut inner)
  if !at_end(inner) {
    return unexpected(inner, "the end of the interpolation")
  }
  mut _p.mentions += inner.mentions
  value
}

/// `x -> e`, `(a, b) -> e`. A lambda's body holds no `_` of a pipe.
fn parse_lambda(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  mut parameters: List[WrittenParameter] = []
  if accept_punctuation(mut _p, "(") {
    was := enter(mut _p)
    while !at_punctuation(_p, ")") {
      mut parameters.push(parse_lambda_parameter(mut _p)!)
      if !accept_punctuation(mut _p, ",") {
        break
      }
    }
    pass_punctuation(mut _p, ")")!
    mut _p.head = was
  } else {
    mut parameters.push(parse_lambda_parameter(mut _p)!)
  }
  pass_punctuation(mut _p, "->")!
  outer := _p.piped
  mut _p.piped = None
  body := parse_expression_here(mut _p)!
  mut _p.piped = outer
  expression(position, WrittenLambda { parameters, body })
}

/// A lambda's parameter: `x`, `mut x`, `x: T`.
fn parse_lambda_parameter(
  mut _p: Parser,
) -> Result[WrittenParameter, ParseError] {
  position := here(_p)
  mut mode := Plain
  if accept_keyword(mut _p, "mut") {
    mode = Mutable
  } else if accept_keyword(mut _p, "cap") {
    mode = Capability
  }
  given := expect_identifier(mut _p, "a parameter's name")!
  mut declared: Option[WrittenExpression] = None
  if accept_punctuation(mut _p, ":") {
    declared = Some(parse_type(mut _p)!)
  }
  WrittenParameter {
    position,
    name: given,
    doc: [],
    comments: [],
    _type: declared,
    mode,
    default: None,
  }
}

/// `Dict { k: v, … }`, `Dict { k: v for x in xs }`, `Set { a, b }`.
fn parse_collection(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  is_dict := at_identifier(_p, "Dict")
  advance(mut _p)
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  if !is_dict {
    elements := parse_expression_list(mut _p, "}")!
    mut _p.head = was
    return set_literal(position, elements)
  }
  mut entries: List[Entry] = []
  while !at_punctuation(_p, "}") {
    key := parse_expression_here(mut _p)!
    pass_punctuation(mut _p, ":")!
    value := parse_expression_here(mut _p)!
    if at_keyword(_p, "for") && len(entries) == 0 {
      (clauses, condition) := parse_for_clauses(mut _p)!
      pass_punctuation(mut _p, "}")!
      mut _p.head = was
      return dict_comprehension(
        position,
        Entry { key, value },
        clauses,
        condition,
      )
    }
    mut entries.push(Entry { key, value })
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, "}")!
  mut _p.head = was
  dict_literal(position, entries)
}

/// Expressions separated by `,`, through the closing bracket `close`.
fn parse_expression_list(
  mut _p: Parser,
  _close: String,
) -> Result[List[WrittenExpression], ParseError] {
  was := enter(mut _p)
  mut items: List[WrittenExpression] = []
  while !at_punctuation(_p, _close) {
    mut items.push(parse_expression_here(mut _p)!)
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, _close)!
  mut _p.head = was
  items
}

/// The `for` clauses of a comprehension and its `where`.
fn parse_for_clauses(
  mut _p: Parser,
) -> Result[(List[ForClause], Option[WrittenExpression]), ParseError] {
  mut clauses: List[ForClause] = []
  while accept_keyword(mut _p, "for") {
    taken := parse_pattern(mut _p)!
    pass_keyword(mut _p, "in")!
    iterable := parse_expression_here(mut _p)!
    mut clauses.push(ForClause { pattern: taken, iterable })
  }
  mut condition: Option[WrittenExpression] = None
  if accept_keyword(mut _p, "where") {
    condition = Some(parse_expression_here(mut _p)!)
  }
  (clauses, condition)
}

/// Notes a name read, while a contract's names are tracked.
fn mention(mut _p: Parser, _given: String) {
  if _p.tracking {
    mut _p.mentions.push(_given)
  }
}

/// A form that starts with a keyword.
fn parse_keyword_form(
  mut _p: Parser,
  _word: String,
) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  if _word == "self" {
    advance(mut _p)
    if _p.renamed == Some("self") {
      return expression(position, WrittenIt)
    }
    mention(mut _p, "self")
    name(position, "self")
  } else if _word == "Self" {
    advance(mut _p)
    expression(position, WrittenSelfType)
  } else if _word == "it" {
    advance(mut _p)
    mention(mut _p, "it")
    expression(position, WrittenIt)
  } else if _word == "true" || _word == "false" {
    value := literal_of(peek(_p)) or name(position, _word)
    advance(mut _p)
    value
  } else if _word == "if" {
    parse_if(mut _p)
  } else if _word == "match" {
    parse_match(mut _p)
  } else if _word == "return" {
    advance(mut _p)
    if starts_expression(_p) {
      value := parse_expression_here(mut _p)!
      expression(position, WrittenReturn { value })
    } else {
      expression(position, WrittenReturn { value: None })
    }
  } else if _word == "break" || _word == "continue" {
    parse_jump(mut _p)
  } else if _word == "comptime" {
    advance(mut _p)
    value := parse_postfix(mut _p, Unmarked)!
    expression(position, WrittenComptime { value })
  } else if _word == "old" {
    advance(mut _p)
    value := parse_postfix(mut _p, Unmarked)!
    expression(position, WrittenOld { value })
  } else if _word == "await" {
    advance(mut _p)
    tasks := parse_postfix(mut _p, Unmarked)!
    expression(position, WrittenAwait { tasks })
  } else if _word == "spawn"
    || _word == "supervised" && keyword_ahead(_p, 1, "spawn") {
    parse_spawn(mut _p)
  } else if _word == "scope" {
    advance(mut _p)
    body := parse_block(mut _p)!
    expression(position, WrittenScope { body })
  } else if _word == "arena" {
    advance(mut _p)
    body := parse_block(mut _p)!
    expression(position, WrittenArena { body })
  } else if _word == "frozen" {
    advance(mut _p)
    value := parse_head(mut _p)!
    pass_keyword(mut _p, "as")!
    given := expect_identifier(mut _p, "a name for the frozen value")!
    body := parse_block(mut _p)!
    expression(position, WrittenFrozen { value, name: given, body })
  } else if _word == "select" {
    parse_select(mut _p)
  } else if _word == "race" {
    parse_race(mut _p)
  } else if _word == "mock" {
    parse_mock(mut _p)
  } else {
    unexpected(_p, "an expression")
  }
}

/// `if c { a } else if d { b } else { e }`.
fn parse_if(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  condition := parse_head(mut _p)!
  then := parse_block(mut _p)!
  mut otherwise: Option[WrittenExpression] = None
  if accept_keyword(mut _p, "else") {
    if at_keyword(_p, "if") {
      otherwise = Some(parse_if(mut _p)!)
    } else {
      otherwise = Some(parse_block(mut _p)!)
    }
  }
  expression(position, WrittenIf { condition, then, otherwise })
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
  if accept_keyword(mut _p, "as") {
    given = Some(expect_identifier(mut _p, "a name for the matched value")!)
  }
  arms := parse_arms(mut _p)!
  expression(position, WrittenMatch { subject, name: given, arms })
}

/// The arms of a match, from its `{` through its `}`.
pub fn parse_arms(mut _p: Parser) -> Result[List[WrittenArm], ParseError] {
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  mut arms: List[WrittenArm] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(_p, "}") {
      break
    }
    above := comments_above(mut _p)
    position := here(_p)
    mut matched: Option[WrittenPattern] = None
    mut condition: Option[WrittenExpression] = None
    if !at_keyword(_p, "where") {
      matched = Some(parse_pattern(mut _p)!)
    }
    if accept_keyword(mut _p, "where") {
      condition = Some(parse_expression_here(mut _p)!)
    }
    pass_punctuation(mut _p, "=>")!
    body := parse_expression_here(mut _p)!
    comments := above + comments_within(mut _p)
    mut arms.push(
      WrittenArm {
        position,
        comments,
        pattern: matched,
        condition,
        body,
      },
    )
    if !accept_punctuation(mut _p, ",")
      && !at_punctuation(_p, "}")
      && !(peek(_p).kind is Newline) {
      return unexpected(_p, "`,` after the arm")
    }
  }
  pass_punctuation(mut _p, "}")!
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
    Keyword(word) => contains([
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
    ], word),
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
  if accept_keyword(mut _p, "continue") {
    expression(position, WrittenContinue)
  } else if accept_keyword(mut _p, "return") {
    expression(position, WrittenReturn { value: None })
  } else {
    pass_keyword(mut _p, "break")!
    mut loops := 1
    while accept_keyword(mut _p, "break") {
      loops += 1
    }
    expression(position, WrittenBreak { loops })
  }
}

/// `spawn e`, `supervised spawn e`, `spawn(stack: s, on: p) e`. A `(` starts the options when `stack:` or `on:` follows it; else it starts the task.
fn parse_spawn(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  supervised_ := accept_keyword(mut _p, "supervised")
  pass_keyword(mut _p, "spawn")!
  mut stack: Option[WrittenExpression] = None
  mut on: Option[WrittenExpression] = None
  options_follow := at_punctuation(_p, "(")
    && punctuation_ahead(_p, 2, ":")
    && match peek_at(_p, 1).kind {
      Identifier(word) => word == "stack" || word == "on",
      _ => false,
    }
  if options_follow && accept_punctuation(mut _p, "(") {
    was := enter(mut _p)
    while !at_punctuation(_p, ")") {
      at := here(_p)
      option := expect_identifier(mut _p, "`stack` or `on`")!
      pass_punctuation(mut _p, ":")!
      value := parse_expression_here(mut _p)!
      if option == "stack" && stack is None {
        stack = value
      } else if option == "on" && on is None {
        on = value
      } else {
        return ParseError {
          position: at,
          message: f"expected the spawn option `stack` or `on`, each once, found `{option}`",
        }
      }
      if !accept_punctuation(mut _p, ",") {
        break
      }
    }
    pass_punctuation(mut _p, ")")!
    mut _p.head = was
  }
  task := parse_expression_here(mut _p)!
  expression(position, WrittenSpawn { _supervised: supervised_, stack, on, task })
}

/// `select { operation as pattern => body, }`.
fn parse_select(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  mut arms: List[WrittenSelectArm] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(_p, "}") {
      break
    }
    at := here(_p)
    operation := parse_expression_here(mut _p)!
    mut bound: Option[WrittenPattern] = None
    if accept_keyword(mut _p, "as") {
      bound = Some(parse_pattern(mut _p)!)
    }
    pass_punctuation(mut _p, "=>")!
    body := parse_expression_here(mut _p)!
    mut arms.push(
      WrittenSelectArm {
        position: at,
        operation,
        binding: bound,
        body,
      },
    )
    if !accept_punctuation(mut _p, ",")
      && !at_punctuation(_p, "}")
      && !(peek(_p).kind is Newline) {
      return unexpected(_p, "`,` after the arm")
    }
  }
  pass_punctuation(mut _p, "}")!
  mut _p.head = was
  expression(position, WrittenSelect { arms })
}

/// `race { supervised task as pattern => body, }`.
fn parse_race(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  mut arms: List[WrittenRaceArm] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(_p, "}") {
      break
    }
    at := here(_p)
    supervised_ := accept_keyword(mut _p, "supervised")
    task := parse_expression_here(mut _p)!
    mut bound: Option[WrittenPattern] = None
    if accept_keyword(mut _p, "as") {
      bound = Some(parse_pattern(mut _p)!)
    }
    pass_punctuation(mut _p, "=>")!
    body := parse_expression_here(mut _p)!
    mut arms.push(
      WrittenRaceArm {
        position: at,
        _supervised: supervised_,
        task,
        binding: bound,
        body,
      },
    )
    if !accept_punctuation(mut _p, ",")
      && !at_punctuation(_p, "}")
      && !(peek(_p).kind is Newline) {
      return unexpected(_p, "`,` after the arm")
    }
  }
  pass_punctuation(mut _p, "}")!
  mut _p.head = was
  expression(position, WrittenRace { arms })
}

/// `mock T`, `mock T with Ghost`, `mock T with Generated`.
fn parse_mock(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  mocked := parse_type(mut _p)!
  mut behaviour := DoesNothing
  if accept_keyword(mut _p, "with") {
    if at_identifier(_p, "Ghost") {
      behaviour = Ghost
    } else if at_identifier(_p, "Generated") {
      behaviour = Generated
    } else {
      return unexpected(_p, "`Ghost` or `Generated`")
    }
    advance(mut _p)
  }
  expression(position, WrittenMock { mocked, behaviour })
}

/// `( )`, `(e)`, `(e: T)`, a tuple.
fn parse_parenthesized(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  was := enter(mut _p)
  if accept_punctuation(mut _p, ")") {
    mut _p.head = was
    return expression(position, WrittenTuple { elements: [] })
  }
  first := parse_expression_here(mut _p)!
  if accept_punctuation(mut _p, ":") {
    annotation := parse_type(mut _p)!
    pass_punctuation(mut _p, ")")!
    mut _p.head = was
    if first.annotation is Some(_) {
      return ParseError {
        position,
        message: "this expression already has a type written for it",
      }
    }
    return WrittenExpression { ...first, annotation }
  }
  if at_punctuation(_p, ")") {
    advance(mut _p)
    mut _p.head = was
    return first
  }
  mut elements := [first]
  while accept_punctuation(mut _p, ",") {
    if at_punctuation(_p, ")") {
      break
    }
    mut elements.push(parse_expression_here(mut _p)!)
  }
  pass_punctuation(mut _p, ")")!
  mut _p.head = was
  expression(position, WrittenTuple { elements })
}

/// `[a, b]`, or the comprehension `[e for x in xs where c]`.
fn parse_list(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  was := enter(mut _p)
  mut elements: List[WrittenExpression] = []
  if !at_punctuation(_p, "]") {
    first := parse_expression_here(mut _p)!
    if at_keyword(_p, "for") {
      (clauses, condition) := parse_for_clauses(mut _p)!
      pass_punctuation(mut _p, "]")!
      mut _p.head = was
      return list_comprehension(position, first, clauses, condition)
    }
    mut elements.push(first)
    while accept_punctuation(mut _p, ",") {
      if at_punctuation(_p, "]") {
        break
      }
      mut elements.push(parse_expression_here(mut _p)!)
    }
  }
  pass_punctuation(mut _p, "]")!
  mut _p.head = was
  expression(position, WrittenList { elements })
}

/// A block, or the structural record `{ x: 1, y: 2 }`: a record when its
/// first item is `name: value` up to a `,` or the `}`, or a spread.
fn parse_braces(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  item := first_item(_p, _p.at)
  named_first := identifier_ahead(_p, 1)
    && punctuation_ahead(_p, 2, ":")
    && !item.assigns
    && !item.newline
  if named_first || punctuation_ahead(_p, 1, "...") {
    fields := parse_field_values(mut _p)!
    expression(position, WrittenRecord { named: None, fields })
  } else {
    parse_block(mut _p)
  }
}

/// The fields of a record literal, from its `{` through its `}`.
fn parse_field_values(
  mut _p: Parser,
) -> Result[List[WrittenFieldValue], ParseError] {
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  mut fields: List[WrittenFieldValue] = []
  while !at_punctuation(_p, "}") {
    position := here(_p)
    if accept_punctuation(mut _p, "...") {
      value := parse_expression_here(mut _p)!
      mut fields.push(WrittenFieldSpread { position, value })
    } else {
      given := expect_identifier(mut _p, "a field's name")!
      if accept_punctuation(mut _p, ":") {
        value := parse_expression_here(mut _p)!
        mut fields.push(
          WrittenFieldGiven { position, name: given, value },
        )
      } else {
        mention(mut _p, given)
        mut fields.push(
          WrittenFieldGiven { position, name: given, value: None },
        )
      }
    }
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, "}")!
  mut _p.head = was
  fields
}

/// The arguments of a call, from its `(` through its `)`.
fn parse_arguments(mut _p: Parser) -> Result[List[WrittenArgument], ParseError] {
  pass_punctuation(mut _p, "(")!
  was := enter(mut _p)
  mut arguments: List[WrittenArgument] = []
  while !at_punctuation(_p, ")") {
    position := here(_p)
    if accept_punctuation(mut _p, "...") {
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
      if identifier_ahead(_p, 0) && punctuation_ahead(_p, 1, ":") {
        given = Some(expect_identifier(mut _p, "an argument's name")!)
        advance(mut _p)
      }
      mark := mark_at(_p)
      if mark != Unmarked {
        advance(mut _p)
      }
      value := parse_expression_here(mut _p)!
      mut arguments.push(
        WrittenArgument {
          position,
          name: given,
          mark,
          spread: false,
          value,
        },
      )
    }
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, ")")!
  mut _p.head = was
  arguments
}

/// `base[items]`. After a type's name the items may be types, and they are
/// read as types first when a record's `{` follows the `]`.
fn parse_bracket(
  mut _p: Parser,
  _position: Int,
  _base: WrittenExpression,
) -> Result[WrittenExpression, ParseError] {
  advance(mut _p)
  mut as_values := _p
  values := parse_expression_list(mut as_values, "]")
  if !names_a_type(_base) {
    _p = as_values
    return expression(_position, WrittenBracket { base: _base, items: values! })
  }
  record_follows := values is Ok(_) && at_punctuation(as_values, "{") && !_p.head
  if values is Ok(_) && !record_follows {
    _p = as_values
    return expression(_position, WrittenBracket { base: _base, items: values! })
  }
  mut as_types := _p
  types := parse_type_arguments(mut as_types)
  match types {
    Ok(items) => {
      _p = as_types
      expression(_position, WrittenBracket { base: _base, items })
    },
    Err(_) => {
      _p = as_values
      expression(_position, WrittenBracket { base: _base, items: values! })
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
  mut _p: Parser,
  _position: Int,
  _base: WrittenExpression,
) -> Result[WrittenExpression, ParseError] {
  advance(mut _p)
  match element_index(_p) {
    Some(index) => {
      advance(mut _p)
      expression(
        _position,
        WrittenTupleElement { tuple: _base, index },
      )
    },
    None => {
      member := expect_identifier(mut _p, "a name or a tuple index after `.`")!
      expression(_position, WrittenMember { base: _base, name: member })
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
  _position: Int,
  _mark: ArgumentMark,
  _value: WrittenExpression,
) -> WrittenExpression {
  if _mark == Unmarked {
    _value
  } else {
    expression(_position, WrittenMarked { mark: _mark, value: _value })
  }
}

/// What stands after `except` or `or`: a block, arms, a binder with a
/// block, a bare jump, or one tight operand.
fn parse_handler(
  mut _p: Parser,
  _position: Int,
  _subject: WrittenExpression,
) -> Result[WrittenExpression, ParseError] {
  catches := at_keyword(_p, "except")
  advance(mut _p)
  if at_punctuation(_p, "{") && !_p.head {
    if first_item(_p, _p.at).arrow {
      if !catches {
        return unexpected(
          _p,
          "a block or a value after `or`, which has no error to match",
        )
      }
      arms := parse_arms(mut _p)!
      handle_error_arms(_position, _subject, arms)
    } else {
      fallback := parse_block(mut _p)!
      if catches {
        handle_error(_position, _subject, None, fallback)
      } else {
        handle_none(_position, _subject, fallback)
      }
    }
  } else if catches && binder_ahead(_p) {
    binder := expect_identifier(mut _p, "a name")!
    fallback := parse_block(mut _p)!
    handle_error(_position, _subject, binder, fallback)
  } else {
    mut fallback := _subject
    if at_keyword(_p, "break")
      || at_keyword(_p, "continue")
      || at_keyword(_p, "return") {
      fallback = parse_jump(mut _p)!
    } else {
      fallback = parse_tight(mut _p)!
    }
    if starts_expression(_p) && fallback.form is (WrittenReturn { .. }) {
      return unexpected(
        _p,
        "the end of the handler: a jump with a value goes in a block, `{ return … }`",
      )
    }
    if operator_follows(_p) {
      return unexpected(
        _p,
        "the end of the handler: a fallback with an operator goes in a block, `{ … }`",
      )
    }
    if catches {
      handle_error(
        _position,
        _subject,
        None,
        fallback_block(fallback),
      )
    } else {
      handle_none(_position, _subject, fallback_block(fallback))
    }
  }
}

/// Whether a handler's binder stands here: a lowercase name before a block's
/// `{`.
fn binder_ahead(_p: Parser) -> Bool {
  match peek(_p).kind {
    Identifier(given) => is_lowercase(given) && punctuation_ahead(_p, 1, "{") && !_p.head,
    _ => false,
  }
}

/// A handler's operand without braces: a primary with calls, indices and
/// members, a record of a named type, or a negative number.
fn parse_tight(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  if at_punctuation(_p, "-") && is_number(peek_at(_p, 1)) {
    advance(mut _p)
    number := parse_primary(mut _p, false)!
    return negated(position, number)
  }
  grouped := at_punctuation(_p, "(")
  mut value := parse_primary(mut _p, false)!
  mut links := 0
  loop {
    if at_punctuation(_p, "(") && touching(_p) {
      arguments := parse_arguments(mut _p)!
      value = expression(
        position,
        WrittenApply { function: value, arguments },
      )
    } else if at_punctuation(_p, "[") && touching(_p) {
      value = parse_bracket(mut _p, position, value)!
    } else if at_punctuation(_p, ".") {
      value = parse_member(mut _p, position, value)!
    } else if at_punctuation(_p, "{")
      && !_p.head
      && names_a_type(value)
      && !(grouped && links == 0) {
      fields := parse_field_values(mut _p)!
      value = expression(position, WrittenRecord { named: value, fields })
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
    Punctuation(text) => contains(
      ["**", "*", "/", "%", "+", "-", "<<", ">>", "&", "^", "|"],
      text,
    ),
    _ => false,
  }
}

/// The operator the current token writes at a level of the binary
/// operators: 0 `|`, 1 `^`, 2 `&`, 3 the shifts, 4 `+` `-`, 5 `*` `/` `%`.
fn binary_at(_p: Parser, _level: Int) -> Option[Operator] {
  match peek(_p).kind {
    Punctuation(text) => if _level == 0 && text == "|" {
      OperatorBitOr
    } else if _level == 1 && text == "^" {
      OperatorBitXor
    } else if _level == 2 && text == "&" {
      OperatorBitAnd
    } else if _level == 3 && text == "<<" {
      OperatorShiftLeft
    } else if _level == 3 && text == ">>" {
      OperatorShiftRight
    } else if _level == 4 && text == "+" {
      OperatorAdd
    } else if _level == 4 && text == "-" {
      OperatorSubtract
    } else if _level == 5 && text == "*" {
      OperatorMultiply
    } else if _level == 5 && text == "/" {
      OperatorDivide
    } else if _level == 5 && text == "%" {
      OperatorRemainder
    } else {
      None
    },
    _ => None,
  }
}

/// Whether the tokens from index `first` to before the current one are one
/// parenthesized form.
fn parenthesized(_p: Parser, _first: Int) -> Bool {
  punctuation_at(_p, _first, "(")
    && matching_close(_p, _first) == _p.at - 1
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
  if !at_punctuation(_p, "[") {
    return parameters
  }
  advance(mut _p)
  was := enter(mut _p)
  while !at_punctuation(_p, "]") {
    position := here(_p)
    given := expect_identifier(mut _p, "a type parameter's name")!
    mut bounds: List[WrittenExpression] = []
    if accept_punctuation(mut _p, ":") {
      mut bounds.push(parse_bound(mut _p)!)
      while accept_punctuation(mut _p, "+") {
        mut bounds.push(parse_bound(mut _p)!)
      }
    }
    mut default: Option[WrittenExpression] = None
    if accept_punctuation(mut _p, "=") {
      default = Some(parse_type(mut _p)!)
    }
    mut parameters.push(
      WrittenTypeParameter {
        position,
        name: given,
        bounds,
        default,
      },
    )
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, "]")!
  mut _p.head = was
  parameters
}

/// A type parameter's bound: a trait with its type arguments, or an open
/// record, `{ total: Cents, .. }` (SPEC.md 6.7).
fn parse_bound(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  if at_punctuation(_p, "{") {
    parse_type(mut _p)
  } else {
    parse_named_type(mut _p)
  }
}

/// A type: sums, with `A ! E` splitting the whole at most once.
pub fn parse_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  value := parse_sum_type(mut _p)!
  if at_punctuation(_p, "!") {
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
  leading := accept_punctuation(mut _p, "|")
  first := parse_list_type(mut _p)!
  if !leading && !at_punctuation(_p, "|") {
    return first
  }
  mut members := [first]
  while accept_punctuation(mut _p, "|") {
    mut members.push(parse_list_type(mut _p)!)
  }
  expression(position, WrittenSumType { members, shared: [] })
}

/// `[]T`, the prefix binding looser than `?`.
fn parse_list_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  if at_punctuation(_p, "[") && punctuation_ahead(_p, 1, "]") {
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
  while at_punctuation(_p, "?") && touching(_p) {
    advance(mut _p)
    value = option_type(position, value)
  }
  if accept_keyword(mut _p, "where") {
    predicate := parse_expression_here(mut _p)!
    value = refined(value, predicate)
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
      expression(position, WrittenSelfType)
    } else {
      unexpected(_p, "a type")
    },
    Punctuation(text) => if text == "(" {
      if punctuation_at(_p, matching_close(_p, _p.at) + 1, "->") {
        parse_function_type(mut _p)
      } else {
        parse_tuple_type(mut _p)
      }
    } else if text == "{" && !_p.head {
      (fields, open) := parse_fields(mut _p)!
      expression(position, WrittenRecordType { fields, open })
    } else {
      unexpected(_p, "a type")
    },
    _ => unexpected(_p, "a type"),
  }
}

/// `Name`, `module.Name`, each with type arguments in brackets that touch it.
pub fn parse_named_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  first := expect_identifier(mut _p, "a type's name")!
  mut value := name(position, first)
  while at_punctuation(_p, ".") && identifier_ahead(_p, 1) {
    advance(mut _p)
    member := expect_identifier(mut _p, "a name")!
    value = expression(
      position,
      WrittenMember { base: value, name: member },
    )
  }
  if at_punctuation(_p, "[") && touching(_p) {
    advance(mut _p)
    items := parse_type_arguments(mut _p)!
    value = expression(position, WrittenBracket { base: value, items })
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
  while !at_punctuation(_p, "]") {
    mut attempt := _p
    read := parse_type(mut attempt)
    match read {
      Ok(item) => if at_punctuation(attempt, ",") || at_punctuation(attempt, "]") {
        _p = attempt
        mut items.push(item)
      } else {
        mut items.push(parse_expression_here(mut _p)!)
      },
      Err(_) => mut items.push(parse_expression_here(mut _p)!),
    }
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, "]")!
  mut _p.head = was
  items
}

/// `(mut a: A, B) -> C`: an unnamed parameter is named by its place, `_0`,
/// `_1`.
fn parse_function_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := expect_punctuation(mut _p, "(")!
  was := enter(mut _p)
  mut parameters: List[WrittenParameter] = []
  while !at_punctuation(_p, ")") {
    at := here(_p)
    mode := parse_mode(mut _p, false)
    mut given := f"_{len(parameters)}"
    if identifier_ahead(_p, 0) && punctuation_ahead(_p, 1, ":") {
      given = expect_identifier(mut _p, "a parameter's name")!
      advance(mut _p)
    }
    declared := parse_type(mut _p)!
    mut parameters.push(
      WrittenParameter {
        position: at,
        name: given,
        doc: [],
        comments: [],
        _type: declared,
        mode,
        default: None,
      },
    )
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, ")")!
  mut _p.head = was
  pass_punctuation(mut _p, "->")!
  result := parse_type(mut _p)!
  expression(position, WrittenFunctionType { parameters, result })
}

/// The mode a keyword before a parameter gives it.
fn parse_mode(mut _p: Parser, _with_comptime: Bool) -> ParameterMode {
  if accept_keyword(mut _p, "mut") {
    Mutable
  } else if accept_keyword(mut _p, "cap") {
    Capability
  } else if _with_comptime && accept_keyword(mut _p, "comptime") {
    AtComptime
  } else {
    Plain
  }
}

/// `()`, a grouped type `(T)`, or a tuple type `(A, B)`.
fn parse_tuple_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := expect_punctuation(mut _p, "(")!
  was := enter(mut _p)
  mut elements: List[WrittenExpression] = []
  mut commas := 0
  while !at_punctuation(_p, ")") {
    mut elements.push(parse_type(mut _p)!)
    if accept_punctuation(mut _p, ",") {
      commas += 1
    } else {
      break
    }
  }
  pass_punctuation(mut _p, ")")!
  mut _p.head = was
  if len(elements) == 1 && commas == 0 {
    return Ok(get(elements, 0) or unit_type(position))
  }
  expression(position, WrittenTupleType { elements })
}

/// The fields of a record type, from its `{` through its `}`, and whether it
/// ends with `..`.
pub fn parse_fields(
  mut _p: Parser,
) -> Result[(List[WrittenField], Bool), ParseError] {
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  mut fields: List[WrittenField] = []
  mut open := false
  loop {
    skip_newlines(mut _p)
    if at_punctuation(_p, "}") {
      break
    }
    if accept_punctuation(mut _p, "..") {
      open = true
      skip_newlines(mut _p)
      break
    }
    above := comments_above(mut _p)
    doc := documentation(mut _p)
    position := here(_p)
    public := accept_keyword(mut _p, "pub")
    given := expect_identifier(mut _p, "a field's name")!
    pass_punctuation(mut _p, ":")!
    declared := parse_type(mut _p)!
    mut default: Option[WrittenExpression] = None
    if accept_punctuation(mut _p, "=") {
      default = Some(parse_expression_here(mut _p)!)
    }
    more := accept_punctuation(mut _p, ",")
    comments := above + comments_within(mut _p)
    mut fields.push(
      WrittenField {
        position,
        name: given,
        doc,
        comments,
        public,
        _type: declared,
        default,
      },
    )
    if !more {
      skip_newlines(mut _p)
      break
    }
  }
  pass_punctuation(mut _p, "}")!
  mut _p.head = was
  (fields, open)
}

/// The parameters of a function, from its `(` through its `)`: `self`, and
/// groups of names sharing a type.
pub fn parse_parameters(
  mut _p: Parser,
) -> Result[List[WrittenParameter], ParseError] {
  pass_punctuation(mut _p, "(")!
  was := enter(mut _p)
  mut parameters: List[WrittenParameter] = []
  while !at_punctuation(_p, ")") {
    above := comments_above(mut _p)
    doc := documentation(mut _p)
    position := here(_p)
    mut group: List[WrittenParameter] = []
    if at_keyword(_p, "self")
      || at_keyword(_p, "mut") && keyword_ahead(_p, 1, "self") {
      mode := parse_mode(mut _p, false)
      advance(mut _p)
      group = grouped_parameters(
        [GroupedName { position, name: "self" }],
        doc,
        [],
        None,
        mode,
        None,
      )
    } else {
      mode := parse_mode(mut _p, true)
      mut names: List[GroupedName] = []
      loop {
        at := here(_p)
        given := expect_identifier(mut _p, "a parameter's name")!
        mut names.push(GroupedName { position: at, name: given })
        if !accept_punctuation(mut _p, ",") {
          break
        }
      }
      pass_punctuation(mut _p, ":")!
      declared := parse_type(mut _p)!
      mut default: Option[WrittenExpression] = None
      if accept_punctuation(mut _p, "=") {
        default = Some(parse_expression_here(mut _p)!)
      }
      group = grouped_parameters(names, doc, [], declared, mode, default)
    }
    more := accept_punctuation(mut _p, ",")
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
  pass_punctuation(mut _p, ")")!
  mut _p.head = was
  parameters
}

/// The value of a type definition: members after `|` with shared fields
/// after `with`, a type when its tokens form one whole type, or an
/// expression.
pub fn parse_type_value(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  skip_newlines(mut _p)
  first_doc := documentation(mut _p)
  if at_punctuation(_p, "|") {
    mut members: List[WrittenExpression] = []
    mut doc := first_doc
    while accept_punctuation(mut _p, "|") {
      after := documentation(mut _p)
      mut members.push(parse_type_member(mut _p, doc + after)!)
      mut ahead := _p
      skip_newlines(mut ahead)
      doc = documentation(mut ahead)
      if at_punctuation(ahead, "|") {
        _p = ahead
      } else {
        doc = []
      }
    }
    mut shared: List[WrittenField] = []
    if accept_keyword(mut _p, "with") {
      (fields, _) := parse_fields(mut _p)!
      shared = fields
    }
    return expression(position, WrittenSumType { members, shared })
  }
  if len(first_doc) > 0 {
    return unexpected(_p, "`|` and a member, after a doc comment")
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
  mut _p: Parser,
  _doc: List[String],
) -> Result[WrittenExpression, ParseError] {
  above := comments_above(mut _p)
  position := here(_p)
  declares := identifier_ahead(_p, 0)
    && !punctuation_ahead(_p, 1, ".")
    && !(punctuation_ahead(_p, 1, "[") && !peek_at(_p, 1).space_before)
  if !declares {
    if len(_doc) > 0 {
      return unexpected(
        _p,
        "the name of a member the sum declares, after its doc comment",
      )
    }
    member := parse_list_type(mut _p)!
    leave_comments(mut _p, above)
    return member
  }
  given := expect_identifier(mut _p, "a member's name")!
  mut payload: Option[WrittenExpression] = None
  if at_punctuation(_p, "(") {
    payload = Some(parse_tuple_type(mut _p)!)
  } else if at_punctuation(_p, "{") {
    at := here(_p)
    (fields, open) := parse_fields(mut _p)!
    payload = expression(at, WrittenRecordType { fields, open })
  }
  comments := above + comments_within(mut _p)
  expression(
    position,
    WrittenDeclared { name: given, doc: _doc, comments, payload },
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

/// A block at the current `{`: statements one to a line; its value is its
/// last statement when that is an expression.
pub fn parse_block(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  mut statements: List[WrittenStatement] = []
  mut last: Option[WrittenStatement] = None
  loop {
    skip_newlines(mut _p)
    if at_punctuation(_p, "}") {
      break
    }
    match last {
      Some(earlier) => mut statements.push(earlier),
      None => (),
    }
    last = Some(parse_statement(mut _p)!)
    if !at_punctuation(_p, "}") && !at_newline(_p) {
      return unexpected(_p, "the end of the statement")
    }
  }
  advance(mut _p)
  mut _p.head = was
  mut result: Option[WrittenExpression] = None
  match last {
    Some(final) => match final.form {
      WrittenEvaluate { value } => {
        result = value
        leave_comments(mut _p, final.comments)
      },
      _ => mut statements.push(final),
    },
    None => (),
  }
  expression(position, WrittenBlock { statements, result })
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
  if accept_keyword(mut _p, "while") {
    condition := parse_head(mut _p)!
    (invariants, decreasing) := parse_loop_clauses(mut _p)!
    body := parse_block(mut _p)!
    return WrittenWhile { condition, invariants, _decreases: decreasing, body }
  }
  if at_keyword(_p, "for")
    || at_keyword(_p, "comptime") && keyword_ahead(_p, 1, "for") {
    unrolled := accept_keyword(mut _p, "comptime")
    advance(mut _p)
    was := _p.head
    mut _p.head = true
    taken := parse_pattern(mut _p)!
    mut _p.head = was
    pass_keyword(mut _p, "in")!
    iterable := parse_head(mut _p)!
    (invariants, decreasing) := parse_loop_clauses(mut _p)!
    body := parse_block(mut _p)!
    return WrittenFor {
      pattern: taken,
      iterable,
      invariants,
      _decreases: decreasing,
      unrolled,
      body,
    }
  }
  if accept_keyword(mut _p, "loop") {
    body := parse_block(mut _p)!
    return endless_loop(position, body)
  }
  if accept_keyword(mut _p, "assert") {
    condition := parse_expression_here(mut _p)!
    mut proof: Option[WrittenExpression] = None
    if accept_keyword(mut _p, "by") {
      proof = Some(parse_proof(mut _p, false)!)
    }
    return WrittenAssert { condition, proof }
  }
  if accept_keyword(mut _p, "dbg") {
    value := parse_expression_here(mut _p)!
    return WrittenDebug { value }
  }
  mutable := at_keyword(_p, "mut")
  offset := if mutable {
    1
  } else {
    0
  }
  match peek_at(_p, offset).kind {
    Keyword(word) => if word != "self"
      && (punctuation_ahead(_p, offset + 1, ":")
        || punctuation_ahead(_p, offset + 1, ":=")) {
      return ParseError {
        position: peek_at(_p, offset).position,
        message: f"`{word}` is a keyword: a variable takes another name",
      }
    },
    _ => (),
  }
  if identifier_ahead(_p, offset)
    && punctuation_ahead(_p, offset + 1, ":") {
    if mutable {
      advance(mut _p)
    }
    given := expect_identifier(mut _p, "a name")!
    advance(mut _p)
    declared := parse_type(mut _p)!
    pass_punctuation(mut _p, "=")!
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
    pass_punctuation(mut _p, ":=")!
    value := parse_expression_here(mut _p)!
    return WrittenBind { pattern: taken, value }
  }
  if sign != "" {
    if mutable {
      advance(mut _p)
    }
    place := parse_postfix(mut _p, Unmarked)!
    if !is_place(place) {
      return ParseError {
        position,
        message: "expected a place to assign to: a name with its fields and indices",
      }
    }
    pass_punctuation(mut _p, sign)!
    value := parse_expression_here(mut _p)!
    return match compound_operator(sign) {
      Some(applied) => compound_assignment(mutable, place, applied, value),
      None => WrittenAssign { marked: mutable, place, value },
    }
  }
  value := parse_expression_here(mut _p)!
  WrittenEvaluate { value }
}

/// The clauses of a loop: its invariants and what decreases.
fn parse_loop_clauses(
  mut _p: Parser,
) -> Result[(List[WrittenExpression], List[WrittenExpression]), ParseError] {
  mut invariants: List[WrittenExpression] = []
  mut decreasing: List[WrittenExpression] = []
  loop {
    if accept_keyword(mut _p, "invariant") {
      mut invariants.push(parse_head(mut _p)!)
    } else if accept_keyword(mut _p, "decreases") {
      mut decreasing.push(parse_head(mut _p)!)
      while accept_punctuation(mut _p, ",") {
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
  mut _p: Parser,
  _in_calc: Bool,
) -> Result[WrittenExpression, ParseError] {
  if at_punctuation(_p, "{") {
    parse_proof_block(mut _p)
  } else {
    line := parse_proof_line(mut _p, _in_calc)!
    step_proof(line)
  }
}

/// A block of proof lines.
fn parse_proof_block(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  mut statements: List[WrittenStatement] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(_p, "}") {
      break
    }
    mut statements.push(parse_proof_line(mut _p, false)!)
    if !at_punctuation(_p, "}") && !at_newline(_p) {
      return unexpected(_p, "the end of the proof step")
    }
  }
  advance(mut _p)
  mut _p.head = was
  expression(position, WrittenBlock { statements, result: None })
}

/// A line of a proof, with its comments.
fn parse_proof_line(
  mut _p: Parser,
  _in_calc: Bool,
) -> Result[WrittenStatement, ParseError] {
  above := comments_above(mut _p)
  position := here(_p)
  form := parse_proof_form(mut _p, _in_calc)!
  comments := above + comments_within(mut _p)
  WrittenStatement { position, comments, form }
}

/// Whether the `,` the parser is at goes on a step's list of laws, and doesn't end a match arm whose body the step is: after it comes no `}` and no arm (no `=>` before the next `,`, newline or `}` outside brackets).
fn law_follows_comma(_p: Parser) -> Bool {
  mut offset := 1
  mut depth := 0
  mut answer := false
  mut going := true
  while going {
    ahead := peek_at(_p, offset)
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
  mut _p: Parser,
  _in_calc: Bool,
) -> Result[WrittenStatementForm, ParseError] {
  position := here(_p)
  if at_keyword(_p, "match") {
    value := parse_proof_match(mut _p)!
    return WrittenEvaluate { value }
  }
  if accept_keyword(mut _p, "if") {
    condition := parse_head(mut _p)!
    then := parse_proof(mut _p, false)!
    pass_keyword(mut _p, "else")!
    otherwise := parse_proof(mut _p, false)!
    return WrittenEvaluate {
      value: expression(position, WrittenIf { condition, then, otherwise }),
    }
  }
  if accept_keyword(mut _p, "assert") {
    condition := parse_expression_here(mut _p)!
    mut proof: Option[WrittenExpression] = None
    if accept_keyword(mut _p, "by") {
      proof = Some(parse_proof(mut _p, _in_calc)!)
    }
    return WrittenAssert { condition, proof }
  }
  if accept_keyword(mut _p, "simplify") {
    once_ := accept_keyword(mut _p, "once")
    mut laws: List[WrittenExpression] = []
    if accept_keyword(mut _p, "by") {
      mut laws.push(parse_step_expression(mut _p, _in_calc)!)
      while at_punctuation(_p, ",") && law_follows_comma(_p) {
        advance(mut _p)
        mut laws.push(parse_step_expression(mut _p, _in_calc)!)
      }
    }
    return WrittenSimplify { laws, _once: once_ }
  }
  if accept_keyword(mut _p, "unfold") {
    mut functions: List[WrittenExpression] = []
    loop {
      at := here(_p)
      mut function := name(at, expect_identifier(mut _p, "a function's name")!)
      while at_punctuation(_p, ".") && identifier_ahead(_p, 1) {
        advance(mut _p)
        function = expression(at, WrittenMember {
          base: function,
          name: expect_identifier(mut _p, "a name")!,
        })
      }
      mut functions.push(function)
      if !accept_punctuation(mut _p, ",") {
        break
      }
    }
    return WrittenUnfold { functions }
  }
  if accept_keyword(mut _p, "witness") {
    value := parse_step_expression(mut _p, _in_calc)!
    return WrittenWitness { value }
  }
  if accept_keyword(mut _p, "assume") {
    if starts_expression(_p) {
      condition := parse_step_expression(mut _p, _in_calc)!
      return WrittenAssume { condition: Some(condition) }
    }
    return WrittenAssume { condition: None }
  }
  if accept_keyword(mut _p, "lemma") {
    given := expect_identifier(mut _p, "a name for the lemma")!
    pass_punctuation(mut _p, ":")!
    condition := parse_expression_here(mut _p)!
    pass_keyword(mut _p, "by")!
    proof := parse_proof(mut _p, _in_calc)!
    return WrittenLemma { name: given, condition, proof }
  }
  if accept_keyword(mut _p, "calc") {
    return parse_calc(mut _p)
  }
  match peek(_p).kind {
    Keyword(word) => match procedure_named(word) {
      Some(procedure) => {
        advance(mut _p)
        return WrittenDecide { procedure }
      },
      None => (),
    },
    _ => (),
  }
  used := parse_step_expression(mut _p, _in_calc)!
  WrittenFact { _law: used }
}

/// `match e { pattern => proof, }` in a proof.
fn parse_proof_match(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  advance(mut _p)
  subject := parse_head(mut _p)!
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  mut arms: List[WrittenArm] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(_p, "}") {
      break
    }
    above := comments_above(mut _p)
    at := here(_p)
    matched := parse_pattern(mut _p)!
    pass_punctuation(mut _p, "=>")!
    body := parse_proof(mut _p, false)!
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
    if !accept_punctuation(mut _p, ",")
      && !at_punctuation(_p, "}")
      && !at_newline(_p) {
      return unexpected(_p, "`,` after the arm")
    }
  }
  advance(mut _p)
  mut _p.head = was
  expression(position, WrittenMatch { subject, name: None, arms })
}

/// The expression of a proof step.
fn parse_step_expression(
  mut _p: Parser,
  _in_calc: Bool,
) -> Result[WrittenExpression, ParseError] {
  if _in_calc {
    parse_piped(mut _p)
  } else {
    parse_expression_here(mut _p)
  }
}

/// `calc { a == b by … < c }`.
fn parse_calc(mut _p: Parser) -> Result[WrittenStatementForm, ParseError] {
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  skip_newlines(mut _p)
  first := parse_piped(mut _p)!
  mut steps: List[WrittenCalcStep] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(_p, "}") {
      break
    }
    match relation_at(_p) {
      Some(relation) => {
        advance(mut _p)
        value := parse_piped(mut _p)!
        mut proof: Option[WrittenExpression] = None
        if accept_keyword(mut _p, "by") {
          proof = Some(parse_proof(mut _p, true)!)
        }
        mut steps.push(WrittenCalcStep { relation, value, proof })
      },
      None => return unexpected(
        _p,
        "`==`, `<`, `<=`, `>` or `>=` and the next value of the chain",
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
