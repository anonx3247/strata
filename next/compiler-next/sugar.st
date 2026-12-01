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
pub type ForClause = { pub pattern: WrittenPattern, pub iterable: WrittenExpression }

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
pub type HandledNone = { pub subject: WrittenExpression, pub fallback: WrittenExpression }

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
  _position: Int,
  _subject: WrittenExpression,
  _arms: List[WrittenArm],
) -> WrittenExpression
  ensures subject_of(it) == Some(_subject) {
  inner := expression(_position, WrittenMatch {
    subject: name(_position, error_binder()),
    name: None,
    arms: _arms,
  })
  two_arm_match(
    _position,
    _subject,
    unwrapping_arm(_position, CoreOk),
    arm(_position, core_pattern(
      _position,
      CoreErr,
      binding(_position, error_binder()),
    ), inner),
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
pub fn expression(_position: Int, _form: WrittenExpressionForm) -> WrittenExpression
  ensures it.position == _position
    && it.form == _form
    && it.annotation == None {
  WrittenExpression { position: _position, annotation: None, form: _form }
}

/// A use of a name.
pub fn name(_position: Int, _text: String) -> WrittenExpression
  ensures (it.form == WrittenName { name: _text }) {
  expression(_position, WrittenName { name: _text })
}

/// The name of the binder a handler's core form gives the error.
pub fn error_binder() -> String {
  "0error"
}

/// A match of two arms with no name for its subject.
fn two_arm_match(
  _position: Int,
  _subject: WrittenExpression,
  _first: WrittenArm,
  _second: WrittenArm,
) -> WrittenExpression
  ensures (it.form == WrittenMatch { subject: _subject, name: None, arms: [_first, _second] }) {
  expression(
    _position,
    WrittenMatch { subject: _subject, name: None, arms: [_first, _second] },
  )
}

/// The arm that gives the value a constructor of core holds: `Ok(v) => v`.
fn unwrapping_arm(_position: Int, _item: CoreItem) -> WrittenArm {
  arm(
    _position,
    core_pattern(_position, _item, binding(_position, value_binder())),
    name(_position, value_binder()),
  )
}

/// A match arm with no condition and no comments.
pub fn arm(
  _position: Int,
  _matched: WrittenPattern,
  _body: WrittenExpression,
) -> WrittenArm
  ensures it.pattern == Some(_matched)
    && it.body == _body
    && it.condition == None {
  WrittenArm {
    position: _position,
    comments: [],
    pattern: _matched,
    condition: None,
    body: _body,
  }
}

/// The pattern `constructor(inner)` for a constructor of core.
fn core_pattern(
  _position: Int,
  _item: CoreItem,
  _inner: WrittenPattern,
) -> WrittenPattern {
  pattern(_position, WrittenNamedPattern {
    named: core(_position, _item),
    arguments: [_inner],
  })
}

/// A pattern with no written type.
pub fn pattern(_position: Int, _form: WrittenPatternForm) -> WrittenPattern
  ensures it.position == _position
    && it.form == _form
    && it.annotation == None {
  WrittenPattern { position: _position, annotation: None, form: _form }
}

/// A use of a definition of core.
pub fn core(_position: Int, _item: CoreItem) -> WrittenExpression
  ensures (it.form == WrittenCore { item: _item }) {
  expression(_position, WrittenCore { item: _item })
}

/// A new immutable binding of a name.
pub fn binding(_position: Int, _text: String) -> WrittenPattern
  ensures (it.form == WrittenBinding { name: _text, mutable: false }) {
  pattern(_position, WrittenBinding { name: _text, mutable: false })
}

/// The name of the binder a handler's core form gives the value. No program
/// can write a name that starts with a digit.
pub fn value_binder() -> String {
  "0value"
}

/// `-a`.
pub fn negated(_position: Int, _value: WrittenExpression) -> WrittenExpression
  ensures (it.form == WrittenOperator { operator: OperatorNegate, operands: [_value] }) {
  operator(_position, OperatorNegate, [_value])
}

/// An operator applied to its operands.
pub fn operator(
  _position: Int,
  _applied: Operator,
  _operands: List[WrittenExpression],
) -> WrittenExpression
  ensures (it.form == WrittenOperator { operator: _applied, operands: _operands }) {
  expression(
    _position,
    WrittenOperator { operator: _applied, operands: _operands },
  )
}

/// `a < b <= c`: `a < b && b <= c`, each middle operand bound first when
/// it is not a name or a literal. One operator gives the plain comparison.
pub fn comparison_chain(
  _position: Int,
  _operands: List[WrittenExpression],
  _operators: List[Operator],
) -> WrittenExpression
  requires len(_operands) == len(_operators) + 1 {
  mut bound: List[WrittenStatement] = []
  mut settled: List[WrittenExpression] = []
  mut place := 0
  for operand in _operands {
    if place == 0
      || place == len(_operators)
      || is_name_or_literal(operand) {
      mut settled.push(operand)
    } else {
      mut bound.push(
        statement(operand.position, WrittenBind {
          pattern: binding(operand.position, middle_binder(place)),
          value: operand,
        }),
      )
      mut settled.push(name(operand.position, middle_binder(place)))
    }
    place += 1
  }
  mut joined: Option[WrittenExpression] = None
  mut index := 0
  for applied in _operators {
    left := get(settled, index) or name(_position, "")
    right := get(settled, index + 1) or name(_position, "")
    compared := operator(left.position, applied, [left, right])
    joined = match joined {
      Some(earlier) => expression(
        _position,
        WrittenAnd { left: earlier, right: compared },
      ),
      None => compared,
    }
    index += 1
  }
  whole := joined or { get(_operands, 0) or name(_position, "") }
  if len(bound) == 0 {
    whole
  } else {
    expression(
      _position,
      WrittenBlock { statements: bound, result: whole },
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
pub fn statement(_position: Int, _form: WrittenStatementForm) -> WrittenStatement
  ensures it.position == _position && it.form == _form && it.comments == [] {
  WrittenStatement { position: _position, comments: [], form: _form }
}

/// The name of the binder of a chain's middle operand, by its place in the
/// chain.
pub fn middle_binder(_place: Int) -> String {
  f"0middle{_place}"
}

/// The type `()`.
pub fn unit_type(_position: Int) -> WrittenExpression
  ensures (it.form == WrittenTupleType { elements: [] }) {
  expression(_position, WrittenTupleType { elements: [] })
}

/// `Dict { k: v, … }`: `dict([(k, v), …])`.
pub fn dict_literal(_position: Int, _entries: List[Entry]) -> WrittenExpression
  ensures it.form is (WrittenApply { .. }) {
  apply(_position, core(_position, CoreDict), [expression(
    _position,
    WrittenList {
      elements: _entries.map(entry -> entry_tuple(entry)),
    },
  )])
}

/// `function(values)`, each value a bare argument.
pub fn apply(
  _position: Int,
  _function: WrittenExpression,
  _values: List[WrittenExpression],
) -> WrittenExpression
  ensures it.form is (WrittenApply { .. }) {
  expression(_position, WrittenApply {
    function: _function,
    arguments: _values.map(value -> bare_argument(value)),
  })
}

/// An argument written bare.
pub fn bare_argument(_value: WrittenExpression) -> WrittenArgument
  ensures it.value == _value
    && it.name == None
    && it.mark == Unmarked
    && !it.spread {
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
    _entry.key.position,
    WrittenTuple { elements: [_entry.key, _entry.value] },
  )
}

/// `Dict { k: v for x in xs }`: `dict(xs.map(x -> (k, v)))`.
pub fn dict_comprehension(
  _position: Int,
  _entry: Entry,
  _clauses: List[ForClause],
  _condition: Option[WrittenExpression],
) -> WrittenExpression
  ensures it.form is (WrittenApply { .. }) {
  apply(_position, core(_position, CoreDict), [list_comprehension(
    _position,
    entry_tuple(_entry),
    _clauses,
    _condition,
  )])
}

/// `[e for x in xs where c]`: `xs.filter(x -> c).map(x -> e)`; each clause
/// before the last is a `flat_map` over the rest.
pub fn list_comprehension(
  _position: Int,
  _element: WrittenExpression,
  _clauses: List[ForClause],
  _condition: Option[WrittenExpression],
) -> WrittenExpression {
  comprehension_from(_position, _element, _clauses, 0, _condition)
}

/// The clauses from `index` on, around the element.
fn comprehension_from(
  _position: Int,
  _element: WrittenExpression,
  _clauses: List[ForClause],
  _index: Int,
  _condition: Option[WrittenExpression],
) -> WrittenExpression
  decreases len(_clauses) - _index {
  match get(_clauses, _index) {
    None => _element,
    Some(clause) => if _index + 1 >= len(_clauses) {
      source := match _condition {
        Some(kept) => method_apply(
          _position,
          clause.iterable,
          "filter",
          [lambda_over(clause.pattern, kept)],
        ),
        None => clause.iterable,
      }
      method_apply(
        _position,
        source,
        "map",
        [lambda_over(clause.pattern, _element)],
      )
    } else {
      method_apply(
        _position,
        clause.iterable,
        "flat_map",
        [lambda_over(clause.pattern, comprehension_from(
          _position,
          _element,
          _clauses,
          _index + 1,
          _condition,
        ))],
      )
    },
  }
}

/// `base.method(values)`.
pub fn method_apply(
  _position: Int,
  _base: WrittenExpression,
  _method: String,
  _values: List[WrittenExpression],
) -> WrittenExpression
  ensures it.form is (WrittenApply { .. }) {
  apply(
    _position,
    expression(_position, WrittenMember { base: _base, name: _method }),
    _values,
  )
}

/// The lambda a comprehension's clause gives: `x -> body` for a name, and
/// for any other pattern a lambda that takes its parameter apart first.
pub fn lambda_over(
  _taken: WrittenPattern,
  _body: WrittenExpression,
) -> WrittenExpression
  ensures it.form is (WrittenLambda { .. }) {
  position := _taken.position
  match _taken.form {
    WrittenBinding { name: text, mutable: false } => expression(position, WrittenLambda {
      parameters: [lambda_parameter(position, text)],
      body: _body,
    }),
    _ => expression(position, WrittenLambda {
      parameters: [lambda_parameter(position, item_binder())],
      body: expression(
        _body.position,
        WrittenBlock {
          statements: [statement(position, WrittenBind {
            pattern: _taken,
            value: name(position, item_binder()),
          })],
          result: _body,
        },
      ),
    }),
  }
}

/// A lambda's parameter with no type.
fn lambda_parameter(_position: Int, _text: String) -> WrittenParameter {
  WrittenParameter {
    position: _position,
    name: _text,
    doc: [],
    comments: [],
    _type: None,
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
  _position: Int,
  _elements: List[WrittenExpression],
) -> WrittenExpression
  ensures it.form is (WrittenApply { .. }) {
  apply(
    _position,
    core(_position, CoreSet),
    [expression(_position, WrittenList { elements: _elements })],
  )
}

/// `f"{a} b"`: `concat([Display.text(a), " b"])`.
pub fn format_text(_position: Int, _pieces: List[FormatPiece]) -> WrittenExpression
  ensures it.form is (WrittenApply { .. }) {
  apply(
    _position,
    core(_position, CoreConcat),
    [expression(_position, WrittenList {
      elements: _pieces.map(piece -> piece_text(_position, piece)),
    })],
  )
}

/// The expression one part of an f-string gives: its text, or `Display.text`
/// of its value.
fn piece_text(_position: Int, _piece: FormatPiece) -> WrittenExpression {
  match _piece {
    TextPiece(text) => expression(_position, WrittenText { value: text }),
    ValuePiece(value) => apply(
      value.position,
      core(value.position, CoreDisplayText),
      [value],
    ),
  }
}

/// `value |> step` where the step holds no `_`: the value is the first
/// argument of the step's call, or the one argument of a step that is no
/// call.
pub fn pipe_into(
  _value: WrittenExpression,
  _step: WrittenExpression,
  _parenthesized: Bool,
) -> WrittenExpression
  ensures it.form is (WrittenApply { .. }) {
  match _step.form {
    WrittenApply { function, arguments } => if _parenthesized {
      apply(_step.position, _step, [_value])
    } else {
      expression(_step.position, WrittenApply {
        function,
        arguments: [bare_argument(_value)] + arguments,
      })
    },
    _ => apply(_step.position, _step, [_value]),
  }
}

/// `a, b: T = d`: one parameter for each name, with the group's type, mode
/// and default. The docs and comments go to the first.
pub fn grouped_parameters(
  _names: List[GroupedName],
  _doc: List[String],
  _comments: List[String],
  _declared: Option[WrittenExpression],
  _mode: ParameterMode,
  _default: Option[WrittenExpression],
) -> List[WrittenParameter]
  ensures len(it) == len(_names) {
  mut parameters: List[WrittenParameter] = []
  for grouped in _names {
    value := WrittenParameter {
        position: grouped.position,
        name: grouped.name,
        doc: if len(parameters) == 0 {
          _doc
        } else {
          []
        },
        comments: if len(parameters) == 0 {
          _comments
        } else {
          []
        },
        _type: _declared,
        mode: _mode,
        default: _default,
      }
    mut parameters.push(
      value,
    )
  }
  parameters
}

/// The home of a `requires` part that mentions these names: the one plain
/// parameter it is about, unless the function is a trait's method.
pub fn requires_home(
  _mentions: List[String],
  _parameters: List[WrittenParameter],
  _in_trait: Bool,
) -> ContractHome {
  (count, last) := mentioned_among(
    _mentions,
    _parameters.map(parameter -> parameter.name),
  )
  if count == 0 {
    SaysNothing
  } else if count > 1 || _in_trait || contains(_mentions, "it") {
    StaysContract
  } else {
    match get(_parameters, last) {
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
fn mentioned_among(_mentions: List[String], _names: List[String]) -> (Int, Int) {
  mut count := 0
  mut last := 0
  mut index := 0
  for candidate in _names {
    if contains(_mentions, candidate) {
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
  _mentions: List[String],
  _parameters: List[WrittenParameter],
  _result_names: List[String],
) -> ContractHome {
  (parameter_count, _) := mentioned_among(
    _mentions,
    _parameters.map(parameter -> parameter.name),
  )
  (result_count, last) := mentioned_among(_mentions, _result_names)
  whole := contains(_mentions, "it")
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
  _parameter: WrittenParameter,
  _predicate: WrittenExpression,
) -> WrittenParameter
  ensures it.name == _parameter.name {
  base := _parameter._type or {
    expression(_parameter.position, WrittenSelfType)
  }
  WrittenParameter {
    ..._parameter,
    _type: refined(base, _predicate),
  }
}

/// `T where p`; a type already refined takes `p` as one more condition.
pub fn refined(
  _base: WrittenExpression,
  _predicate: WrittenExpression,
) -> WrittenExpression
  ensures it.form is (WrittenRefinement { .. }) {
  match _base.form {
    WrittenRefinement { base: inner, predicate: earlier } => expression(
      _base.position,
      WrittenRefinement { base: inner, predicate: expression(
        earlier.position,
        WrittenAnd { left: earlier, right: _predicate },
      ) },
    ),
    _ => expression(_base.position, WrittenRefinement { base: _base, predicate: _predicate }),
  }
}

/// A tuple type with one more condition on its element at `index`.
pub fn refine_element(
  _result: WrittenExpression,
  _index: Int,
  _predicate: WrittenExpression,
) -> WrittenExpression {
  match _result.form {
    WrittenTupleType { elements } => {
      mut changed: List[WrittenExpression] = []
      for element in elements {
        if len(changed) == _index {
          mut changed.push(refined(element, _predicate))
        } else {
          mut changed.push(element)
        }
      }
      expression(
        _result.position,
        WrittenTupleType { elements: changed },
      )
    },
    _ => _result,
  }
}

/// A proof of one step: a block holding it.
pub fn step_proof(_step: WrittenStatement) -> WrittenExpression
  ensures (it.form == WrittenBlock { statements: [_step], result: None }) {
  expression(
    _step.position,
    WrittenBlock { statements: [_step], result: None },
  )
}

/// A handler's operand without braces, `x or d`: the block `{ d }`.
pub fn fallback_block(_value: WrittenExpression) -> WrittenExpression
  ensures (it.form == WrittenBlock { statements: [], result: Some(_value) }) {
  expression(
    _value.position,
    WrittenBlock { statements: [], result: _value },
  )
}

/// The parts of `x except { b }` or `x except e { b }`, when an expression is
/// the core form `handle_error` builds.
pub fn read_handle_error(_written: WrittenExpression) -> Option[HandledError]
  ensures match it {
    Some(parts) => handle_error(
      _written.position,
      parts.subject,
      parts.binder,
      parts.fallback,
    ) == _written,
    None => true,
  } {
  match _written.form {
    WrittenMatch { subject, arms, .. } => match get(arms, 1) {
      Some(second) => {
        binder := caught_name(second)
        if _written == handle_error(_written.position, subject, binder, second.body) {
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
  _position: Int,
  _subject: WrittenExpression,
  _binder: Option[String],
  _fallback: WrittenExpression,
) -> WrittenExpression
  ensures subject_of(it) == Some(_subject) {
  caught := match _binder {
    Some(text) => binding(_position, text),
    None => pattern(_position, WrittenWildcard),
  }
  two_arm_match(
    _position,
    _subject,
    unwrapping_arm(_position, CoreOk),
    arm(_position, core_pattern(_position, CoreErr, caught), _fallback),
  )
}

/// The name an arm's pattern `Err(name)` binds.
fn caught_name(_caught: WrittenArm) -> Option[String] {
  match _caught.pattern {
    Some(outer) => match outer.form {
      WrittenNamedPattern { arguments, .. } => match get(arguments, 0) {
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
pub fn read_compound_assignment(_written: WrittenStatementForm) -> Option[Compound]
  ensures match it {
    Some(parts) => compound_assignment(parts.marked, parts.place, parts.applied, parts.value) == _written,
    None => true,
  } {
  match _written {
    WrittenAssign { marked, place, value: assigned } => match assigned.form {
      WrittenOperator { operator: applied, operands } => match get(operands, 1) {
        Some(value) => if _written == compound_assignment(marked, place, applied, value) {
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
  _marked: Bool,
  _place: WrittenExpression,
  _applied: Operator,
  _value: WrittenExpression,
) -> WrittenStatementForm
  ensures (it == WrittenAssign {
    marked: _marked,
    place: _place,
    value: operator(_place.position, _applied, [_place, _value]),
  }) {
  WrittenAssign {
    marked: _marked,
    place: _place,
    value: operator(_place.position, _applied, [_place, _value]),
  }
}

/// SPEC.md 2.11 `sugar_pairs` for `x!`: reading what `propagate_error` built gives its parts back.
law propagate_error_reads_back(_position: Int, _subject: WrittenExpression)
  holds read_propagate_error(propagate_error(_position, _subject)) == Some(_subject)
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `x?`: reading what `propagate_none` built gives its parts back.
law propagate_none_reads_back(_position: Int, _subject: WrittenExpression)
  holds read_propagate_none(propagate_none(_position, _subject)) == Some(_subject)
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `x or { b }`: reading what `handle_none` built gives its parts back.
law handle_none_reads_back(_position: Int, _subject: WrittenExpression, _fallback: WrittenExpression)
  holds read_handle_none(handle_none(_position, _subject, _fallback)) == Some(HandledNone { subject: _subject, fallback: _fallback })
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `x except { b }` and `x except e { b }`: reading what `handle_error` built gives its parts back.
law handle_error_reads_back(_position: Int, _subject: WrittenExpression, _binder: Option[String], _fallback: WrittenExpression)
  holds read_handle_error(handle_error(_position, _subject, _binder, _fallback)) == Some(HandledError { subject: _subject, binder: _binder, fallback: _fallback })
  by {
    match _binder {
      _ => simplify,
    }
  }

/// SPEC.md 2.11 `sugar_pairs` for `place op= value`: reading what `compound_assignment` built gives its parts back.
law compound_assignment_reads_back(_marked: Bool, _place: WrittenExpression, _applied: Operator, _value: WrittenExpression)
  holds read_compound_assignment(compound_assignment(_marked, _place, _applied, _value)) == Some(Compound { marked: _marked, place: _place, applied: _applied, value: _value })
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `a != b`: reading what `not_equal` built gives its parts back.
law not_equal_reads_back(_position: Int, _left: WrittenExpression, _right: WrittenExpression)
  holds read_not_equal(not_equal(_position, _left, _right)) == Some(Sides { left: _left, right: _right })
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `T?`: reading what `option_type` built gives its parts back.
law option_type_reads_back(_position: Int, _inner: WrittenExpression)
  holds read_option_type(option_type(_position, _inner)) == Some(_inner)
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `[]T`: reading what `list_type` built gives its parts back.
law list_type_reads_back(_position: Int, _inner: WrittenExpression)
  holds read_list_type(list_type(_position, _inner)) == Some(_inner)
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `A ! E`: reading what `result_type` built gives its parts back.
law result_type_reads_back(_position: Int, _value: WrittenExpression, _error: WrittenExpression)
  holds read_result_type(result_type(_position, _value, _error)) == Some(Sides { left: _value, right: _error })
  by simplify

/// SPEC.md 2.11 `sugar_pairs` for `loop { … }`: reading what `endless_loop` built gives its parts back.
law endless_loop_reads_back(_position: Int, _body: WrittenExpression)
  holds read_endless_loop(endless_loop(_position, _body)) == Some(_body)
  by simplify

/// The subject of `x!`, when an expression is the core form `propagate_error`
/// builds.
pub fn read_propagate_error(
  _written: WrittenExpression,
) -> Option[WrittenExpression]
  ensures match it {
    Some(subject) => propagate_error(_written.position, subject) == _written,
    None => true,
  } {
  match _written.form {
    WrittenMatch { subject, .. } => if _written == propagate_error(_written.position, subject) {
      subject
    } else {
      None
    },
    _ => None,
  }
}

/// `x!`: `match x { Ok(v) => v, Err(e) => return Err(e) }`.
pub fn propagate_error(
  _position: Int,
  _subject: WrittenExpression,
) -> WrittenExpression
  ensures subject_of(it) == Some(_subject) {
  returned := expression(_position, WrittenReturn { value: apply(
    _position,
    core(_position, CoreErr),
    [name(_position, error_binder())],
  ) })
  two_arm_match(
    _position,
    _subject,
    unwrapping_arm(_position, CoreOk),
    arm(_position, core_pattern(
      _position,
      CoreErr,
      binding(_position, error_binder()),
    ), returned),
  )
}

/// The subject of `x?`, when an expression is the core form `propagate_none`
/// builds.
pub fn read_propagate_none(
  _written: WrittenExpression,
) -> Option[WrittenExpression]
  ensures match it {
    Some(subject) => propagate_none(_written.position, subject) == _written,
    None => true,
  } {
  match _written.form {
    WrittenMatch { subject, .. } => if _written == propagate_none(_written.position, subject) {
      subject
    } else {
      None
    },
    _ => None,
  }
}

/// `x?`: `match x { Some(v) => v, None => return None }`.
pub fn propagate_none(
  _position: Int,
  _subject: WrittenExpression,
) -> WrittenExpression
  ensures subject_of(it) == Some(_subject) {
  returned := expression(
    _position,
    WrittenReturn { value: core(_position, CoreNone) },
  )
  two_arm_match(
    _position,
    _subject,
    unwrapping_arm(_position, CoreSome),
    none_arm(_position, returned),
  )
}

/// The arm for core's `None`.
fn none_arm(_position: Int, _body: WrittenExpression) -> WrittenArm {
  arm(_position, pattern(
    _position,
    WrittenLiteralPattern { value: core(_position, CoreNone) },
  ), _body)
}

/// The parts of `x or { b }`, when an expression is the core form
/// `handle_none` builds.
pub fn read_handle_none(_written: WrittenExpression) -> Option[HandledNone]
  ensures match it {
    Some(parts) => handle_none(_written.position, parts.subject, parts.fallback) == _written,
    None => true,
  } {
  match _written.form {
    WrittenMatch { subject, arms, .. } => match get(arms, 1) {
      Some(second) => if _written == handle_none(_written.position, subject, second.body) {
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
  _position: Int,
  _subject: WrittenExpression,
  _fallback: WrittenExpression,
) -> WrittenExpression
  ensures subject_of(it) == Some(_subject) {
  two_arm_match(
    _position,
    _subject,
    unwrapping_arm(_position, CoreSome),
    none_arm(_position, _fallback),
  )
}

/// The sides of `a != b`, when an expression is the core form `not_equal`
/// builds.
pub fn read_not_equal(_written: WrittenExpression) -> Option[Sides]
  ensures match it {
    Some(sides) => not_equal(_written.position, sides.left, sides.right) == _written,
    None => true,
  } {
  match _written.form {
    WrittenNot { value } => match value.form {
      WrittenOperator { operands, .. } => match (get(operands, 0), get(operands, 1)) {
        (Some(left), Some(right)) => if _written == not_equal(_written.position, left, right) {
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
  _position: Int,
  _left: WrittenExpression,
  _right: WrittenExpression,
) -> WrittenExpression
  ensures (it.form == WrittenNot {
    value: operator(_position, OperatorEqual, [_left, _right]),
  }) {
  expression(_position, WrittenNot {
    value: operator(_position, OperatorEqual, [_left, _right]),
  })
}

/// The `T` of `T?`, when a type is the core form `option_type` builds.
pub fn read_option_type(_written: WrittenExpression) -> Option[WrittenExpression]
  ensures match it {
    Some(inner) => option_type(_written.position, inner) == _written,
    None => true,
  } {
  match _written.form {
    WrittenBracket { items, .. } => match get(items, 0) {
      Some(inner) => if _written == option_type(_written.position, inner) {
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
pub fn option_type(_position: Int, _inner: WrittenExpression) -> WrittenExpression
  ensures (it.form == WrittenBracket {
    base: core(_position, CoreOption),
    items: [_inner],
  }) {
  expression(_position, WrittenBracket {
    base: core(_position, CoreOption),
    items: [_inner],
  })
}

/// The `T` of `[]T`, when a type is the core form `list_type` builds.
pub fn read_list_type(_written: WrittenExpression) -> Option[WrittenExpression]
  ensures match it {
    Some(inner) => list_type(_written.position, inner) == _written,
    None => true,
  } {
  match _written.form {
    WrittenBracket { items, .. } => match get(items, 0) {
      Some(inner) => if _written == list_type(_written.position, inner) {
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
pub fn list_type(_position: Int, _inner: WrittenExpression) -> WrittenExpression
  ensures (it.form == WrittenBracket { base: core(_position, CoreList), items: [_inner] }) {
  expression(
    _position,
    WrittenBracket {
      base: core(_position, CoreList),
      items: [_inner],
    },
  )
}

/// The `A` and `E` of `A ! E`, when a type is the core form `result_type`
/// builds.
pub fn read_result_type(_written: WrittenExpression) -> Option[Sides]
  ensures match it {
    Some(sides) => result_type(_written.position, sides.left, sides.right) == _written,
    None => true,
  } {
  match _written.form {
    WrittenBracket { items, .. } => match (get(items, 0), get(items, 1)) {
      (Some(left), Some(right)) => if _written == result_type(_written.position, left, right) {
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
  _position: Int,
  _value: WrittenExpression,
  _error: WrittenExpression,
) -> WrittenExpression
  ensures (it.form == WrittenBracket {
    base: core(_position, CoreResult),
    items: [_value, _error],
  }) {
  expression(_position, WrittenBracket {
    base: core(_position, CoreResult),
    items: [_value, _error],
  })
}

/// The body of `loop { … }`, when a statement is the core form `endless_loop`
/// builds.
pub fn read_endless_loop(
  _written: WrittenStatementForm,
) -> Option[WrittenExpression]
  ensures match it {
    Some(body) => match _written {
      WrittenWhile { condition, .. } => endless_loop(condition.position, body) == _written,
      _ => false,
    },
    None => true,
  } {
  match _written {
    WrittenWhile { condition, body, .. } => if _written == endless_loop(condition.position, body) {
      body
    } else {
      None
    },
    _ => None,
  }
}

/// `loop { … }`: a `while` whose condition is `true`.
pub fn endless_loop(
  _position: Int,
  _body: WrittenExpression,
) -> WrittenStatementForm
  ensures (it == WrittenWhile {
    condition: core(_position, CoreTrue),
    invariants: [],
    _decreases: [],
    body: _body,
  }) {
  WrittenWhile {
    condition: core(_position, CoreTrue),
    invariants: [],
    _decreases: [],
    body: _body,
  }
}
