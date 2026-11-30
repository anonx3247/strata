//! Statements, blocks and proofs: SPEC.md sections 2.8 and 8.4.

use parse_cursor.{
  Parser,
  peek,
  here,
  advance,
  at_punctuation,
  punctuation_ahead,
  at_keyword,
  keyword_ahead,
  identifier_ahead,
  at_newline,
  at_end,
  skip_newlines,
  unexpected,
  pass_punctuation,
  pass_keyword,
  expect_identifier,
  accept_punctuation,
  accept_keyword,
  statement_operator,
  comments_above,
  comments_within,
  leave_comments,
  enter,
}

use written.{
  ParseError,
  WrittenExpression,
  WrittenName,
  WrittenMember,
  WrittenBracket,
  WrittenTupleElement,
  WrittenBlock,
  WrittenIf,
  WrittenMatch,
  Unmarked,
  Operator,
  OperatorAdd,
  OperatorSubtract,
  OperatorMultiply,
  OperatorDivide,
  OperatorRemainder,
  OperatorEqual,
  OperatorLess,
  OperatorLessOrEqual,
  OperatorGreater,
  OperatorGreaterOrEqual,
  CoreFalse,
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
  WrittenPattern,
  WrittenBinding,
  WrittenCalcStep,
  WrittenArm,
}

use parse_expressions.{
  parse_expression_here,
  parse_head,
  parse_piped,
  parse_postfix,
  starts_expression,
}

use parse_patterns.{parse_pattern, mutable_pattern}

use parse_types.{parse_type}

use sugar.{
  expression,
  pattern,
  name,
  core,
  compound_assignment,
  endless_loop,
  step_proof,
}

use token.{Keyword, Punctuation}

use tree.{Procedure, Arithmetic, Nonlinear, Bits, Compute, Auto}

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
  if accept_keyword(mut _p, "simplify") {
    once_ := accept_keyword(mut _p, "once")
    mut laws: List[WrittenExpression] = []
    if accept_keyword(mut _p, "by") {
      mut laws.push(parse_step_expression(mut _p, _in_calc)!)
      while accept_punctuation(mut _p, ",") {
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
      return WrittenAssume { condition }
    }
    return WrittenAssume { condition: core(position, CoreFalse) }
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
