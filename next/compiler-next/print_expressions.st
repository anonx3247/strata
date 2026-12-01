//! The printed form of every expression, type, pattern and statement of the stored tree (SPEC.md sections 2.4 to 2.9, read from core form to text).

use tree

use sugar_readers

use tree.{
  Target,
  Static,
  Key,
  Expression,
  Integer,
  Decimal,
  Text,
  Local,
  Global,
  SelfType,
  Call,
  Lambda,
  Construct,
  RecordLiteral,
  Tuple,
  ListLiteral,
  FieldAccess,
  TupleElement,
  Block,
  If,
  Match,
  Return,
  Break,
  Continue,
  And,
  Or,
  Implies,
  Iff,
  Not,
  Is,
  Scope,
  Spawn,
  Await,
  Select,
  Race,
  Arena,
  Frozen,
  It,
  Move,
  SelfValue,
  Mock,
  Old,
  Comptime,
  RecordType,
  TupleType,
  Named,
  Atom,
  SumType,
  FunctionType,
  Refinement,
  TypeApplication,
  Hole,
  Parameter,
  ParameterMode,
  Plain,
  Mutable,
  Capability,
  AtComptime,
  FieldValue,
  Field,
  Statement,
  Bind,
  Assign,
  While,
  For,
  Assert,
  Evaluate,
  Simplify,
  Fact,
  Unfold,
  Witness,
  Assume,
  Lemma,
  Calc,
  Decide,
  Pattern,
  Wildcard,
  Binding,
  LiteralPattern,
  NamedPattern,
  RecordPattern,
  ListPattern,
  TuplePattern,
  TypeTest,
  Alternatives,
  FieldPattern,
  Arithmetic,
  Nonlinear,
  Bits,
  Compute,
  Auto,
  DoesNothing,
  Ghost,
  Generated,
  Debug,
}

use walk.{ParameterNode, FieldNode, SelectArmNode, RaceArmNode, size}

use layout.{
  Document,
  Words,
  Sequence,
  Group,
  Nested,
  Forced,
  AtMargin,
  listed,
  spaced_listed,
  braced_lines,
  joined,
  render,
  flat_width,
  code_points,
  code_point_text,
  Line,
}

use lex.{render_number, render_decimal, render_string}

use print_scope.{
  mentions_kept,
  mentions_unnamed,
  writing_as,
  Settings,
  Site,
  closed_type,
  is_closed,
  with_returns,
  signature_of,
  name_of_key,
  name_of_id,
  written_name,
  is_core,
  is_core_global,
  local_name,
  binder_name,
  docs_of,
  has_name,
  comments_of,
  expression_size,
  declared_without_parameters,
}

use sugar_readers.{
  Placed,
  PlacedArm,
  NamedArgument,
  NamedCallee,
  ValueCallee,
  NamedBinder,
  PatternBinder,
  FormatPiece,
  TextPiece,
  ValuePiece,
  FallbackBlock,
  FallbackArms,
  FallbackSomeArms,
  Reading,
  PlainForm,
  Infix,
  PrefixSign,
  Compared,
  Indexed,
  RangeTo,
  RangeFrom,
  Called,
  Propagated,
  Handled,
  Formatted,
  DictLiteral,
  SetLiteral,
  Comprehension,
  Piped,
  placed,
  node_index,
  pattern_size,
  statement_size,
  placed_in_order,
  placed_arms,
  read,
  level_of,
  takes_postfix,
  starts_marked,
  is_tight,
  is_unit,
  is_positional,
  read_index_set,
  operator_sign,
  named_key,
}

use world.{
  Type,
  TypeNamed,
  TypeGeneric,
  TypeTuple,
  TypeSum,
  TypeRecord,
  TypeFunction,
  TypeRefined,
  FieldInfo,
  DistinctShape,
  SumShape,
  WrapperPayload,
  TuplePayload,
  TupleShape,
  unrefined,
  substitute,
  fields_of,
}

use types.{empty_solver, fits_without_change, as_sum}

use builtin_keys.{is_number}

/// Where an expression stands, for what its place changes in how it is
/// written.
pub type Place = {
  // between a keyword and its block: a `{` would start the block
  pub head: Bool,
  // a place that holds a type
  pub in_type: Bool,
  // inside a refinement's predicate: `it` is the value refined
  pub refined: Bool,
  // a pipe may be written here
  pub chained: Bool,
  // inside a proof
  pub proof: Bool,
  // an argument of a call: a lambda's parameter types come from the callee
  pub argument: Bool,
  // no `(e: T)` is written around the expression itself, under the setting
  // that writes every type: a pattern's literal, a constant's value
  pub untyped: Bool,
  // the type the place expects, when it is known and closed: a constructor
  // inference puts back there is left out
  pub expected: Option[Type],
}

/// The two operands of an infix form, when an expression is written as one.
type InfixParts = { symbol: String, level: Int, left: Placed, right: Placed }

/// A lambda's or a function type's parameters, each placed.
pub type PlacedParameter = { pub parameter: Parameter, pub start: Int }

/// A record type's field with its docs above it and its comments at the end
/// of its line.
pub type FieldLine = { pub written: Document, pub lined: Bool }

/// Fields and the index of the first node of the first of them.
type LaterFields = { fields: List[Field], start: Int }

/// A place read back from the statements it is assigned through, as its
/// text, and the value assigned.
type PlaceRead = { place: String, value: Placed, steps: Int }

/// An operand looser than its place takes is written in parentheses
/// (SPEC.md section 2.5).
law looser_operand_is_parenthesized(
  _site: Site,
  _part: Placed,
  _place: Place,
  _limit: Int,
)
  requires (!_place.in_type) && (!_site.settings.types) && (_place.expected == None) && (level_of(read(_site, _part, _place.chained), _part.written) > _limit)
  holds operand(_site, _part, _place, _limit) == parenthesized(written_form(
    _site,
    _part,
    inside(_place),
    read(_site, _part, _place.chained),
  ))

/// An expression as an operand of a form that takes operands up to
/// `limit`: in parentheses when its own level is looser.
pub fn operand(_site: Site, _part: Placed, _place: Place, _limit: Int) -> Document
  ensures !_place.in_type
    && !_site.settings.types
    && _place.expected == None
    && level_of(read(_site, _part, _place.chained), _part.written) > _limit ==> it == parenthesized(written_form(
    _site,
    _part,
    inside(_place),
    read(_site, _part, _place.chained),
  ))
  ensures !_place.in_type
    && !_site.settings.types
    && !_place.head
    && _place.expected == None
    && level_of(read(_site, _part, _place.chained), _part.written) <= _limit ==> it == written_form(_site, _part, _place, read(_site, _part, _place.chained)) {
  if _place.in_type {
    return type_operand(_site, _part, _place, 5)
  }
  match (_place.expected, _part.written.form) {
    (Some(wanted), Construct { named, value }) => if constructor_left_out(_site, wanted, named, value) {
      return operand(
        _site,
        placed(value, _part.start),
        Place { ..._place, expected: None },
        _limit,
      )
    },
    _ => (),
  }
  reading := read(_site, _part, _place.chained)
  level := level_of(reading, _part.written)
  typed := typed_form(_site, _part, _place)
  match typed {
    Some(annotated) => return annotated,
    None => (),
  }
  if level > _limit
    || _place.head && opens_with_brace(reading, _part.written) {
    return parenthesized(written_form(_site, _part, inside(_place), reading))
  }
  written_form(_site, _part, _place, reading)
}

/// A document between parentheses.
fn parenthesized(_inner: Document) -> Document {
  Sequence([Words("("), _inner, Words(")")])
}

/// The written form of an expression read as `reading`.
fn written_form(
  _site: Site,
  _part: Placed,
  _place: Place,
  _reading: Reading,
) -> Document {
  match _reading {
    PlainForm => plain_form(_site, _part, _place),
    Infix { symbol, level, left, right } => infix_form(_site, _place, symbol, level, left, right),
    PrefixSign { symbol, value } => Sequence([Words(symbol), operand(
      _site,
      value,
      Place { ...of_operand(_place), untyped: is_literal(value.written) },
      4,
    )]),
    Compared { operands, symbols } => {
      mut parts: List[Document] = []
      mut index := 0
      for item in operands {
        if index > 0 {
          parts += [Words(" " + (get(symbols, index - 1) or "==") + " ")]
        }
        mut parts.push(infix_operand(_site, item, of_operand(_place), 12))
        index += 1
      }
      Sequence(parts)
    },
    Indexed { base, keys } => Sequence([postfix_base(_site, base, _place), listed(
      "[",
      keys.map(key -> expression(_site, key, inside(_place))),
      "]",
    )]),
    RangeTo { end } => Sequence(
      [Words(".."), operand(_site, end, of_operand(_place), 10)],
    ),
    RangeFrom { begin } => Sequence(
      [operand(_site, begin, of_operand(_place), 10), Words("..")],
    ),
    Called { callee, receiver, marked, arguments } => {
      mut parts: List[Document] = []
      if marked {
        mut parts.push(Words("mut "))
      }
      match receiver {
        Some(base) => {
          mut parts.push(postfix_base(_site, base, _place))
          match callee {
            NamedCallee(name) => mut parts.push(Words("." + name)),
            ValueCallee(_) => (),
          }
        },
        None => match callee {
          NamedCallee(name) => mut parts.push(Words(name)),
          ValueCallee(function) => mut parts.push(postfix_base(_site, function, _place)),
        },
      }
      mut parts.push(arguments_form(_site, arguments, _place))
      Sequence(parts)
    },
    Propagated { subject, sign, .. } => Sequence([handler_subject(_site, subject, _place), Words(sign)]),
    Handled { subject, keyword, binder, fallback, .. } => {
      mut parts: List[Document] = [
        handler_subject(_site, subject, _place),
        Words(" " + keyword + " "),
      ]
      match fallback {
        FallbackBlock(body) => match binder {
          Some(name) => {
            mut parts.push(Words(name + " "))
            mut parts.push(
              block_form(
                _site,
                body,
                expecting(inside(_place), _place.expected),
                false,
              ),
            )
          },
          None => match tight_fallback(_site, body) {
            Some(tight) => mut parts.push(
              written_form(
                _site,
                tight,
                of_operand(_place),
                read(_site, tight, false),
              ),
            ),
            None => mut parts.push(
              block_form(
                _site,
                body,
                expecting(inside(_place), _place.expected),
                false,
              ),
            ),
          },
        },
        FallbackArms(arms) => mut parts.push(
          braced_lines(arms.map(
            arm -> arm_form(
              _site,
              arm,
              expecting(inside(_place), _place.expected),
            ),
          )),
        ),
        FallbackSomeArms(arms) => mut parts.push(
          braced_lines(
            arms.map(arm -> arm_form(_site, arm, inside(_place))),
          ),
        ),
      }
      Sequence(parts)
    },
    Formatted { pieces } => formatted_form(_site, _part, _place, pieces),
    DictLiteral { entries } => Sequence([Words("Dict "), spaced_listed(
      "{",
      entries.map(entry -> entry_form(_site, entry, _place)),
      "}",
    )]),
    SetLiteral { elements } => Sequence([Words("Set "), spaced_listed("{", elements.map(
      element -> expression(_site, element, inside(_place)),
    ), "}")]),
    Comprehension { element, clauses, condition, of_dict } => {
      mut parts: List[Document] = []
      if of_dict {
        mut parts.push(Words("Dict { "))
        mut parts.push(entry_form(_site, element, _place))
      } else {
        mut parts.push(Words("["))
        mut parts.push(operand(_site, element, inside(_place), 17))
      }
      for clause in clauses {
        mut parts.push(Words(" for "))
        match clause.binder {
          NamedBinder(name) => mut parts.push(Words(name)),
          PatternBinder(taken) => mut parts.push(
            pattern_form(_site, taken.pattern, taken.start, false),
          ),
        }
        mut parts.push(Words(" in "))
        mut parts.push(
          operand(
            _site,
            clause.iterable,
            Place { ...inside(_place), chained: false },
            17,
          ),
        )
      }
      match condition {
        Some(kept) => {
          mut parts.push(Words(" where "))
          mut parts.push(
            operand(
              _site,
              kept,
              Place { ...inside(_place), chained: false },
              17,
            ),
          )
        },
        None => (),
      }
      if of_dict {
        mut parts.push(Words(" }"))
      } else {
        mut parts.push(Words("]"))
      }
      Sequence(parts)
    },
    Piped { first, steps } => {
      mut rest: List[Document] = []
      for step in steps {
        mut rest.push(Line(" "))
        mut rest.push(Words("|> " + step.name))
        if len(step.arguments) > 0 {
          mut rest.push(arguments_form(_site, step.arguments, _place))
        }
      }
      Group(Sequence([
        operand(_site, first, of_operand(_place), 11),
        Nested(Sequence(rest)),
      ]))
    },
  }
}

/// An expression written from its node alone.
fn plain_form(_site: Site, _part: Placed, _place: Place) -> Document {
  match _part.written.form {
    Integer { value } => Words(render_number(value)),
    Decimal { digits, exponent } => Words(render_decimal(digits, exponent)),
    Text { value } => Words(string_form(_site, value)),
    Local { binder } => Words(binder_name(_site, binder)),
    Global { key } => Words(global_text(_site, key)),
    SelfType => Words("Self"),
    It => Words(if _site.it_is_self && !_place.refined {
      "self"
    } else {
      "it"
    }),
    Call { .. } => match sugar_readers.read_call(_site, _part) {
      Some(reading) => written_form(_site, _part, _place, reading),
      None => Words("?"),
    },
    Lambda { parameters, body } => lambda_form(_site, _part, _place, parameters, body),
    Construct { named, value } => {
      name := written_name(_site, named)
      content := placed(value, _part.start)
      match value.form {
        RecordLiteral { base, fields } => Sequence([Words(name + " "), record_literal_form(
          _site,
          content,
          _place,
          base,
          fields,
          named,
        )]),
        Tuple { elements } => if len(elements) >= 2 && holds_tuple(_site, named) {
          Sequence([
            Words(name),
            listed("(", placed_in_order(elements, _part.start).map(
              element -> expression(_site, element, inside(_place)),
            ), ")"),
          ])
        } else {
          Sequence([
            Words(name + "("),
            expression(_site, content, inside(_place)),
            Words(")"),
          ])
        },
        _ => Sequence([Words(name), listed("(", [operand(
          _site,
          content,
          Place { ...inside(_place), chained: false, argument: true },
          18,
        )], ")")]),
      }
    },
    RecordLiteral { base, fields } => record_literal_form(_site, _part, _place, base, fields, None),
    Tuple { elements } => listed("(", placed_in_order(elements, _part.start).map(
      element -> expression(_site, element, inside(_place)),
    ), ")"),
    ListLiteral { elements } => listed("[", placed_in_order(elements, _part.start).map(
      element -> expression(
        _site,
        element,
        expecting(inside(_place), element_type(_site, _place.expected)),
      ),
    ), "]"),
    FieldAccess { record, field } => Sequence([
      postfix_base(_site, placed(record, _part.start), _place),
      Words("." + field_name(_site, field)),
    ]),
    TupleElement { tuple, index } => {
      match tuple.form {
        It => if !_place.refined {
          match get(_site.results, index) {
            Some(name) => return Words(name),
            None => (),
          }
        },
        _ => (),
      }
      base := match tuple.form {
        TupleElement { .. } => parenthesized(
          expression(_site, placed(tuple, _part.start), inside(_place)),
        ),
        _ => postfix_base(_site, placed(tuple, _part.start), _place),
      }
      Sequence([base, Words(f".{index}")])
    },
    Block { .. } => element_argument_form(_site, _part, _place) or {
      block_form(_site, _part, _place, true)
    },
    If { condition, then, otherwise } => if_form(_site, _part, _place, condition, then, otherwise),
    Match { subject, name, arms } => {
      mut head: List[Document] = [Words("match "), operand(
        _site,
        placed(subject, _part.start),
        before_block(of_operand(_place)),
        17,
      )]
      mut next := _part.start + expression_size(subject)
      match name {
        Some(binder) => {
          mut head.push(Words(" as " + binder_name(_site, next)))
          next += pattern_size(binder)
        },
        None => (),
      }
      mut head.push(Words(" "))
      mut head.push(
        braced_lines(placed_arms(arms, next).map(
          arm -> arm_form(
            _site,
            arm,
            expecting(inside(_place), _place.expected),
          ),
        )),
      )
      Sequence(head)
    },
    Return { value } => if is_unit(value) {
      Words("return")
    } else {
      Sequence([
        Words("return "),
        operand(_site, placed(value, _part.start), Place {
          ..._place,
          chained: true,
          argument: false,
          expected: _site.returns,
        }, 18),
      ])
    },
    Break { loops } => {
      mut text := "break"
      mut left := loops - 1
      while left > 0 {
        text += " break"
        left -= 1
      }
      Words(text)
    },
    Continue => Words("continue"),
    And { left, right } => infix_form(
      _site,
      _place,
      "&&",
      14,
      placed(left, _part.start),
      placed(right, _part.start + expression_size(left)),
    ),
    Or { left, right } => infix_form(
      _site,
      _place,
      "||",
      15,
      placed(left, _part.start),
      placed(right, _part.start + expression_size(left)),
    ),
    Implies { left, right } => infix_form(
      _site,
      _place,
      "==>",
      16,
      placed(left, _part.start),
      placed(right, _part.start + expression_size(left)),
    ),
    Iff { left, right } => infix_form(
      _site,
      _place,
      "<=>",
      17,
      placed(left, _part.start),
      placed(right, _part.start + expression_size(left)),
    ),
    Not { value } => Sequence([
      Words("!"),
      operand(_site, placed(value, _part.start), of_operand(_place), 4),
    ]),
    Is { subject, pattern } => Sequence([operand(
      _site,
      placed(subject, _part.start),
      of_operand(_place),
      12,
    ), Words(" is "), pattern_form(
      _site,
      pattern,
      _part.start + expression_size(subject),
      _place.head,
    )]),
    Scope { body } => Sequence([
      Words("scope "),
      block_form(
        _site,
        placed(body, _part.start),
        inside(_place),
        true,
      ),
    ]),
    Spawn { _supervised: supervised_, stack, on, task } => {
      mut options: List[Document] = []
      mut next := _part.start
      match stack {
        Some(given) => {
          mut options.push(
            Sequence([
              Words("stack: "),
              expression(_site, placed(given, next), inside(_place)),
            ]),
          )
          next += expression_size(given)
        },
        None => (),
      }
      match on {
        Some(given) => {
          mut options.push(
            Sequence([
              Words("on: "),
              expression(_site, placed(given, next), inside(_place)),
            ]),
          )
          next += expression_size(given)
        },
        None => (),
      }
      mut parts: List[Document] = []
      if supervised_ {
        mut parts.push(Words("supervised "))
      }
      mut parts.push(Words("spawn"))
      if len(options) > 0 {
        mut parts.push(listed("(", options, ")"))
      }
      mut parts.push(Words(" "))
      spawned_task := operand(
        _site,
        placed(task, next),
        Place { ..._place, argument: false, untyped: true, expected: None },
        18,
      )
      mut parts.push(spawned_task)
      Sequence(parts)
    },
    Await { tasks } => Sequence([
      Words("await "),
      operand(_site, placed(tasks, _part.start), of_operand(_place), 2),
    ]),
    Select { arms } => {
      mut lines: List[Document] = []
      mut next := _part.start
      for arm in arms {
        mut line: List[Document] = [operand(
          _site,
          placed(arm.operation, next),
          of_operand(inside(_place)),
          17,
        )]
        mut body_start := next + expression_size(arm.operation)
        match arm.binding {
          Some(bound) => {
            mut line.push(Words(" as "))
            mut line.push(pattern_form(_site, bound, body_start, false))
            body_start += pattern_size(bound)
          },
          None => (),
        }
        mut line.push(Words(" => "))
        mut line.push(
          expression(
            _site,
            placed(arm.body, body_start),
            inside(_place),
          ),
        )
        mut line.push(Words(","))
        mut lines.push(Sequence(line))
        next += size(SelectArmNode(arm))
      }
      Sequence([Words("select "), braced_lines(lines)])
    },
    Race { arms } => {
      mut lines: List[Document] = []
      mut next := _part.start
      for arm in arms {
        mut line: List[Document] = []
        if arm._supervised {
          mut line.push(Words("supervised "))
        }
        mut line.push(
          operand(
            _site,
            placed(arm.task, next),
            of_operand(inside(_place)),
            17,
          ),
        )
        mut body_start := next + expression_size(arm.task)
        match arm.binding {
          Some(bound) => {
            mut line.push(Words(" as "))
            mut line.push(pattern_form(_site, bound, body_start, false))
            body_start += pattern_size(bound)
          },
          None => (),
        }
        mut line.push(Words(" => "))
        mut line.push(
          expression(
            _site,
            placed(arm.body, body_start),
            inside(_place),
          ),
        )
        mut line.push(Words(","))
        mut lines.push(Sequence(line))
        next += size(RaceArmNode(arm))
      }
      Sequence([Words("race "), braced_lines(lines)])
    },
    Arena { body } => Sequence([
      Words("arena "),
      block_form(
        _site,
        placed(body, _part.start),
        inside(_place),
        true,
      ),
    ]),
    Frozen { value, body, .. } => Sequence([Words("frozen "), operand(
      _site,
      placed(value, _part.start),
      before_block(of_operand(_place)),
      17,
    ), Words(" as " + binder_name(_site, _part.start + expression_size(value)) + " "), block_form(
      _site,
      placed(body, _part.start + expression_size(value) + 1),
      inside(_place),
      true,
    )]),
    Move { value } => Sequence([Words("move "), operand(
      _site,
      placed(value, _part.start),
      of_operand(_place),
      4,
    )]),
    SelfValue => Words("self"),
    Mock { mocked, behaviour } => Sequence([Words("mock "), type_operand(
      _site,
      placed(mocked, _part.start),
      of_type(_place),
      0,
    ), Words(match behaviour {
      DoesNothing => "",
      Ghost => " with Ghost",
      Generated => " with Generated",
    })]),
    Old { value } => Sequence([
      Words("old "),
      operand(_site, placed(value, _part.start), of_operand(_place), 2),
    ]),
    Comptime { value } => Sequence([
      Words("comptime "),
      operand(_site, placed(value, _part.start), of_operand(_place), 2),
    ]),
    Hole { choices } => hole_form(_site, _part, _place, choices),
    _ => type_form(_site, _part, of_type(_place), false),
  }
}

/// A string literal: raw when the reader asks and it can be, else plain.
fn string_form(_site: Site, _value: String) -> String {
  if _site.settings.raw_strings && can_be_raw(_value) {
    "r\"" + _value + "\""
  } else {
    render_string(_value)
  }
}

/// Whether a raw string can hold a value, and says more than a plain one:
/// it holds a backslash, and no quote or control character.
fn can_be_raw(_value: String) -> Bool {
  mut has_backslash := false
  for index in 0..byte_len(_value) {
    byte := Int(byte_at(_value, index))
    if byte == 34 || byte < 32 || byte == 127 {
      return false
    }
    if byte == 92 {
      has_backslash = true
    }
  }
  has_backslash
}

/// A use of a definition by its name; core's atoms `True` and `False` are
/// written `true` and `false`.
fn global_text(_site: Site, _key: Key) -> String {
  if is_core(_site, _key, "True") {
    "true"
  } else if is_core(_site, _key, "False") {
    "false"
  } else {
    written_name(_site, _key)
  }
}

/// A lambda: `x -> body`, or `(a, b) -> body`; its parameters' types are
/// written unless it is an argument, where the callee gives them.
fn lambda_form(
  _site: Site,
  _part: Placed,
  _place: Place,
  _parameters: List[Parameter],
  _body: Expression,
) -> Document {
  listed_parameters := placed_parameters(_parameters, _part.start)
  mut body_start := _part.start
  mut written: List[Document] = []
  mut bare := len(_parameters) == 1
  for item in listed_parameters {
    name := binder_name(_site, parameter_index(item))
    if _place.argument && !_site.settings.types {
      mut written.push(Words(mode_mark(item.parameter.mode) + name))
    } else {
      bare = false
      mut written.push(
        Sequence([
          Words(mode_mark(item.parameter.mode) + name + ": "),
          type_document(
            _site,
            placed(item.parameter._type, item.start),
            inside(_place),
          ),
        ]),
      )
    }
    if item.parameter.mode != Plain {
      bare = false
    }
    body_start = item.start + size(ParameterNode(item.parameter))
  }
  head := if bare {
    Sequence(written)
  } else {
    listed("(", written, ")")
  }
  Sequence([head, Words(" -> "), operand(
    with_returns(_site, None),
    placed(_body, body_start),
    Place {
      ..._place,
      in_type: false,
      chained: true,
      argument: false,
      expected: None,
    },
    18,
  )])
}

/// Parameters that follow one another, each placed after the one before.
pub fn placed_parameters(
  _parameters: List[Parameter],
  _start: Int,
) -> List[PlacedParameter] {
  mut parts: List[PlacedParameter] = []
  mut next := _start
  for parameter in _parameters {
    mut parts.push(PlacedParameter { parameter, start: next })
    next += size(ParameterNode(parameter))
  }
  parts
}

/// The index of a placed parameter's own node.
pub fn parameter_index(_part: PlacedParameter) -> Int {
  _part.start + size(ParameterNode(_part.parameter)) - 1
}

/// The mark a parameter's mode is written as.
pub fn mode_mark(_mode: ParameterMode) -> String {
  match _mode {
    Plain => "",
    Mutable => "mut ",
    Capability => "cap ",
    AtComptime => "comptime ",
  }
}

/// A type in a place that holds one.
pub fn type_document(_site: Site, _part: Placed, _place: Place) -> Document {
  type_operand(_site, _part, of_type(_place), 5)
}

/// A type as a part of a type that takes parts up to `limit`: in
/// parentheses when its own level is looser.
pub fn type_operand(
  _site: Site,
  _part: Placed,
  _place: Place,
  _limit: Int,
) -> Document {
  if type_level(_site, _part.written) > _limit {
    parenthesized(
      type_form(_site, _part, Place { ..._place, head: false }, false),
    )
  } else {
    type_form(_site, _part, _place, false)
  }
}

/// The level of a type's written form (SPEC.md section 2.4): 0 an atom, 1
/// `T?`, 2 `[]T`, 3 a sum, 4 `A ! E`, 5 a form that runs as far to the right
/// as it can.
pub fn type_level(_site: Site, _written: Expression) -> Int
  ensures 0 <= it && it <= 5 {
  match _written.form {
    Refinement { .. } => 5,
    FunctionType { .. } => 5,
    SumType { .. } => 3,
    TypeApplication { generic, arguments } => match short_notation(_site, generic, arguments) {
      1 => 1,
      2 => 2,
      3 => 4,
      _ => 0,
    },
    _ => 0,
  }
}

/// The short notation a type application is written in under the reader's
/// settings: 1 `T?`, 2 `[]T`, 3 `A ! E`, 0 none.
fn short_notation(
  _site: Site,
  _generic: Expression,
  _arguments: List[Expression],
) -> Int {
  if _site.settings.core {
    0
  } else if _site.settings.short_option
    && len(_arguments) == 1
    && is_core_global(_site, _generic, "Option") {
    1
  } else if _site.settings.short_list
    && len(_arguments) == 1
    && is_core_global(_site, _generic, "List") {
    2
  } else if _site.settings.short_result
    && len(_arguments) == 2
    && is_core_global(_site, _generic, "Result") {
    3
  } else {
    0
  }
}

/// A type's written form. `value` says it is the whole value of a type
/// definition, where a sum that declares members starts on a new line.
pub fn type_form(_site: Site, _part: Placed, _place: Place, _value: Bool) -> Document {
  match _part.written.form {
    RecordType { fields, open } => {
      written := fields_form(_site, fields, open, _part.start, _place, _value)
      if _place.head {
        parenthesized(written)
      } else {
        written
      }
    },
    TupleType { elements } => listed("(", placed_in_order(elements, _part.start).map(
      element -> type_document(_site, element, inside(_place)),
    ), ")"),
    Named { .. } => member_form(_site, _part, _place, 0, true),
    Atom { .. } => member_form(_site, _part, _place, 0, true),
    SumType { members } => {
      parts := placed_in_order(members, _part.start)
      if declares_members(members) {
        shared := shared_fields(members)
        mut lines: List[Document] = []
        mut position := 0
        for member in parts {
          position += 1
          lines += [Forced, member_form(
            _site,
            member,
            Place { ..._place, head: false },
            shared,
            position == len(parts),
          )]
        }
        if shared > 0 {
          match get(parts, 0) {
            Some(first) => match first.written.form {
              Named { inner, .. } => match inner.form {
                RecordType { fields, .. } => {
                  lines += [Forced, Words("with "), fields_form(
                    _site,
                    fields_before(fields, shared),
                    false,
                    first.start,
                    Place { ..._place, head: false },
                    true,
                  )]
                },
                _ => (),
              },
              _ => (),
            },
            None => (),
          }
        }
        return Nested(Sequence(lines))
      }
      mut rest: List[Document] = []
      mut index := 0
      for member in parts {
        if index > 0 {
          rest += [Line(" "), Words("| ")]
        }
        mut rest.push(type_operand(_site, member, _place, 2))
        index += 1
      }
      if len(members) == 0 {
        return Words("Never")
      }
      Group(Nested(Sequence(rest)))
    },
    FunctionType { parameters, result } => {
      listed_parameters := placed_parameters(parameters, _part.start)
      mut result_start := _part.start
      for item in listed_parameters {
        result_start = item.start + size(ParameterNode(item.parameter))
      }
      Sequence([
        listed("(", listed_parameters.map(
          item -> function_type_parameter(_site, item, _place),
        ), ")"),
        Words(" -> "),
        type_operand(_site, placed(result, result_start), _place, 5),
      ])
    },
    Refinement { base, predicate } => Sequence([match base.form {
      RecordType { fields, open } => if _value {
        fields_form(_site, fields, open, _part.start, _place, true)
      } else {
        type_operand(_site, placed(base, _part.start), _place, 0)
      },
      _ => type_operand(_site, placed(base, _part.start), _place, 0),
    }, Words(" where "), operand(
      _site,
      placed(predicate, _part.start + expression_size(base)),
      Place {
        ..._place,
        in_type: false,
        refined: true,
        chained: false,
        argument: false,
      },
      17,
    )]),
    TypeApplication { generic, arguments } => {
      listed_arguments := placed_in_order(
        arguments,
        _part.start + expression_size(generic),
      )
      notation := if _place.in_type {
        short_notation(_site, generic, arguments)
      } else {
        0
      }
      match (notation, get(listed_arguments, 0), get(listed_arguments, 1)) {
        (1, Some(inner), _) => Sequence([type_operand(_site, inner, _place, 1), Words("?")]),
        (2, Some(inner), _) => Sequence([Words("[]"), type_operand(_site, inner, _place, 2)]),
        (3, Some(value_type), Some(error_type)) => Sequence([
          type_operand(_site, value_type, _place, 3),
          Words(" ! "),
          type_operand(_site, error_type, _place, 3),
        ]),
        _ => Sequence([
          type_operand(_site, placed(generic, _part.start), _place, 0),
          listed("[", listed_arguments.map(
            argument -> type_argument(_site, argument, _place),
          ), "]"),
        ]),
      }
    },
    Local { binder } => Words(binder_name(_site, binder)),
    Global { key } => Words(written_name(_site, key)),
    SelfType => Words("Self"),
    _ => operand(_site, _part, Place { ..._place, in_type: false }, 17),
  }
}

/// Fields between braces; `pub` is written for the fields a type
/// definition declares, never in a structural record type; a field's
/// comments stand on the lines after it, where the parser reads them as
/// its own; one per line when any has a doc or a comment, the
/// comment after the field's comma.
pub fn fields_form(
  _site: Site,
  _fields: List[Field],
  _open: Bool,
  _start: Int,
  _place: Place,
  _declared: Bool,
) -> Document {
  mut items: List[Document] = []
  mut lined := false
  mut next := _start
  mut commented: List[Document] = []
  for field in _fields {
    line := field_line(_site, field, next, _place, _declared)
    index := next + size(FieldNode(field)) - 1
    mut items.push(line.written)
    comments := comments_of(_site, index)
    mut commented.push(match get(comments, 0) {
      Some(only) => if len(comments) == 1 {
        Sequence([line.written, Words(", " + marked_line("//", only))])
      } else {
        Sequence(comment_lines(comments) + [line.written, Words(",")])
      },
      None => Sequence([line.written, Words(",")]),
    })
    if line.lined {
      lined = true
    }
    next += size(FieldNode(field))
  }
  if _open {
    mut items.push(Words(".."))
    mut commented.push(Words(".."))
  }
  if lined {
    braced_lines(commented)
  } else {
    spaced_listed("{", items, "}")
  }
}

/// A field: `pub name: type = default`.
pub fn field_line(
  _site: Site,
  _field: Field,
  _start: Int,
  _place: Place,
  _declared: Bool,
) -> FieldLine {
  index := _start + size(FieldNode(_field)) - 1
  docs := docs_of(_site, index)
  comments := comments_of(_site, index)
  mut parts: List[Document] = []
  for doc in docs {
    parts += [Words(marked_line("///", doc)), Forced]
  }
  mut text := ""
  if _field.public && _declared {
    text = "pub "
  }
  parts += [
    Words(text + name_of_id_or_key(_site, _field) + ": "),
    type_document(
      _site,
      placed(_field._type, _start),
      inside(_place),
    ),
  ]
  match _field.default {
    Some(default) => {
      parts += [Words(" = "), expression(
        _site,
        placed(default, _start + expression_size(_field._type)),
        inside(_place),
      )]
    },
    None => (),
  }
  FieldLine {
    written: Sequence(parts),
    lined: len(docs) > 0 || len(comments) > 0,
  }
}

/// A comment's or a doc's line after its marker.
pub fn marked_line(_marker: String, _text: String) -> String {
  if _text == "" {
    _marker
  } else {
    _marker + " " + _text
  }
}

/// A field's name: its id's in the module printed.
fn name_of_id_or_key(_site: Site, _field: Field) -> String {
  name_of_id(_site, _field.id)
}

/// The place of what stands between brackets or braces inside `place`.
fn inside(_place: Place) -> Place {
  Place { ...anywhere(), refined: _place.refined, proof: _place.proof }
}

/// A place with nothing around it that changes how an expression is written.
pub fn anywhere() -> Place {
  Place {
    head: false,
    in_type: false,
    refined: false,
    chained: true,
    proof: false,
    argument: false,
    untyped: false,
    expected: None,
  }
}

/// An expression in its written form, parenthesized where a `{` of its
/// own would be read as the block its place stands before.
pub fn expression(_site: Site, _part: Placed, _place: Place) -> Document {
  operand(_site, _part, _place, 18)
}

/// A member a sum declares, `Name { … }`, `Name(T)` or `Name`, without its
/// first `shared` fields; any other member is a type. Its comments stand
/// on the lines after it, where the parser reads them as its own; the last
/// member's at the end of its line.
fn member_form(
  _site: Site,
  _part: Placed,
  _place: Place,
  _shared: Int,
  _last: Bool,
) -> Document {
  index := node_index(_part)
  mut parts: List[Document] = comment_lines(comments_of(_site, index))
  for doc in docs_of(_site, index) {
    parts += [Words(marked_line("///", doc)), Forced]
  }
  mut parts.push(Words("| "))
  match _part.written.form {
    Named { id, inner } => {
      mut parts.push(Words(name_of_id(_site, id)))
      match inner.form {
        RecordType { fields, open } => {
          later := fields_after(fields, _shared, _part.start)
          if len(later.fields) > 0 || open || _shared == 0 {
            parts += [Words(" "), fields_form(
              _site,
              later.fields,
              open,
              later.start,
              _place,
              true,
            )]
          }
        },
        TupleType { elements } => if len(elements) >= 2 {
          mut parts.push(
            listed("(", placed_in_order(elements, _part.start).map(
              element -> type_document(_site, element, inside(_place)),
            ), ")"),
          )
        } else {
          parts += [Words("("), type_document(
            _site,
            placed(inner, _part.start),
            inside(_place),
          ), Words(")")]
        },
        _ => {
          parts += [Words("("), type_document(
            _site,
            placed(inner, _part.start),
            inside(_place),
          ), Words(")")]
        },
      }
    },
    Atom { id } => mut parts.push(Words(name_of_id(_site, id))),
    _ => mut parts.push(type_operand(_site, _part, _place, 2)),
  }
  Sequence(parts)
}

/// The fields after the first `count`, and the index of the first of them.
fn fields_after(_fields: List[Field], _count: Int, _start: Int) -> LaterFields {
  mut rest: List[Field] = []
  mut next := _start
  mut index := 0
  for field in _fields {
    if index < _count {
      next += size(FieldNode(field))
    } else {
      mut rest.push(field)
    }
    index += 1
  }
  LaterFields { fields: rest, start: next }
}

/// Whether a sum declares a member: it is then written one `| member` per
/// line.
pub fn declares_members(_members: List[Expression]) -> Bool {
  for member in _members {
    match member.form {
      Named { .. } => return true,
      Atom { .. } => return true,
      _ => (),
    }
  }
  false
}

/// The number of fields every member of a sum starts with, under the same
/// ids: its shared fields (SPEC.md section 3.4). 0 unless every member is a
/// named record and there are two members or more.
pub fn shared_fields(_members: List[Expression]) -> Int {
  if len(_members) < 2 {
    return 0
  }
  mut shared: Option[List[Int]] = None
  for member in _members {
    ids := match member.form {
      Named { inner, .. } => match inner.form {
        RecordType { fields, .. } => fields.map(field -> field.id),
        _ => return 0,
      },
      _ => return 0,
    }
    shared = match shared {
      None => ids,
      Some(earlier) => common_start(earlier, ids),
    }
  }
  len(shared or [])
}

/// The items two lists both start with.
fn common_start(_first: List[Int], _second: List[Int]) -> List[Int] {
  mut common: List[Int] = []
  mut index := 0
  mut going := true
  for item in _first {
    if going && get(_second, index) == Some(item) {
      mut common.push(item)
    } else {
      going = false
    }
    index += 1
  }
  common
}

/// The first `count` fields.
fn fields_before(_fields: List[Field], _count: Int) -> List[Field] {
  mut first: List[Field] = []
  for field in _fields {
    if len(first) < _count {
      mut first.push(field)
    }
  }
  first
}

/// A function type's parameter: its mode, its name unless it is named by
/// its position, its type.
fn function_type_parameter(
  _site: Site,
  _item: PlacedParameter,
  _place: Place,
) -> Document {
  name := match _item.parameter.id {
    Some(id) => name_of_key(_site, Key {
      module: tree.ModulePath { package: "core", path: [] },
      id,
    }),
    None => binder_name(_site, parameter_index(_item)),
  }
  written_type := type_document(
    _site,
    placed(_item.parameter._type, _item.start),
    inside(_place),
  )
  if is_position_name(name) {
    Sequence([Words(mode_mark(_item.parameter.mode)), written_type])
  } else {
    Sequence([
      Words(mode_mark(_item.parameter.mode) + name + ": "),
      written_type,
    ])
  }
}

/// Whether a name is `_` and digits: the name of an unnamed parameter.
fn is_position_name(_name: String) -> Bool {
  if byte_len(_name) < 2 || Int(byte_at(_name, 0)) != 95 {
    return false
  }
  for index in 1..byte_len(_name) {
    byte := Int(byte_at(_name, index))
    if byte < 48 || byte > 57 {
      return false
    }
  }
  true
}

/// An argument of a type application: a type, or a value.
fn type_argument(_site: Site, _part: Placed, _place: Place) -> Document {
  type_operand(
    _site,
    _part,
    Place { ...inside(_place), in_type: true },
    5,
  )
}

/// The place of a type written inside `place`.
fn of_type(_place: Place) -> Place {
  Place {
    ..._place,
    in_type: true,
    chained: false,
    argument: false,
    expected: None,
  }
}

/// `{ ...base, name: value }`; under a constructor, a variable of its
/// field's name is written bare.
fn record_literal_form(
  _site: Site,
  _part: Placed,
  _place: Place,
  _base: Option[Expression],
  _fields: List[FieldValue],
  _named: Option[Key],
) -> Document {
  puns := _named != None
  declared := match _named {
    Some(key) => fields_of(_site.world, TypeNamed { key, arguments: [] }) or [],
    None => [],
  }
  mut items: List[Document] = []
  mut next := _part.start
  match _base {
    Some(spread) => {
      mut items.push(
        Sequence([Words("..."), operand(
          _site,
          placed(spread, next),
          Place { ...inside(_place), chained: false },
          17,
        )]),
      )
      next += expression_size(spread)
    },
    None => (),
  }
  for field in _fields {
    name := name_of_key(_site, field.field)
    punned := puns
      && !_site.settings.types
      && match field.value.form {
        Local { binder } => local_name(_site, binder) == Some(name),
        _ => false,
      }
    if punned {
      mut items.push(Words(name))
    } else {
      mut items.push(
        Sequence([
          Words(name + ": "),
          operand(_site, placed(field.value, next), Place {
            ...inside(_place),
            chained: false,
            argument: true,
            expected: field_type(declared, field.field),
          }, 18),
        ]),
      )
    }
    next += expression_size(field.value)
  }
  spaced_listed("{", items, "}")
}

/// A field's declared type among a type's fields, when it is closed.
fn field_type(_declared: List[FieldInfo], _field: Key) -> Option[Type] {
  for candidate in _declared {
    if candidate.key == _field {
      return if is_closed(candidate._type) {
        candidate._type
      } else {
        None
      }
    }
  }
  None
}

/// Whether a named type holds a tuple of its own, `Pair(a, b)`; a wrapper
/// over one type that is a tuple is written `Ok((a, b))`.
fn holds_tuple(_site: Site, _named: Key) -> Bool {
  match get(_site.world.members, _named) {
    Some(member) => match member.payload {
      TuplePayload { .. } => true,
      _ => false,
    },
    None => match get(_site.world.types, _named) {
      Some(info) => match info.shape {
        TupleShape { .. } => true,
        _ => false,
      },
      None => false,
    },
  }
}

/// A place that expects a type.
pub fn expecting(_place: Place, _expected: Option[Type]) -> Place {
  Place { ..._place, expected: _expected }
}

/// The type a list's elements are expected to have, where the list is
/// expected to be a `List` of it.
fn element_type(_site: Site, _expected: Option[Type]) -> Option[Type] {
  match _expected {
    Some(TypeNamed { key, arguments }) => if key == _site.core.list && len(arguments) == 1 {
      get(arguments, 0)
    } else {
      None
    },
    _ => None,
  }
}

/// The base of a call, an index, a field or a postfix sign: in parentheses
/// unless it may be followed by one directly.
fn postfix_base(_site: Site, _part: Placed, _place: Place) -> Document {
  reading := read(_site, _part, false)
  base_place := of_operand(_place)
  if takes_postfix(reading, _part.written)
    && typed_form(_site, _part, _place) == None {
    written_form(_site, _part, base_place, reading)
  } else {
    typed_form(_site, _part, _place) or {
      parenthesized(
        written_form(_site, _part, inside(_place), reading),
      )
    }
  }
}

/// The place of an operand of a form at `place`.
fn of_operand(_place: Place) -> Place {
  Place {
    ..._place,
    in_type: false,
    chained: false,
    argument: false,
    untyped: false,
    expected: None,
  }
}

/// `(e: T)` for an expression under the setting that writes every type.
fn typed_form(_site: Site, _part: Placed, _place: Place) -> Option[Document]
  ensures !_site.settings.types ==> it == None {
  if !_site.settings.types {
    return None
  }
  written_type := _part.written._type?
  if is_core_global(_site, written_type, "Type")
    || is_type_form(_part.written)
    || is_logic(_part.written) {
    return None
  }
  if _place.untyped {
    return None
  }
  reading := read(_site, _part, false)
  inner := Place { ...inside(_place), chained: false }
  Sequence([
    Words("("),
    operand_unchecked(_site, _part, inner, reading, 12),
    Words(": "),
    type_document(_site, placed(written_type, 0), inner),
    Words(")"),
  ])
}

/// Whether a node is a type by its form alone.
fn is_type_form(_written: Expression) -> Bool {
  match _written.form {
    RecordType { .. } => true,
    TupleType { .. } => true,
    Named { .. } => true,
    Atom { .. } => true,
    SumType { .. } => true,
    FunctionType { .. } => true,
    Refinement { .. } => true,
    TypeApplication { .. } => true,
    SelfType => true,
    It => true,
    _ => false,
  }
}

/// Whether a node's type is never written: a `Bool` or a jump by its form
/// alone, so a condition narrows as it is read; an `if`, a `match`, a
/// handler or a block, whose branches show their types, and where a written
/// type would be given to a branch that leaves.
fn is_logic(_written: Expression) -> Bool {
  match _written.form {
    And { .. } => true,
    Or { .. } => true,
    Implies { .. } => true,
    Iff { .. } => true,
    Not { .. } => true,
    Is { .. } => true,
    Return { .. } => true,
    Break { .. } => true,
    Continue => true,
    If { .. } => true,
    Match { .. } => true,
    Block { .. } => true,
    _ => false,
  }
}

/// An operand already read, with no type written around it.
fn operand_unchecked(
  _site: Site,
  _part: Placed,
  _place: Place,
  _reading: Reading,
  _limit: Int,
) -> Document {
  if level_of(_reading, _part.written) > _limit {
    parenthesized(written_form(_site, _part, inside(_place), _reading))
  } else {
    written_form(_site, _part, _place, _reading)
  }
}

/// A field's name; `value`, a distinct type's, for a field of core that
/// no module names.
fn field_name(_site: Site, _field: Key) -> String {
  if _field.module.package == "core" && !has_name(_site, _field) {
    "value"
  } else {
    name_of_key(_site, _field)
  }
}

/// `f(mut xs[i])`: the call a block is the stored form of, when the block
/// copies an element under a binder no program named, calls with the copy
/// and sets the element back.
fn element_argument_form(
  _site: Site,
  _part: Placed,
  _place: Place,
) -> Option[Document] {
  if _site.settings.core {
    return None
  }
  match _part.written.form {
    Block { statements, result } => {
      if len(statements) != 3 {
        return None
      }
      first_start := _part.start
      (copied, second_start) := match get(statements, 0) {
        Some(Bind { pattern, value }) => match pattern.form {
          Binding { .. } => if local_name(_site, first_start) == None {
            (
              value,
              first_start + statement_size(Bind { pattern, value }),
            )
          } else {
            return None
          },
          _ => return None,
        },
        _ => return None,
      }
      plain := without_types(_site)
      copied_text := flat_text(
        plain,
        placed(copied, first_start + 1),
        inside(_place),
      )
      second := get(statements, 1)?
      third_start := second_start + statement_size(second)
      set := match get(statements, 2) {
        Some(Evaluate { value: setting }) => read_index_set(_site, placed(setting, third_start))?,
        _ => return None,
      }
      match set.value.written.form {
        Local { binder } => if binder != first_start {
          return None
        },
        _ => return None,
      }
      if flat_text(plain, set.base, inside(_place))
        + "["
        + keys_text(plain, set.keys, inside(_place))
        + "]" != copied_text {
        return None
      }
      through := writing_as(_site, first_start, copied_text)
      match second {
        Bind { pattern, value: call } => match (pattern.form, result.form) {
          (Binding { .. }, Local { binder }) => if binder == second_start
            && local_name(_site, second_start) == None {
            operand(
              through,
              placed(call, second_start + 1),
              _place,
              18,
            )
          } else {
            None
          },
          _ => None,
        },
        Evaluate { value: call } => if is_unit(result) {
          operand(through, placed(call, second_start), _place, 18)
        } else {
          None
        },
        _ => None,
      }
    },
    _ => None,
  }
}

/// The site under the same settings but that no type is written.
fn without_types(_site: Site) -> Site {
  Site {
    ..._site,
    settings: Settings { ..._site.settings, types: false },
  }
}

/// An expression's text on one line.
fn flat_text(_site: Site, _part: Placed, _place: Place) -> String {
  render(
    operand(_site, _part, Place { ..._place, chained: false }, 2),
    1000000,
    2,
  )
}

/// The keys of an index as text.
fn keys_text(_site: Site, _keys: List[Placed], _around: Place) -> String {
  join(
    _keys.map(
      key -> render(expression(_site, key, _around), 1000000, 2),
    ),
    ", ",
  )
}

/// A block: `{}`, `{ value }` when it holds one value that fits its line,
/// else a line for each statement. `()` is written as the value only after
/// an expression statement, which would be read as the value otherwise.
pub fn block_form(_site: Site, _part: Placed, _place: Place, _lined: Bool) -> Document {
  match _part.written.form {
    Block { statements, result } => {
      mut lines: List[Document] = []
      mut next := _part.start
      mut last_is_expression := false
      for statement in statements {
        mut lines.push(statement_form(_site, statement, next, _place))
        last_is_expression = match statement {
          Evaluate { .. } => true,
          _ => false,
        }
        next += statement_size(statement)
      }
      value := expression(_site, placed(result, next), Place {
        ...inside(_place),
        proof: _place.proof,
        argument: _place.argument,
        expected: _place.expected,
      })
      if len(statements) == 0 {
        if is_unit(result) {
          return Words("{}")
        }
        if _lined {
          return braced_lines([value])
        }
        return Group(Sequence([
          Words("{"),
          Nested(Sequence([Line(" "), value])),
          Line(" "),
          Words("}"),
        ]))
      }
      if !is_unit(result) || last_is_expression && !_place.proof {
        mut lines.push(value)
      }
      braced_lines(lines)
    },
    _ => Group(Sequence([Words("{"), Nested(
      Sequence([Line(" "), expression(_site, _part, inside(_place))]),
    ), Line(" "), Words("}")])),
  }
}

/// A statement: its comments above it, then its written form.
pub fn statement_form(
  _site: Site,
  _statement: Statement,
  _start: Int,
  _place: Place,
) -> Document {
  comments := comment_lines(
    comments_of(_site, _start + statement_size(_statement) - 1),
  )
  Sequence(
    comments + [bare_statement(_site, _statement, _start, _place)],
  )
}

/// `//` lines, each on a line of its own, before what they are about.
pub fn comment_lines(_comments: List[String]) -> List[Document] {
  mut lines: List[Document] = []
  for comment in _comments {
    mut lines.push(Words(marked_line("//", comment)))
    mut lines.push(Forced)
  }
  lines
}

fn bare_statement(
  _site: Site,
  _statement: Statement,
  _start: Int,
  _place: Place,
) -> Document {
  around := Place { ...inside(_place), proof: _place.proof }
  match _statement {
    Bind { pattern, value } => {
      value_part := placed(value, _start + pattern_size(pattern))
      match pattern.form {
        Binding { mutable } => {
          name := binder_name(_site, _start)
          mark := if mutable {
            "mut "
          } else {
            ""
          }
          if binding_type_left_out(_site, pattern, value_part) {
            Sequence([
              Words(mark + name + " := "),
              expression(_site, value_part, around),
            ])
          } else {
            match pattern._type {
              Some(bound) => Sequence([
                Words(mark + name + ": "),
                type_document(_site, placed(bound, 0), around),
                Words(" = "),
                operand(_site, value_part, Place {
                  ...around,
                  argument: true,
                  expected: closed_type(bound),
                }, 18),
              ]),
              None => Sequence([
                Words(mark + name + " := "),
                expression(_site, value_part, around),
              ]),
            }
          }
        },
        _ => Sequence([
          pattern_form(_site, pattern, _start, false),
          Words(" := "),
          expression(_site, value_part, around),
        ]),
      }
    },
    Assign { place: target, value } => {
      target_part := placed(target, _start)
      value_part := placed(value, _start + expression_size(target))
      mark := match target.form {
        Local { .. } => "",
        _ => "mut ",
      }
      target_form := Sequence([Words(mark), operand(
        without_types(_site),
        target_part,
        Place { ...around, chained: false },
        2,
      )])
      match read(_site, value_part, false) {
        Infix { symbol, left, right, .. } => if left.written == target
          && !_site.settings.core
          && !_site.settings.types
          && (symbol == "+"
            || symbol == "-"
            || symbol == "*"
            || symbol == "/"
            || symbol == "%") {
          return Sequence([
            target_form,
            Words(" " + symbol + "= "),
            expression(_site, right, around),
          ])
        },
        _ => (),
      }
      Sequence([
        target_form,
        Words(" = "),
        expression(_site, value_part, around),
      ])
    },
    While { condition, invariants, _decreases: decreasing, body } => {
      clauses_start := _start + expression_size(condition)
      mut body_start := clauses_start
      for clause in invariants + decreasing {
        body_start += expression_size(clause)
      }
      body_form := block_form(_site, placed(body, body_start), around, true)
      if is_core_global(_site, condition, "True")
        && len(invariants) == 0
        && len(decreasing) == 0
        && !_site.settings.core {
        return Sequence([Words("loop "), body_form])
      }
      Sequence([Words("while "), operand(
        _site,
        placed(condition, _start),
        before_block(Place { ...around, chained: false }),
        17,
      ), loop_clauses(
        _site,
        invariants,
        decreasing,
        clauses_start,
        around,
      ), Words(" "), body_form])
    },
    For { pattern, iterable, invariants, _decreases: decreasing, unrolled, body } => {
      iterable_start := _start + pattern_size(pattern)
      clauses_start := iterable_start + expression_size(iterable)
      mut body_start := clauses_start
      for clause in invariants + decreasing {
        body_start += expression_size(clause)
      }
      Sequence([Words(if unrolled {
        "comptime for "
      } else {
        "for "
      }), pattern_form(_site, pattern, _start, true), Words(" in "), operand(
        _site,
        placed(iterable, iterable_start),
        before_block(Place { ...around, chained: false }),
        17,
      ), loop_clauses(
        _site,
        invariants,
        decreasing,
        clauses_start,
        around,
      ), Words(" "), block_form(_site, placed(body, body_start), around, true)])
    },
    Assert { condition, proof } => {
      mut parts: List[Document] = [Words("assert "), operand(
        _site,
        placed(condition, _start),
        Place { ...around, chained: false },
        17,
      )]
      match proof {
        Some(given) => {
          parts += [Words(" by "), proof_form(
            _site,
            placed(given, _start + expression_size(condition)),
            around,
          )]
        },
        None => (),
      }
      Sequence(parts)
    },
    Debug { value } => Sequence(
      [
        Words("dbg "),
        expression(_site, placed(value, _start), around),
      ],
    ),
    Evaluate { value } => {
      part := placed(value, _start)
      if !_site.settings.core {
        match read_index_set(_site, part) {
          Some(set) => return Sequence([Words("mut "), operand(
            _site,
            set.base,
            Place { ...around, chained: false },
            2,
          ), listed(
            "[",
            set.keys.map(key -> expression(_site, key, around)),
            "]",
          ), Words(" = "), expression(_site, set.value, around)]),
          None => (),
        }
      }
      if !_site.settings.core {
        match nested_place_form(_site, part, around) {
          Some(written) => return written,
          None => (),
        }
      }
      if _place.proof {
        match value.form {
          Match { .. } => return expression(_site, part, Place { ...around, proof: true }),
          If { .. } => return expression(_site, part, Place { ...around, proof: true }),
          _ => (),
        }
      }
      expression(
        _site,
        part,
        Place { ...around, proof: false, untyped: true },
      )
    },
    Simplify { laws, _once: once_ } => {
      mut parts: List[Document] = [Words(if once_ {
        "simplify once"
      } else {
        "simplify"
      })]
      if len(laws) > 0 {
        mut parts.push(Words(" by "))
        mut parts.push(
          joined(placed_in_order(laws, _start).map(
            used -> operand(
              _site,
              used,
              Place { ...around, chained: false },
              17,
            ),
          ), ", "),
        )
      }
      Sequence(parts)
    },
    Fact { _law: used } => expression(
      _site,
      placed(used, _start),
      Place { ...around, proof: false },
    ),
    Unfold { functions } => Words("unfold "
      + join(functions.map(key -> written_name(_site, key)), ", ")),
    Witness { value } => Sequence([
      Words("witness "),
      expression(_site, placed(value, _start), around),
    ]),
    Assume { condition } => match condition {
      Some(given) => Sequence([
        Words("assume "),
        expression(_site, placed(given, _start), around),
      ]),
      None => Words("assume"),
    },
    Lemma { condition, proof } => Sequence([Words("lemma "
      + binder_name(_site, _start + statement_size(_statement) - 1)
      + ": "), operand(
      _site,
      placed(condition, _start),
      Place { ...around, chained: false },
      17,
    ), Words(" by "), proof_form(
      _site,
      placed(proof, _start + expression_size(condition)),
      around,
    )]),
    Calc { first, steps } => {
      mut lines: List[Document] = [expression(
        _site,
        placed(first, _start),
        Place { ...around, chained: false },
      )]
      mut next := _start + expression_size(first)
      for step in steps {
        relation := match operator_sign(_site, step.relation) {
          Some(sign) => sign.symbol,
          None => "==",
        }
        mut line: List[Document] = [Words(relation + " "), operand(
          _site,
          placed(step.value, next),
          Place { ...around, chained: false },
          12,
        )]
        next += expression_size(step.value)
        match step.proof {
          Some(given) => {
            line += [
              Words(" by "),
              proof_form(_site, placed(given, next), around),
            ]
            next += expression_size(given)
          },
          None => (),
        }
        mut lines.push(Sequence(line))
      }
      Sequence([Words("calc "), braced_lines(lines)])
    },
    Decide { procedure } => Words(match procedure {
      Arithmetic => "arithmetic",
      Nonlinear => "nonlinear",
      Bits => "bits",
      Compute => "compute",
      Auto => "auto",
    }),
  }
}

/// Whether a binding's type is left out: inference gives a binding with no
/// written type its value's type without refinement (SPEC.md section 6.4),
/// so the type is left out when that is the type stored and the value's
/// type does not depend on the type its place expects.
pub fn binding_type_left_out(_site: Site, _pattern: Pattern, _part: Placed) -> Bool {
  value := _part.written
  match (_pattern._type, value._type) {
    (Some(bound), Some(given)) => mentions_unnamed(_site, bound)
      || !mentions_kept(_site, bound)
        && is_binding_type_of(_site, _pattern, bound, given)
        && (synthesizes(_site, value)
          || some_arms_settle(_site, _part, given)),
    _ => false,
  }
}

/// Whether `bound` is the type a binding with no written type gets from a
/// value of type `given`: the value's type without refinement, and for a
/// `mut` binding of a member of a sum, that sum.
fn is_binding_type_of(
  _site: Site,
  _pattern: Pattern,
  _bound: Expression,
  _given: Expression,
) -> Bool {
  mutable := match _pattern.form {
    Binding { mutable: is_mutable } => is_mutable,
    _ => false,
  }
  match (closed_type(_bound), closed_type(_given)) {
    (Some(wanted), Some(found)) => {
      plain := unrefined(_site.world, found)
      if mutable {
        wanted == as_sum(_site.world, plain)
      } else {
        wanted == plain
      }
    },
    _ => _bound == without_refinement(_given),
  }
}

/// A type without the refinement around it.
fn without_refinement(_written: Expression) -> Expression {
  match _written.form {
    Refinement { base, .. } => without_refinement(base),
    _ => _written,
  }
}

/// Whether an expression's stored type is the one inference gives it with no
/// expected type. True only for the forms where that is sure: names, fields,
/// literals of the default types, logic, calls of functions with no type
/// parameter, calls of methods with no type parameter whose arguments are
/// such forms or literals beside one, constructors of types with no
/// type parameter, and tuples, lists, blocks and branches of such forms.
pub fn synthesizes(_site: Site, _written: Expression) -> Bool {
  match _written.form {
    Local { .. } => true,
    Global { key } => match get(_site.world.members, key) {
      Some(member) => member.generics == 0,
      None => get(_site.world.constants, key) != None,
    },
    FieldAccess { .. } => true,
    TupleElement { .. } => true,
    Integer { .. } => has_core_type(_site, _written, "Int"),
    Decimal { .. } => has_core_type(_site, _written, "Real"),
    Text { .. } => has_core_type(_site, _written, "String"),
    And { .. } => true,
    Or { .. } => true,
    Implies { .. } => true,
    Iff { .. } => true,
    Not { .. } => true,
    Is { .. } => true,
    Call { target, arguments } => {
      key := named_key(target) or { return false }
      signature := signature_of(_site, key) or { return false }
      if signature.generic {
        if len(arguments) == 0
          || signature.settled_by_context
          || !result_follows_arguments(_site, target) {
          return false
        }
        for argument in arguments {
          if !synthesizes(_site, argument.value) {
            return false
          }
        }
        return true
      }
      if !signature.method {
        return true
      }
      mut anchored := false
      for argument in arguments {
        if synthesizes(_site, argument.value) {
          anchored = true
        } else if !is_literal(argument.value) {
          return false
        }
      }
      anchored
    },
    Construct { named, value } => declared_without_parameters(_site, named)
      || synthesizes(_site, value) && has_head(_written, named),
    Tuple { elements } => {
      for element in elements {
        if !synthesizes(_site, element) {
          return false
        }
      }
      is_tuple_of_its_elements(_written, elements)
    },
    ListLiteral { elements } => {
      if len(elements) == 0 {
        return false
      }
      first := get(elements, 0) or _written
      for element in elements {
        if !synthesizes(_site, element) || element._type != first._type {
          return false
        }
      }
      is_list_of(_written, first)
    },
    // a block read with no expected type is stored with its result's type
    Block { result, .. } => synthesizes(_site, result) && _written._type == result._type,
    If { then, otherwise, .. } => branch_settles(_site, then, _written._type)
      && branch_settles(_site, otherwise, _written._type)
      && (branch_anchors(_site, then) || branch_anchors(_site, otherwise)),
    Match { arms, .. } => {
      mut anchored := false
      for arm in arms {
        if !branch_settles(_site, arm.body, _written._type) {
          return false
        }
        if branch_anchors(_site, arm.body) {
          anchored = true
        }
      }
      anchored
    },
    Lambda { body, .. } => synthesizes(_site, body),
    RecordLiteral { base, fields } => {
      if base != None {
        return false
      }
      for field in fields {
        if !synthesizes(_site, field.value) {
          return false
        }
      }
      true
    },
    Old { value } => synthesizes(_site, value),
    Mock { .. } => true,
    _ => false,
  }
}

/// Whether an expression's type is core's type of that name.
fn has_core_type(_site: Site, _written: Expression, _name: String) -> Bool {
  match _written._type {
    Some(stored) => is_core_global(_site, stored, _name),
    None => false,
  }
}

/// Whether every type parameter in a generic callee's result type is in one
/// of its parameters' types, so the arguments settle the call's type.
fn result_follows_arguments(_site: Site, _target: Target) -> Bool {
  match _target {
    Static { definition, .. } => {
      info := _site.world.functions.get(definition) or { return false }
      mut given: List[Int] = []
      for parameter in info.parameters {
        generics_in(parameter._type, mut given)
      }
      mut needed: List[Int] = []
      generics_in(info.result, mut needed)
      for index in needed {
        if !contains(given, index) {
          return false
        }
      }
      true
    },
    _ => false,
  }
}

/// Adds the indices of the type parameters a type names.
fn generics_in(_declared: Type, mut _found: List[Int]) {
  match _declared {
    TypeNamed { arguments, .. } => {
      for argument in arguments {
        generics_in(argument, mut _found)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        generics_in(element, mut _found)
      }
    },
    TypeSum { members } => {
      for member in members {
        generics_in(member, mut _found)
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        generics_in(field._type, mut _found)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        generics_in(parameter._type, mut _found)
      }
      generics_in(result, mut _found)
    },
    TypeRefined { base, .. } => generics_in(base, mut _found),
    TypeGeneric { index } => mut _found.push(index),
    _ => (),
  }
}

/// Whether an expression is a number or a text literal.
fn is_literal(_written: Expression) -> Bool {
  match _written.form {
    Integer { .. } => true,
    Decimal { .. } => true,
    Text { .. } => true,
    _ => false,
  }
}

/// Whether an expression's stored type is the type of that key, with
/// arguments or without.
fn has_head(_written: Expression, _key: Key) -> Bool {
  match _written._type {
    Some(stored) => match stored.form {
      Global { key: head } => head == _key,
      TypeApplication { generic, .. } => match generic.form {
        Global { key: head } => head == _key,
        _ => false,
      },
      _ => false,
    },
    None => false,
  }
}

/// Whether a tuple's stored type is the tuple of its elements' stored
/// types: the type it has with no expected type.
fn is_tuple_of_its_elements(
  _value: Expression,
  _elements: List[Expression],
) -> Bool {
  match _value._type {
    Some(stored) => match stored.form {
      TupleType { elements: types } => {
        if len(types) != len(_elements) {
          return false
        }
        mut index := 0
        for element in _elements {
          match (get(types, index), element._type) {
            (Some(wanted), Some(found)) => if wanted.form != found.form {
              return false
            },
            _ => return false,
          }
          index += 1
        }
        true
      },
      _ => false,
    },
    None => false,
  }
}

/// Whether a list's stored type is the list of its first element's stored
/// type: the type it has with no expected type.
fn is_list_of(_list: Expression, _first: Expression) -> Bool {
  match (_list._type, _first._type) {
    (Some(stored), Some(element)) => match stored.form {
      TypeApplication { arguments, .. } => match get(arguments, 0) {
        Some(argument) => len(arguments) == 1 && argument.form == element.form,
        None => false,
      },
      _ => false,
    },
    _ => false,
  }
}

/// Whether a branch gives its `if` or `match` the stored type with no
/// expected type: it has that type by its form alone; or it leaves (a
/// `return`, a `break`, a `continue`) and is stored as `Never`; or it is a
/// literal of that type, which takes the type of the branches beside it.
fn branch_settles(
  _site: Site,
  _branch: Expression,
  _whole: Option[Expression],
) -> Bool {
  if has_core_type(_site, _branch, "Never") {
    return true
  }
  if leaves(_branch) {
    return false
  }
  if gives_generic_member(_site, _branch) {
    return member_reads_back(_site, _branch)
  }
  synthesizes(_site, _branch)
    || is_literal_branch(_branch) && _branch._type == _whole
    || is_bare_member(_branch)
}

/// Whether an expression is a jump, or a block that ends in one.
fn leaves(_written: Expression) -> Bool {
  match _written.form {
    Return { .. } => true,
    Break { .. } => true,
    Continue => true,
    Block { result, .. } => leaves(result),
    _ => false,
  }
}

/// Whether a branch gives a value under a constructor of a generic sum:
/// whether the constructor was written or put back can't be told from the
/// stored branch, so the binding's type is written.
fn gives_generic_member(_site: Site, _branch: Expression) -> Bool {
  match _branch.form {
    Construct { named, .. } => !declared_without_parameters(_site, named),
    Block { result, .. } => gives_generic_member(_site, result),
    _ => false,
  }
}

/// Whether a branch under a constructor of a generic sum reads back with
/// no expected type: the constructor is written there, its value has its
/// type by its form alone, and a block around it is stored with the
/// member's own type, as one read with no expected type is.
fn member_reads_back(_site: Site, _branch: Expression) -> Bool {
  match _branch.form {
    Construct { value, .. } => (synthesizes(_site, value) || is_literal(value))
      && !is_refined(_site, value),
    Block { result, .. } => match result.form {
      Construct { named, .. } => has_head(_branch, named) && member_reads_back(_site, result),
      _ => false,
    },
    _ => false,
  }
}

/// Whether an expression's stored type is a refinement: a type parameter
/// found from it is the type without the refinement.
fn is_refined(_site: Site, _written: Expression) -> Bool {
  match _written._type {
    Some(stored) => match closed_type(stored) {
      Some(given) => unrefined(_site.world, given) != given,
      None => true,
    },
    None => false,
  }
}

/// Whether a branch is a literal, or a block, an `if` or a `match` whose
/// every branch is one or leaves: it takes its type from the branches
/// beside it.
fn is_literal_branch(_branch: Expression) -> Bool {
  match _branch.form {
    Block { statements, result } => len(statements) == 0 && is_literal_branch(result),
    If { then, otherwise, .. } => (is_literal_branch(then) || leaves(then))
      && (is_literal_branch(otherwise) || leaves(otherwise)),
    Match { arms, .. } => {
      for arm in arms {
        if !is_literal_branch(arm.body) && !leaves(arm.body) {
          return false
        }
      }
      true
    },
    ListLiteral { elements } => len(elements) == 0,
    _ => is_literal(_branch),
  }
}

/// Whether a branch is an atom of a generic sum stored with the atom's own
/// type, `None` as `None[T]`: the type it has with no expected type, its
/// arguments from the branches beside it.
fn is_bare_member(_branch: Expression) -> Bool {
  match _branch.form {
    Global { key } => has_head(_branch, key),
    Block { statements, result } => (len(statements) == 0 || _branch._type == result._type)
      && is_bare_member(result),
    _ => false,
  }
}

/// Whether a branch has its type by its form alone.
fn branch_anchors(_site: Site, _branch: Expression) -> Bool {
  !leaves(_branch) && synthesizes(_site, _branch)
}

/// Whether `x except { P => b, … }` whose arms leave some members has the
/// stored type with no expected type: each arm leaves, or gives a value of
/// the `Result`'s first type by its form alone.
fn some_arms_settle(_site: Site, _part: Placed, _given: Expression) -> Bool {
  payload := match _given.form {
    TypeApplication { arguments, .. } => get(arguments, 0),
    _ => None,
  }
  match read(_site, _part, false) {
    Handled { subject, fallback, binder, .. } => match fallback {
      // `x or []`, read with no expected type, stores the literal with the
      // type it has alone, which is `x`'s without its refinements
      FallbackBlock(body) => binder == None
        && synthesizes(_site, subject.written)
        && is_literal_branch(body.written)
        && body.written._type != Some(_given),
      FallbackSomeArms(arms) => {
        for arm in arms {
          body := arm.arm.body
          settles := leaves(body)
            || (synthesizes(_site, body) || is_literal_branch(body))
              && body._type == payload
          if !settles {
            return false
          }
        }
        true
      },
      _ => false,
    },
    _ => false,
  }
}

/// A pattern. In a head, one that holds a `{` is parenthesized.
pub fn pattern_form(
  _site: Site,
  _pattern: Pattern,
  _start: Int,
  _head: Bool,
) -> Document {
  match _pattern.form {
    Wildcard => Words("_"),
    Binding { mutable } => Words(if mutable {
      "mut " + binder_name(_site, _start)
    } else {
      binder_name(_site, _start)
    }),
    LiteralPattern { value } => operand(
      _site,
      placed(value, _start),
      Place { ...anywhere(), head: _head, chained: false, untyped: true },
      4,
    ),
    NamedPattern { named, inner } => {
      name := written_name(_site, named)
      match inner.form {
        RecordPattern { fields, rest } => {
          written := Sequence([
            Words(name + " "),
            record_pattern_form(_site, fields, rest, _start),
          ])
          if _head {
            parenthesized(written)
          } else {
            written
          }
        },
        TuplePattern { elements } => if len(elements) >= 2 && holds_tuple(_site, named) {
          Sequence([
            Words(name),
            patterns_listed(_site, elements, _start, "(", ")"),
          ])
        } else {
          Sequence([
            Words(name + "("),
            pattern_form(_site, inner, _start, false),
            Words(")"),
          ])
        },
        _ => Sequence([
          Words(name + "("),
          pattern_form(_site, inner, _start, false),
          Words(")"),
        ]),
      }
    },
    RecordPattern { fields, rest } => {
      written := record_pattern_form(_site, fields, rest, _start)
      if _head {
        parenthesized(written)
      } else {
        written
      }
    },
    ListPattern { elements, rest } => {
      mut items: List[Document] = []
      mut next := _start
      for element in elements {
        mut items.push(pattern_form(_site, element, next, false))
        next += pattern_size(element)
      }
      match rest {
        Some(remaining) => match remaining.form {
          Binding { .. } => mut items.push(Words(".." + binder_name(_site, next))),
          _ => mut items.push(Words("..")),
        },
        None => (),
      }
      Sequence([Words("["), joined(items, ", "), Words("]")])
    },
    TuplePattern { elements } => patterns_listed(_site, elements, _start, "(", ")"),
    TypeTest { tested, binding } => {
      tested_type := type_operand(
        _site,
        placed(tested, _start),
        Place { ...of_type(anywhere()), head: _head },
        2,
      )
      match binding {
        Some(_) => Sequence([Words(
          binder_name(_site, _start + expression_size(tested)) + ": ",
        ), tested_type]),
        None => tested_type,
      }
    },
    Alternatives { patterns: alternatives } => {
      mut items: List[Document] = []
      mut next := _start
      for alternative in alternatives {
        mut items.push(pattern_form(_site, alternative, next, _head))
        next += pattern_size(alternative)
      }
      joined(items, " | ")
    },
  }
}

/// `{ x, y: p, .. }`: a binding of its field's name is written bare.
fn record_pattern_form(
  _site: Site,
  _fields: List[FieldPattern],
  _rest: Bool,
  _start: Int,
) -> Document {
  mut items: List[Document] = []
  mut next := _start
  for field in _fields {
    name := name_of_key(_site, field.field)
    punned := match field.pattern.form {
      Binding { mutable } => !mutable && local_name(_site, next) == Some(name),
      _ => false,
    }
    if punned {
      mut items.push(Words(name))
    } else {
      mut items.push(
        Sequence([
          Words(name + ": "),
          pattern_form(_site, field.pattern, next, false),
        ]),
      )
    }
    next += pattern_size(field.pattern)
  }
  if _rest {
    mut items.push(Words(".."))
  }
  if len(items) == 0 {
    return Words("{}")
  }
  Sequence([Words("{ "), joined(items, ", "), Words(" }")])
}

/// Patterns between brackets, on one line.
fn patterns_listed(
  _site: Site,
  _elements: List[Pattern],
  _start: Int,
  _opening: String,
  _closing: String,
) -> Document {
  mut items: List[Document] = []
  mut next := _start
  for element in _elements {
    mut items.push(pattern_form(_site, element, next, false))
    next += pattern_size(element)
  }
  Sequence([Words(_opening), joined(items, ", "), Words(_closing)])
}

/// A place before a block.
pub fn before_block(_place: Place) -> Place {
  Place { ..._place, head: true }
}

/// The clauses of a loop, each on a line of its own.
fn loop_clauses(
  _site: Site,
  _invariants: List[Expression],
  _decreasing: List[Expression],
  _start: Int,
  _place: Place,
) -> Document {
  mut parts: List[Document] = []
  mut next := _start
  head := before_block(Place { ...inside(_place), chained: false })
  for invariant_ in _invariants {
    parts += [
      Forced,
      Words("invariant "),
      operand(_site, placed(invariant_, next), head, 17),
    ]
    next += expression_size(invariant_)
  }
  if len(_decreasing) > 0 {
    measures := placed_in_order(_decreasing, next).map(
      measure -> operand(_site, measure, head, 17),
    )
    parts += [Forced, Words("decreases "), joined(measures, ", ")]
  }
  Nested(Sequence(parts))
}

/// A proof after `by` or `=>`: its one step, or its block of lines.
pub fn proof_form(_site: Site, _part: Placed, _place: Place) -> Document {
  around := Place { ...inside(_place), proof: true }
  match _part.written.form {
    Block { statements, result } => {
      if len(statements) == 1 && is_unit(result) {
        match get(statements, 0) {
          Some(step) => if is_proof_step(step) {
            return statement_form(_site, step, _part.start, around)
          },
          None => (),
        }
      }
      block_form(_site, _part, around, true)
    },
    _ => expression(_site, _part, around),
  }
}

/// Whether a statement is one step of a proof (SPEC.md section 8.4).
fn is_proof_step(_statement: Statement) -> Bool {
  match _statement {
    Simplify { .. } => true,
    Fact { .. } => true,
    Unfold { .. } => true,
    Witness { .. } => true,
    Assume { .. } => true,
    Lemma { .. } => true,
    Calc { .. } => true,
    Decide { .. } => true,
    _ => false,
  }
}

/// `mut a.b[i].c = v`: the assignment a block of statements is the stored
/// form of, when the block assigns a nested place.
fn nested_place_form(
  _typed_site: Site,
  _part: Placed,
  _around: Place,
) -> Option[Document] {
  site := without_types(_typed_site)
  match _part.written.form {
    Block { statements, result } => {
      if !is_unit(result) || len(statements) == 0 {
        return None
      }
      mut starts: List[Int] = []
      mut next := _part.start
      for statement in statements {
        mut starts.push(next)
        next += statement_size(statement)
      }
      place_read := read_place(site, statements, starts, 0, _around)?
      if place_read.steps == 0 {
        return None
      }
      match read(site, place_read.value, false) {
        Infix { symbol, left, right, .. } => if flat_text(site, left, _around) == place_read.place
          && !_typed_site.settings.types
          && (symbol == "+"
            || symbol == "-"
            || symbol == "*"
            || symbol == "/"
            || symbol == "%") {
          return Sequence([
            Words("mut " + place_read.place + " " + symbol + "= "),
            expression(_typed_site, right, _around),
          ])
        },
        _ => (),
      }
      Sequence([
        Words("mut " + place_read.place + " = "),
        expression(_typed_site, place_read.value, _around),
      ])
    },
    _ => None,
  }
}

/// The place the statements from `index` on assign, and the value: the
/// statements a nested place is stored as (SPEC.md section 2.8), read from
/// the inside out. A copy of a place under a binder no program named, an
/// element set in it, then the copy assigned back to that place.
fn read_place(
  _site: Site,
  _statements: List[Statement],
  _starts: List[Int],
  _index: Int,
  _around: Place,
) -> Option[PlaceRead] {
  statement := get(_statements, _index)?
  start := get(_starts, _index) or 0
  is_last := _index + 1 == len(_statements)
  match statement {
    Bind { pattern, value: copied } => {
      match pattern.form {
        Binding { .. } => if local_name(_site, start) != None {
          return None
        },
        _ => return None,
      }
      set := match get(_statements, _index + 1) {
        Some(Evaluate { value: setting }) => read_index_set(
          _site,
          placed(setting, get(_starts, _index + 1) or 0),
        )?,
        _ => return None,
      }
      match set.base.written.form {
        Local { binder } => if binder != start {
          return None
        },
        _ => return None,
      }
      outer := read_place(_site, _statements, _starts, _index + 2, _around)?
      copied_text := flat_text(_site, placed(copied, start + 1), _around)
      match outer.value.written.form {
        Local { binder } => if binder != start || outer.place != copied_text {
          return None
        },
        _ => return None,
      }
      through_updates(_site, PlaceRead {
        place: copied_text + "[" + keys_text(_site, set.keys, _around) + "]",
        value: set.value,
        steps: outer.steps + 1,
      }, _around)
    },
    Evaluate { value: setting } => {
      if !is_last {
        return None
      }
      set := read_index_set(_site, placed(setting, start))?
      through_updates(
        _site,
        PlaceRead { place: flat_text(_site, set.base, _around)
          + "["
          + keys_text(_site, set.keys, _around)
          + "]", value: set.value, steps: 0 },
        _around,
      )
    },
    Assign { place: target, value } => {
      if !is_last {
        return None
      }
      through_updates(_site, PlaceRead {
        place: flat_text(_site, placed(target, start), _around),
        value: placed(value, start + expression_size(target)),
        steps: 0,
      }, _around)
    },
    _ => None,
  }
}

/// A place and the value it is given, with each record update of the place
/// itself read as an assignment to the field: `p = { ...p, f: v }` is
/// `p.f = v`.
fn through_updates(_site: Site, _read: PlaceRead, _around: Place) -> PlaceRead {
  record := match _read.value.written.form {
    Construct { value, .. } => value,
    _ => _read.value.written,
  }
  match record.form {
    RecordLiteral { base, fields } => match (base, get(fields, 0)) {
      (Some(spread), Some(field)) => {
        if len(fields) != 1
          || flat_text(_site, placed(spread, _read.value.start), _around) != _read.place {
          return _read
        }
        through_updates(_site, PlaceRead {
          place: _read.place + "." + name_of_key(_site, field.field),
          value: placed(
            field.value,
            _read.value.start + expression_size(spread),
          ),
          steps: _read.steps + 1,
        }, _around)
      },
      _ => _read,
    },
    _ => _read,
  }
}

/// `if c { a } else { b }`; with no `else` when the other branch is `()`.
fn if_form(
  _site: Site,
  _part: Placed,
  _place: Place,
  _condition: Expression,
  _then: Expression,
  _otherwise: Expression,
) -> Document {
  then_start := _part.start + expression_size(_condition)
  otherwise_start := then_start + expression_size(_then)
  mut parts: List[Document] = [Words("if "), operand(
    _site,
    placed(_condition, _part.start),
    before_block(of_operand(_place)),
    17,
  ), Words(" "), branch_form(_site, placed(_then, then_start), _place)]
  match _otherwise.form {
    Tuple { elements } => if len(elements) > 0 {
      parts += [
        Words(" else "),
        branch_form(_site, placed(_otherwise, otherwise_start), _place),
      ]
    },
    If { condition: next_condition, then: next_then, otherwise: next_otherwise } => {
      parts += [Words(" else "), if_form(
        _site,
        placed(_otherwise, otherwise_start),
        _place,
        next_condition,
        next_then,
        next_otherwise,
      )]
    },
    _ => {
      parts += [
        Words(" else "),
        branch_form(_site, placed(_otherwise, otherwise_start), _place),
      ]
    },
  }
  Sequence(parts)
}

/// A branch of an `if`: its block, or braces around any other expression.
fn branch_form(_site: Site, _part: Placed, _place: Place) -> Document {
  match _part.written.form {
    Block { .. } => block_form(_site, _part, Place {
      ...inside(_place),
      argument: _place.argument,
      expected: _place.expected,
    }, true),
    _ => braced_lines([expression(_site, _part, inside(_place))]),
  }
}

/// A match arm: its comments above, then `pattern where condition => body,`.
pub fn arm_form(_site: Site, _arm: PlacedArm, _place: Place) -> Document {
  mut parts: List[Document] = comment_lines(comments_of(_site, _arm.index))
  mut body_start := _arm.start + pattern_size(_arm.arm.pattern)
  match _arm.arm.condition {
    Some(condition) => {
      match _arm.arm.pattern.form {
        Wildcard => (),
        _ => {
          mut parts.push(
            pattern_form(_site, _arm.arm.pattern, _arm.start, false),
          )
          mut parts.push(Words(" "))
        },
      }
      mut parts.push(Words("where "))
      mut parts.push(
        operand(
          _site,
          placed(condition, body_start),
          Place { ..._place, chained: false, expected: None },
          17,
        ),
      )
      body_start += expression_size(condition)
    },
    None => mut parts.push(
      pattern_form(_site, _arm.arm.pattern, _arm.start, false),
    ),
  }
  mut parts.push(Words(" => "))
  body := placed(_arm.arm.body, body_start)
  if _place.proof {
    mut parts.push(proof_form(_site, body, _place))
  } else {
    mut parts.push(expression(_site, body, _place))
  }
  mut parts.push(Words(","))
  Sequence(parts)
}

/// An operator between its operands. A run of one level that groups to the
/// left breaks as one, each line after the first starting with its operator;
/// `-` ends its line instead, since a line that starts with `-` starts a
/// statement, and a range never breaks.
fn infix_form(
  _site: Site,
  _place: Place,
  _symbol: String,
  _level: Int,
  _left: Placed,
  _right: Placed,
) -> Document {
  side := grouping_side(_symbol, _level)
  around := of_operand(_place)
  if _level == 11 {
    return Sequence([
      infix_operand(_site, _left, around, 10),
      Words(_symbol),
      infix_operand(_site, _right, around, 10),
    ])
  }
  if _level == 3 {
    return Sequence([
      operand_base(_site, _left, around),
      Words(" ** "),
      infix_operand(_site, _right, around, 4),
    ])
  }
  if side != 1 {
    left_limit := _level - 1
    right_limit := if side == 2 {
      _level
    } else {
      _level - 1
    }
    return Group(Sequence([
      infix_operand(_site, _left, around, left_limit),
      Nested(Sequence([
        Line(" "),
        Words(_symbol + " "),
        infix_operand(_site, _right, around, right_limit),
      ])),
    ]))
  }
  mut symbols_reversed: List[String] = [_symbol]
  mut operands_reversed: List[Placed] = [_right]
  mut first := _left
  mut bound := expression_size(_left.written)
  mut going := true
  while going && bound > 0 {
    bound -= 1
    match infix_parts(_site, first) {
      Some(inner) => if inner.level == _level
        && grouping_side(inner.symbol, inner.level) == 1
        && !_site.settings.types {
        mut symbols_reversed.push(inner.symbol)
        mut operands_reversed.push(inner.right)
        first = inner.left
      } else {
        going = false
      },
      None => {
        going = false
      },
    }
  }
  mut rest: List[Document] = []
  mut index := len(symbols_reversed)
  while index > 0 {
    index -= 1
    sign := get(symbols_reversed, index) or _symbol
    match get(operands_reversed, index) {
      Some(next) => {
        if sign == "-" {
          mut rest.push(Words(" -"))
          mut rest.push(Line(" "))
        } else {
          mut rest.push(Line(" "))
          mut rest.push(Words(sign + " "))
        }
        mut rest.push(infix_operand(_site, next, around, _level - 1))
      },
      None => (),
    }
  }
  Group(Sequence([
    infix_operand(_site, first, around, _level),
    Nested(Sequence(rest)),
  ]))
}

/// The side an operator of a level groups on: 1 left, 2 right, 0 neither.
fn grouping_side(_symbol: String, _level: Int) -> Int {
  if _level == 11 || _level == 13 || _level == 17 {
    0
  } else if _level == 16 || _level == 3 {
    2
  } else {
    1
  }
}

/// An operand of an operator. A handler whose fallback has no braces is
/// parenthesized: `x or d - y` is refused (SPEC.md section 2.9).
fn infix_operand(
  _site: Site,
  _part: Placed,
  _place: Place,
  _limit: Int,
) -> Document {
  match read(_site, _part, false) {
    Handled { fallback, binder, .. } => {
      braced := match fallback {
        FallbackBlock(body) => binder != None || tight_fallback(_site, body) == None,
        _ => true,
      }
      if !braced && !_site.settings.types {
        return parenthesized(operand(_site, _part, inside(_place), 18))
      }
      operand(_site, _part, _place, _limit)
    },
    _ => operand(_site, _part, _place, _limit),
  }
}

/// A handler's fallback written without braces: the one value of its
/// block, when that is a tight operand.
fn tight_fallback(_site: Site, _body: Placed) -> Option[Placed] {
  match _body.written.form {
    Block { statements, result } => {
      if len(statements) != 0 || is_unit(result) {
        return None
      }
      value := placed(result, _body.start)
      if is_tight(_site, value) && !_site.settings.types {
        value
      } else {
        None
      }
    },
    _ => None,
  }
}

/// The left operand of `**`: a postfix form.
fn operand_base(_site: Site, _part: Placed, _place: Place) -> Document {
  operand(_site, _part, _place, 2)
}

fn infix_parts(_site: Site, _part: Placed) -> Option[InfixParts] {
  match read(_site, _part, false) {
    Infix { symbol, level, left, right } => InfixParts { symbol, level, left, right },
    PlainForm => match _part.written.form {
      And { left, right } => node_infix("&&", 14, left, right, _part.start),
      Or { left, right } => node_infix("||", 15, left, right, _part.start),
      Implies { left, right } => node_infix("==>", 16, left, right, _part.start),
      Iff { left, right } => node_infix("<=>", 17, left, right, _part.start),
      _ => None,
    },
    _ => None,
  }
}

/// The parts of a logic node, its operands placed from `start`.
fn node_infix(
  _symbol: String,
  _level: Int,
  _left: Expression,
  _right: Expression,
  _start: Int,
) -> Option[InfixParts] {
  InfixParts {
    symbol: _symbol,
    level: _level,
    left: placed(_left, _start),
    right: placed(_right, _start + expression_size(_left)),
  }
}

/// A hole, `?name`; one that holds a conflict's sides is written between
/// git's markers, or as `?conflict { … }` when the reader asks.
fn hole_form(
  _site: Site,
  _part: Placed,
  _place: Place,
  _choices: List[Expression],
) -> Document {
  if len(_choices) < 2 {
    return Words("?" + local_name(_site, node_index(_part)) or "hole")
  }
  sides := placed_in_order(_choices, _part.start).map(
    side -> expression(_site, side, inside(_place)),
  )
  ours := get(sides, 0) or Words("")
  theirs := get(sides, 1) or Words("")
  if _site.settings.conflict_blocks {
    mut entries: List[Document] = [
      Sequence([Words("ours: "), ours]),
      Sequence([Words("theirs: "), theirs]),
    ]
    match get(sides, 2) {
      Some(base) => mut entries.push(Sequence([Words("base: "), base])),
      None => (),
    }
    return Sequence(
      [Words("?conflict "), spaced_listed("{", entries, "}")],
    )
  }
  mut lines: List[Document] = [AtMargin("<<<<<<< ours"), Forced, ours]
  match get(sides, 2) {
    Some(base) => {
      lines += [AtMargin("||||||| base"), Forced, base]
    },
    None => (),
  }
  lines += [
    AtMargin("======="),
    Forced,
    theirs,
    AtMargin(">>>>>>> theirs"),
    Forced,
  ]
  Sequence(lines)
}

/// A call's arguments between parentheses; one argument that takes several
/// lines (a lambda over a block) stays against the parentheses. One passed
/// without its name
/// when its parameter's name starts with `_`, a variable of its
/// parameter's name written bare, the marks `mut` and `cap` from the
/// parameter's mode.
fn arguments_form(
  _site: Site,
  _arguments: List[NamedArgument],
  _place: Place,
) -> Document {
  written := _arguments.map(argument -> argument_form(_site, argument, _place))
  match get(written, 0) {
    Some(only) => if len(written) == 1 && flat_width(only) == None {
      return Sequence([Words("("), only, Words(")")])
    },
    None => (),
  }
  listed("(", written, ")")
}

fn argument_form(
  _site: Site,
  _argument: NamedArgument,
  _place: Place,
) -> Document {
  mark := match _argument.mode {
    Mutable => "mut ",
    Capability => "cap ",
    _ => "",
  }
  value_place := Place {
    ...inside(_place),
    chained: false,
    argument: true,
    untyped: _argument.mode == Capability,
    expected: _argument.expected,
  }
  value := if starts_marked(_site, _argument.value) {
    parenthesized(expression(_site, _argument.value, inside(_place)))
  } else {
    operand(_site, _argument.value, value_place, 18)
  }
  punned := match _argument.value.written.form {
    Local { binder } => local_name(_site, binder) == Some(_argument.name)
      && !_site.settings.types,
    _ => false,
  }
  if is_positional(_argument.name) || punned {
    Sequence([Words(mark), value])
  } else {
    Sequence([Words(_argument.name + ": " + mark), value])
  }
}

/// A handler's subject: as a postfix base, but a handler before it or a
/// marked call needs no parentheses.
fn handler_subject(_site: Site, _part: Placed, _place: Place) -> Document {
  reading := read(_site, _part, false)
  match reading {
    Handled { .. } => written_form(_site, _part, of_operand(_place), reading),
    Propagated { .. } => written_form(_site, _part, of_operand(_place), reading),
    Called { .. } => written_form(_site, _part, of_operand(_place), reading),
    _ => postfix_base(_site, _part, _place),
  }
}

/// An f-string; a call of `concat` when a piece can't stand on one line.
fn formatted_form(
  _site: Site,
  _part: Placed,
  _place: Place,
  _pieces: List[FormatPiece],
) -> Document {
  mut text := "f\""
  for piece in _pieces {
    match piece {
      TextPiece(value) => {
        text += format_text(value)
      },
      ValuePiece(value) => {
        document := expression(_site, value, inside(_place))
        match flat_width(document) {
          Some(_) => {
            written := render(document, 1000000, 2)
            if byte_len(written) > 0 && Int(byte_at(written, 0)) == 123 {
              text += "{(" + written + ")}"
            } else {
              text += "{" + written + "}"
            }
          },
          None => return match sugar_readers.read_call(_site, _part) {
            Some(reading) => written_form(_site, _part, _place, reading),
            None => Words("?"),
          },
        }
      },
    }
  }
  Words(text + "\"")
}

/// A plain string's text between its quotes with `{` and `}` escaped, as an
/// f-string's text is written.
fn format_text(_value: String) -> String {
  points := code_points(render_string(_value))
  mut text := ""
  mut index := 1
  end := len(points) - 1
  mut in_code_point := false
  while index < end {
    code := get(points, index) or 0
    if code == 92 && index + 1 < end {
      following := get(points, index + 1) or 0
      text += "\\" + code_point_text(following)
      if following == 117 {
        in_code_point = true
      }
      index += 2
    } else {
      if code == 125 && in_code_point {
        in_code_point = false
        text += "}"
      } else if code == 123 && in_code_point {
        text += "{"
      } else if code == 123 {
        text += "\\{"
      } else if code == 125 {
        text += "\\}"
      } else {
        text += code_point_text(code)
      }
      index += 1
    }
  }
  text
}

/// `key: value` of a dict literal, from the pair stored.
fn entry_form(_site: Site, _entry: Placed, _place: Place) -> Document {
  match _entry.written.form {
    Tuple { elements } => {
      parts := placed_in_order(elements, _entry.start)
      match (get(parts, 0), get(parts, 1)) {
        (Some(key), Some(value)) => Sequence([
          operand(_site, key, inside(_place), 17),
          Words(": "),
          operand(_site, value, inside(_place), 17),
        ]),
        _ => expression(_site, _entry, inside(_place)),
      }
    },
    _ => expression(_site, _entry, inside(_place)),
  }
}

/// Whether a constructor is left out at a place that expects `expected`:
/// inference puts it back (SPEC.md section 6.4). R3: the place expects the
/// `distinct` type the constructor makes, and the value is of the type it
/// is over. R2: the place expects a generic sum, the value is none of its
/// values, and the constructor is its one member over a type parameter
/// that accepts the value. Only for a value whose type does not depend on
/// its place, or a number literal.
pub fn constructor_left_out(
  _site: Site,
  _expected: Type,
  _named: Key,
  _value: Expression,
) -> Bool {
  if _site.settings.core
    || _site.settings.types
    || contains(_site.kept, _named) {
    return false
  }
  literal := is_number_literal(_site, _value)
  if !literal && !synthesizes(_site, _value) {
    return false
  }
  match _value.form {
    Construct { named: inner, .. } => if !declared_without_parameters(_site, inner) {
      return false
    },
    Tuple { elements } => if !is_tuple_of_its_elements(_value, elements) {
      return false
    },
    ListLiteral { .. } => return false,
    If { .. } => return false,
    Match { .. } => return false,
    Block { .. } => return false,
    RecordLiteral { .. } => return false,
    _ => (),
  }
  if !literal {
    fits_whole := match _value._type {
      Some(stored) => match closed_type(stored) {
        Some(given) => fits_without_change(
          empty_solver(),
          _site.world,
          _site.core,
          given,
          _expected,
        ),
        None => true,
      },
      None => true,
    }
    if fits_whole {
      return false
    }
  }
  match unrefined(_site.world, _expected) {
    TypeNamed { key, arguments } => {
      info := get(_site.world.types, key) or { return false }
      match info.shape {
        DistinctShape { underlying } => key == _named
          && accepted_at(
            _site,
            _value,
            substitute(underlying, arguments),
          ),
        SumShape { members } => {
          if info.generics == 0 {
            return false
          }
          mut accepting := 0
          mut ours := false
          for member in members {
            match member {
              TypeNamed { key: member_key, .. } => match get(_site.world.members, member_key) {
                Some(member_info) => match member_info.payload {
                  WrapperPayload { inner } => match inner {
                    TypeGeneric { .. } => if accepted_at(
                      _site,
                      _value,
                      substitute(inner, arguments),
                    ) {
                      accepting += 1
                      if member_key == _named {
                        ours = true
                      }
                    },
                    _ => (),
                  },
                  _ => (),
                },
                None => (),
              },
              _ => (),
            }
          }
          accepting == 1 && ours
        },
        _ => false,
      }
    },
    _ => false,
  }
}

/// Whether an expression is a number literal, or one under `-`: its type
/// is the one its place gives it.
fn is_number_literal(_site: Site, _written: Expression) -> Bool {
  match _written.form {
    Integer { .. } => true,
    Decimal { .. } => true,
    Call { .. } => match sugar_readers.read_operator(_site, placed(_written, 0)) {
      Some(PrefixSign { symbol, value }) => symbol == "-" && is_number_literal(_site, value.written),
      _ => false,
    },
    _ => false,
  }
}

/// Whether a value may be given where `inner` is expected: its type fits,
/// or fits the type a `distinct` one is over. A number literal is taken to
/// fit every number type, so a constructor is kept wherever a literal could
/// go to two members.
fn accepted_at(_site: Site, _value: Expression, _inner: Type) -> Bool {
  wanted := unrefined(_site.world, _inner)
  over := match wanted {
    TypeNamed { key, arguments } => match get(_site.world.types, key) {
      Some(info) => match info.shape {
        DistinctShape { underlying } => unrefined(_site.world, substitute(underlying, arguments)),
        _ => wanted,
      },
      None => wanted,
    },
    _ => wanted,
  }
  if is_number_literal(_site, _value) {
    return match over {
      TypeNamed { key, .. } => is_number(_site.core, key),
      _ => false,
    }
  }
  match _value._type {
    Some(stored) => match closed_type(stored) {
      Some(given) => fits_without_change(
          empty_solver(),
          _site.world,
          _site.core,
          given,
          _inner,
        )
        || fits_without_change(
          empty_solver(),
          _site.world,
          _site.core,
          given,
          over,
        ),
      None => true,
    },
    None => true,
  }
}

/// Whether a written form holds a `{` that a head would read as its block:
/// a record literal, a block, a collection literal.
fn opens_with_brace(_reading: Reading, _written: Expression) -> Bool {
  match _reading {
    DictLiteral { .. } => true,
    SetLiteral { .. } => true,
    Comprehension { of_dict, .. } => of_dict,
    PlainForm => match _written.form {
      RecordLiteral { .. } => true,
      Block { .. } => true,
      Construct { value, .. } => match value.form {
        RecordLiteral { .. } => true,
        _ => false,
      },
      Lambda { body, .. } => match body.form {
        Block { .. } => true,
        RecordLiteral { .. } => true,
        _ => false,
      },
      RecordType { .. } => true,
      _ => false,
    },
    Compared { .. } => match _written.form {
      Block { .. } => false,
      _ => false,
    },
    _ => false,
  }
}

/// An operand no looser than its place takes, with no `{` a head would
/// read as its block, is written as it is.
law tighter_operand_is_bare(
  _site: Site,
  _part: Placed,
  _place: Place,
  _limit: Int,
)
  requires (!_place.in_type) && (!_site.settings.types) && (!_place.head) && (_place.expected == None) && (level_of(read(_site, _part, _place.chained), _part.written) <= _limit)
  holds operand(_site, _part, _place, _limit) == written_form(_site, _part, _place, read(_site, _part, _place.chained))
