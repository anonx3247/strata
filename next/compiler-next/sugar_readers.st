//! The readers of sugar: one per sugar form of SPEC.md section 2, each recognising the core form its table states in a stored tree and giving back the parts the sugar is written from; and the level of each written form (section 2.5).

use tree.{
  Key,
  Expression,
  ExpressionForm,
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
  Target,
  Static,
  Bound,
  Dynamic,
  Value,
  Argument,
  Parameter,
  ParameterMode,
  Plain,
  Mutable,
  Capability,
  AtComptime,
  Statement,
  Bind,
  Assign,
  While,
  Evaluate,
  Pattern,
  PatternForm,
  Wildcard,
  Binding,
  LiteralPattern,
  NamedPattern,
  Arm,
}

use walk.{
  Node,
  ExpressionNode,
  PatternNode,
  StatementNode,
  ParameterNode,
  ArmNode,
  size,
}

use print_scope.{
  Site,
  Signature,
  SignatureParameter,
  signature_of,
  takes_self,
  name_of_key,
  written_name,
  is_core,
  is_core_global,
  local_name,
  binder_name,
  is_closed,
  expression_size,
}

use world.{Type}

/// The form an expression is written in.
pub type Reading =
  // by its node alone
  | PlainForm
  | Infix { pub symbol: String, pub level: Int, pub left: Placed, pub right: Placed }
  | PrefixSign { pub symbol: String, pub value: Placed }
  // `a < b <= c`
  | Compared { pub operands: List[Placed], pub symbols: List[String] }
  | Indexed { pub base: Placed, pub keys: List[Placed] }
  | RangeTo { pub end: Placed }
  | RangeFrom { pub begin: Placed }
  | Called { pub callee: Callee, pub receiver: Option[Placed], pub marked: Bool, pub arguments: List[NamedArgument] }
  // `x!`, `x?`
  | Propagated { pub subject: Placed, pub sign: String, pub marked: Bool }
  // `x or …`, `x except …`
  | Handled { pub subject: Placed, pub keyword: String, pub binder: Option[String], pub fallback: Fallback, pub marked: Bool }
  | Formatted { pub pieces: List[FormatPiece] }
  | DictLiteral { pub entries: List[Placed] }
  | SetLiteral { pub elements: List[Placed] }
  | Comprehension { pub element: Placed, pub clauses: List[Clause], pub condition: Option[Placed], pub of_dict: Bool }
  | Piped { pub first: Placed, pub steps: List[PipeStep] }

/// An expression and the index of the first node below it.
pub type Placed = { pub written: Expression, pub start: Int }

/// What a call calls, as it is written.
pub type Callee =
  | NamedCallee(String)
  | ValueCallee(Placed)

/// An argument with the name and mode of the parameter it is for.
pub type NamedArgument = {
  pub name: String,
  pub mode: ParameterMode,
  pub value: Placed,
  // the parameter's type, when the callee is known and the type is closed
  pub expected: Option[Type],
}

/// What a handler does when its subject holds no value.
pub type Fallback =
  // `x or { b }`, `x except e { b }`: the block
  | FallbackBlock(Placed)
  // `x except { P => b, … }`, the arms covering every member of the error
  | FallbackArms(List[PlacedArm])
  // the same, the arms leaving some members: a `Result` of the rest
  | FallbackSomeArms(List[PlacedArm])

/// A match arm, the index of the first node below it and its own.
pub type PlacedArm = { pub arm: Arm, pub start: Int, pub index: Int }

/// A part of an f-string.
pub type FormatPiece =
  | TextPiece(String)
  | ValuePiece(Placed)

/// One `for binder in iterable` of a comprehension.
pub type Clause = { pub binder: ClauseBinder, pub iterable: Placed }

pub type ClauseBinder =
  | NamedBinder(String)
  | PatternBinder(PlacedPattern)

/// A pattern and the index of the first node below it.
pub type PlacedPattern = { pub pattern: Pattern, pub start: Int }

/// A step of a pipe: the callee and the arguments written after the piped
/// value.
pub type PipeStep = { pub name: String, pub arguments: List[NamedArgument] }

pub type OperatorSign = { pub symbol: String, pub level: Int, pub shape: OperatorShape }

/// How an operator of core is written.
pub type OperatorShape =
  | InfixShape
  | PrefixShape
  | IndexShape
  | IndexSetShape
  | RangeToShape
  | RangeFromShape

/// The parts of `mut xs[i] = v`: the call `Index.set(mut xs, i, v)`.
pub type IndexSet = { pub base: Placed, pub keys: List[Placed], pub value: Placed }

/// The parts of `receiver.method(lambda)`: a method call with one argument,
/// a lambda of one plain parameter.
type MethodOverLambda = {
  receiver: Placed,
  binder: ClauseBinder,
  // the binder's name, when a program wrote one
  name: Option[String],
  body: Placed,
}

/// A match's subject and its two arms.
type TwoArms = { subject: Placed, first: PlacedArm, second: PlacedArm }

/// The index of a placed expression's own node.
pub fn node_index(_part: Placed) -> Int {
  _part.start + expression_size(_part.written) - 1
}

/// The index after a placed expression's nodes.
pub fn after(_part: Placed) -> Int {
  _part.start + expression_size(_part.written)
}

/// `mut xs[i] = v`, when a statement's expression is core's `Index.set`.
pub fn read_index_set(_site: Site, _part: Placed) -> Option[IndexSet] {
  match _part.written.form {
    Call { target, arguments } => {
      key := named_key(target)?
      sign := operator_sign(_site, key)?
      values := argument_values(target, arguments, _part.start)
      match sign.shape {
        IndexSetShape => match (get(values, 0), get(values, 1), get(values, 2)) {
          (Some(base), Some(key_value), Some(value)) => if len(values) == 3 {
            IndexSet { base, keys: index_keys(key_value), value }
          } else {
            None
          },
          _ => None,
        },
        _ => None,
      }
    },
    _ => None,
  }
}

/// The method or function a call names in the source: the trait method it
/// was written as, else the definition it runs.
pub fn named_key(_target: Target) -> Option[Key] {
  match _target {
    Static { definition, written_as } => Some(written_as or definition),
    Bound { method, .. } => method,
    Dynamic { method } => method,
    Value { .. } => None,
  }
}

/// The sign of core's operator method or range function a key names.
pub fn operator_sign(_site: Site, _key: Key) -> Option[OperatorSign] {
  if _key.module.package != "core" {
    return None
  }
  signature := signature_of(_site, _key)?
  owner := signature.owner or ""
  name := signature.name
  if owner == "Add" && name == "add" {
    infix("+", 6)
  } else if owner == "Sub" && name == "sub" {
    infix("-", 6)
  } else if owner == "Mul" && name == "mul" {
    infix("*", 5)
  } else if owner == "Div" && name == "div" {
    infix("/", 5)
  } else if owner == "Rem" && name == "rem" {
    infix("%", 5)
  } else if owner == "Pow" && name == "pow" {
    infix("**", 3)
  } else if owner == "Neg" && name == "neg" {
    OperatorSign { symbol: "-", level: 4, shape: PrefixShape }
  } else if owner == "Eq" && name == "eq" {
    infix("==", 13)
  } else if owner == "Ord" && name == "lt" {
    infix("<", 13)
  } else if owner == "Ord" && name == "le" {
    infix("<=", 13)
  } else if owner == "Ord" && name == "gt" {
    infix(">", 13)
  } else if owner == "Ord" && name == "ge" {
    infix(">=", 13)
  } else if owner == "BitAnd" && name == "bit_and" {
    infix("&", 8)
  } else if owner == "BitOr" && name == "bit_or" {
    infix("|", 10)
  } else if owner == "BitXor" && name == "bit_xor" {
    infix("^", 9)
  } else if owner == "Shl" && name == "shl" {
    infix("<<", 7)
  } else if owner == "Shr" && name == "shr" {
    infix(">>", 7)
  } else if owner == "Index" && name == "at" {
    OperatorSign { symbol: "[", level: 2, shape: IndexShape }
  } else if owner == "Index" && name == "set" {
    OperatorSign { symbol: "[", level: 2, shape: IndexSetShape }
  } else if owner == "" && name == "range" {
    infix("..", 11)
  } else if owner == "" && name == "range_inclusive" {
    infix("..=", 11)
  } else if owner == "" && name == "range_to" {
    OperatorSign { symbol: "..", level: 11, shape: RangeToShape }
  } else if owner == "" && name == "range_from" {
    OperatorSign { symbol: "..", level: 11, shape: RangeFromShape }
  } else {
    None
  }
}

/// An operator written between its two operands.
fn infix(_symbol: String, _level: Int) -> Option[OperatorSign] {
  OperatorSign { symbol: _symbol, level: _level, shape: InfixShape }
}

/// The values of a call's arguments, placed.
fn argument_values(
  _target: Target,
  _arguments: List[Argument],
  _start: Int,
) -> List[Placed] {
  mut values: List[Expression] = []
  for argument in _arguments {
    mut values.push(argument.value)
  }
  first := match _target {
    Value { function } => _start + expression_size(function),
    _ => _start,
  }
  placed_in_order(values, first)
}

/// Expressions that follow one another, each placed after the one before.
pub fn placed_in_order(_items: List[Expression], _start: Int) -> List[Placed] {
  mut parts: List[Placed] = []
  mut next := _start
  for item in _items {
    mut parts.push(placed(item, next))
    next += expression_size(item)
  }
  parts
}

/// An expression placed at its first node's index.
pub fn placed(_written: Expression, _start: Int) -> Placed
  ensures it.written == _written && it.start == _start {
  Placed { written: _written, start: _start }
}

/// The keys written between an index's brackets: a tuple's elements, or the
/// one key.
fn index_keys(_key: Placed) -> List[Placed] {
  match _key.written.form {
    Tuple { elements } => if len(elements) >= 2 {
      placed_in_order(elements, _key.start)
    } else {
      [_key]
    },
    _ => [_key],
  }
}

/// Whether the written form starts with the mark `mut`: a call of a method
/// that takes `mut self`, or a form whose first operand is one.
pub fn starts_marked(_site: Site, _part: Placed) -> Bool {
  match read(_site, _part, false) {
    Called { marked, .. } => marked,
    Infix { left, level, .. } => level_of(read(_site, left, false), left.written) <= level
      && starts_marked(_site, left),
    Handled { marked, .. } => marked,
    Propagated { marked, .. } => marked,
    Compared { operands, .. } => match get(operands, 0) {
      Some(first) => starts_marked(_site, first),
      None => false,
    },
    _ => false,
  }
}

/// The form an expression is written in: the first sugar whose core form it
/// is, else its call form, else its node alone. Under `--core` only calls
/// are read. A pipe is read only where `chained` allows one.
pub fn read(_site: Site, _part: Placed, _chained: Bool) -> Reading {
  if _site.settings.core {
    return read_call(_site, _part) or PlainForm
  }
  match _part.written.form {
    Call { .. } => {
      match read_operator(_site, _part) {
        Some(reading) => return reading,
        None => (),
      }
      match read_formatted(_site, _part) {
        Some(reading) => return reading,
        None => (),
      }
      match read_collection(_site, _part) {
        Some(reading) => return reading,
        None => (),
      }
      match read_comprehension(_site, _part) {
        Some(reading) => return reading,
        None => (),
      }
      if _chained {
        match read_piped(_site, _part) {
          Some(reading) => return reading,
          None => (),
        }
      }
      read_call(_site, _part) or PlainForm
    },
    Not { .. } => read_operator(_site, _part) or PlainForm,
    Match { .. } => read_propagated(_site, _part) or {
      read_handled(_site, _part) or PlainForm
    },
    And { .. } => read_compared(_site, _part) or PlainForm,
    Block { .. } => read_compared(_site, _part) or PlainForm,
    _ => PlainForm,
  }
}

/// A call as it is written: a method after its receiver, or a function.
pub fn read_call(_site: Site, _part: Placed) -> Option[Reading] {
  match _part.written.form {
    Call { target, arguments } => {
      named := named_arguments(_site, target, arguments, _part.start)
      match target {
        Value { function } => Called {
          callee: ValueCallee(placed(function, _part.start)),
          receiver: None,
          marked: false,
          arguments: named,
        },
        _ => {
          key := named_key(target)?
          match (signature_of(_site, key), get(named, 0)) {
            (Some(signature), Some(first)) => if takes_self(signature) && first.name == "self" {
              return Called {
                callee: NamedCallee(signature.name),
                receiver: first.value,
                marked: first.mode == Mutable,
                arguments: without_first(named),
              }
            },
            _ => (),
          }
          Called {
            callee: NamedCallee(function_name(_site, target, key)),
            receiver: None,
            marked: false,
            arguments: named,
          }
        },
      }
    },
    _ => None,
  }
}

/// A call's arguments, each placed and named.
pub fn named_arguments(
  _site: Site,
  _target: Target,
  _arguments: List[Argument],
  _start: Int,
) -> List[NamedArgument] {
  signature := match named_key(_target) {
    Some(key) => signature_of(_site, key),
    None => None,
  }
  mut next := match _target {
    Value { function } => _start + expression_size(function),
    _ => _start,
  }
  mut named: List[NamedArgument] = []
  for argument in _arguments {
    name := name_of_key(_site, argument.parameter)
    mut named.push(
      NamedArgument {
        name,
        mode: mode_of(signature, name),
        value: placed(argument.value, next),
        expected: parameter_type(_site, _target, argument.parameter),
      },
    )
    next += expression_size(argument.value)
  }
  named
}

/// The mode of a callee's parameter of that name; plain when the callee is
/// not known.
fn mode_of(_signature: Option[Signature], _name: String) -> ParameterMode {
  match _signature {
    Some(known) => {
      for parameter in known.parameters {
        if parameter.name == _name {
          return parameter.mode
        }
      }
      Plain
    },
    None => Plain,
  }
}

/// The declared type of a parameter of the definition a call runs, when it
/// names no type parameter.
fn parameter_type(_site: Site, _target: Target, _parameter: Key) -> Option[Type] {
  match _target {
    Static { definition, .. } => {
      info := get(_site.world.functions, definition)?
      for candidate in info.parameters {
        if candidate.key == _parameter {
          return if is_closed(candidate._type) {
            candidate._type
          } else {
            None
          }
        }
      }
      None
    },
    _ => None,
  }
}

/// The arguments after the first.
fn without_first(_arguments: List[NamedArgument]) -> List[NamedArgument] {
  mut rest: List[NamedArgument] = []
  mut index := 0
  for argument in _arguments {
    if index > 0 {
      mut rest.push(argument)
    }
    index += 1
  }
  rest
}

/// The name a call with no receiver names its callee by: a function's name;
/// `Type.name` for a method of an impl that takes no `self`; the type's name
/// alone for a conversion (SPEC.md section 12.4); `T.name` for a method of a
/// type parameter's bound.
fn function_name(_site: Site, _target: Target, _key: Key) -> String {
  match _target {
    Static { definition, written_as } => {
      match signature_of(_site, definition) {
        Some(signature) => match signature.target {
          Some(type_name) => {
            if is_conversion(_site, written_as) && !_site.settings.core {
              return type_name
            }
            return type_name + "." + signature.name
          },
          None => (),
        },
        None => (),
      }
      written_name(_site, _key)
    },
    Bound { type_parameter, method } => binder_name(_site, type_parameter)
      + "."
      + name_of_key(_site, method),
    _ => written_name(_site, _key),
  }
}

/// Whether a call was written as core's `Conversion.convert`.
fn is_conversion(_site: Site, _written_as: Option[Key]) -> Bool {
  key := _written_as or { return false }
  if key.module.package != "core" {
    return false
  }
  match signature_of(_site, key) {
    Some(signature) => signature.owner == Some("Conversion")
      && signature.name == "convert",
    None => false,
  }
}

/// An operator of core applied: `a + b`, `-a`, `xs[i]`, `a..b`.
pub fn read_operator(_site: Site, _part: Placed) -> Option[Reading] {
  match _part.written.form {
    Call { target, arguments } => {
      key := named_key(target)?
      sign := operator_sign(_site, key)?
      values := argument_values(target, arguments, _part.start)
      match sign.shape {
        InfixShape => match (get(values, 0), get(values, 1)) {
          (Some(left), Some(right)) => if len(values) == 2 {
            Infix {
              symbol: sign.symbol,
              level: sign.level,
              left,
              right,
            }
          } else {
            None
          },
          _ => None,
        },
        PrefixShape => match get(values, 0) {
          Some(value) => if len(values) == 1 {
            PrefixSign { symbol: sign.symbol, value }
          } else {
            None
          },
          None => None,
        },
        IndexShape => match (get(values, 0), get(values, 1)) {
          (Some(base), Some(key_value)) => if len(values) == 2 {
            Indexed { base, keys: index_keys(key_value) }
          } else {
            None
          },
          _ => None,
        },
        IndexSetShape => None,
        RangeToShape => match get(values, 0) {
          Some(end) => if len(values) == 1 {
            RangeTo { end }
          } else {
            None
          },
          None => None,
        },
        RangeFromShape => match get(values, 0) {
          Some(begin) => if len(values) == 1 {
            RangeFrom { begin }
          } else {
            None
          },
          None => None,
        },
      }
    },
    Not { value } => match read_operator(_site, placed(value, _part.start)) {
      Some(Infix { symbol, left, right, .. }) => if symbol == "==" {
        Infix { symbol: "!=", level: 13, left, right }
      } else {
        None
      },
      _ => None,
    },
    _ => None,
  }
}

/// `f"{a} b"`: the pieces, when a call is `concat` of a list of texts and
/// `Display.text` calls that an f-string reads back as the same list.
pub fn read_formatted(_site: Site, _part: Placed) -> Option[Reading] {
  list := core_call_argument(_site, _part, "concat")?
  match list.written.form {
    ListLiteral { elements } => {
      mut pieces: List[FormatPiece] = []
      mut after_text := false
      for element in placed_in_order(elements, list.start) {
        match element.written.form {
          Text { value } => {
            if after_text || value == "" {
              return None
            }
            mut pieces.push(TextPiece(value))
            after_text = true
          },
          Call { target, arguments } => {
            key := named_key(target)?
            signature := signature_of(_site, key)?
            if key.module.package != "core"
              || signature.owner != Some("Display")
              || signature.name != "text"
              || len(arguments) != 1 {
              return None
            }
            match get(arguments, 0) {
              Some(argument) => mut pieces.push(
                ValuePiece(placed(argument.value, element.start)),
              ),
              None => return None,
            }
            after_text = false
          },
          _ => return None,
        }
      }
      Formatted { pieces }
    },
    _ => None,
  }
}

/// The one argument of a call of core's function of that name.
fn core_call_argument(
  _site: Site,
  _part: Placed,
  _name: String,
) -> Option[Placed] {
  match _part.written.form {
    Call { target, arguments } => match target {
      Static { definition, written_as } => {
        if written_as != None
          || !is_core(_site, definition, _name)
          || len(arguments) != 1 {
          return None
        }
        match get(arguments, 0) {
          Some(argument) => placed(argument.value, _part.start),
          None => None,
        }
      },
      _ => None,
    },
    _ => None,
  }
}

/// `Dict { k: v, … }` and `Set { a, … }`: the entries, when a call is `dict`
/// of a list of pairs or `set` of a list; and a dict comprehension.
pub fn read_collection(_site: Site, _part: Placed) -> Option[Reading] {
  match core_call_argument(_site, _part, "dict") {
    Some(list) => return match list.written.form {
      ListLiteral { elements } => {
        for element in elements {
          match element.form {
            Tuple { elements: pair } => if len(pair) != 2 {
              return None
            },
            _ => return None,
          }
        }
        DictLiteral {
          entries: placed_in_order(elements, list.start),
        }
      },
      _ => match read_comprehension(_site, list) {
        Some(Comprehension { element, clauses, condition, .. }) => match element.written.form {
          Tuple { elements: pair } => if len(pair) == 2 {
            Comprehension {
              element,
              clauses,
              condition,
              of_dict: true,
            }
          } else {
            None
          },
          _ => None,
        },
        _ => None,
      },
    },
    None => (),
  }
  list := core_call_argument(_site, _part, "set")?
  match list.written.form {
    ListLiteral { elements } => SetLiteral { elements: placed_in_order(elements, list.start) },
    _ => None,
  }
}

/// `[e for x in xs where c]`: the element, the clauses and the condition,
/// when calls of `map`, `filter` and `flat_map` are the core form of a
/// comprehension (SPEC.md section 2.7).
pub fn read_comprehension(_site: Site, _part: Placed) -> Option[Reading] {
  match read_method_over_lambda(_site, _part, "flat_map") {
    Some(outer) => return match read_comprehension(_site, outer.body) {
      Some(Comprehension { element, clauses, condition, .. }) => Comprehension {
        element,
        clauses: [
            Clause {
              binder: outer.binder,
              iterable: outer.receiver,
            },
          ]
          + clauses,
        condition,
        of_dict: false,
      },
      _ => None,
    },
    None => (),
  }
  mapped := read_method_over_lambda(_site, _part, "map")?
  match read_method_over_lambda(_site, mapped.receiver, "filter") {
    Some(filtered) => if mapped.name != None && filtered.name == mapped.name {
      return Comprehension { element: mapped.body, clauses: [
        Clause {
          binder: mapped.binder,
          iterable: filtered.receiver,
        },
      ], condition: filtered.body, of_dict: false }
    },
    None => (),
  }
  match (mapped.body.written.form, mapped.name) {
    (Block { .. }, Some(_)) => return None,
    _ => (),
  }
  Comprehension {
    element: mapped.body,
    clauses: [Clause { binder: mapped.binder, iterable: mapped.receiver }],
    condition: None,
    of_dict: false,
  }
}

/// `receiver.method(x -> body)` for the method of that name.
fn read_method_over_lambda(
  _site: Site,
  _part: Placed,
  _method: String,
) -> Option[MethodOverLambda] {
  match read_call(_site, _part) {
    Some(Called { callee, receiver, marked, arguments }) => {
      if marked || len(arguments) != 1 || callee != NamedCallee(_method) {
        return None
      }
      source := receiver?
      argument := get(arguments, 0)?
      if is_positional(argument.name) == false || argument.mode != Plain {
        return None
      }
      match argument.value.written.form {
        Lambda { parameters, body } => {
          if len(parameters) != 1 {
            return None
          }
          parameter := get(parameters, 0)?
          if parameter.mode != Plain || parameter.default != None {
            return None
          }
          parameter_index := argument.value.start + expression_size(parameter._type)
          body_part := placed(body, parameter_index + 1)
          match local_name(_site, parameter_index) {
            Some(name) => MethodOverLambda {
              receiver: source,
              binder: NamedBinder(name),
              name,
              body: body_part,
            },
            None => match body.form {
              Block { statements, result } => {
                if len(statements) != 1 {
                  return None
                }
                match get(statements, 0) {
                  Some(Bind { pattern, value }) => match value.form {
                    Local { binder: used } => if used == parameter_index {
                      MethodOverLambda {
                        receiver: source,
                        binder: PatternBinder(PlacedPattern {
                          pattern,
                          start: body_part.start,
                        }),
                        name: None,
                        body: placed(
                          result,
                          body_part.start
                            + pattern_size(pattern)
                            + 2,
                        ),
                      }
                    } else {
                      None
                    },
                    _ => None,
                  },
                  _ => None,
                }
              },
              _ => None,
            },
          }
        },
        _ => None,
      }
    },
    _ => None,
  }
}

/// Whether a name starts with `_`: its parameter is passed without its name.
pub fn is_positional(_name: String) -> Bool {
  byte_len(_name) > 0 && Int(byte_at(_name, 0)) == 95
}

/// The nodes of a pattern.
pub fn pattern_size(_pattern: Pattern) -> Int {
  size(PatternNode(_pattern))
}

/// `f(a, b) |> g |> h`: the first call and the steps, for a chain of three
/// calls or more, each the first argument of the next and passed without a
/// name (SPEC.md section 2.6).
pub fn read_piped(_site: Site, _part: Placed) -> Option[Reading] {
  mut steps_reversed: List[PipeStep] = []
  mut current := _part
  mut calls := 0
  mut going := true
  mut bound := expression_size(_part.written)
  while going && bound > 0 {
    bound -= 1
    match read_function_call(_site, current) {
      Some(step) => {
        name := step.name
        arguments := step.arguments
        calls += 1
        match get(arguments, 0) {
          Some(first) => {
            inner_is_call := read_function_call(_site, first.value) != None
            if is_positional(first.name)
              && first.mode == Plain
              && inner_is_call {
              mut steps_reversed.push(
                PipeStep {
                  name,
                  arguments: without_first(arguments),
                },
              )
              current = first.value
            } else {
              going = false
            }
          },
          None => {
            going = false
          },
        }
      },
      None => {
        going = false
      },
    }
  }
  if calls < 3 {
    return None
  }
  mut steps: List[PipeStep] = []
  mut index := len(steps_reversed)
  while index > 0 {
    index -= 1
    match get(steps_reversed, index) {
      Some(step) => mut steps.push(step),
      None => (),
    }
  }
  Piped { first: current, steps }
}

/// A call of a function by its name, with no receiver.
fn read_function_call(_site: Site, _part: Placed) -> Option[PipeStep] {
  match read(_site, _part, false) {
    Called { callee, receiver, arguments, .. } => match (callee, receiver) {
      (NamedCallee(name), None) => PipeStep { name, arguments },
      _ => None,
    },
    _ => None,
  }
}

/// `x!` and `x?`: the subject, when a match is the core form of one
/// (SPEC.md section 2.9).
pub fn read_propagated(_site: Site, _part: Placed) -> Option[Reading]
  ensures match it {
    Some(Propagated { subject, .. }) => is_subject_of(subject, _part),
    Some(_) => false,
    None => true,
  } {
  arms := two_arms(_part)?
  subject := arms.subject
  first := arms.first
  second := arms.second
  if second.arm.condition != None {
    return None
  }
  if is_unwrapping_arm(_site, first, "Ok") {
    binder := nameless_inner(_site, second.arm.pattern, second.start, "Err")?
    match second.arm.body.form {
      Return { value } => match value.form {
        Construct { named, value: passed } => if is_core(_site, named, "Err") {
          match passed.form {
            Local { binder: used } => if used == binder {
              Propagated {
                subject,
                sign: "!",
                marked: is_marked(_site, subject),
              }
            } else {
              None
            },
            _ => None,
          }
        } else {
          None
        },
        _ => None,
      },
      _ => None,
    }
  } else if is_unwrapping_arm(_site, first, "Some")
    && is_none_pattern(_site, second.arm.pattern) {
    match second.arm.body.form {
      Return { value } => if is_core_global(_site, value, "None") {
        Propagated {
          subject,
          sign: "?",
          marked: is_marked(_site, subject),
        }
      } else {
        None
      },
      _ => None,
    }
  } else {
    None
  }
}

/// Whether `subject` is the subject of the match `part`, placed where the
/// match starts.
pub fn is_subject_of(_subject: Placed, _part: Placed) -> Bool {
  match _part.written.form {
    Match { subject: matched, .. } => _subject.written == matched && _subject.start == _part.start,
    _ => false,
  }
}

/// The two arms of a match with no name for its subject and exactly two
/// arms.
fn two_arms(_part: Placed) -> Option[TwoArms]
  ensures match it {
    Some(arms) => is_subject_of(arms.subject, _part),
    None => true,
  } {
  match _part.written.form {
    Match { subject, name, arms } => {
      if name != None || len(arms) != 2 {
        return None
      }
      listed := placed_arms(arms, _part.start + expression_size(subject))
      match (get(listed, 0), get(listed, 1)) {
        (Some(first), Some(second)) => TwoArms {
          subject: placed(subject, _part.start),
          first,
          second,
        },
        _ => None,
      }
    },
    _ => None,
  }
}

/// A match's arms, each placed after the one before.
pub fn placed_arms(_arms: List[Arm], _start: Int) -> List[PlacedArm] {
  mut parts: List[PlacedArm] = []
  mut next := _start
  for arm in _arms {
    mut parts.push(
      PlacedArm {
        arm,
        start: next,
        index: next + arm_size(arm) - 1,
      },
    )
    next += arm_size(arm)
  }
  parts
}

/// The nodes of an arm.
pub fn arm_size(_arm: Arm) -> Int {
  size(ArmNode(_arm))
}

/// Whether an arm is `Ok(v) => v` or `Some(v) => v`, `v` a binder no program
/// named, with the constructors inference put around the value.
fn is_unwrapping_arm(_site: Site, _arm: PlacedArm, _constructor: String) -> Bool {
  if _arm.arm.condition != None {
    return false
  }
  match nameless_inner(_site, _arm.arm.pattern, _arm.start, _constructor) {
    Some(binder) => unwrapped_local(_arm.arm.body) == Some(binder),
    None => false,
  }
}

/// The inner binder of `Ok(v)`, `Some(v)` or `Err(e)`: the index of the
/// pattern's binding when the pattern is core's constructor of that name
/// over a binding no program wrote a name for.
fn nameless_inner(
  _site: Site,
  _pattern: Pattern,
  _start: Int,
  _constructor: String,
) -> Option[Int] {
  match _pattern.form {
    NamedPattern { named, inner } => if is_core(_site, named, _constructor) {
      match inner.form {
        Binding { mutable } => if !mutable && local_name(_site, _start) == None {
          _start
        } else {
          None
        },
        _ => None,
      }
    } else {
      None
    },
    _ => None,
  }
}

/// The binder a variable refers to, through the constructors inference put
/// around it (SPEC.md section 6.4): a handler at a place that expects a
/// `Result` gives `Ok(v)` for its value.
fn unwrapped_local(_written: Expression) -> Option[Int] {
  match _written.form {
    Local { binder } => binder,
    Construct { value, .. } => unwrapped_local(value),
    _ => None,
  }
}

/// Whether a handler's or a propagation's subject is written after the mark
/// `mut`, which then stands before the whole form.
fn is_marked(_site: Site, _subject: Placed) -> Bool {
  match read(_site, _subject, false) {
    Called { marked, .. } => marked,
    Handled { marked, .. } => marked,
    Propagated { marked, .. } => marked,
    _ => false,
  }
}

/// Whether a pattern is core's `None`.
fn is_none_pattern(_site: Site, _pattern: Pattern) -> Bool {
  match _pattern.form {
    LiteralPattern { value } => is_core_global(_site, value, "None"),
    _ => false,
  }
}

/// `x or { b }`, `x except { b }`, `x except e { b }` and `x except { P =>
/// b, … }`: the subject, the binder and the fallback, when a match is the
/// core form of one.
pub fn read_handled(_site: Site, _part: Placed) -> Option[Reading]
  ensures match it {
    Some(Handled { subject, .. }) => is_subject_of(subject, _part),
    Some(_) => false,
    None => true,
  } {
  arms := two_arms(_part)?
  subject := arms.subject
  first := arms.first
  second := arms.second
  if second.arm.condition != None {
    return None
  }
  body_start := second.start + pattern_size(second.arm.pattern)
  body := placed(second.arm.body, body_start)
  if is_unwrapping_arm(_site, first, "Some")
    && is_none_pattern(_site, second.arm.pattern) {
    return match second.arm.body.form {
      Block { .. } => Some(Handled {
        subject,
        keyword: "or",
        binder: None,
        fallback: FallbackBlock(body),
        marked: is_marked(_site, subject),
      }),
      _ => None,
    }
  }
  if !is_unwrapping_arm(_site, first, "Ok") {
    return None
  }
  match second.arm.pattern.form {
    NamedPattern { named, inner } => {
      if !is_core(_site, named, "Err") {
        return None
      }
      match inner.form {
        Wildcard => match second.arm.body.form {
          Block { .. } => Some(Handled {
            subject,
            keyword: "except",
            binder: None,
            fallback: FallbackBlock(body),
            marked: is_marked(_site, subject),
          }),
          _ => None,
        },
        Binding { mutable } => {
          if mutable {
            return None
          }
          match local_name(_site, second.start) {
            Some(name) => match second.arm.body.form {
              Block { .. } => if starts_lowercase(name) {
                Some(Handled {
                  subject,
                  keyword: "except",
                  binder: Some(name),
                  fallback: FallbackBlock(body),
                  marked: is_marked(_site, subject),
                })
              } else {
                None
              },
              _ => None,
            },
            None => match second.arm.body.form {
              Match { subject: inner_subject, name: inner_name, arms: inner_arms } => match inner_subject.form {
                Local { binder: used } => if used == second.start && inner_name == None {
                  stored_arms := placed_arms(inner_arms, body_start + 1)
                  written_arms := written_except_arms(_site, stored_arms)?
                  Some(Handled {
                    subject,
                    keyword: "except",
                    binder: None,
                    fallback: if len(written_arms) < len(stored_arms) {
                      FallbackSomeArms(written_arms)
                    } else {
                      FallbackArms(written_arms)
                    },
                    marked: is_marked(_site, subject),
                  })
                } else {
                  None
                },
                _ => None,
              },
              _ => None,
            },
          }
        },
        _ => None,
      }
    },
    _ => None,
  }
}

/// Whether a name starts with a lowercase letter or `_`.
pub fn starts_lowercase(_name: String) -> Bool {
  if byte_len(_name) == 0 {
    return false
  }
  first := Int(byte_at(_name, 0))
  first >= 97 && first <= 122 || first == 95
}

/// The arms written in `x except { P => b, … }`. Arms that cover every
/// member of the error are stored as they are. Arms that leave some are
/// stored as a `Result` of the rest (SPEC.md section 2.9): each `P => Ok(b)`,
/// then `r => Err(r)` with a binder no program named; the arms written are
/// those before it, each giving `b`.
fn written_except_arms(
  _site: Site,
  _arms: List[PlacedArm],
) -> Option[List[PlacedArm]] {
  if len(_arms) == 0 {
    return _arms
  }
  last := get(_arms, len(_arms) - 1) or { return _arms }
  rest_binder := match last.arm.pattern.form {
    Binding { mutable } => if !mutable && local_name(_site, last.start) == None {
      Some(last.start)
    } else {
      None
    },
    _ => None,
  }
  passes_on := match (rest_binder, last.arm.body.form) {
    (Some(binder), Construct { named, value }) => is_core(_site, named, "Err")
      && unwrapped_local(value) == Some(binder)
      && last.arm.condition == None,
    _ => false,
  }
  if !passes_on {
    return _arms
  }
  mut written: List[PlacedArm] = []
  for arm in _arms {
    if len(written) + 1 < len(_arms) {
      match arm.arm.body.form {
        Construct { named, value } => {
          if !is_core(_site, named, "Ok") {
            return None
          }
          mut written.push(
            PlacedArm { arm: Arm {
              pattern: arm.arm.pattern,
              condition: arm.arm.condition,
              body: value,
            }, start: arm.start, index: arm.index },
          )
        },
        _ => mut written.push(arm),
      }
    }
  }
  written
}

/// `a < b <= c`: the operands and the symbols, when an `And` of comparisons
/// repeats each middle operand, a name or a literal, or a block binds each
/// other middle operand first to a binder no program named (SPEC.md section
/// 2.5).
pub fn read_compared(_site: Site, _part: Placed) -> Option[Reading] {
  mut bound: Dict[Int, Placed] = Dict {}
  mut chain := _part
  match _part.written.form {
    Block { statements, result } => {
      if len(statements) == 0 {
        return None
      }
      mut next := _part.start
      for statement in statements {
        match statement {
          Bind { pattern, value } => match pattern.form {
            Binding { mutable } => {
              if mutable || local_name(_site, next) != None {
                return None
              }
              mut bound.insert(next, placed(value, next + 1))
            },
            _ => return None,
          },
          _ => return None,
        }
        next += statement_size(statement)
      }
      chain = placed(result, next)
    },
    _ => (),
  }
  comparisons := comparisons_of(_site, chain)?
  if len(comparisons) < 2 {
    return None
  }
  mut operands: List[Placed] = []
  mut symbols: List[String] = []
  mut family := 0
  mut used := 0
  mut previous: Option[Placed] = None
  for comparison in comparisons {
    match comparison {
      Infix { symbol, left, right, .. } => {
        if family == 0 {
          family = chain_family(symbol)
        }
        if family == 0 || chain_family(symbol) != family {
          return None
        }
        match previous {
          Some(middle) => {
            if !same_simple_operand(middle.written, left.written) {
              return None
            }
            match middle.written.form {
              Local { binder } => match get(bound, binder) {
                Some(value) => {
                  mut operands.push(value)
                  used += 1
                },
                None => mut operands.push(middle),
              },
              _ => mut operands.push(middle),
            }
          },
          None => mut operands.push(left),
        }
        mut symbols.push(symbol)
        previous = right
      },
      _ => return None,
    }
  }
  match previous {
    Some(last) => mut operands.push(last),
    None => (),
  }
  if used != len(bound) {
    return None
  }
  Compared { operands, symbols }
}

/// The nodes of a statement.
pub fn statement_size(_statement: Statement) -> Int {
  size(StatementNode(_statement))
}

/// The comparisons of `c1 && c2 && …`, nested to the left, each a
/// comparison of core.
fn comparisons_of(_site: Site, _part: Placed) -> Option[List[Reading]] {
  match read_operator(_site, _part) {
    Some(Infix { symbol, level, left, right }) => if level == 13 && symbol != "!=" {
      return Some([Infix { symbol, level, left, right }])
    } else {
      return None
    },
    _ => (),
  }
  match _part.written.form {
    And { left, right } => {
      earlier := comparisons_of(_site, placed(left, _part.start))?
      last := comparisons_of(
        _site,
        placed(right, _part.start + expression_size(left)),
      )?
      if len(last) != 1 {
        return None
      }
      earlier + last
    },
    _ => None,
  }
}

/// The family of a comparison's symbol: chains stay within one.
fn chain_family(_symbol: String) -> Int {
  if _symbol == "<" || _symbol == "<=" {
    1
  } else if _symbol == ">" || _symbol == ">=" {
    2
  } else if _symbol == "==" {
    3
  } else {
    0
  }
}

/// Whether two operands are one name or one literal written twice.
fn same_simple_operand(_left: Expression, _right: Expression) -> Bool {
  match (_left.form, _right.form) {
    (Local { binder: first }, Local { binder: second }) => first == second,
    (Integer { .. }, Integer { .. }) => _left.form == _right.form,
    (Decimal { .. }, Decimal { .. }) => _left.form == _right.form,
    (Text { .. }, Text { .. }) => _left.form == _right.form,
    (Global { key: first }, Global { key: second }) => first == second,
    (It, It) => true,
    _ => false,
  }
}

/// The level of a written form, from 1, the tightest, to 17 (SPEC.md
/// section 2.5); 18 for a form that runs as far to the right as it can, so
/// it is parenthesized as any operand.
pub fn level_of(_reading: Reading, _written: Expression) -> Int
  ensures 1 <= it && it <= 18 {
  match _reading {
    Infix { level, .. } => if level >= 1 && level <= 17 {
      level
    } else {
      17
    },
    PrefixSign { .. } => 4,
    Compared { .. } => 13,
    Indexed { .. } => 2,
    RangeTo { .. } => 11,
    RangeFrom { .. } => 11,
    Called { marked, .. } => if marked {
      4
    } else {
      2
    },
    Propagated { marked, .. } => if marked {
      4
    } else {
      2
    },
    Handled { marked, .. } => if marked {
      4
    } else {
      2
    },
    Formatted { .. } => 1,
    DictLiteral { .. } => 1,
    SetLiteral { .. } => 1,
    Comprehension { .. } => 1,
    Piped { .. } => 12,
    PlainForm => match _written.form {
      FieldAccess { .. } => 2,
      TupleElement { .. } => 2,
      Call { .. } => 2,
      Construct { .. } => 2,
      TypeApplication { .. } => 2,
      Old { .. } => 2,
      Comptime { .. } => 2,
      Await { .. } => 2,
      Not { .. } => 4,
      Is { .. } => 13,
      And { .. } => 14,
      Or { .. } => 15,
      Implies { .. } => 16,
      Iff { .. } => 17,
      Lambda { .. } => 18,
      Spawn { .. } => 18,
      Return { value } => if is_unit(value) {
        1
      } else {
        18
      },
      SumType { .. } => 18,
      FunctionType { .. } => 18,
      Refinement { .. } => 18,
      _ => 1,
    },
  }
}

/// Whether an expression is `()`.
pub fn is_unit(_written: Expression) -> Bool {
  match _written.form {
    Tuple { elements } => len(elements) == 0,
    _ => false,
  }
}

/// Whether a written form may be followed directly by a call's `(`, an
/// index's `[`, `.name`, `!`, `?` or a handler: a level 1 or 2 form that is
/// no handler and starts with no keyword that takes all that follows.
pub fn takes_postfix(_reading: Reading, _written: Expression) -> Bool {
  if level_of(_reading, _written) > 2 {
    return false
  }
  match _reading {
    Handled { .. } => false,
    PlainForm => match _written.form {
      Old { .. } => false,
      Comptime { .. } => false,
      Await { .. } => false,
      Integer { .. } => false,
      Mock { .. } => false,
      _ => true,
    },
    _ => true,
  }
}

/// Whether a handler's fallback may be written without braces: a tight
/// operand (SPEC.md section 2.5) or a bare jump.
pub fn is_tight(_site: Site, _part: Placed) -> Bool {
  match read(_site, _part, false) {
    PlainForm => match _part.written.form {
      Integer { .. } => true,
      Decimal { .. } => true,
      Text { .. } => true,
      Local { .. } => true,
      Global { .. } => true,
      SelfType => true,
      It => true,
      Tuple { .. } => true,
      ListLiteral { .. } => true,
      Break { .. } => true,
      Continue => true,
      Return { value } => is_unit(value),
      Construct { named, value } => !starts_lowercase(name_of_key(_site, named))
        && match value.form {
          RecordLiteral { .. } => true,
          _ => true,
        },
      FieldAccess { record, .. } => is_tight_base(_site, placed(record, _part.start)),
      TupleElement { tuple, .. } => is_tight_base(_site, placed(tuple, _part.start)),
      _ => false,
    },
    Called { callee, receiver, marked, .. } => !marked
      && match receiver {
        Some(base) => is_tight_base(_site, base),
        None => match callee {
          NamedCallee(_) => true,
          ValueCallee(function) => is_tight_base(_site, function),
        },
      },
    Indexed { base, keys } => len(keys) == 1 && is_tight_base(_site, base),
    PrefixSign { symbol, value } => symbol == "-"
      && match value.written.form {
        Integer { .. } => true,
        Decimal { .. } => true,
        _ => false,
      },
    Formatted { .. } => true,
    _ => false,
  }
}

/// Whether the base of a tight operand's call, index or field is tight
/// itself, or is written in parentheses.
fn is_tight_base(_site: Site, _part: Placed) -> Bool {
  reading := read(_site, _part, false)
  if !takes_postfix(reading, _part.written) {
    return true
  }
  match reading {
    Propagated { .. } => false,
    PlainForm => match _part.written.form {
      Integer { .. } => false,
      Block { .. } => false,
      If { .. } => false,
      Match { .. } => false,
      _ => is_tight(_site, _part),
    },
    _ => is_tight(_site, _part),
  }
}
