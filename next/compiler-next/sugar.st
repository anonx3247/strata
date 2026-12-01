//! The builders of sugar: one per sugar form of SPEC.md section 2, each giving the core form its table states.

use tree.{ParameterMode, Plain, Mutable}
use written.{
  WrittenExpression,
  WrittenExpressionForm,
  WrittenInteger,
  WrittenDecimal,
  WrittenText,
  WrittenName,
  WrittenIt,
  WrittenSelfType,
  WrittenMember,
  WrittenApply,
  WrittenBracket,
  WrittenOperator,
  WrittenCore,
  WrittenLambda,
  WrittenTuple,
  WrittenList,
  WrittenTupleType,
  WrittenBlock,
  WrittenMatch,
  WrittenReturn,
  WrittenAnd,
  WrittenNot,
  WrittenRefinement,
  WrittenArgument,
  Unmarked,
  Operator,
  OperatorEqual,
  OperatorNegate,
  CoreItem,
  CoreOk,
  CoreErr,
  CoreSome,
  CoreNone,
  CoreTrue,
  CoreConcat,
  CoreDisplayText,
  CoreDict,
  CoreSet,
  CoreOption,
  CoreList,
  CoreResult,
  WrittenParameter,
  WrittenStatement,
  WrittenStatementForm,
  WrittenBind,
  WrittenAssign,
  WrittenWhile,
  WrittenPattern,
  WrittenPatternForm,
  WrittenWildcard,
  WrittenBinding,
  WrittenLiteralPattern,
  WrittenNamedPattern,
  WrittenArm,
}

/// One `for pattern in iterable` of a comprehension.
pub type ForClause = {
  pub pattern: WrittenPattern,
  pub iterable: WrittenExpression,
}

/// One `key: value` of a dict literal.
pub type Entry = { pub key: WrittenExpression, pub value: WrittenExpression }

/// A part of an f-string, its interpolation already read.
pub type FormatPiece =
  | TextPiece(String)
  | ValuePiece(WrittenExpression)

/// A name in a parameter group, at its byte offset.
pub type GroupedName = { pub position: Int, pub name: String }

/// Where one part of a contract goes: it stays a contract, or it becomes
/// the refinement of the one value it is about.
pub type ContractHome =
  | StaysContract
  | RefinesParameter(Int)
  | RefinesResult
  | RefinesResultElement(Int)
  | SaysNothing

/// The parts of `x or { b }`: the subject and the fallback.
pub type HandledNone = {
  pub subject: WrittenExpression,
  pub fallback: WrittenExpression,
}

/// The parts of `x except e { b }`: the subject, the binder when one is
/// written, and the fallback.
pub type HandledError = {
  pub subject: WrittenExpression,
  pub binder: Option[String],
  pub fallback: WrittenExpression,
}

/// The two sides of `a != b`.
pub type Sides = { pub left: WrittenExpression, pub right: WrittenExpression }

/// The parts of `place op= value`.
pub type Compound = {
  pub marked: Bool,
  pub place: WrittenExpression,
  pub applied: Operator,
  pub value: WrittenExpression,
}

/// `x except { P => b, … }`: `match x { Ok(v) => v, Err(e) => match e { P =>
/// b, … } }`.
pub fn handle_error_arms(
  position: Int,
  subject: WrittenExpression,
  arms: List[WrittenArm],
) -> WrittenExpression
  ensures subject_of(it) == Some(subject) {
  inner := expression(
    position,
    form: WrittenMatch {
      subject: name(position, text: error_binder()),
      name: None,
      arms,
    },
  )
  two_arm_match(
    position,
    subject,
    first: unwrapping_arm(position, item: CoreOk),
    second: arm(
      position,
      matched: core_pattern(
        position,
        item: CoreErr,
        inner: binding(position, text: error_binder()),
      ),
      body: inner,
    ),
  )
}

/// The subject of a match.
pub fn subject_of(_written: WrittenExpression) -> Option[WrittenExpression] {
  match _written.form {
    WrittenMatch { subject, .. } => subject,
    _ => None,
  }
}

/// An expression with no written type.
pub fn expression(
  position: Int,
  form: WrittenExpressionForm,
) -> WrittenExpression where it.annotation == None
  ensures it.position == position && it.form == form {
  WrittenExpression { position, annotation: None, form }
}

/// A use of a name.
pub fn name(position: Int, text: String) -> WrittenExpression
  ensures it.form == (WrittenName { name: text }) {
  expression(position, form: WrittenName { name: text })
}

/// The name of the binder a handler's core form gives the error.
pub fn error_binder() -> String {
  "0error"
}

/// A match of two arms with no name for its subject.
fn two_arm_match(
  position: Int,
  subject: WrittenExpression,
  first, second: WrittenArm,
) -> WrittenExpression
  ensures it.form
    == (WrittenMatch { subject, name: None, arms: [first, second] }) {
  expression(
    position,
    form: WrittenMatch { subject, name: None, arms: [first, second] },
  )
}

/// The arm that gives the value a constructor of core holds: `Ok(v) => v`.
fn unwrapping_arm(position: Int, item: CoreItem) -> WrittenArm {
  arm(
    position,
    matched: core_pattern(
      position,
      item,
      inner: binding(position, text: value_binder()),
    ),
    body: name(position, text: value_binder()),
  )
}

/// A match arm with no condition and no comments.
pub fn arm(
  position: Int,
  matched: WrittenPattern,
  body: WrittenExpression,
) -> WrittenArm where it.condition == None
  ensures it.pattern == Some(matched) && it.body == body {
  WrittenArm { position, comments: [], pattern: matched, condition: None, body }
}

/// The pattern `constructor(inner)` for a constructor of core.
fn core_pattern(
  position: Int,
  item: CoreItem,
  inner: WrittenPattern,
) -> WrittenPattern {
  pattern(
    position,
    form: WrittenNamedPattern {
      named: core(position, item),
      arguments: [inner],
    },
  )
}

/// A pattern with no written type.
pub fn pattern(
  position: Int,
  form: WrittenPatternForm,
) -> WrittenPattern where it.annotation == None
  ensures it.position == position && it.form == form {
  WrittenPattern { position, annotation: None, form }
}

/// A use of a definition of core.
pub fn core(position: Int, item: CoreItem) -> WrittenExpression
  ensures it.form == (WrittenCore { item }) {
  expression(position, form: WrittenCore { item })
}

/// A new immutable binding of a name.
pub fn binding(position: Int, text: String) -> WrittenPattern
  ensures it.form == (WrittenBinding { name: text, mutable: false }) {
  pattern(position, form: WrittenBinding { name: text, mutable: false })
}

/// The name of the binder a handler's core form gives the value. No program
/// can write a name that starts with a digit.
pub fn value_binder() -> String {
  "0value"
}

/// `-a`.
pub fn negated(position: Int, value: WrittenExpression) -> WrittenExpression
  ensures it.form
    == (WrittenOperator { operator: OperatorNegate, operands: [value] }) {
  operator(position, applied: OperatorNegate, operands: [value])
}

/// An operator applied to its operands.
pub fn operator(
  position: Int,
  applied: Operator,
  operands: List[WrittenExpression],
) -> WrittenExpression
  ensures it.form == (WrittenOperator { operator: applied, operands }) {
  expression(position, form: WrittenOperator { operator: applied, operands })
}

/// `a < b <= c`: `a < b && b <= c`, each middle operand bound first when
/// it is not a name or a literal. One operator gives the plain comparison.
pub fn comparison_chain(
  position: Int,
  operands: List[WrittenExpression],
  operators: List[Operator],
) -> WrittenExpression
  requires operands.len() == operators.len() + 1 {
  mut bound: List[WrittenStatement] = []
  mut settled: List[WrittenExpression] = []
  mut place := 0
  for operand in operands {
    if place == 0 || place == operators.len() || is_name_or_literal(operand) {
      mut settled.push(operand)
    } else {
      mut bound.push(
        statement(
          position: operand.position,
          form: WrittenBind {
            pattern: binding(
              position: operand.position,
              text: middle_binder(place),
            ),
            value: operand,
          },
        ),
      )
      mut settled.push(
        name(position: operand.position, text: middle_binder(place)),
      )
    }
    place += 1
  }
  mut joined: Option[WrittenExpression] = None
  mut index := 0
  for applied in operators {
    left := settled.get(index) or name(position, text: "")
    right := settled.get(index + 1) or name(position, text: "")
    compared := operator(
      position: left.position,
      applied,
      operands: [left, right],
    )
    joined = match joined {
      Some(earlier) => Some(
        expression(
          position,
          form: WrittenAnd { left: earlier, right: compared },
        ),
      ),
      None => Some(compared),
    }
    index += 1
  }
  whole := joined or { operands.get(0) or name(position, text: "") }
  if bound.len() == 0 {
    whole
  } else {
    expression(
      position,
      form: WrittenBlock { statements: bound, result: whole },
    )
  }
}

/// Whether an operand may be written twice without being evaluated twice.
pub fn is_name_or_literal(_operand: WrittenExpression) -> Bool {
  match _operand.form {
    WrittenName { .. } => true,
    WrittenIt => true,
    WrittenInteger { .. } => true,
    WrittenDecimal { .. } => true,
    WrittenText { .. } => true,
    WrittenCore { .. } => true,
    _ => false,
  }
}

/// A statement with no comments.
pub fn statement(
  position: Int,
  form: WrittenStatementForm,
) -> WrittenStatement where it.comments == []
  ensures it.position == position && it.form == form {
  WrittenStatement { position, comments: [], form }
}

/// The name of the binder of a chain's middle operand, by its place in the
/// chain.
pub fn middle_binder(_place: Int) -> String {
  f"0middle{_place}"
}

/// The type `()`.
pub fn unit_type(_position: Int) -> WrittenExpression where it.form
  == (WrittenTupleType { elements: [] }) {
  expression(position: _position, form: WrittenTupleType { elements: [] })
}

/// `Dict { k: v, … }`: `dict([(k, v), …])`.
pub fn dict_literal(
  position: Int,
  entries: List[Entry],
) -> WrittenExpression where it.form is (WrittenApply { .. }) {
  apply(
    position,
    function: core(position, item: CoreDict),
    values: [
      expression(
        position,
        form: WrittenList {
          elements: [entry_tuple(entry) for entry in entries],
        },
      ),
    ],
  )
}

/// `function(values)`, each value a bare argument.
pub fn apply(
  position: Int,
  function: WrittenExpression,
  values: List[WrittenExpression],
) -> WrittenExpression where it.form is (WrittenApply { .. }) {
  expression(
    position,
    form: WrittenApply {
      function,
      arguments: [bare_argument(value) for value in values],
    },
  )
}

/// An argument written bare.
pub fn bare_argument(_value: WrittenExpression) -> WrittenArgument where it.name
  == None
  && it.mark == Unmarked
  && !it.spread
  ensures it.value == _value {
  WrittenArgument {
    position: _value.position,
    name: None,
    mark: Unmarked,
    spread: false,
    value: _value,
  }
}

/// The tuple `(key, value)` of an entry.
fn entry_tuple(_entry: Entry) -> WrittenExpression {
  expression(
    position: _entry.key.position,
    form: WrittenTuple { elements: [_entry.key, _entry.value] },
  )
}

/// `Dict { k: v for x in xs }`: `dict(xs.map(x -> (k, v)))`.
pub fn dict_comprehension(
  position: Int,
  entry: Entry,
  clauses: List[ForClause],
  condition: Option[WrittenExpression],
) -> WrittenExpression where it.form is (WrittenApply { .. }) {
  apply(
    position,
    function: core(position, item: CoreDict),
    values: [
      list_comprehension(
        position,
        element: entry_tuple(entry),
        clauses,
        condition,
      ),
    ],
  )
}

/// `[e for x in xs where c]`: `xs.filter(x -> c).map(x -> e)`; each clause
/// before the last is a `flat_map` over the rest.
pub fn list_comprehension(
  position: Int,
  element: WrittenExpression,
  clauses: List[ForClause],
  condition: Option[WrittenExpression],
) -> WrittenExpression {
  comprehension_from(position, element, clauses, index: 0, condition)
}

/// The clauses from `index` on, around the element.
fn comprehension_from(
  position: Int,
  element: WrittenExpression,
  clauses: List[ForClause],
  index: Int,
  condition: Option[WrittenExpression],
) -> WrittenExpression
  decreases clauses.len() - index {
  match clauses.get(index) {
    None => element,
    Some(clause) => if index + 1 >= clauses.len() {
      source := match condition {
        Some(kept) => method_apply(
          position,
          base: clause.iterable,
          method: "filter",
          values: [lambda_over(taken: clause.pattern, body: kept)],
        ),
        None => clause.iterable,
      }
      method_apply(
        position,
        base: source,
        method: "map",
        values: [lambda_over(taken: clause.pattern, body: element)],
      )
    } else {
      method_apply(
        position,
        base: clause.iterable,
        method: "flat_map",
        values: [
          lambda_over(
            taken: clause.pattern,
            body: comprehension_from(
              position,
              element,
              clauses,
              index: index + 1,
              condition,
            ),
          ),
        ],
      )
    },
  }
}

/// `base.method(values)`.
pub fn method_apply(
  position: Int,
  base: WrittenExpression,
  method: String,
  values: List[WrittenExpression],
) -> WrittenExpression where it.form is (WrittenApply { .. }) {
  apply(
    position,
    function: expression(position, form: WrittenMember { base, name: method }),
    values,
  )
}

/// The lambda a comprehension's clause gives: `x -> body` for a name, and
/// for any other pattern a lambda that takes its parameter apart first.
pub fn lambda_over(
  taken: WrittenPattern,
  body: WrittenExpression,
) -> WrittenExpression where it.form is (WrittenLambda { .. }) {
  position := taken.position
  match taken.form {
    WrittenBinding { name: text, mutable: false } => expression(
      position,
      form: WrittenLambda {
        parameters: [lambda_parameter(position, text)],
        body,
      },
    ),
    _ => expression(
      position,
      form: WrittenLambda {
        parameters: [lambda_parameter(position, text: item_binder())],
        body: expression(
          position: body.position,
          form: WrittenBlock {
            statements: [
              statement(
                position,
                form: WrittenBind {
                  pattern: taken,
                  value: name(position, text: item_binder()),
                },
              ),
            ],
            result: body,
          },
        ),
      },
    ),
  }
}

/// A lambda's parameter with no type.
fn lambda_parameter(position: Int, text: String) -> WrittenParameter {
  WrittenParameter {
    position,
    name: text,
    doc: [],
    comments: [],
    type_: None,
    mode: Plain,
    default: None,
  }
}

/// The name of a comprehension's parameter when its clause takes a pattern
/// apart.
pub fn item_binder() -> String {
  "0item"
}

/// `Set { a, b }`: `set([a, b])`.
pub fn set_literal(
  position: Int,
  elements: List[WrittenExpression],
) -> WrittenExpression where it.form is (WrittenApply { .. }) {
  apply(
    position,
    function: core(position, item: CoreSet),
    values: [expression(position, form: WrittenList { elements })],
  )
}

/// `f"{a} b"`: `concat([Display.text(a), " b"])`.
pub fn format_text(
  position: Int,
  pieces: List[FormatPiece],
) -> WrittenExpression where it.form is (WrittenApply { .. }) {
  apply(
    position,
    function: core(position, item: CoreConcat),
    values: [
      expression(
        position,
        form: WrittenList {
          elements: [piece_text(position, piece) for piece in pieces],
        },
      ),
    ],
  )
}

/// The expression one part of an f-string gives: its text, or `Display.text`
/// of its value.
fn piece_text(position: Int, piece: FormatPiece) -> WrittenExpression {
  match piece {
    TextPiece(text) => expression(position, form: WrittenText { value: text }),
    ValuePiece(value) => apply(
      position: value.position,
      function: core(position: value.position, item: CoreDisplayText),
      values: [value],
    ),
  }
}

/// `value |> step` where the step holds no `_`: the value is the first
/// argument of the step's call, or the one argument of a step that is no
/// call.
pub fn pipe_into(
  value, step: WrittenExpression,
  parenthesized: Bool,
) -> WrittenExpression where it.form is (WrittenApply { .. }) {
  match step.form {
    WrittenApply { function, arguments } => if parenthesized {
      apply(position: step.position, function: step, values: [value])
    } else {
      expression(
        position: step.position,
        form: WrittenApply {
          function,
          arguments: [bare_argument(value)] + arguments,
        },
      )
    },
    _ => apply(position: step.position, function: step, values: [value]),
  }
}

/// `a, b: T = d`: one parameter for each name, with the group's type, mode
/// and default. The docs and comments go to the first.
pub fn grouped_parameters(
  names: List[GroupedName],
  doc, comments: List[String],
  declared: Option[WrittenExpression],
  mode: ParameterMode,
  default: Option[WrittenExpression],
) -> List[WrittenParameter]
  ensures it.len() == names.len() {
  mut parameters: List[WrittenParameter] = []
  for grouped in names {
    value := WrittenParameter {
      position: grouped.position,
      name: grouped.name,
      doc: if parameters.len() == 0 {
        doc
      } else {
        []
      },
      comments: if parameters.len() == 0 {
        comments
      } else {
        []
      },
      type_: declared,
      mode,
      default,
    }
    mut parameters.push(value)
  }
  parameters
}

/// The home of a `requires` part that mentions these names: the one plain
/// parameter it is about, unless the function is a trait's method.
pub fn requires_home(
  mentions: List[String],
  parameters: List[WrittenParameter],
  in_trait: Bool,
) -> ContractHome {
  (count, last) := mentioned_among(
    mentions,
    names: [parameter.name for parameter in parameters],
  )
  if count == 0 {
    SaysNothing
  } else if count > 1 || in_trait || mentions.contains("it") {
    StaysContract
  } else {
    match parameters.get(last) {
      Some(parameter) => if parameter.mode == Mutable {
        StaysContract
      } else {
        RefinesParameter(last)
      },
      None => StaysContract,
    }
  }
}

/// How many of the names are among the mentions, and the index of the last
/// that is.
fn mentioned_among(mentions, names: List[String]) -> (Int, Int) {
  mut count := 0
  mut last := 0
  mut index := 0
  for candidate in names {
    if mentions.contains(candidate) {
      count += 1
      last = index
    }
    index += 1
  }
  (count, last)
}

/// The home of an `ensures` part that mentions these names: the result
/// when it mentions `it` alone, one named result when it mentions that alone.
pub fn ensures_home(
  mentions: List[String],
  parameters: List[WrittenParameter],
  result_names: List[String],
) -> ContractHome {
  (parameter_count, _) := mentioned_among(
    mentions,
    names: [parameter.name for parameter in parameters],
  )
  (result_count, last) := mentioned_among(mentions, names: result_names)
  whole := mentions.contains("it")
  if parameter_count > 0 {
    StaysContract
  } else if whole && result_count == 0 {
    RefinesResult
  } else if !whole && result_count == 1 {
    RefinesResultElement(last)
  } else if !whole && result_count == 0 {
    SaysNothing
  } else {
    StaysContract
  }
}

/// A parameter with one more condition on its type; `self` is refined as
/// `Self`.
pub fn refine_parameter(
  parameter: WrittenParameter,
  predicate: WrittenExpression,
) -> WrittenParameter
  ensures it.name == parameter.name {
  base: WrittenExpression = parameter.type_ or expression(
    position: parameter.position,
    form: WrittenSelfType,
  )
  WrittenParameter { ...parameter, type_: refined(base, predicate) }
}

/// `T where p`; a type already refined takes `p` as one more condition.
pub fn refined(
  base, predicate: WrittenExpression,
) -> WrittenExpression where it.form is (WrittenRefinement { .. }) {
  match base.form {
    WrittenRefinement { base: inner, predicate: earlier } => expression(
      position: base.position,
      form: WrittenRefinement {
        base: inner,
        predicate: expression(
          position: earlier.position,
          form: WrittenAnd { left: earlier, right: predicate },
        ),
      },
    ),
    _ => expression(
      position: base.position,
      form: WrittenRefinement { base, predicate },
    ),
  }
}

/// A tuple type with one more condition on its element at `index`.
pub fn refine_element(
  result: WrittenExpression,
  index: Int,
  predicate: WrittenExpression,
) -> WrittenExpression {
  match result.form {
    WrittenTupleType { elements } => {
      mut changed: List[WrittenExpression] = []
      for element in elements {
        if changed.len() == index {
          mut changed.push(refined(base: element, predicate))
        } else {
          mut changed.push(element)
        }
      }
      expression(
        position: result.position,
        form: WrittenTupleType { elements: changed },
      )
    },
    _ => result,
  }
}

/// A proof of one step: a block holding it.
pub fn step_proof(_step: WrittenStatement) -> WrittenExpression
  ensures it.form == (WrittenBlock { statements: [_step], result: None }) {
  expression(
    position: _step.position,
    form: WrittenBlock { statements: [_step], result: None },
  )
}

/// A handler's operand without braces, `x or d`: the block `{ d }`.
pub fn fallback_block(_value: WrittenExpression) -> WrittenExpression
  ensures it.form == (WrittenBlock { statements: [], result: _value }) {
  expression(
    position: _value.position,
    form: WrittenBlock { statements: [], result: _value },
  )
}

/// The parts of `x except { b }` or `x except e { b }`, when an expression is
/// the core form `handle_error` builds.
pub fn read_handle_error(_written: WrittenExpression) -> Option[HandledError]
  ensures match it {
    Some(parts) => handle_error(
      position: _written.position,
      subject: parts.subject,
      binder: parts.binder,
      fallback: parts.fallback,
    )
      == _written,
    None => true,
  } {
  match _written.form {
    WrittenMatch { subject, arms, .. } => match arms.get(1) {
      Some(second) => {
        binder := caught_name(second)
        if _written
          == handle_error(
            position: _written.position,
            subject,
            binder,
            fallback: second.body,
          ) {
          HandledError { subject, binder, fallback: second.body }
        } else {
          None
        }
      },
      None => None,
    },
    _ => None,
  }
}

/// `x except { b }` with no binder, or `x except e { b }`:
/// `match x { Ok(v) => v, Err(e) => b }`.
pub fn handle_error(
  position: Int,
  subject: WrittenExpression,
  binder: Option[String],
  fallback: WrittenExpression,
) -> WrittenExpression
  ensures subject_of(it) == Some(subject) {
  caught := match binder {
    Some(text) => binding(position, text),
    None => pattern(position, form: WrittenWildcard),
  }
  two_arm_match(
    position,
    subject,
    first: unwrapping_arm(position, item: CoreOk),
    second: arm(
      position,
      matched: core_pattern(position, item: CoreErr, inner: caught),
      body: fallback,
    ),
  )
}

/// The name an arm's pattern `Err(name)` binds.
fn caught_name(_caught: WrittenArm) -> Option[String] {
  match _caught.pattern {
    Some(outer) => match outer.form {
      WrittenNamedPattern { arguments, .. } => match arguments.get(0) {
        Some(inner) => match inner.form {
          WrittenBinding { name: text, .. } => text,
          _ => None,
        },
        None => None,
      },
      _ => None,
    },
    None => None,
  }
}

/// The parts of `place op= value`, when a statement is the core form
/// `compound_assignment` builds.
pub fn read_compound_assignment(
  _written: WrittenStatementForm,
) -> Option[Compound]
  ensures match it {
    Some(parts) => compound_assignment(
      marked: parts.marked,
      place: parts.place,
      applied: parts.applied,
      value: parts.value,
    )
      == _written,
    None => true,
  } {
  match _written {
    WrittenAssign { marked, place, value: assigned } => match assigned.form {
      WrittenOperator { operator: applied, operands } => match operands.get(1) {
        Some(value) => if _written
          == compound_assignment(marked, place, applied, value) {
          Compound { marked, place, applied, value }
        } else {
          None
        },
        None => None,
      },
      _ => None,
    },
    _ => None,
  }
}

/// `place op= value`: the assignment of `place op value` to the place.
pub fn compound_assignment(
  marked: Bool,
  place: WrittenExpression,
  applied: Operator,
  value: WrittenExpression,
) -> WrittenStatementForm
  ensures it
    == (WrittenAssign {
      marked,
      place,
      value: operator(
        position: place.position,
        applied,
        operands: [place, value],
      ),
    }) {
  WrittenAssign {
    marked,
    place,
    value: operator(position: place.position, applied, operands: [place, value]),
  }
}

/// SPEC.md 2.11 `sugar_pairs` for `x!`: reading what `propagate_error` built gives its parts back.
law propagate_error_reads_back(position: Int, subject: WrittenExpression)
  holds read_propagate_error(propagate_error(position, subject))
    == Some(subject)
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `x?`: reading what `propagate_none` built gives its parts back.
law propagate_none_reads_back(position: Int, subject: WrittenExpression)
  holds read_propagate_none(propagate_none(position, subject)) == Some(subject)
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `x or { b }`: reading what `handle_none` built gives its parts back.
law handle_none_reads_back(position: Int, subject, fallback: WrittenExpression)
  holds read_handle_none(handle_none(position, subject, fallback))
    == Some(HandledNone { subject, fallback })
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `x except { b }` and `x except e { b }`: reading what `handle_error` built gives its parts back.
law handle_error_reads_back(
  position: Int,
  subject: WrittenExpression,
  binder: Option[String],
  fallback: WrittenExpression,
)
  holds read_handle_error(handle_error(position, subject, binder, fallback))
    == Some(HandledError { subject, binder, fallback })
  by {
    match binder {
      _ => simplify,
    }
  }

/// SPEC.md 2.11 `sugar_pairs` for `place op= value`: reading what `compound_assignment` built gives its parts back.
law compound_assignment_reads_back(
  marked: Bool,
  place: WrittenExpression,
  applied: Operator,
  value: WrittenExpression,
)
  holds read_compound_assignment(
    compound_assignment(marked, place, applied, value),
  )
    == Some(Compound { marked, place, applied, value })
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `a != b`: reading what `not_equal` built gives its parts back.
law not_equal_reads_back(position: Int, left, right: WrittenExpression)
  holds read_not_equal(not_equal(position, left, right))
    == Some(Sides { left, right })
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `T?`: reading what `option_type` built gives its parts back.
law option_type_reads_back(position: Int, inner: WrittenExpression)
  holds read_option_type(option_type(position, inner)) == Some(inner)
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `[]T`: reading what `list_type` built gives its parts back.
law list_type_reads_back(position: Int, inner: WrittenExpression)
  holds read_list_type(list_type(position, inner)) == Some(inner)
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `A ! E`: reading what `result_type` built gives its parts back.
law result_type_reads_back(position: Int, value, error: WrittenExpression)
  holds read_result_type(result_type(position, value, error))
    == Some(Sides { left: value, right: error })
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `loop { … }`: reading what `endless_loop` built gives its parts back.
law endless_loop_reads_back(position: Int, body: WrittenExpression)
  holds read_endless_loop(endless_loop(position, body)) == Some(body)
  by simplify

/// The subject of `x!`, when an expression is the core form `propagate_error`
/// builds.
pub fn read_propagate_error(
  _written: WrittenExpression,
) -> Option[WrittenExpression]
  ensures match it {
    Some(subject) => propagate_error(position: _written.position, subject)
      == _written,
    None => true,
  } {
  match _written.form {
    WrittenMatch { subject, .. } => if _written
      == propagate_error(position: _written.position, subject) {
      subject
    } else {
      None
    },
    _ => None,
  }
}

/// `x!`: `match x { Ok(v) => v, Err(e) => return Err(e) }`.
pub fn propagate_error(
  position: Int,
  subject: WrittenExpression,
) -> WrittenExpression
  ensures subject_of(it) == Some(subject) {
  returned := expression(
    position,
    form: WrittenReturn {
      value: apply(
        position,
        function: core(position, item: CoreErr),
        values: [name(position, text: error_binder())],
      ),
    },
  )
  two_arm_match(
    position,
    subject,
    first: unwrapping_arm(position, item: CoreOk),
    second: arm(
      position,
      matched: core_pattern(
        position,
        item: CoreErr,
        inner: binding(position, text: error_binder()),
      ),
      body: returned,
    ),
  )
}

/// The subject of `x?`, when an expression is the core form `propagate_none`
/// builds.
pub fn read_propagate_none(
  _written: WrittenExpression,
) -> Option[WrittenExpression]
  ensures match it {
    Some(subject) => propagate_none(position: _written.position, subject)
      == _written,
    None => true,
  } {
  match _written.form {
    WrittenMatch { subject, .. } => if _written
      == propagate_none(position: _written.position, subject) {
      subject
    } else {
      None
    },
    _ => None,
  }
}

/// `x?`: `match x { Some(v) => v, None => return None }`.
pub fn propagate_none(
  position: Int,
  subject: WrittenExpression,
) -> WrittenExpression
  ensures subject_of(it) == Some(subject) {
  returned := expression(
    position,
    form: WrittenReturn { value: core(position, item: CoreNone) },
  )
  two_arm_match(
    position,
    subject,
    first: unwrapping_arm(position, item: CoreSome),
    second: none_arm(position, body: returned),
  )
}

/// The arm for core's `None`.
fn none_arm(position: Int, body: WrittenExpression) -> WrittenArm {
  arm(
    position,
    matched: pattern(
      position,
      form: WrittenLiteralPattern { value: core(position, item: CoreNone) },
    ),
    body,
  )
}

/// The parts of `x or { b }`, when an expression is the core form
/// `handle_none` builds.
pub fn read_handle_none(_written: WrittenExpression) -> Option[HandledNone]
  ensures match it {
    Some(parts) => handle_none(
      position: _written.position,
      subject: parts.subject,
      fallback: parts.fallback,
    )
      == _written,
    None => true,
  } {
  match _written.form {
    WrittenMatch { subject, arms, .. } => match arms.get(1) {
      Some(second) => if _written
        == handle_none(
          position: _written.position,
          subject,
          fallback: second.body,
        ) {
        HandledNone { subject, fallback: second.body }
      } else {
        None
      },
      None => None,
    },
    _ => None,
  }
}

/// `x or { b }`: `match x { Some(v) => v, None => b }`.
pub fn handle_none(
  position: Int,
  subject, fallback: WrittenExpression,
) -> WrittenExpression
  ensures subject_of(it) == Some(subject) {
  two_arm_match(
    position,
    subject,
    first: unwrapping_arm(position, item: CoreSome),
    second: none_arm(position, body: fallback),
  )
}

/// The sides of `a != b`, when an expression is the core form `not_equal`
/// builds.
pub fn read_not_equal(_written: WrittenExpression) -> Option[Sides]
  ensures match it {
    Some(sides) => not_equal(
      position: _written.position,
      left: sides.left,
      right: sides.right,
    )
      == _written,
    None => true,
  } {
  match _written.form {
    WrittenNot { value } => match value.form {
      WrittenOperator { operands, .. } => match (
        operands.get(0),
        operands.get(1),
      ) {
        (Some(left), Some(right)) => if _written
          == not_equal(position: _written.position, left, right) {
          Sides { left, right }
        } else {
          None
        },
        _ => None,
      },
      _ => None,
    },
    _ => None,
  }
}

/// `a != b`: `Not` of `a == b`.
pub fn not_equal(
  position: Int,
  left, right: WrittenExpression,
) -> WrittenExpression
  ensures it.form
    == (WrittenNot {
      value: operator(position, applied: OperatorEqual, operands: [left, right]),
    }) {
  expression(
    position,
    form: WrittenNot {
      value: operator(position, applied: OperatorEqual, operands: [left, right]),
    },
  )
}

/// The `T` of `T?`, when a type is the core form `option_type` builds.
pub fn read_option_type(
  _written: WrittenExpression,
) -> Option[WrittenExpression]
  ensures match it {
    Some(inner) => option_type(position: _written.position, inner) == _written,
    None => true,
  } {
  match _written.form {
    WrittenBracket { items, .. } => match items.get(0) {
      Some(inner) => if _written
        == option_type(position: _written.position, inner) {
        inner
      } else {
        None
      },
      None => None,
    },
    _ => None,
  }
}

/// `T?`: `Option[T]`.
pub fn option_type(position: Int, inner: WrittenExpression) -> WrittenExpression
  ensures it.form
    == (WrittenBracket {
      base: core(position, item: CoreOption),
      items: [inner],
    }) {
  expression(
    position,
    form: WrittenBracket {
      base: core(position, item: CoreOption),
      items: [inner],
    },
  )
}

/// The `T` of `[]T`, when a type is the core form `list_type` builds.
pub fn read_list_type(_written: WrittenExpression) -> Option[WrittenExpression]
  ensures match it {
    Some(inner) => list_type(position: _written.position, inner) == _written,
    None => true,
  } {
  match _written.form {
    WrittenBracket { items, .. } => match items.get(0) {
      Some(inner) => if _written
        == list_type(position: _written.position, inner) {
        inner
      } else {
        None
      },
      None => None,
    },
    _ => None,
  }
}

/// `[]T`: `List[T]`.
pub fn list_type(position: Int, inner: WrittenExpression) -> WrittenExpression
  ensures it.form
    == (WrittenBracket {
      base: core(position, item: CoreList),
      items: [inner],
    }) {
  expression(
    position,
    form: WrittenBracket {
      base: core(position, item: CoreList),
      items: [inner],
    },
  )
}

/// The `A` and `E` of `A ! E`, when a type is the core form `result_type`
/// builds.
pub fn read_result_type(_written: WrittenExpression) -> Option[Sides]
  ensures match it {
    Some(sides) => result_type(
      position: _written.position,
      value: sides.left,
      error: sides.right,
    )
      == _written,
    None => true,
  } {
  match _written.form {
    WrittenBracket { items, .. } => match (items.get(0), items.get(1)) {
      (Some(left), Some(right)) => if _written
        == result_type(position: _written.position, value: left, error: right) {
        Sides { left, right }
      } else {
        None
      },
      _ => None,
    },
    _ => None,
  }
}

/// `A ! E`: `Result[A, E]`.
pub fn result_type(
  position: Int,
  value, error: WrittenExpression,
) -> WrittenExpression
  ensures it.form
    == (WrittenBracket {
      base: core(position, item: CoreResult),
      items: [value, error],
    }) {
  expression(
    position,
    form: WrittenBracket {
      base: core(position, item: CoreResult),
      items: [value, error],
    },
  )
}

/// The body of `loop { … }`, when a statement is the core form `endless_loop`
/// builds.
pub fn read_endless_loop(
  _written: WrittenStatementForm,
) -> Option[WrittenExpression]
  ensures match it {
    Some(body) => match _written {
      WrittenWhile { condition, .. } => endless_loop(
        position: condition.position,
        body,
      )
        == _written,
      _ => false,
    },
    None => true,
  } {
  match _written {
    WrittenWhile { condition, body, .. } => if _written
      == endless_loop(position: condition.position, body) {
      body
    } else {
      None
    },
    _ => None,
  }
}

/// `loop { … }`: a `while` whose condition is `true`.
pub fn endless_loop(
  position: Int,
  body: WrittenExpression,
) -> WrittenStatementForm
  ensures it
    == (WrittenWhile {
      condition: core(position, item: CoreTrue),
      invariants: [],
      decreases_: [],
      body,
    }) {
  WrittenWhile {
    condition: core(position, item: CoreTrue),
    invariants: [],
    decreases_: [],
    body,
  }
}
