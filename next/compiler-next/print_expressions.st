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
use builtin_keys.is_number

/// Where an expression stands, for what its place changes in how it is
/// written.
pub type Place = {
  pub head: Bool, // between a keyword and its block: a `{` would start the block
  pub in_type: Bool, // a place that holds a type
  pub refined: Bool, // inside a refinement's predicate: `it` is the value refined
  pub chained: Bool, // a pipe may be written here
  pub proof: Bool, // inside a proof
  pub argument: Bool, // an argument of a call: a lambda's parameter types come from the callee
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
  site: Site,
  part: Placed,
  place: Place,
  limit: Int,
)
  requires !place.in_type
    && !site.settings.types
    && place.expected == None
    && level_of(
      reading: read(site, part, chained: place.chained),
      written: part.written,
    )
      > limit
  holds operand(site, part, place, limit)
    == parenthesized(
      written_form(
        site,
        part,
        place: inside(place),
        reading: read(site, part, chained: place.chained),
      ),
    )

/// An expression as an operand of a form that takes operands up to
/// `limit`: in parentheses when its own level is looser.
pub fn operand(site: Site, part: Placed, place: Place, limit: Int) -> Document
  ensures !place.in_type
    && !site.settings.types
    && place.expected == None
    && level_of(
      reading: read(site, part, chained: place.chained),
      written: part.written,
    )
      > limit
    ==> it
      == parenthesized(
        written_form(
          site,
          part,
          place: inside(place),
          reading: read(site, part, chained: place.chained),
        ),
      )
  ensures !place.in_type
    && !site.settings.types
    && !place.head
    && place.expected == None
    && level_of(
      reading: read(site, part, chained: place.chained),
      written: part.written,
    )
      <= limit
    ==> it
      == written_form(
        site,
        part,
        place,
        reading: read(site, part, chained: place.chained),
      ) {
  if place.in_type {
    return type_operand(site, part, place, limit: 5)
  }
  match (place.expected, part.written.form) {
    (Some(wanted), Construct { named, value }) => if constructor_left_out(
      site,
      expected: wanted,
      named,
      value,
    ) {
      return operand(
        site,
        part: placed(written: value, start: part.start),
        place: Place { ...place, expected: None },
        limit,
      )
    },
    _ => (),
  }
  reading := read(site, part, chained: place.chained)
  level := level_of(reading, written: part.written)
  typed := typed_form(site, part, place)
  match typed {
    Some(annotated) => return annotated,
    None => (),
  }
  if level > limit
    || place.head && opens_with_brace(reading, written: part.written) {
    return parenthesized(
      written_form(site, part, place: inside(place), reading),
    )
  }
  written_form(site, part, place, reading)
}

/// A document between parentheses.
fn parenthesized(_inner: Document) -> Document {
  Sequence([Words("("), _inner, Words(")")])
}

/// The written form of an expression read as `reading`.
fn written_form(
  site: Site,
  part: Placed,
  place: Place,
  reading: Reading,
) -> Document {
  match reading {
    PlainForm => plain_form(site, part, place),
    Infix { symbol, level, left, right } => infix_form(
      site,
      place,
      symbol,
      level,
      left,
      right,
    ),
    PrefixSign { symbol, value } => Sequence(
      [
        Words(symbol),
        operand(
          site,
          part: value,
          place: Place {
            ...of_operand(place),
            untyped: is_literal(value.written),
          },
          limit: 4,
        ),
      ],
    ),
    Compared { operands, symbols } => {
      mut parts: List[Document] = []
      mut index := 0
      for item in operands {
        if index > 0 {
          parts += [Words(" " + (symbols.get(index - 1) or "==") + " ")]
        }
        mut parts.push(
          infix_operand(site, part: item, place: of_operand(place), limit: 12),
        )
        index += 1
      }
      Sequence(parts)
    },
    Indexed { base, keys } => Sequence(
      [
        postfix_base(site, part: base, place),
        listed(
          opening: "[",
          items: [expression(
            site,
            part: key,
            place: inside(place),
          ) for key in keys],
          closing: "]",
        ),
      ],
    ),
    RangeTo { end } => Sequence(
      [
        Words(".."),
        operand(site, part: end, place: of_operand(place), limit: 10),
      ],
    ),
    RangeFrom { begin } => Sequence(
      [
        operand(site, part: begin, place: of_operand(place), limit: 10),
        Words(".."),
      ],
    ),
    Called { callee, receiver, marked, arguments } => {
      mut parts: List[Document] = []
      if marked {
        mut parts.push(Words("mut "))
      }
      match receiver {
        Some(base) => {
          mut parts.push(postfix_base(site, part: base, place))
          match callee {
            NamedCallee(name) => mut parts.push(Words("." + name)),
            ValueCallee(_) => (),
          }
        },
        None => match callee {
          NamedCallee(name) => mut parts.push(Words(name)),
          ValueCallee(function) => mut parts.push(
            postfix_base(site, part: function, place),
          ),
        },
      }
      mut parts.push(arguments_form(site, arguments, place))
      Sequence(parts)
    },
    Propagated { subject, sign, .. } => Sequence(
      [handler_subject(site, part: subject, place), Words(sign)],
    ),
    Handled { subject, keyword, binder, fallback, .. } => {
      mut parts: List[Document] = [
        handler_subject(site, part: subject, place),
        Words(" " + keyword + " "),
      ]
      match fallback {
        FallbackBlock(body) => match binder {
          Some(name) => {
            mut parts.push(Words(name + " "))
            mut parts.push(
              block_form(
                site,
                part: body,
                place: expecting(
                  place: inside(place),
                  expected: place.expected,
                ),
                lined: false,
              ),
            )
          },
          None => match tight_fallback(site, body) {
            Some(tight) => mut parts.push(
              written_form(
                site,
                part: tight,
                place: of_operand(place),
                reading: read(site, part: tight, chained: false),
              ),
            ),
            None => mut parts.push(
              block_form(
                site,
                part: body,
                place: expecting(
                  place: inside(place),
                  expected: place.expected,
                ),
                lined: false,
              ),
            ),
          },
        },
        FallbackArms(arms) => mut parts.push(
          braced_lines(
            [arm_form(
              site,
              arm,
              place: expecting(place: inside(place), expected: place.expected),
            ) for arm in arms],
          ),
        ),
        FallbackSomeArms(arms) => mut parts.push(
          braced_lines(
            [arm_form(site, arm, place: inside(place)) for arm in arms],
          ),
        ),
      }
      Sequence(parts)
    },
    Formatted { pieces } => formatted_form(site, part, place, pieces),
    DictLiteral { entries } => Sequence(
      [
        Words("Dict "),
        spaced_listed(
          opening: "{",
          items: [entry_form(site, entry, place) for entry in entries],
          closing: "}",
        ),
      ],
    ),
    SetLiteral { elements } => Sequence(
      [
        Words("Set "),
        spaced_listed(
          opening: "{",
          items: [expression(
            site,
            part: element,
            place: inside(place),
          ) for element in elements],
          closing: "}",
        ),
      ],
    ),
    Comprehension { element, clauses, condition, of_dict } => {
      mut parts: List[Document] = []
      if of_dict {
        mut parts.push(Words("Dict { "))
        mut parts.push(entry_form(site, entry: element, place))
      } else {
        mut parts.push(Words("["))
        mut parts.push(
          operand(site, part: element, place: inside(place), limit: 17),
        )
      }
      for clause in clauses {
        mut parts.push(Words(" for "))
        match clause.binder {
          NamedBinder(name) => mut parts.push(Words(name)),
          PatternBinder(taken) => mut parts.push(
            pattern_form(
              site,
              pattern: taken.pattern,
              start: taken.start,
              head: false,
            ),
          ),
        }
        mut parts.push(Words(" in "))
        mut parts.push(
          operand(
            site,
            part: clause.iterable,
            place: Place { ...inside(place), chained: false },
            limit: 17,
          ),
        )
      }
      match condition {
        Some(kept) => {
          mut parts.push(Words(" where "))
          mut parts.push(
            operand(
              site,
              part: kept,
              place: Place { ...inside(place), chained: false },
              limit: 17,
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
        if step.arguments.len() > 0 {
          mut rest.push(arguments_form(site, arguments: step.arguments, place))
        }
      }
      Group(
        Sequence(
          [
            operand(site, part: first, place: of_operand(place), limit: 11),
            Nested(Sequence(rest)),
          ],
        ),
      )
    },
  }
}

/// An expression written from its node alone.
fn plain_form(site: Site, part: Placed, place: Place) -> Document {
  match part.written.form {
    Integer { value } => Words(render_number(value)),
    Decimal { digits, exponent } => Words(render_decimal(digits, exponent)),
    Text { value } => Words(string_form(site, value)),
    Local { binder } => Words(binder_name(site, index: binder)),
    Global { key } => Words(global_text(site, key)),
    SelfType => Words("Self"),
    It => Words(
      if site.it_is_self && !place.refined {
        "self"
      } else {
        "it"
      },
    ),
    Call { .. } => match sugar_readers.read_call(site, part) {
      Some(reading) => written_form(site, part, place, reading),
      None => Words("?"),
    },
    Lambda { parameters, body } => lambda_form(
      site,
      part,
      place,
      parameters,
      body,
    ),
    Construct { named, value } => {
      name := written_name(site, key: named)
      content := placed(written: value, start: part.start)
      match value.form {
        RecordLiteral { base, fields } => Sequence(
          [
            Words(name + " "),
            record_literal_form(
              site,
              part: content,
              place,
              base,
              fields,
              named: named,
            ),
          ],
        ),
        Tuple { elements } => if elements.len() >= 2
          && holds_tuple(site, named) {
          Sequence(
            [
              Words(name),
              listed(
                opening: "(",
                items: [expression(
                  site,
                  part: element,
                  place: inside(place),
                ) for element in placed_in_order(
                  items: elements,
                  start: part.start,
                )],
                closing: ")",
              ),
            ],
          )
        } else {
          Sequence(
            [
              Words(name + "("),
              expression(site, part: content, place: inside(place)),
              Words(")"),
            ],
          )
        },
        _ => Sequence(
          [
            Words(name),
            listed(
              opening: "(",
              items: [
                operand(
                  site,
                  part: content,
                  place: Place {
                    ...inside(place),
                    chained: false,
                    argument: true,
                  },
                  limit: 18,
                ),
              ],
              closing: ")",
            ),
          ],
        ),
      }
    },
    RecordLiteral { base, fields } => record_literal_form(
      site,
      part,
      place,
      base,
      fields,
      named: None,
    ),
    Tuple { elements } => listed(
      opening: "(",
      items: [expression(
        site,
        part: element,
        place: inside(place),
      ) for element in placed_in_order(items: elements, start: part.start)],
      closing: ")",
    ),
    ListLiteral { elements } => listed(
      opening: "[",
      items: [expression(
        site,
        part: element,
        place: expecting(
          place: inside(place),
          expected: element_type(site, expected: place.expected),
        ),
      ) for element in placed_in_order(items: elements, start: part.start)],
      closing: "]",
    ),
    FieldAccess { record, field } => Sequence(
      [
        postfix_base(
          site,
          part: placed(written: record, start: part.start),
          place,
        ),
        Words("." + field_name(site, field)),
      ],
    ),
    TupleElement { tuple, index } => {
      match tuple.form {
        It => if !place.refined {
          match site.results.get(index) {
            Some(name) => return Words(name),
            None => (),
          }
        },
        _ => (),
      }
      base := match tuple.form {
        TupleElement { .. } => parenthesized(
          expression(
            site,
            part: placed(written: tuple, start: part.start),
            place: inside(place),
          ),
        ),
        _ => postfix_base(
          site,
          part: placed(written: tuple, start: part.start),
          place,
        ),
      }
      Sequence([base, Words(f".{index}")])
    },
    Block { .. } => element_argument_form(site, part, place) or block_form(
      site,
      part,
      place,
      lined: true,
    ),
    If { condition, then, otherwise } => if_form(
      site,
      part,
      place,
      condition,
      then,
      otherwise,
    ),
    Match { subject, name, arms } => {
      mut head: List[Document] = [
        Words("match "),
        operand(
          site,
          part: placed(written: subject, start: part.start),
          place: before_block(of_operand(place)),
          limit: 17,
        ),
      ]
      mut next := part.start + expression_size(subject)
      match name {
        Some(binder) => {
          mut head.push(Words(" as " + binder_name(site, index: next)))
          next += pattern_size(binder)
        },
        None => (),
      }
      mut head.push(Words(" "))
      mut head.push(
        braced_lines(
          [arm_form(
            site,
            arm,
            place: expecting(place: inside(place), expected: place.expected),
          ) for arm in placed_arms(arms, start: next)],
        ),
      )
      Sequence(head)
    },
    Return { value } => if is_unit(value) {
      Words("return")
    } else {
      Sequence(
        [
          Words("return "),
          operand(
            site,
            part: placed(written: value, start: part.start),
            place: Place {
              ...place,
              chained: true,
              argument: false,
              expected: site.returns,
            },
            limit: 18,
          ),
        ],
      )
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
      site,
      place,
      symbol: "&&",
      level: 14,
      left: placed(written: left, start: part.start),
      right: placed(written: right, start: part.start + expression_size(left)),
    ),
    Or { left, right } => infix_form(
      site,
      place,
      symbol: "||",
      level: 15,
      left: placed(written: left, start: part.start),
      right: placed(written: right, start: part.start + expression_size(left)),
    ),
    Implies { left, right } => infix_form(
      site,
      place,
      symbol: "==>",
      level: 16,
      left: placed(written: left, start: part.start),
      right: placed(written: right, start: part.start + expression_size(left)),
    ),
    Iff { left, right } => infix_form(
      site,
      place,
      symbol: "<=>",
      level: 17,
      left: placed(written: left, start: part.start),
      right: placed(written: right, start: part.start + expression_size(left)),
    ),
    Not { value } => Sequence(
      [
        Words("!"),
        operand(
          site,
          part: placed(written: value, start: part.start),
          place: of_operand(place),
          limit: 4,
        ),
      ],
    ),
    Is { subject, pattern } => Sequence(
      [
        operand(
          site,
          part: placed(written: subject, start: part.start),
          place: of_operand(place),
          limit: 12,
        ),
        Words(" is "),
        pattern_form(
          site,
          pattern,
          start: part.start + expression_size(subject),
          head: place.head,
        ),
      ],
    ),
    Scope { body } => Sequence(
      [
        Words("scope "),
        block_form(
          site,
          part: placed(written: body, start: part.start),
          place: inside(place),
          lined: true,
        ),
      ],
    ),
    Spawn { supervised_, stack, on, task } => {
      mut options: List[Document] = []
      mut next := part.start
      match stack {
        Some(given) => {
          mut options.push(
            Sequence(
              [
                Words("stack: "),
                expression(
                  site,
                  part: placed(written: given, start: next),
                  place: inside(place),
                ),
              ],
            ),
          )
          next += expression_size(given)
        },
        None => (),
      }
      match on {
        Some(given) => {
          mut options.push(
            Sequence(
              [
                Words("on: "),
                expression(
                  site,
                  part: placed(written: given, start: next),
                  place: inside(place),
                ),
              ],
            ),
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
      if options.len() > 0 {
        mut parts.push(listed(opening: "(", items: options, closing: ")"))
      }
      mut parts.push(Words(" "))
      spawned_task := operand(
        site,
        part: placed(written: task, start: next),
        place: Place {
          ...place,
          argument: false,
          untyped: true,
          expected: None,
        },
        limit: 18,
      )
      mut parts.push(spawned_task)
      Sequence(parts)
    },
    Await { tasks } => Sequence(
      [
        Words("await "),
        operand(
          site,
          part: placed(written: tasks, start: part.start),
          place: of_operand(place),
          limit: 2,
        ),
      ],
    ),
    Select { arms } => {
      mut lines: List[Document] = []
      mut next := part.start
      for arm in arms {
        mut line := [
          operand(
            site,
            part: placed(written: arm.operation, start: next),
            place: of_operand(inside(place)),
            limit: 17,
          ),
        ]
        mut body_start := next + expression_size(arm.operation)
        match arm.binding {
          Some(bound) => {
            mut line.push(Words(" as "))
            mut line.push(
              pattern_form(site, pattern: bound, start: body_start, head: false),
            )
            body_start += pattern_size(bound)
          },
          None => (),
        }
        mut line.push(Words(" => "))
        mut line.push(
          expression(
            site,
            part: placed(written: arm.body, start: body_start),
            place: inside(place),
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
      mut next := part.start
      for arm in arms {
        mut line: List[Document] = []
        if arm.supervised_ {
          mut line.push(Words("supervised "))
        }
        mut line.push(
          operand(
            site,
            part: placed(written: arm.task, start: next),
            place: of_operand(inside(place)),
            limit: 17,
          ),
        )
        mut body_start := next + expression_size(arm.task)
        match arm.binding {
          Some(bound) => {
            mut line.push(Words(" as "))
            mut line.push(
              pattern_form(site, pattern: bound, start: body_start, head: false),
            )
            body_start += pattern_size(bound)
          },
          None => (),
        }
        mut line.push(Words(" => "))
        mut line.push(
          expression(
            site,
            part: placed(written: arm.body, start: body_start),
            place: inside(place),
          ),
        )
        mut line.push(Words(","))
        mut lines.push(Sequence(line))
        next += size(RaceArmNode(arm))
      }
      Sequence([Words("race "), braced_lines(lines)])
    },
    Arena { body } => Sequence(
      [
        Words("arena "),
        block_form(
          site,
          part: placed(written: body, start: part.start),
          place: inside(place),
          lined: true,
        ),
      ],
    ),
    Frozen { value, body, .. } => Sequence(
      [
        Words("frozen "),
        operand(
          site,
          part: placed(written: value, start: part.start),
          place: before_block(of_operand(place)),
          limit: 17,
        ),
        Words(
          " as "
            + binder_name(site, index: part.start + expression_size(value))
            + " ",
        ),
        block_form(
          site,
          part: placed(
            written: body,
            start: part.start + expression_size(value) + 1,
          ),
          place: inside(place),
          lined: true,
        ),
      ],
    ),
    Move { value } => Sequence(
      [
        Words("move "),
        operand(
          site,
          part: placed(written: value, start: part.start),
          place: of_operand(place),
          limit: 4,
        ),
      ],
    ),
    SelfValue => Words("self"),
    Mock { mocked, behaviour } => Sequence(
      [
        Words("mock "),
        type_operand(
          site,
          part: placed(written: mocked, start: part.start),
          place: of_type(place),
          limit: 0,
        ),
        Words(
          match behaviour {
            DoesNothing => "",
            Ghost => " with Ghost",
            Generated => " with Generated",
          },
        ),
      ],
    ),
    Old { value } => Sequence(
      [
        Words("old "),
        operand(
          site,
          part: placed(written: value, start: part.start),
          place: of_operand(place),
          limit: 2,
        ),
      ],
    ),
    Comptime { value } => Sequence(
      [
        Words("comptime "),
        operand(
          site,
          part: placed(written: value, start: part.start),
          place: of_operand(place),
          limit: 2,
        ),
      ],
    ),
    Hole { choices } => hole_form(site, part, place, choices),
    _ => type_form(site, part, place: of_type(place), value: false),
  }
}

/// A string literal: raw when the reader asks and it can be, else plain.
fn string_form(site: Site, value: String) -> String {
  if site.settings.raw_strings && can_be_raw(value) {
    "r\"" + value + "\""
  } else {
    render_string(value)
  }
}

/// Whether a raw string can hold a value, and says more than a plain one:
/// it holds a backslash, and no quote or control character.
fn can_be_raw(_value: String) -> Bool {
  mut has_backslash := false
  for index in 0.._value.byte_len() {
    byte := Int(_value.byte_at(index))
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
fn global_text(site: Site, key: Key) -> String {
  if is_core(site, key, name: "True") {
    "true"
  } else if is_core(site, key, name: "False") {
    "false"
  } else {
    written_name(site, key)
  }
}

/// A lambda: `x -> body`, or `(a, b) -> body`; its parameters' types are
/// written unless it is an argument, where the callee gives them.
fn lambda_form(
  site: Site,
  part: Placed,
  place: Place,
  parameters: List[Parameter],
  body: Expression,
) -> Document {
  listed_parameters := placed_parameters(parameters, start: part.start)
  mut body_start := part.start
  mut written: List[Document] = []
  mut bare := parameters.len() == 1
  for item in listed_parameters {
    name := binder_name(site, index: parameter_index(item))
    if place.argument && !site.settings.types {
      mut written.push(Words(mode_mark(item.parameter.mode) + name))
    } else {
      bare = false
      mut written.push(
        Sequence(
          [
            Words(mode_mark(item.parameter.mode) + name + ": "),
            type_document(
              site,
              part: placed(written: item.parameter.type_, start: item.start),
              place: inside(place),
            ),
          ],
        ),
      )
    }
    if item.parameter.mode != Plain {
      bare = false
    }
    body_start = item.start + size(ParameterNode(item.parameter))
  }
  head: Document = if bare {
    Sequence(written)
  } else {
    listed(opening: "(", items: written, closing: ")")
  }
  Sequence(
    [
      head,
      Words(" -> "),
      operand(
        site: with_returns(site, returns: None),
        part: placed(written: body, start: body_start),
        place: Place {
          ...place,
          in_type: false,
          chained: true,
          argument: false,
          expected: None,
        },
        limit: 18,
      ),
    ],
  )
}

/// Parameters that follow one another, each placed after the one before.
pub fn placed_parameters(
  parameters: List[Parameter],
  start: Int,
) -> List[PlacedParameter] {
  mut parts: List[PlacedParameter] = []
  mut next := start
  for parameter in parameters {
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
pub fn type_document(site: Site, part: Placed, place: Place) -> Document {
  type_operand(site, part, place: of_type(place), limit: 5)
}

/// A type as a part of a type that takes parts up to `limit`: in
/// parentheses when its own level is looser.
pub fn type_operand(
  site: Site,
  part: Placed,
  place: Place,
  limit: Int,
) -> Document {
  if type_level(site, written: part.written) > limit {
    parenthesized(
      type_form(
        site,
        part,
        place: Place { ...place, head: false },
        value: false,
      ),
    )
  } else {
    type_form(site, part, place, value: false)
  }
}

/// The level of a type's written form (SPEC.md section 2.4): 0 an atom, 1
/// `T?`, 2 `[]T`, 3 a sum, 4 `A ! E`, 5 a form that runs as far to the right
/// as it can.
pub fn type_level(site: Site, written: Expression) -> Int where 0 <= it <= 5 {
  match written.form {
    Refinement { .. } => 5,
    FunctionType { .. } => 5,
    SumType { .. } => 3,
    TypeApplication { generic, arguments } => match short_notation(
      site,
      generic,
      arguments,
    ) {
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
  site: Site,
  generic: Expression,
  arguments: List[Expression],
) -> Int {
  if site.settings.core {
    0
  } else if site.settings.short_option
    && arguments.len() == 1
    && is_core_global(site, written: generic, name: "Option") {
    1
  } else if site.settings.short_list
    && arguments.len() == 1
    && is_core_global(site, written: generic, name: "List") {
    2
  } else if site.settings.short_result
    && arguments.len() == 2
    && is_core_global(site, written: generic, name: "Result") {
    3
  } else {
    0
  }
}

/// A type's written form. `value` says it is the whole value of a type
/// definition, where a sum that declares members starts on a new line.
pub fn type_form(
  site: Site,
  part: Placed,
  place: Place,
  value: Bool,
) -> Document {
  match part.written.form {
    RecordType { fields, open } => {
      written := fields_form(
        site,
        fields,
        open,
        start: part.start,
        place,
        declared: value,
      )
      if place.head {
        parenthesized(written)
      } else {
        written
      }
    },
    TupleType { elements } => listed(
      opening: "(",
      items: [type_document(
        site,
        part: element,
        place: inside(place),
      ) for element in placed_in_order(items: elements, start: part.start)],
      closing: ")",
    ),
    Named { .. } => member_form(site, part, place, shared: 0, last: true),
    Atom { .. } => member_form(site, part, place, shared: 0, last: true),
    SumType { members } => {
      parts := placed_in_order(items: members, start: part.start)
      if declares_members(members) {
        shared := shared_fields(members)
        mut lines: List[Document] = []
        mut position := 0
        for member in parts {
          position += 1
          lines += [
            Forced,
            member_form(
              site,
              part: member,
              place: Place { ...place, head: false },
              shared,
              last: position == parts.len(),
            ),
          ]
        }
        if shared > 0 {
          match parts.get(0) {
            Some(first) => match first.written.form {
              Named { inner, .. } => match inner.form {
                RecordType { fields, .. } => {
                  lines += [
                    Forced,
                    Words("with "),
                    fields_form(
                      site,
                      fields: fields_before(fields, count: shared),
                      open: false,
                      start: first.start,
                      place: Place { ...place, head: false },
                      declared: true,
                    ),
                  ]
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
        mut rest.push(type_operand(site, part: member, place, limit: 2))
        index += 1
      }
      if members.len() == 0 {
        return Words("Never")
      }
      Group(Nested(Sequence(rest)))
    },
    FunctionType { parameters, result } => {
      listed_parameters := placed_parameters(parameters, start: part.start)
      mut result_start := part.start
      for item in listed_parameters {
        result_start = item.start + size(ParameterNode(item.parameter))
      }
      Sequence(
        [
          listed(
            opening: "(",
            items: [function_type_parameter(
              site,
              item,
              place,
            ) for item in listed_parameters],
            closing: ")",
          ),
          Words(" -> "),
          type_operand(
            site,
            part: placed(written: result, start: result_start),
            place,
            limit: 5,
          ),
        ],
      )
    },
    Refinement { base, predicate } => Sequence(
      [
        match base.form {
          RecordType { fields, open } => if value {
            fields_form(
              site,
              fields,
              open,
              start: part.start,
              place,
              declared: true,
            )
          } else {
            type_operand(
              site,
              part: placed(written: base, start: part.start),
              place,
              limit: 0,
            )
          },
          _ => type_operand(
            site,
            part: placed(written: base, start: part.start),
            place,
            limit: 0,
          ),
        },
        Words(" where "),
        operand(
          site,
          part: placed(
            written: predicate,
            start: part.start + expression_size(base),
          ),
          place: Place {
            ...place,
            in_type: false,
            refined: true,
            chained: false,
            argument: false,
          },
          limit: 17,
        ),
      ],
    ),
    TypeApplication { generic, arguments } => {
      listed_arguments := placed_in_order(
        items: arguments,
        start: part.start + expression_size(generic),
      )
      notation := if place.in_type {
        short_notation(site, generic, arguments)
      } else {
        0
      }
      match (notation, listed_arguments.get(0), listed_arguments.get(1)) {
        (1, Some(inner), _) => Sequence(
          [type_operand(site, part: inner, place, limit: 1), Words("?")],
        ),
        (2, Some(inner), _) => Sequence(
          [Words("[]"), type_operand(site, part: inner, place, limit: 2)],
        ),
        (3, Some(value_type), Some(error_type)) => Sequence(
          [
            type_operand(site, part: value_type, place, limit: 3),
            Words(" ! "),
            type_operand(site, part: error_type, place, limit: 3),
          ],
        ),
        _ => Sequence(
          [
            type_operand(
              site,
              part: placed(written: generic, start: part.start),
              place,
              limit: 0,
            ),
            listed(
              opening: "[",
              items: [type_argument(
                site,
                part: argument,
                place,
              ) for argument in listed_arguments],
              closing: "]",
            ),
          ],
        ),
      }
    },
    Local { binder } => Words(binder_name(site, index: binder)),
    Global { key } => Words(written_name(site, key)),
    SelfType => Words("Self"),
    _ => operand(
      site,
      part,
      place: Place { ...place, in_type: false },
      limit: 17,
    ),
  }
}

/// Fields between braces; `pub` is written for the fields a type
/// definition declares, never in a structural record type; a field's
/// comments stand on the lines after it, where the parser reads them as
/// its own; one per line when any has a doc or a comment, the
/// comment after the field's comma.
pub fn fields_form(
  site: Site,
  fields: List[Field],
  open: Bool,
  start: Int,
  place: Place,
  declared: Bool,
) -> Document {
  mut items: List[Document] = []
  mut lined := false
  mut next := start
  mut commented: List[Document] = []
  for field in fields {
    line := field_line(site, field, start: next, place, declared)
    index := next + size(FieldNode(field)) - 1
    mut items.push(line.written)
    comments := comments_of(site, index)
    mut commented.push(match comments.get(0) {
      Some(only) => if comments.len() == 1 {
        Sequence(
          [line.written, Words(", " + marked_line(marker: "//", text: only))],
        )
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
  if open {
    mut items.push(Words(".."))
    mut commented.push(Words(".."))
  }
  if lined {
    braced_lines(commented)
  } else {
    spaced_listed(opening: "{", items, closing: "}")
  }
}

/// A field: `pub name: type = default`.
pub fn field_line(
  site: Site,
  field: Field,
  start: Int,
  place: Place,
  declared: Bool,
) -> FieldLine {
  index := start + size(FieldNode(field)) - 1
  docs := docs_of(site, index)
  comments := comments_of(site, index)
  mut parts: List[Document] = []
  for doc in docs {
    parts += [Words(marked_line(marker: "///", text: doc)), Forced]
  }
  mut text := ""
  if field.public && declared {
    text = "pub "
  }
  parts += [
    Words(text + name_of_id_or_key(site, field) + ": "),
    type_document(
      site,
      part: placed(written: field.type_, start),
      place: inside(place),
    ),
  ]
  match field.default {
    Some(default) => {
      parts += [
        Words(" = "),
        expression(
          site,
          part: placed(
            written: default,
            start: start + expression_size(field.type_),
          ),
          place: inside(place),
        ),
      ]
    },
    None => (),
  }
  FieldLine {
    written: Sequence(parts),
    lined: docs.len() > 0 || comments.len() > 0,
  }
}

/// A comment's or a doc's line after its marker.
pub fn marked_line(marker, text: String) -> String {
  if text == "" {
    marker
  } else {
    marker + " " + text
  }
}

/// A field's name: its id's in the module printed.
fn name_of_id_or_key(site: Site, field: Field) -> String {
  name_of_id(site, id: field.id)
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
pub fn expression(site: Site, part: Placed, place: Place) -> Document {
  operand(site, part, place, limit: 18)
}

/// A member a sum declares, `Name { … }`, `Name(T)` or `Name`, without its
/// first `shared` fields; any other member is a type. Its comments stand
/// on the lines after it, where the parser reads them as its own; the last
/// member's at the end of its line.
fn member_form(
  site: Site,
  part: Placed,
  place: Place,
  shared: Int,
  last: Bool,
) -> Document {
  index := node_index(part)
  mut parts := comment_lines(comments_of(site, index))
  for doc in docs_of(site, index) {
    parts += [Words(marked_line(marker: "///", text: doc)), Forced]
  }
  mut parts.push(Words("| "))
  match part.written.form {
    Named { id, inner } => {
      mut parts.push(Words(name_of_id(site, id)))
      match inner.form {
        RecordType { fields, open } => {
          later := fields_after(fields, count: shared, start: part.start)
          if later.fields.len() > 0 || open || shared == 0 {
            parts += [
              Words(" "),
              fields_form(
                site,
                fields: later.fields,
                open,
                start: later.start,
                place,
                declared: true,
              ),
            ]
          }
        },
        TupleType { elements } => if elements.len() >= 2 {
          mut parts.push(
            listed(
              opening: "(",
              items: [type_document(
                site,
                part: element,
                place: inside(place),
              ) for element in placed_in_order(
                items: elements,
                start: part.start,
              )],
              closing: ")",
            ),
          )
        } else {
          parts += [
            Words("("),
            type_document(
              site,
              part: placed(written: inner, start: part.start),
              place: inside(place),
            ),
            Words(")"),
          ]
        },
        _ => {
          parts += [
            Words("("),
            type_document(
              site,
              part: placed(written: inner, start: part.start),
              place: inside(place),
            ),
            Words(")"),
          ]
        },
      }
    },
    Atom { id } => mut parts.push(Words(name_of_id(site, id))),
    _ => mut parts.push(type_operand(site, part, place, limit: 2)),
  }
  Sequence(parts)
}

/// The fields after the first `count`, and the index of the first of them.
fn fields_after(fields: List[Field], count, start: Int) -> LaterFields {
  mut rest: List[Field] = []
  mut next := start
  mut index := 0
  for field in fields {
    if index < count {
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
  if _members.len() < 2 {
    return 0
  }
  mut shared: Option[List[Int]] = None
  for member in _members {
    ids := match member.form {
      Named { inner, .. } => match inner.form {
        RecordType { fields, .. } => [field.id for field in fields],
        _ => return 0,
      },
      _ => return 0,
    }
    shared = match shared {
      None => Some(ids),
      Some(earlier) => Some(common_start(first: earlier, second: ids)),
    }
  }
  (shared or []).len()
}

/// The items two lists both start with.
fn common_start(first, second: List[Int]) -> List[Int] {
  mut common: List[Int] = []
  mut index := 0
  mut going := true
  for item in first {
    if going && second.get(index) == Some(item) {
      mut common.push(item)
    } else {
      going = false
    }
    index += 1
  }
  common
}

/// The first `count` fields.
fn fields_before(fields: List[Field], count: Int) -> List[Field] {
  mut first: List[Field] = []
  for field in fields {
    if first.len() < count {
      mut first.push(field)
    }
  }
  first
}

/// A function type's parameter: its mode, its name unless it is named by
/// its position, its type.
fn function_type_parameter(
  site: Site,
  item: PlacedParameter,
  place: Place,
) -> Document {
  name := match item.parameter.id {
    Some(id) => name_of_key(
      site,
      key: Key { module: tree.ModulePath { package: "core", path: [] }, id },
    ),
    None => binder_name(site, index: parameter_index(item)),
  }
  written_type := type_document(
    site,
    part: placed(written: item.parameter.type_, start: item.start),
    place: inside(place),
  )
  if is_position_name(name) {
    Sequence([Words(mode_mark(item.parameter.mode)), written_type])
  } else {
    Sequence(
      [Words(mode_mark(item.parameter.mode) + name + ": "), written_type],
    )
  }
}

/// Whether a name is `_` and digits: the name of an unnamed parameter.
fn is_position_name(_name: String) -> Bool {
  if _name.byte_len() < 2 || Int(_name.byte_at(0)) != 95 {
    return false
  }
  for index in 1.._name.byte_len() {
    byte := Int(_name.byte_at(index))
    if byte < 48 || byte > 57 {
      return false
    }
  }
  true
}

/// An argument of a type application: a type, or a value.
fn type_argument(site: Site, part: Placed, place: Place) -> Document {
  type_operand(
    site,
    part,
    place: Place { ...inside(place), in_type: true },
    limit: 5,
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
  site: Site,
  part: Placed,
  place: Place,
  base: Option[Expression],
  fields: List[FieldValue],
  named: Option[Key],
) -> Document {
  puns := named != None
  declared := match named {
    Some(key) => fields_of(
      world: site.world,
      declared: TypeNamed { key, arguments: [] },
    ) or [],
    None => [],
  }
  mut items: List[Document] = []
  mut next := part.start
  match base {
    Some(spread) => {
      mut items.push(
        Sequence(
          [
            Words("..."),
            operand(
              site,
              part: placed(written: spread, start: next),
              place: Place { ...inside(place), chained: false },
              limit: 17,
            ),
          ],
        ),
      )
      next += expression_size(spread)
    },
    None => (),
  }
  for field in fields {
    name := name_of_key(site, key: field.field)
    punned := puns
      && !site.settings.types
      && match field.value.form {
        Local { binder } => local_name(site, index: binder) == Some(name),
        _ => false,
      }
    if punned {
      mut items.push(Words(name))
    } else {
      mut items.push(
        Sequence(
          [
            Words(name + ": "),
            operand(
              site,
              part: placed(written: field.value, start: next),
              place: Place {
                ...inside(place),
                chained: false,
                argument: true,
                expected: field_type(declared, field: field.field),
              },
              limit: 18,
            ),
          ],
        ),
      )
    }
    next += expression_size(field.value)
  }
  spaced_listed(opening: "{", items, closing: "}")
}

/// A field's declared type among a type's fields, when it is closed.
fn field_type(declared: List[FieldInfo], field: Key) -> Option[Type] {
  for candidate in declared {
    if candidate.key == field {
      return if is_closed(candidate.type_) {
        candidate.type_
      } else {
        None
      }
    }
  }
  None
}

/// Whether a named type holds a tuple of its own, `Pair(a, b)`; a wrapper
/// over one type that is a tuple is written `Ok((a, b))`.
fn holds_tuple(site: Site, named: Key) -> Bool {
  match site.world.members.get(named) {
    Some(member) => match member.payload {
      TuplePayload { .. } => true,
      _ => false,
    },
    None => match site.world.types.get(named) {
      Some(info) => match info.shape {
        TupleShape { .. } => true,
        _ => false,
      },
      None => false,
    },
  }
}

/// A place that expects a type.
pub fn expecting(place: Place, expected: Option[Type]) -> Place {
  Place { ...place, expected }
}

/// The type a list's elements are expected to have, where the list is
/// expected to be a `List` of it.
fn element_type(site: Site, expected: Option[Type]) -> Option[Type] {
  match expected {
    Some(TypeNamed { key, arguments }) => if key == site.core.list
      && arguments.len() == 1 {
      arguments.get(0)
    } else {
      None
    },
    _ => None,
  }
}

/// The base of a call, an index, a field or a postfix sign: in parentheses
/// unless it may be followed by one directly.
fn postfix_base(site: Site, part: Placed, place: Place) -> Document {
  reading := read(site, part, chained: false)
  base_place := of_operand(place)
  if takes_postfix(reading, written: part.written)
    && typed_form(site, part, place) == None {
    written_form(site, part, place: base_place, reading)
  } else {
    typed_form(site, part, place) or parenthesized(
      written_form(site, part, place: inside(place), reading),
    )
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
fn typed_form(site: Site, part: Placed, place: Place) -> Option[Document]
  ensures !site.settings.types ==> it == None {
  if !site.settings.types {
    return None
  }
  written_type := part.written.type_?
  if is_core_global(site, written: written_type, name: "Type")
    || is_type_form(part.written)
    || is_logic(part.written) {
    return None
  }
  if place.untyped {
    return None
  }
  reading := read(site, part, chained: false)
  inner := Place { ...inside(place), chained: false }
  Sequence(
    [
      Words("("),
      operand_unchecked(site, part, place: inner, reading, limit: 12),
      Words(": "),
      type_document(
        site,
        part: placed(written: written_type, start: 0),
        place: inner,
      ),
      Words(")"),
    ],
  )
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
  site: Site,
  part: Placed,
  place: Place,
  reading: Reading,
  limit: Int,
) -> Document {
  if level_of(reading, written: part.written) > limit {
    parenthesized(written_form(site, part, place: inside(place), reading))
  } else {
    written_form(site, part, place, reading)
  }
}

/// A field's name; `value`, a distinct type's, for a field of core that
/// no module names.
fn field_name(site: Site, field: Key) -> String {
  if field.module.package == "core" && !has_name(site, key: field) {
    "value"
  } else {
    name_of_key(site, key: field)
  }
}

/// `f(mut xs[i])`: the call a block is the stored form of, when the block
/// copies an element under a binder no program named, calls with the copy
/// and sets the element back.
fn element_argument_form(
  site: Site,
  part: Placed,
  place: Place,
) -> Option[Document] {
  if site.settings.core {
    return None
  }
  match part.written.form {
    Block { statements, result } => {
      if statements.len() != 3 {
        return None
      }
      first_start := part.start
      (copied, second_start) := match statements.get(0) {
        Some(Bind { pattern, value }) => match pattern.form {
          Binding { .. } => if local_name(site, index: first_start) == None {
            (value, first_start + statement_size(Bind { pattern, value }))
          } else {
            return None
          },
          _ => return None,
        },
        _ => return None,
      }
      plain := without_types(site)
      copied_text := flat_text(
        site: plain,
        part: placed(written: copied, start: first_start + 1),
        place: inside(place),
      )
      second := statements.get(1)?
      third_start := second_start + statement_size(second)
      set := match statements.get(2) {
        Some(Evaluate { value: setting }) => read_index_set(
          site,
          part: placed(written: setting, start: third_start),
        )?,
        _ => return None,
      }
      match set.value.written.form {
        Local { binder } => if binder != first_start {
          return None
        },
        _ => return None,
      }
      if flat_text(site: plain, part: set.base, place: inside(place))
        + "["
        + keys_text(site: plain, keys: set.keys, around: inside(place))
        + "]"
        != copied_text {
        return None
      }
      through := writing_as(site, binder: first_start, text: copied_text)
      match second {
        Bind { pattern, value: call } => match (pattern.form, result.form) {
          (Binding { .. }, Local { binder }) => if binder == second_start
            && local_name(site, index: second_start) == None {
            operand(
              site: through,
              part: placed(written: call, start: second_start + 1),
              place,
              limit: 18,
            )
          } else {
            None
          },
          _ => None,
        },
        Evaluate { value: call } => if is_unit(result) {
          operand(
            site: through,
            part: placed(written: call, start: second_start),
            place,
            limit: 18,
          )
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
  Site { ..._site, settings: Settings { ..._site.settings, types: false } }
}

/// An expression's text on one line.
fn flat_text(site: Site, part: Placed, place: Place) -> String {
  render(
    document: operand(
      site,
      part,
      place: Place { ...place, chained: false },
      limit: 2,
    ),
    width: 1000000,
    indentation: 2,
  )
}

/// The keys of an index as text.
fn keys_text(site: Site, keys: List[Placed], around: Place) -> String {
  join(
    parts: [render(
      document: expression(site, part: key, place: around),
      width: 1000000,
      indentation: 2,
    ) for key in keys],
    separator: ", ",
  )
}

/// A block: `{}`, `{ value }` when it holds one value that fits its line,
/// else a line for each statement. `()` is written as the value only after
/// an expression statement, which would be read as the value otherwise.
pub fn block_form(
  site: Site,
  part: Placed,
  place: Place,
  lined: Bool,
) -> Document {
  match part.written.form {
    Block { statements, result } => {
      mut lines: List[Document] = []
      mut next := part.start
      mut last_is_expression := false
      for statement in statements {
        mut lines.push(statement_form(site, statement, start: next, place))
        last_is_expression = match statement {
          Evaluate { .. } => true,
          _ => false,
        }
        next += statement_size(statement)
      }
      value := expression(
        site,
        part: placed(written: result, start: next),
        place: Place {
          ...inside(place),
          proof: place.proof,
          argument: place.argument,
          expected: place.expected,
        },
      )
      if statements.len() == 0 {
        if is_unit(result) {
          return Words("{}")
        }
        if lined {
          return braced_lines([value])
        }
        return Group(
          Sequence(
            [
              Words("{"),
              Nested(Sequence([Line(" "), value])),
              Line(" "),
              Words("}"),
            ],
          ),
        )
      }
      if !is_unit(result) || last_is_expression && !place.proof {
        mut lines.push(value)
      }
      braced_lines(lines)
    },
    _ => Group(
      Sequence(
        [
          Words("{"),
          Nested(
            Sequence([Line(" "), expression(site, part, place: inside(place))]),
          ),
          Line(" "),
          Words("}"),
        ],
      ),
    ),
  }
}

/// A statement: its comments above it, then its written form.
pub fn statement_form(
  site: Site,
  statement: Statement,
  start: Int,
  place: Place,
) -> Document {
  comments := comment_lines(
    comments_of(site, index: start + statement_size(statement) - 1),
  )
  Sequence(comments + [bare_statement(site, statement, start, place)])
}

/// `//` lines, each on a line of its own, before what they are about.
pub fn comment_lines(_comments: List[String]) -> List[Document] {
  mut lines: List[Document] = []
  for comment in _comments {
    mut lines.push(Words(marked_line(marker: "//", text: comment)))
    mut lines.push(Forced)
  }
  lines
}

fn bare_statement(
  site: Site,
  statement: Statement,
  start: Int,
  place: Place,
) -> Document {
  around := Place { ...inside(place), proof: place.proof }
  match statement {
    Bind { pattern, value } => {
      value_part := placed(written: value, start: start + pattern_size(pattern))
      match pattern.form {
        Binding { mutable } => {
          name := binder_name(site, index: start)
          mark := if mutable {
            "mut "
          } else {
            ""
          }
          if binding_type_left_out(site, pattern, part: value_part) {
            Sequence(
              [
                Words(mark + name + " := "),
                expression(site, part: value_part, place: around),
              ],
            )
          } else {
            match pattern.type_ {
              Some(bound) => Sequence(
                [
                  Words(mark + name + ": "),
                  type_document(
                    site,
                    part: placed(written: bound, start: 0),
                    place: around,
                  ),
                  Words(" = "),
                  operand(
                    site,
                    part: value_part,
                    place: Place {
                      ...around,
                      argument: true,
                      expected: closed_type(bound),
                    },
                    limit: 18,
                  ),
                ],
              ),
              None => Sequence(
                [
                  Words(mark + name + " := "),
                  expression(site, part: value_part, place: around),
                ],
              ),
            }
          }
        },
        _ => Sequence(
          [
            pattern_form(site, pattern, start, head: false),
            Words(" := "),
            expression(site, part: value_part, place: around),
          ],
        ),
      }
    },
    Assign { place: target, value } => {
      target_part := placed(written: target, start)
      value_part := placed(
        written: value,
        start: start + expression_size(target),
      )
      mark := match target.form {
        Local { .. } => "",
        _ => "mut ",
      }
      target_form := Sequence(
        [
          Words(mark),
          operand(
            site: without_types(site),
            part: target_part,
            place: Place { ...around, chained: false },
            limit: 2,
          ),
        ],
      )
      match read(site, part: value_part, chained: false) {
        Infix { symbol, left, right, .. } => if left.written == target
          && !site.settings.core
          && !site.settings.types
          && (symbol == "+"
            || symbol == "-"
            || symbol == "*"
            || symbol == "/"
            || symbol == "%") {
          return Sequence(
            [
              target_form,
              Words(" " + symbol + "= "),
              expression(site, part: right, place: around),
            ],
          )
        },
        _ => (),
      }
      Sequence(
        [
          target_form,
          Words(" = "),
          expression(site, part: value_part, place: around),
        ],
      )
    },
    While { condition, invariants, decreases_: decreasing, body } => {
      clauses_start := start + expression_size(condition)
      mut body_start := clauses_start
      for clause in invariants + decreasing {
        body_start += expression_size(clause)
      }
      body_form := block_form(
        site,
        part: placed(written: body, start: body_start),
        place: around,
        lined: true,
      )
      if is_core_global(site, written: condition, name: "True")
        && invariants.len() == 0
        && decreasing.len() == 0
        && !site.settings.core {
        return Sequence([Words("loop "), body_form])
      }
      Sequence(
        [
          Words("while "),
          operand(
            site,
            part: placed(written: condition, start),
            place: before_block(Place { ...around, chained: false }),
            limit: 17,
          ),
          loop_clauses(
            site,
            invariants,
            decreasing,
            start: clauses_start,
            place: around,
          ),
          Words(" "),
          body_form,
        ],
      )
    },
    For { pattern, iterable, invariants, decreases_: decreasing, unrolled, body } => {
      iterable_start := start + pattern_size(pattern)
      clauses_start := iterable_start + expression_size(iterable)
      mut body_start := clauses_start
      for clause in invariants + decreasing {
        body_start += expression_size(clause)
      }
      Sequence(
        [
          Words(
            if unrolled {
              "comptime for "
            } else {
              "for "
            },
          ),
          pattern_form(site, pattern, start, head: true),
          Words(" in "),
          operand(
            site,
            part: placed(written: iterable, start: iterable_start),
            place: before_block(Place { ...around, chained: false }),
            limit: 17,
          ),
          loop_clauses(
            site,
            invariants,
            decreasing,
            start: clauses_start,
            place: around,
          ),
          Words(" "),
          block_form(
            site,
            part: placed(written: body, start: body_start),
            place: around,
            lined: true,
          ),
        ],
      )
    },
    Assert { condition, proof } => {
      mut parts: List[Document] = [
        Words("assert "),
        operand(
          site,
          part: placed(written: condition, start),
          place: Place { ...around, chained: false },
          limit: 17,
        ),
      ]
      match proof {
        Some(given) => {
          parts += [
            Words(" by "),
            proof_form(
              site,
              part: placed(
                written: given,
                start: start + expression_size(condition),
              ),
              place: around,
            ),
          ]
        },
        None => (),
      }
      Sequence(parts)
    },
    Debug { value } => Sequence(
      [
        Words("dbg "),
        expression(site, part: placed(written: value, start), place: around),
      ],
    ),
    Evaluate { value } => {
      part := placed(written: value, start)
      if !site.settings.core {
        match read_index_set(site, part) {
          Some(set) => return Sequence(
            [
              Words("mut "),
              operand(
                site,
                part: set.base,
                place: Place { ...around, chained: false },
                limit: 2,
              ),
              listed(
                opening: "[",
                items: [expression(
                  site,
                  part: key,
                  place: around,
                ) for key in set.keys],
                closing: "]",
              ),
              Words(" = "),
              expression(site, part: set.value, place: around),
            ],
          ),
          None => (),
        }
      }
      if !site.settings.core {
        match nested_place_form(typed_site: site, part, around) {
          Some(written) => return written,
          None => (),
        }
      }
      if place.proof {
        match value.form {
          Match { .. } => return expression(
            site,
            part,
            place: Place { ...around, proof: true },
          ),
          If { .. } => return expression(
            site,
            part,
            place: Place { ...around, proof: true },
          ),
          _ => (),
        }
      }
      expression(
        site,
        part,
        place: Place { ...around, proof: false, untyped: true },
      )
    },
    Simplify { laws, once_ } => {
      mut parts: List[Document] = [
        Words(
          if once_ {
            "simplify once"
          } else {
            "simplify"
          },
        ),
      ]
      if laws.len() > 0 {
        mut parts.push(Words(" by "))
        mut parts.push(
          joined(
            items: [operand(
              site,
              part: used,
              place: Place { ...around, chained: false },
              limit: 17,
            ) for used in placed_in_order(items: laws, start)],
            separator: ", ",
          ),
        )
      }
      Sequence(parts)
    },
    Fact { law_: used } => expression(
      site,
      part: placed(written: used, start),
      place: Place { ...around, proof: false },
    ),
    Unfold { functions } => Words(
      "unfold "
        + join(
          parts: [written_name(site, key) for key in functions],
          separator: ", ",
        ),
    ),
    Witness { value } => Sequence(
      [
        Words("witness "),
        expression(site, part: placed(written: value, start), place: around),
      ],
    ),
    Assume { condition } => match condition {
      Some(given) => Sequence(
        [
          Words("assume "),
          expression(site, part: placed(written: given, start), place: around),
        ],
      ),
      None => Words("assume"),
    },
    Lemma { condition, proof } => Sequence(
      [
        Words(
          "lemma "
            + binder_name(site, index: start + statement_size(statement) - 1)
            + ": ",
        ),
        operand(
          site,
          part: placed(written: condition, start),
          place: Place { ...around, chained: false },
          limit: 17,
        ),
        Words(" by "),
        proof_form(
          site,
          part: placed(
            written: proof,
            start: start + expression_size(condition),
          ),
          place: around,
        ),
      ],
    ),
    Calc { first, steps } => {
      mut lines := [
        expression(
          site,
          part: placed(written: first, start),
          place: Place { ...around, chained: false },
        ),
      ]
      mut next := start + expression_size(first)
      for step in steps {
        relation := match operator_sign(site, key: step.relation) {
          Some(sign) => sign.symbol,
          None => "==",
        }
        mut line: List[Document] = [
          Words(relation + " "),
          operand(
            site,
            part: placed(written: step.value, start: next),
            place: Place { ...around, chained: false },
            limit: 12,
          ),
        ]
        next += expression_size(step.value)
        match step.proof {
          Some(given) => {
            line += [
              Words(" by "),
              proof_form(
                site,
                part: placed(written: given, start: next),
                place: around,
              ),
            ]
            next += expression_size(given)
          },
          None => (),
        }
        mut lines.push(Sequence(line))
      }
      Sequence([Words("calc "), braced_lines(lines)])
    },
    Decide { procedure } => Words(
      match procedure {
        Arithmetic => "arithmetic",
        Nonlinear => "nonlinear",
        Bits => "bits",
        Compute => "compute",
        Auto => "auto",
      },
    ),
  }
}

/// Whether a binding's type is left out: inference gives a binding with no
/// written type its value's type without refinement (SPEC.md section 6.4),
/// so the type is left out when that is the type stored and the value's
/// type does not depend on the type its place expects.
pub fn binding_type_left_out(
  site: Site,
  pattern: Pattern,
  part: Placed,
) -> Bool {
  value := part.written
  match (pattern.type_, value.type_) {
    (Some(bound), Some(given)) => mentions_unnamed(site, written: bound)
      || !mentions_kept(site, written: bound)
        && is_binding_type_of(site, pattern, bound, given)
        && (synthesizes(site, written: value)
          || some_arms_settle(site, part, given)),
    _ => false,
  }
}

/// Whether `bound` is the type a binding with no written type gets from a
/// value of type `given`: the value's type without refinement, and for a
/// `mut` binding of a member of a sum, that sum.
fn is_binding_type_of(
  site: Site,
  pattern: Pattern,
  bound, given: Expression,
) -> Bool {
  mutable := match pattern.form {
    Binding { mutable: is_mutable } => is_mutable,
    _ => false,
  }
  match (closed_type(bound), closed_type(given)) {
    (Some(wanted), Some(found)) => {
      plain := unrefined(world: site.world, declared: found)
      if mutable {
        wanted == as_sum(world: site.world, declared: plain)
      } else {
        wanted == plain
      }
    },
    _ => bound == without_refinement(given),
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
pub fn synthesizes(site: Site, written: Expression) -> Bool {
  match written.form {
    Local { .. } => true,
    Global { key } => match site.world.members.get(key) {
      Some(member) => member.generics == 0,
      None => site.world.constants.get(key) != None,
    },
    FieldAccess { .. } => true,
    TupleElement { .. } => true,
    Integer { .. } => has_core_type(site, written, name: "Int"),
    Decimal { .. } => has_core_type(site, written, name: "Real"),
    Text { .. } => has_core_type(site, written, name: "String"),
    And { .. } => true,
    Or { .. } => true,
    Implies { .. } => true,
    Iff { .. } => true,
    Not { .. } => true,
    Is { .. } => true,
    Call { target, arguments } => {
      key := named_key(target) or { return false }
      signature := signature_of(site, key) or { return false }
      if signature.generic {
        if arguments.len() == 0
          || signature.settled_by_context
          || !result_follows_arguments(site, target) {
          return false
        }
        for argument in arguments {
          if !synthesizes(site, written: argument.value) {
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
        if synthesizes(site, written: argument.value) {
          anchored = true
        } else if !is_literal(argument.value) {
          return false
        }
      }
      anchored
    },
    Construct { named, value } => declared_without_parameters(site, key: named)
      || synthesizes(site, written: value) && has_head(written, key: named),
    Tuple { elements } => {
      for element in elements {
        if !synthesizes(site, written: element) {
          return false
        }
      }
      is_tuple_of_its_elements(value: written, elements)
    },
    ListLiteral { elements } => {
      if elements.len() == 0 {
        return false
      }
      first := elements.get(0) or written
      for element in elements {
        if !synthesizes(site, written: element)
          || element.type_ != first.type_ {
          return false
        }
      }
      is_list_of(list: written, first)
    },
    // a block read with no expected type is stored with its result's type
    Block { result, .. } => synthesizes(site, written: result)
      && written.type_ == result.type_,
    If { then, otherwise, .. } => branch_settles(
      site,
      branch: then,
      whole: written.type_,
    )
      && branch_settles(site, branch: otherwise, whole: written.type_)
      && (branch_anchors(site, branch: then)
        || branch_anchors(site, branch: otherwise)),
    Match { arms, .. } => {
      mut anchored := false
      for arm in arms {
        if !branch_settles(site, branch: arm.body, whole: written.type_) {
          return false
        }
        if branch_anchors(site, branch: arm.body) {
          anchored = true
        }
      }
      anchored
    },
    Lambda { body, .. } => synthesizes(site, written: body),
    RecordLiteral { base, fields } => {
      if base != None {
        return false
      }
      for field in fields {
        if !synthesizes(site, written: field.value) {
          return false
        }
      }
      true
    },
    Old { value } => synthesizes(site, written: value),
    Mock { .. } => true,
    _ => false,
  }
}

/// Whether an expression's type is core's type of that name.
fn has_core_type(site: Site, written: Expression, name: String) -> Bool {
  match written.type_ {
    Some(stored) => is_core_global(site, written: stored, name),
    None => false,
  }
}

/// Whether every type parameter in a generic callee's result type is in one
/// of its parameters' types, so the arguments settle the call's type.
fn result_follows_arguments(site: Site, target: Target) -> Bool {
  match target {
    Static { definition, .. } => {
      info := site.world.functions.get(definition) or { return false }
      mut given: List[Int] = []
      for parameter in info.parameters {
        generics_in(declared: parameter.type_, found: mut given)
      }
      mut needed: List[Int] = []
      generics_in(declared: info.result, found: mut needed)
      for index in needed {
        if !given.contains(index) {
          return false
        }
      }
      true
    },
    _ => false,
  }
}

/// Adds the indices of the type parameters a type names.
fn generics_in(declared: Type, mut found: List[Int]) {
  match declared {
    TypeNamed { arguments, .. } => {
      for argument in arguments {
        generics_in(declared: argument, mut found)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        generics_in(declared: element, mut found)
      }
    },
    TypeSum { members } => {
      for member in members {
        generics_in(declared: member, mut found)
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        generics_in(declared: field.type_, mut found)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        generics_in(declared: parameter.type_, mut found)
      }
      generics_in(declared: result, mut found)
    },
    TypeRefined { base, .. } => generics_in(declared: base, mut found),
    TypeGeneric { index } => mut found.push(index),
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
fn has_head(written: Expression, key: Key) -> Bool {
  match written.type_ {
    Some(stored) => match stored.form {
      Global { key: head } => head == key,
      TypeApplication { generic, .. } => match generic.form {
        Global { key: head } => head == key,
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
  value: Expression,
  elements: List[Expression],
) -> Bool {
  match value.type_ {
    Some(stored) => match stored.form {
      TupleType { elements: types } => {
        if types.len() != elements.len() {
          return false
        }
        mut index := 0
        for element in elements {
          match (types.get(index), element.type_) {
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
fn is_list_of(list, first: Expression) -> Bool {
  match (list.type_, first.type_) {
    (Some(stored), Some(element)) => match stored.form {
      TypeApplication { arguments, .. } => match arguments.get(0) {
        Some(argument) => arguments.len() == 1 && argument.form == element.form,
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
  site: Site,
  branch: Expression,
  whole: Option[Expression],
) -> Bool {
  if has_core_type(site, written: branch, name: "Never") {
    return true
  }
  if leaves(branch) {
    return false
  }
  if gives_generic_member(site, branch) {
    return member_reads_back(site, branch)
  }
  synthesizes(site, written: branch)
    || is_literal_branch(branch) && branch.type_ == whole
    || is_bare_member(branch)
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
fn gives_generic_member(site: Site, branch: Expression) -> Bool {
  match branch.form {
    Construct { named, .. } => !declared_without_parameters(site, key: named),
    Block { result, .. } => gives_generic_member(site, branch: result),
    _ => false,
  }
}

/// Whether a branch under a constructor of a generic sum reads back with
/// no expected type: the constructor is written there, its value has its
/// type by its form alone, and a block around it is stored with the
/// member's own type, as one read with no expected type is.
fn member_reads_back(site: Site, branch: Expression) -> Bool {
  match branch.form {
    Construct { value, .. } => (synthesizes(site, written: value)
      || is_literal(value))
      && !is_refined(site, written: value),
    Block { result, .. } => match result.form {
      Construct { named, .. } => has_head(written: branch, key: named)
        && member_reads_back(site, branch: result),
      _ => false,
    },
    _ => false,
  }
}

/// Whether an expression's stored type is a refinement: a type parameter
/// found from it is the type without the refinement.
fn is_refined(site: Site, written: Expression) -> Bool {
  match written.type_ {
    Some(stored) => match closed_type(stored) {
      Some(given) => unrefined(world: site.world, declared: given) != given,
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
    Block { statements, result } => statements.len() == 0
      && is_literal_branch(result),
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
    ListLiteral { elements } => elements.len() == 0,
    _ => is_literal(_branch),
  }
}

/// Whether a branch is an atom of a generic sum stored with the atom's own
/// type, `None` as `None[T]`: the type it has with no expected type, its
/// arguments from the branches beside it.
fn is_bare_member(_branch: Expression) -> Bool {
  match _branch.form {
    Global { key } => has_head(written: _branch, key),
    Block { statements, result } => (statements.len() == 0
      || _branch.type_ == result.type_)
      && is_bare_member(result),
    _ => false,
  }
}

/// Whether a branch has its type by its form alone.
fn branch_anchors(site: Site, branch: Expression) -> Bool {
  !leaves(branch) && synthesizes(site, written: branch)
}

/// The expression a block of nothing else holds.
fn alone(_written: Expression) -> Expression {
  match _written.form {
    Block { statements, result } => if statements.len() == 0 {
      result
    } else {
      _written
    },
    _ => _written,
  }
}

/// The type an `Option` or a `Result` holds: its first type argument.
fn held_type(_written: Expression) -> Option[Expression] {
  match _written.type_ {
    Some(stored) => match stored.form {
      TypeApplication { arguments, .. } => arguments.get(0),
      _ => None,
    },
    None => None,
  }
}

/// Whether `x except { P => b, … }` whose arms leave some members has the
/// stored type with no expected type: each arm leaves, or gives a value of
/// the `Result`'s first type by its form alone.
fn some_arms_settle(site: Site, part: Placed, given: Expression) -> Bool {
  payload := match given.form {
    TypeApplication { arguments, .. } => arguments.get(0),
    _ => None,
  }
  match read(site, part, chained: false) {
    Handled { subject, fallback, binder, .. } => match fallback {
      // `x or []`, read with no expected type, stores the literal with the
      // type it has alone, which is `x`'s without its refinements; `x or y`
      // read so has the type `x` holds, and read under a written type has
      // that type
      FallbackBlock(body) => binder == None
        && synthesizes(site, written: subject.written)
        && (is_literal_branch(body.written) && body.written.type_ != Some(given)
          || synthesizes(site, written: alone(body.written)) && held_type(subject.written) == Some(given)),
      FallbackSomeArms(arms) => {
        for arm in arms {
          body := arm.arm.body
          settles := leaves(body)
            || (synthesizes(site, written: body) || is_literal_branch(body))
              && body.type_ == payload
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
  site: Site,
  pattern: Pattern,
  start: Int,
  head: Bool,
) -> Document {
  match pattern.form {
    Wildcard => Words("_"),
    Binding { mutable } => Words(
      if mutable {
        "mut " + binder_name(site, index: start)
      } else {
        binder_name(site, index: start)
      },
    ),
    LiteralPattern { value } => operand(
      site,
      part: placed(written: value, start),
      place: Place { ...anywhere(), head, chained: false, untyped: true },
      limit: 4,
    ),
    NamedPattern { named, inner } => {
      name := written_name(site, key: named)
      match inner.form {
        RecordPattern { fields, rest } => {
          written := Sequence(
            [Words(name + " "), record_pattern_form(site, fields, rest, start)],
          )
          if head {
            parenthesized(written)
          } else {
            written
          }
        },
        TuplePattern { elements } => if elements.len() >= 2
          && holds_tuple(site, named) {
          Sequence(
            [
              Words(name),
              patterns_listed(site, elements, start, opening: "(", closing: ")"),
            ],
          )
        } else {
          Sequence(
            [
              Words(name + "("),
              pattern_form(site, pattern: inner, start, head: false),
              Words(")"),
            ],
          )
        },
        _ => Sequence(
          [
            Words(name + "("),
            pattern_form(site, pattern: inner, start, head: false),
            Words(")"),
          ],
        ),
      }
    },
    RecordPattern { fields, rest } => {
      written := record_pattern_form(site, fields, rest, start)
      if head {
        parenthesized(written)
      } else {
        written
      }
    },
    ListPattern { elements, rest } => {
      mut items: List[Document] = []
      mut next := start
      for element in elements {
        mut items.push(
          pattern_form(site, pattern: element, start: next, head: false),
        )
        next += pattern_size(element)
      }
      match rest {
        Some(remaining) => match remaining.form {
          Binding { .. } => mut items.push(
            Words(".." + binder_name(site, index: next)),
          ),
          _ => mut items.push(Words("..")),
        },
        None => (),
      }
      Sequence([Words("["), joined(items, separator: ", "), Words("]")])
    },
    TuplePattern { elements } => patterns_listed(
      site,
      elements,
      start,
      opening: "(",
      closing: ")",
    ),
    TypeTest { tested, binding } => {
      tested_type := type_operand(
        site,
        part: placed(written: tested, start),
        place: Place { ...of_type(anywhere()), head },
        limit: 2,
      )
      match binding {
        Some(_) => Sequence(
          [
            Words(
              binder_name(site, index: start + expression_size(tested)) + ": ",
            ),
            tested_type,
          ],
        ),
        None => tested_type,
      }
    },
    Alternatives { patterns: alternatives } => {
      mut items: List[Document] = []
      mut next := start
      for alternative in alternatives {
        mut items.push(
          pattern_form(site, pattern: alternative, start: next, head),
        )
        next += pattern_size(alternative)
      }
      joined(items, separator: " | ")
    },
  }
}

/// `{ x, y: p, .. }`: a binding of its field's name is written bare.
fn record_pattern_form(
  site: Site,
  fields: List[FieldPattern],
  rest: Bool,
  start: Int,
) -> Document {
  mut items: List[Document] = []
  mut next := start
  for field in fields {
    name := name_of_key(site, key: field.field)
    punned := match field.pattern.form {
      Binding { mutable } => !mutable
        && local_name(site, index: next) == Some(name),
      _ => false,
    }
    if punned {
      mut items.push(Words(name))
    } else {
      mut items.push(
        Sequence(
          [
            Words(name + ": "),
            pattern_form(site, pattern: field.pattern, start: next, head: false),
          ],
        ),
      )
    }
    next += pattern_size(field.pattern)
  }
  if rest {
    mut items.push(Words(".."))
  }
  if items.len() == 0 {
    return Words("{}")
  }
  Sequence([Words("{ "), joined(items, separator: ", "), Words(" }")])
}

/// Patterns between brackets, on one line.
fn patterns_listed(
  site: Site,
  elements: List[Pattern],
  start: Int,
  opening, closing: String,
) -> Document {
  mut items: List[Document] = []
  mut next := start
  for element in elements {
    mut items.push(
      pattern_form(site, pattern: element, start: next, head: false),
    )
    next += pattern_size(element)
  }
  Sequence([Words(opening), joined(items, separator: ", "), Words(closing)])
}

/// A place before a block.
pub fn before_block(_place: Place) -> Place {
  Place { ..._place, head: true }
}

/// The clauses of a loop, each on a line of its own.
fn loop_clauses(
  site: Site,
  invariants, decreasing: List[Expression],
  start: Int,
  place: Place,
) -> Document {
  mut parts: List[Document] = []
  mut next := start
  head := before_block(Place { ...inside(place), chained: false })
  for invariant_ in invariants {
    parts += [
      Forced,
      Words("invariant "),
      operand(
        site,
        part: placed(written: invariant_, start: next),
        place: head,
        limit: 17,
      ),
    ]
    next += expression_size(invariant_)
  }
  if decreasing.len() > 0 {
    measures := [operand(
      site,
      part: measure,
      place: head,
      limit: 17,
    ) for measure in placed_in_order(items: decreasing, start: next)]
    parts += [
      Forced,
      Words("decreases "),
      joined(items: measures, separator: ", "),
    ]
  }
  Nested(Sequence(parts))
}

/// A proof after `by` or `=>`: its one step, or its block of lines.
pub fn proof_form(site: Site, part: Placed, place: Place) -> Document {
  around := Place { ...inside(place), proof: true }
  match part.written.form {
    Block { statements, result } => {
      if statements.len() == 1 && is_unit(result) {
        match statements.get(0) {
          Some(step) => if is_proof_step(step) {
            return statement_form(
              site,
              statement: step,
              start: part.start,
              place: around,
            )
          },
          None => (),
        }
      }
      block_form(site, part, place: around, lined: true)
    },
    _ => expression(site, part, place: around),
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
  typed_site: Site,
  part: Placed,
  around: Place,
) -> Option[Document] {
  site := without_types(typed_site)
  match part.written.form {
    Block { statements, result } => {
      if !is_unit(result) || statements.len() == 0 {
        return None
      }
      mut starts: List[Int] = []
      mut next := part.start
      for statement in statements {
        mut starts.push(next)
        next += statement_size(statement)
      }
      place_read := read_place(site, statements, starts, index: 0, around)?
      if place_read.steps == 0 {
        return None
      }
      match read(site, part: place_read.value, chained: false) {
        Infix { symbol, left, right, .. } => if flat_text(
          site,
          part: left,
          place: around,
        )
          == place_read.place
          && !typed_site.settings.types
          && (symbol == "+"
            || symbol == "-"
            || symbol == "*"
            || symbol == "/"
            || symbol == "%") {
          return Sequence(
            [
              Words("mut " + place_read.place + " " + symbol + "= "),
              expression(site: typed_site, part: right, place: around),
            ],
          )
        },
        _ => (),
      }
      Sequence(
        [
          Words("mut " + place_read.place + " = "),
          expression(site: typed_site, part: place_read.value, place: around),
        ],
      )
    },
    _ => None,
  }
}

/// The place the statements from `index` on assign, and the value: the
/// statements a nested place is stored as (SPEC.md section 2.8), read from
/// the inside out. A copy of a place under a binder no program named, an
/// element set in it, then the copy assigned back to that place.
fn read_place(
  site: Site,
  statements: List[Statement],
  starts: List[Int],
  index: Int,
  around: Place,
) -> Option[PlaceRead] {
  statement := statements.get(index)?
  start := starts.get(index) or 0
  is_last := index + 1 == statements.len()
  match statement {
    Bind { pattern, value: copied } => {
      match pattern.form {
        Binding { .. } => if local_name(site, index: start) != None {
          return None
        },
        _ => return None,
      }
      set := match statements.get(index + 1) {
        Some(Evaluate { value: setting }) => read_index_set(
          site,
          part: placed(written: setting, start: starts.get(index + 1) or 0),
        )?,
        _ => return None,
      }
      match set.base.written.form {
        Local { binder } => if binder != start {
          return None
        },
        _ => return None,
      }
      outer := read_place(site, statements, starts, index: index + 2, around)?
      copied_text := flat_text(
        site,
        part: placed(written: copied, start: start + 1),
        place: around,
      )
      match outer.value.written.form {
        Local { binder } => if binder != start || outer.place != copied_text {
          return None
        },
        _ => return None,
      }
      through_updates(
        site,
        read_: PlaceRead {
          place: copied_text
            + "["
            + keys_text(site, keys: set.keys, around)
            + "]",
          value: set.value,
          steps: outer.steps + 1,
        },
        around,
      )
    },
    Evaluate { value: setting } => {
      if !is_last {
        return None
      }
      set := read_index_set(site, part: placed(written: setting, start))?
      through_updates(
        site,
        read_: PlaceRead {
          place: flat_text(site, part: set.base, place: around)
            + "["
            + keys_text(site, keys: set.keys, around)
            + "]",
          value: set.value,
          steps: 0,
        },
        around,
      )
    },
    Assign { place: target, value } => {
      if !is_last {
        return None
      }
      through_updates(
        site,
        read_: PlaceRead {
          place: flat_text(
            site,
            part: placed(written: target, start),
            place: around,
          ),
          value: placed(written: value, start: start + expression_size(target)),
          steps: 0,
        },
        around,
      )
    },
    _ => None,
  }
}

/// A place and the value it is given, with each record update of the place
/// itself read as an assignment to the field: `p = { ...p, f: v }` is
/// `p.f = v`.
fn through_updates(site: Site, read_: PlaceRead, around: Place) -> PlaceRead {
  record := match read_.value.written.form {
    Construct { value, .. } => value,
    _ => read_.value.written,
  }
  match record.form {
    RecordLiteral { base, fields } => match (base, fields.get(0)) {
      (Some(spread), Some(field)) => {
        if fields.len() != 1
          || flat_text(
            site,
            part: placed(written: spread, start: read_.value.start),
            place: around,
          )
            != read_.place {
          return read_
        }
        through_updates(
          site,
          read_: PlaceRead {
            place: read_.place + "." + name_of_key(site, key: field.field),
            value: placed(
              written: field.value,
              start: read_.value.start + expression_size(spread),
            ),
            steps: read_.steps + 1,
          },
          around,
        )
      },
      _ => read_,
    },
    _ => read_,
  }
}

/// `if c { a } else { b }`; with no `else` when the other branch is `()`.
fn if_form(
  site: Site,
  part: Placed,
  place: Place,
  condition, then, otherwise: Expression,
) -> Document {
  then_start := part.start + expression_size(condition)
  otherwise_start := then_start + expression_size(then)
  mut parts: List[Document] = [
    Words("if "),
    operand(
      site,
      part: placed(written: condition, start: part.start),
      place: before_block(of_operand(place)),
      limit: 17,
    ),
    Words(" "),
    branch_form(site, part: placed(written: then, start: then_start), place),
  ]
  match otherwise.form {
    Tuple { elements } => if elements.len() > 0 {
      parts += [
        Words(" else "),
        branch_form(
          site,
          part: placed(written: otherwise, start: otherwise_start),
          place,
        ),
      ]
    },
    If { condition: next_condition, then: next_then, otherwise: next_otherwise } => {
      parts += [
        Words(" else "),
        if_form(
          site,
          part: placed(written: otherwise, start: otherwise_start),
          place,
          condition: next_condition,
          then: next_then,
          otherwise: next_otherwise,
        ),
      ]
    },
    _ => {
      parts += [
        Words(" else "),
        branch_form(
          site,
          part: placed(written: otherwise, start: otherwise_start),
          place,
        ),
      ]
    },
  }
  Sequence(parts)
}

/// A branch of an `if`: its block, or braces around any other expression.
fn branch_form(site: Site, part: Placed, place: Place) -> Document {
  match part.written.form {
    Block { .. } => block_form(
      site,
      part,
      place: Place {
        ...inside(place),
        argument: place.argument,
        expected: place.expected,
      },
      lined: true,
    ),
    _ => braced_lines([expression(site, part, place: inside(place))]),
  }
}

/// A match arm: its comments above, then `pattern where condition => body,`.
pub fn arm_form(site: Site, arm: PlacedArm, place: Place) -> Document {
  mut parts := comment_lines(comments_of(site, index: arm.index))
  mut body_start := arm.start + pattern_size(arm.arm.pattern)
  match arm.arm.condition {
    Some(condition) => {
      match arm.arm.pattern.form {
        Wildcard => (),
        _ => {
          mut parts.push(
            pattern_form(
              site,
              pattern: arm.arm.pattern,
              start: arm.start,
              head: false,
            ),
          )
          mut parts.push(Words(" "))
        },
      }
      mut parts.push(Words("where "))
      mut parts.push(
        operand(
          site,
          part: placed(written: condition, start: body_start),
          place: Place { ...place, chained: false, expected: None },
          limit: 17,
        ),
      )
      body_start += expression_size(condition)
    },
    None => mut parts.push(
      pattern_form(
        site,
        pattern: arm.arm.pattern,
        start: arm.start,
        head: false,
      ),
    ),
  }
  mut parts.push(Words(" => "))
  body := placed(written: arm.arm.body, start: body_start)
  if place.proof {
    mut parts.push(proof_form(site, part: body, place))
  } else {
    mut parts.push(expression(site, part: body, place))
  }
  mut parts.push(Words(","))
  Sequence(parts)
}

/// An operator between its operands. A run of one level that groups to the
/// left breaks as one, each line after the first starting with its operator;
/// `-` ends its line instead, since a line that starts with `-` starts a
/// statement, and a range never breaks.
fn infix_form(
  site: Site,
  place: Place,
  symbol: String,
  level: Int,
  left, right: Placed,
) -> Document {
  side := grouping_side(symbol, level)
  around := of_operand(place)
  if level == 11 {
    return Sequence(
      [
        infix_operand(site, part: left, place: around, limit: 10),
        Words(symbol),
        infix_operand(site, part: right, place: around, limit: 10),
      ],
    )
  }
  if level == 3 {
    return Sequence(
      [
        operand_base(site, part: left, place: around),
        Words(" ** "),
        infix_operand(site, part: right, place: around, limit: 4),
      ],
    )
  }
  if side != 1 {
    left_limit := level - 1
    right_limit := if side == 2 {
      level
    } else {
      level - 1
    }
    return Group(
      Sequence(
        [
          infix_operand(site, part: left, place: around, limit: left_limit),
          Nested(
            Sequence(
              [
                Line(" "),
                Words(symbol + " "),
                infix_operand(
                  site,
                  part: right,
                  place: around,
                  limit: right_limit,
                ),
              ],
            ),
          ),
        ],
      ),
    )
  }
  mut symbols_reversed := [symbol]
  mut operands_reversed := [right]
  mut first := left
  mut bound := expression_size(left.written)
  mut going := true
  while going && bound > 0 {
    bound -= 1
    match infix_parts(site, part: first) {
      Some(inner) => if inner.level == level
        && grouping_side(symbol: inner.symbol, level: inner.level) == 1
        && !site.settings.types {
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
  mut index := symbols_reversed.len()
  while index > 0 {
    index -= 1
    sign := symbols_reversed.get(index) or symbol
    match operands_reversed.get(index) {
      Some(next) => {
        if sign == "-" {
          mut rest.push(Words(" -"))
          mut rest.push(Line(" "))
        } else {
          mut rest.push(Line(" "))
          mut rest.push(Words(sign + " "))
        }
        mut rest.push(
          infix_operand(site, part: next, place: around, limit: level - 1),
        )
      },
      None => (),
    }
  }
  Group(
    Sequence(
      [
        infix_operand(site, part: first, place: around, limit: level),
        Nested(Sequence(rest)),
      ],
    ),
  )
}

/// The side an operator of a level groups on: 1 left, 2 right, 0 neither.
fn grouping_side(symbol: String, level: Int) -> Int {
  if level == 11 || level == 13 || level == 17 {
    0
  } else if level == 16 || level == 3 {
    2
  } else {
    1
  }
}

/// An operand of an operator. A handler whose fallback has no braces is
/// parenthesized: `x or d - y` is refused (SPEC.md section 2.9).
fn infix_operand(
  site: Site,
  part: Placed,
  place: Place,
  limit: Int,
) -> Document {
  match read(site, part, chained: false) {
    Handled { fallback, binder, .. } => {
      braced := match fallback {
        FallbackBlock(body) => binder != None
          || tight_fallback(site, body) == None,
        _ => true,
      }
      if !braced && !site.settings.types {
        return parenthesized(
          operand(site, part, place: inside(place), limit: 18),
        )
      }
      operand(site, part, place, limit)
    },
    _ => operand(site, part, place, limit),
  }
}

/// A handler's fallback written without braces: the one value of its
/// block, when that is a tight operand.
fn tight_fallback(site: Site, body: Placed) -> Option[Placed] {
  match body.written.form {
    Block { statements, result } => {
      if statements.len() != 0 || is_unit(result) {
        return None
      }
      value := placed(written: result, start: body.start)
      if is_tight(site, part: value) && !site.settings.types {
        value
      } else {
        None
      }
    },
    _ => None,
  }
}

/// The left operand of `**`: a postfix form.
fn operand_base(site: Site, part: Placed, place: Place) -> Document {
  operand(site, part, place, limit: 2)
}

fn infix_parts(site: Site, part: Placed) -> Option[InfixParts] {
  match read(site, part, chained: false) {
    Infix { symbol, level, left, right } => InfixParts {
      symbol,
      level,
      left,
      right,
    },
    PlainForm => match part.written.form {
      And { left, right } => node_infix(
        symbol: "&&",
        level: 14,
        left,
        right,
        start: part.start,
      ),
      Or { left, right } => node_infix(
        symbol: "||",
        level: 15,
        left,
        right,
        start: part.start,
      ),
      Implies { left, right } => node_infix(
        symbol: "==>",
        level: 16,
        left,
        right,
        start: part.start,
      ),
      Iff { left, right } => node_infix(
        symbol: "<=>",
        level: 17,
        left,
        right,
        start: part.start,
      ),
      _ => None,
    },
    _ => None,
  }
}

/// The parts of a logic node, its operands placed from `start`.
fn node_infix(
  symbol: String,
  level: Int,
  left, right: Expression,
  start: Int,
) -> Option[InfixParts] {
  InfixParts {
    symbol,
    level,
    left: placed(written: left, start),
    right: placed(written: right, start: start + expression_size(left)),
  }
}

/// A hole, `?name`; one that holds a conflict's sides is written between
/// git's markers, or as `?conflict { … }` when the reader asks.
fn hole_form(
  site: Site,
  part: Placed,
  place: Place,
  choices: List[Expression],
) -> Document {
  if choices.len() < 2 {
    return Words("?" + (local_name(site, index: node_index(part)) or "hole"))
  }
  sides := [expression(
    site,
    part: side,
    place: inside(place),
  ) for side in placed_in_order(items: choices, start: part.start)]
  ours: Document = sides.get(0) or Words("")
  theirs: Document = sides.get(1) or Words("")
  if site.settings.conflict_blocks {
    mut entries: List[Document] = [
      Sequence([Words("ours: "), ours]),
      Sequence([Words("theirs: "), theirs]),
    ]
    match sides.get(2) {
      Some(base) => mut entries.push(Sequence([Words("base: "), base])),
      None => (),
    }
    return Sequence(
      [
        Words("?conflict "),
        spaced_listed(opening: "{", items: entries, closing: "}"),
      ],
    )
  }
  mut lines: List[Document] = [AtMargin("<<<<<<< ours"), Forced, ours]
  match sides.get(2) {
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
  site: Site,
  arguments: List[NamedArgument],
  place: Place,
) -> Document {
  written := [argument_form(site, argument, place) for argument in arguments]
  match written.get(0) {
    Some(only) => if written.len() == 1 && flat_width(only) == None {
      return Sequence([Words("("), only, Words(")")])
    },
    None => (),
  }
  listed(opening: "(", items: written, closing: ")")
}

fn argument_form(
  site: Site,
  argument: NamedArgument,
  place: Place,
) -> Document {
  mark := match argument.mode {
    Mutable => "mut ",
    Capability => "cap ",
    _ => "",
  }
  value_place := Place {
    ...inside(place),
    chained: false,
    argument: true,
    untyped: argument.mode == Capability,
    expected: argument.expected,
  }
  value := if starts_marked(site, part: argument.value) {
    parenthesized(expression(site, part: argument.value, place: inside(place)))
  } else {
    operand(site, part: argument.value, place: value_place, limit: 18)
  }
  punned := match argument.value.written.form {
    Local { binder } => local_name(site, index: binder) == Some(argument.name)
      && !site.settings.types,
    _ => false,
  }
  if is_positional(argument.name) || punned {
    Sequence([Words(mark), value])
  } else {
    Sequence([Words(argument.name + ": " + mark), value])
  }
}

/// A handler's subject: as a postfix base, but a handler before it or a
/// marked call needs no parentheses.
fn handler_subject(site: Site, part: Placed, place: Place) -> Document {
  reading := read(site, part, chained: false)
  match reading {
    Handled { .. } => written_form(
      site,
      part,
      place: of_operand(place),
      reading,
    ),
    Propagated { .. } => written_form(
      site,
      part,
      place: of_operand(place),
      reading,
    ),
    Called { .. } => written_form(
      site,
      part,
      place: of_operand(place),
      reading,
    ),
    _ => postfix_base(site, part, place),
  }
}

/// An f-string; a call of `concat` when a piece can't stand on one line.
fn formatted_form(
  site: Site,
  part: Placed,
  place: Place,
  pieces: List[FormatPiece],
) -> Document {
  mut text := "f\""
  for piece in pieces {
    match piece {
      TextPiece(value) => {
        text += format_text(value)
      },
      ValuePiece(value) => {
        document := expression(site, part: value, place: inside(place))
        match flat_width(document) {
          Some(_) => {
            written := render(document, width: 1000000, indentation: 2)
            if written.byte_len() > 0 && Int(written.byte_at(0)) == 123 {
              text += "{(" + written + ")}"
            } else {
              text += "{" + written + "}"
            }
          },
          None => return match sugar_readers.read_call(site, part) {
            Some(reading) => written_form(site, part, place, reading),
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
  end := points.len() - 1
  mut in_code_point := false
  while index < end {
    code := points.get(index) or 0
    if code == 92 && index + 1 < end {
      following := points.get(index + 1) or 0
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
fn entry_form(site: Site, entry: Placed, place: Place) -> Document {
  match entry.written.form {
    Tuple { elements } => {
      parts := placed_in_order(items: elements, start: entry.start)
      match (parts.get(0), parts.get(1)) {
        (Some(key), Some(value)) => Sequence(
          [
            operand(site, part: key, place: inside(place), limit: 17),
            Words(": "),
            operand(site, part: value, place: inside(place), limit: 17),
          ],
        ),
        _ => expression(site, part: entry, place: inside(place)),
      }
    },
    _ => expression(site, part: entry, place: inside(place)),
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
  site: Site,
  expected: Type,
  named: Key,
  value: Expression,
) -> Bool {
  if site.settings.core || site.settings.types || site.kept.contains(named) {
    return false
  }
  literal := is_number_literal(site, written: value)
  if !literal && !synthesizes(site, written: value) {
    return false
  }
  match value.form {
    Construct { named: inner, .. } => if !declared_without_parameters(
      site,
      key: inner,
    ) {
      return false
    },
    Tuple { elements } => if !is_tuple_of_its_elements(value, elements) {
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
    fits_whole := match value.type_ {
      Some(stored) => match closed_type(stored) {
        Some(given) => fits_without_change(
          solver: empty_solver(),
          world: site.world,
          core: site.core,
          actual: given,
          expected,
        ),
        None => true,
      },
      None => true,
    }
    if fits_whole {
      return false
    }
  }
  match unrefined(world: site.world, declared: expected) {
    TypeNamed { key, arguments } => {
      info := site.world.types.get(key) or { return false }
      match info.shape {
        DistinctShape { underlying } => key == named
          && accepted_at(
            site,
            value,
            inner: substitute(declared: underlying, arguments),
          ),
        SumShape { members } => {
          if info.generics == 0 {
            return false
          }
          mut accepting := 0
          mut ours := false
          for member in members {
            match member {
              TypeNamed { key: member_key, .. } => match site.world.members.get(
                member_key,
              ) {
                Some(member_info) => match member_info.payload {
                  WrapperPayload { inner } => match inner {
                    TypeGeneric { .. } => if accepted_at(
                      site,
                      value,
                      inner: substitute(declared: inner, arguments),
                    ) {
                      accepting += 1
                      if member_key == named {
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
fn is_number_literal(site: Site, written: Expression) -> Bool {
  match written.form {
    Integer { .. } => true,
    Decimal { .. } => true,
    Call { .. } => match sugar_readers.read_operator(
      site,
      part: placed(written, start: 0),
    ) {
      Some(PrefixSign { symbol, value }) => symbol == "-"
        && is_number_literal(site, written: value.written),
      _ => false,
    },
    _ => false,
  }
}

/// Whether a value may be given where `inner` is expected: its type fits,
/// or fits the type a `distinct` one is over. A number literal is taken to
/// fit every number type, so a constructor is kept wherever a literal could
/// go to two members.
fn accepted_at(site: Site, value: Expression, inner: Type) -> Bool {
  wanted := unrefined(world: site.world, declared: inner)
  over := match wanted {
    TypeNamed { key, arguments } => match site.world.types.get(key) {
      Some(info) => match info.shape {
        DistinctShape { underlying } => unrefined(
          world: site.world,
          declared: substitute(declared: underlying, arguments),
        ),
        _ => wanted,
      },
      None => wanted,
    },
    _ => wanted,
  }
  if is_number_literal(site, written: value) {
    return match over {
      TypeNamed { key, .. } => is_number(core: site.core, key),
      _ => false,
    }
  }
  match value.type_ {
    Some(stored) => match closed_type(stored) {
      Some(given) => fits_without_change(
        solver: empty_solver(),
        world: site.world,
        core: site.core,
        actual: given,
        expected: inner,
      )
        || fits_without_change(
          solver: empty_solver(),
          world: site.world,
          core: site.core,
          actual: given,
          expected: over,
        ),
      None => true,
    },
    None => true,
  }
}

/// Whether a written form holds a `{` that a head would read as its block:
/// a record literal, a block, a collection literal.
fn opens_with_brace(reading: Reading, written: Expression) -> Bool {
  match reading {
    DictLiteral { .. } => true,
    SetLiteral { .. } => true,
    Comprehension { of_dict, .. } => of_dict,
    PlainForm => match written.form {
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
    Compared { .. } => match written.form {
      Block { .. } => false,
      _ => false,
    },
    _ => false,
  }
}

/// An operand no looser than its place takes, with no `{` a head would
/// read as its block, is written as it is.
law tighter_operand_is_bare(site: Site, part: Placed, place: Place, limit: Int)
  requires !place.in_type
    && !site.settings.types
    && !place.head
    && place.expected == None
    && level_of(
      reading: read(site, part, chained: place.chained),
      written: part.written,
    )
      <= limit
  holds operand(site, part, place, limit)
    == written_form(
      site,
      part,
      place,
      reading: read(site, part, chained: place.chained),
    )
