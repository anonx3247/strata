//! The printer tested over stored trees built by hand, with a small core beside them.

use tree.{
  Module,
  ModulePath,
  Key,
  Id,
  NodeKey,
  WholeModule,
  Definition,
  Function,
  TypeDefinition,
  Trait,
  Impl,
  Test,
  Constant,
  Extern,
  C,
  Assert,
  TypeParameter,
  Expression,
  ExpressionForm,
  Integer,
  Text,
  Local,
  Global,
  SelfType,
  Call,
  Lambda,
  Construct,
  Tuple,
  ListLiteral,
  FieldAccess,
  Block,
  If,
  Match,
  Return,
  And,
  Or,
  Not,
  It,
  RecordType,
  TupleType,
  Named,
  SumType,
  Refinement,
  TypeApplication,
  Small,
  Static,
  Argument,
  Parameter,
  ParameterMode,
  Plain,
  Mutable,
  Statement,
  Bind,
  Assign,
  While,
  Evaluate,
  Pattern,
  PatternForm,
  Binding,
  LiteralPattern,
  NamedPattern,
  Arm,
  Field,
  Invariant,
  Contract,
  Requires,
  Ensures,
  Break,
}

use program.{Package, PackageModule}

use print_scope.{Settings, default_settings}

use print.{print_module, print_definition}

use lex.{lex}

use parse.{parse_module}

fn own(_id: Id) -> Key {
  Key { module: here(), id: _id }
}

fn here() -> ModulePath {
  ModulePath { package: "demo", path: ["main"] }
}

fn add(_left: Expression, _right: Expression) -> Expression {
  operator_call(21, [_left, _right])
}

/// A call of a method of core as its operator is stored.
fn operator_call(_method: Id, _values: List[Expression]) -> Expression {
  mut arguments: List[Argument] = []
  mut parameter_id := _method + 1
  for value in _values {
    mut arguments.push(
      Argument { parameter: core_key(parameter_id), value },
    )
    parameter_id += 1
  }
  node(Call { target: Static {
    definition: core_key(_method),
    written_as: core_key(_method),
  }, arguments })
}

fn method(
  _id: Id,
  _self_id: Id,
  _result: Expression,
  _body: Option[Expression],
) -> Definition {
  Definition { id: _id, public: false, form: Function {
    type_parameters: [],
    parameters: [self_parameter(_self_id)],
    result: _result,
    contracts: [],
    body: _body,
  } }
}

fn self_parameter(_id: Id) -> Parameter {
  parameter(_id, node(SelfType))
}

fn parameter(_id: Id, _declared: Expression) -> Parameter {
  Parameter { id: _id, _type: _declared, mode: Plain, default: None }
}

fn node(_form: ExpressionForm) -> Expression {
  Expression { _type: None, form: _form }
}

fn core_key(_id: Id) -> Key {
  Key { module: core_path(), id: _id }
}

fn core_path() -> ModulePath {
  ModulePath { package: "core", path: ["ops"] }
}

fn multiply(_left: Expression, _right: Expression) -> Expression {
  operator_call(41, [_left, _right])
}

/// `clamp` of SPEC.md section 2.3: its parameters are nodes 1, 3 and 5.
fn clamp() -> Definition {
  s64 := core_type(4)
  body := value_block(node(If {
    condition: less(local(1), local(3)),
    then: value_block(local(3)),
    otherwise: node(If {
      condition: greater(local(1), local(5)),
      then: value_block(local(5)),
      otherwise: value_block(local(1)),
    }),
  }))
  Definition { id: 100, public: true, form: Function {
    type_parameters: [],
    parameters: [parameter(101, s64), parameter(102, s64), parameter(103, s64)],
    result: s64,
    contracts: [Contract {
      _assumed: false,
      form: Requires { condition: less_or_equal(local(3), local(5)) },
    }, Contract { _assumed: false, form: Ensures { condition: node(And {
      left: less_or_equal(local(3), node(It)),
      right: less_or_equal(node(It), local(5)),
    }) } }],
    body,
  } }
}

fn core_type(_id: Id) -> Expression {
  node(Global { key: core_key(_id) })
}

fn value_block(_result: Expression) -> Expression {
  node(Block { statements: [], result: _result })
}

fn less(_left: Expression, _right: Expression) -> Expression {
  operator_call(71, [_left, _right])
}

fn local(_binder: Int where it >= 0 && it < 1000) -> Expression {
  node(Local { binder: _binder })
}

fn greater(_left: Expression, _right: Expression) -> Expression {
  operator_call(81, [_left, _right])
}

fn less_or_equal(_left: Expression, _right: Expression) -> Expression {
  operator_call(75, [_left, _right])
}

/// The text of `f`'s value: the line between the braces of its body.
fn value_text(
  _result: Expression,
  _local_names: Dict[NodeKey, String],
) -> String {
  names: Dict[Id, String] = Dict { 100: "f", 101: "x", 102: "y", 103: "Point", 104: "Shape", 105: "Circle", 106: "Square", 107: "Empty", 108: "id", 109: "r", 110: "side" }
  printed(demo([giving(_result)], names, _local_names))
}

/// A module's text, which the parser must read.
fn printed(_module: PackageModule) -> String {
  text := print_module(_module, [small_core()], default_settings())
  refused := refusal(text)
  if refused == "" {
    text
  } else {
    refused + "\n" + text
  }
}

/// A core with the names the printer reads: types 1 to 14, the operator
/// traits from 20, functions from 100.
fn small_core() -> Package {
  mut names: Dict[Id, String] = Dict {}
  mut definitions: List[Definition] = []
  mut id := 1
  for name in [
    "Type",
    "Int",
    "String",
    "s64",
    "Bool",
    "True",
    "False",
    "Option",
    "Some",
    "None",
    "Result",
    "Ok",
    "Err",
    "List",
  ] {
    if id > 0 && id < 1000 {
      mut names.insert(id, name)
      mut definitions.push(core_type_definition(id))
    }
    id += 1
  }
  // each trait at 20 + 10 k, its methods at +1 and +5
  mut base := 20
  for entry in [
    "Add add",
    "Sub sub",
    "Mul mul",
    "Neg neg",
    "Eq eq",
    "Ord lt le",
    "Compare gt ge",
    "Index at set",
    "Display text",
    "Iterate map filter",
    "Flatten flat_map push",
  ] {
    words := split(entry, " ")
    owner := get(words, 0) or ""
    first := get(words, 1) or ""
    second := get(words, 2) or ""
    if base > 0 && base < 1000 {
      mut names.insert(base, owner)
      mut names.insert(base + 1, first)
      mut names.insert(base + 2, "self")
      mut names.insert(base + 3, "_other")
      mut names.insert(base + 4, "_value")
      mut methods: List[Definition] = []
      one := first == "neg" || first == "text"
      mut methods.push(
        core_method(base + 1, if one {
          1
        } else {
          2
        }, Plain),
      )
      if second != "" {
        mut names.insert(base + 5, second)
        mut names.insert(base + 6, "self")
        mut names.insert(base + 7, "_other")
        mut names.insert(base + 8, "_value")
        mut methods.push(
          core_method(base + 5, if second == "set" {
            3
          } else {
            2
          }, if second == "set" || second == "push" {
            Mutable
          } else {
            Plain
          }),
        )
      }
      mut definitions.push(core_trait(base, methods))
    }
    base += 10
  }
  mut function := 200
  for name in ["concat", "dict", "set", "range", "sqrt", "sum", "max"] {
    if function > 0 && function < 1000 {
      mut names.insert(function, name)
      mut names.insert(function + 1, "_first")
      mut names.insert(function + 2, "_second")
      mut definitions.push(
        core_function(
          function,
          if name == "range" || name == "max" {
            2
          } else {
            1
          },
        ),
      )
    }
    function += 10
  }
  // `Ord` is the owner of all four comparisons
  mut names.insert(80, "Ord")
  Package {
    name: "core",
    modules: [PackageModule { path: core_path(), module: Module {
      doc: [],
      imports: [],
      definitions,
      names,
      local_names: Dict {},
      docs: Dict {},
      comments: Dict {},
    } }],
  }
}

fn core_type_definition(_id: Id) -> Definition {
  Definition { id: _id, public: true, form: TypeDefinition {
    is_distinct: false,
    type_parameters: [],
    value: node(SumType { members: [] }),
  } }
}

/// A method of a trait of core: `self` and the parameters after it take the
/// ids that follow the method's.
fn core_method(
  _id: Id,
  _parameters: Int,
  _self_mode: ParameterMode,
) -> Definition {
  mut listed: List[Parameter] = [Parameter {
    id: _id + 1,
    _type: node(SelfType),
    mode: _self_mode,
    default: None,
  }]
  mut next := _id + 2
  while len(listed) < _parameters {
    mut listed.push(parameter(next, node(SelfType)))
    next += 1
  }
  Definition { id: _id, public: true, form: Function {
    type_parameters: [],
    parameters: listed,
    result: node(SelfType),
    contracts: [],
    body: None,
  } }
}

fn core_trait(_id: Id, _methods: List[Definition]) -> Definition {
  Definition { id: _id, public: true, form: Trait {
    type_parameters: [],
    supertraits: [],
    models: [],
    contracts: [],
    laws: [],
    methods: _methods,
  } }
}

fn core_function(_id: Id, _parameters: Int) -> Definition {
  mut listed: List[Parameter] = []
  mut next := _id + 1
  while len(listed) < _parameters {
    mut listed.push(parameter(next, node(SelfType)))
    next += 1
  }
  Definition { id: _id, public: true, form: Function {
    type_parameters: [],
    parameters: listed,
    result: node(SelfType),
    contracts: [],
    body: value_block(unit()),
  } }
}

fn unit() -> Expression {
  node(Tuple { elements: [] })
}

/// Why the parser refuses a text; empty when it reads it.
fn refusal(_text: String) -> String {
  tokens := lex(_text) except failure {
    return f"lex: {failure.message} at {failure.position}"
  }
  match parse_module(tokens) {
    Ok(_) => "",
    Err(failure) => f"parse: {failure.message} at {failure.position}",
  }
}

fn text(_value: String) -> Expression {
  node(Text { value: _value })
}

/// A module of the package `demo` with these definitions and names.
fn demo(
  _definitions: List[Definition],
  _names: Dict[Id, String],
  _local_names: Dict[NodeKey, String],
) -> PackageModule {
  PackageModule { path: here(), module: Module {
    doc: [],
    imports: [],
    definitions: _definitions,
    names: _names,
    local_names: _local_names,
    docs: Dict {},
    comments: Dict {},
  } }
}

/// A function `f` with no parameters whose body gives `result`; the body's
/// nodes start at index 2.
fn giving(_result: Expression) -> Definition {
  Definition { id: 100, public: false, form: Function {
    type_parameters: [],
    parameters: [],
    result: unit_type(),
    contracts: [],
    body: value_block(_result),
  } }
}

fn unit_type() -> Expression {
  node(TupleType { elements: [] })
}

fn in_body(_line: String) -> String {
  "fn f() {\n  " + _line + "\n}\n"
}

fn list_of(_elements: List[Expression]) -> Expression {
  node(ListLiteral { elements: _elements })
}

/// `sqrt(1)!` as stored, its nodes from index 2: the binders are 4 and 8.
fn propagated() -> Expression {
  node(
    Match {
      subject: core_call(240, [number(1)]),
      name: None,
      arms: [
        arm(constructor_pattern(12), local(4)),
        arm(constructor_pattern(13), node(Return {
          value: node(Construct { named: core_key(13), value: local(8) }),
        })),
      ],
    },
  )
}

/// A call of a function of core.
fn core_call(_function: Id, _values: List[Expression]) -> Expression {
  mut arguments: List[Argument] = []
  mut parameter_id := _function + 1
  for value in _values {
    mut arguments.push(
      Argument { parameter: core_key(parameter_id), value },
    )
    parameter_id += 1
  }
  node(Call {
    target: Static { definition: core_key(_function), written_as: None },
    arguments,
  })
}

fn number(_value: Int) -> Expression {
  node(Integer { value: Small(_value) })
}

fn arm(_matched: Pattern, _body: Expression) -> Arm {
  Arm { pattern: _matched, condition: None, body: _body }
}

fn constructor_pattern(_id: Id) -> Pattern {
  pattern(NamedPattern {
    named: core_key(_id),
    inner: pattern(Binding { mutable: false }),
  })
}

fn pattern(_form: PatternForm) -> Pattern {
  Pattern { _type: None, form: _form }
}

/// `sqrt(1) or fallback` as stored.
fn or_else(_fallback: Expression) -> Expression {
  node(
    Match {
      subject: core_call(240, [number(1)]),
      name: None,
      arms: [arm(constructor_pattern(9), local(4)), arm(
        pattern(LiteralPattern { value: core_type(10) }),
        _fallback,
      )],
    },
  )
}

fn lambda(_body: Expression) -> Expression {
  node(Lambda { parameters: [Parameter {
    id: None,
    _type: core_type(2),
    mode: Plain,
    default: None,
  }], body: _body })
}

fn field(_id: Id, _declared: Expression) -> Field {
  Field { id: _id, public: false, _type: _declared, default: None }
}

fn statement_body(_statements: List[Statement]) -> Definition {
  Definition { id: 100, public: false, form: Function {
    type_parameters: [],
    parameters: [],
    result: unit_type(),
    contracts: [],
    body: node(Block { statements: _statements, result: unit() }),
  } }
}

/// a function with grouped parameters, contracts and a chained comparison
test a_function_with_grouped_parameters_contracts_and_a_chained_comparison {
  names: Dict[Id, String] = Dict { 100: "clamp", 101: "_x", 102: "lo", 103: "hi" }
  text := printed(demo([clamp()], names, Dict {}))
  assert text == "pub fn clamp(_x, lo, hi: s64) -> s64\n  requires lo <= hi\n  ensures lo <= it <= hi {\n  if _x < lo {\n    lo\n  } else if _x > hi {\n    hi\n  } else {\n    _x\n  }\n}\n"
}

/// parentheses stand exactly where the levels need them
test parentheses_stand_exactly_where_the_levels_need_them {
  one := number(1)
  text := value_text(list_of([
    multiply(add(one, number(2)), number(3)),
    add(one, multiply(number(2), number(3))),
    add(add(one, number(2)), number(3)),
    add(one, add(number(2), number(3))),
    operator_call(51, [add(one, one)]),
    less(less(one, number(2)), number(3)),
    node(Not { value: node(
      And {
        left: less(one, number(2)),
        right: less(number(3), one),
      },
    ) }),
    node(Not { value: operator_call(61, [one, number(2)]) }),
    node(Or { left: node(
      And {
        left: less(one, number(2)),
        right: less(number(3), one),
      },
    ), right: less(one, one) }),
    node(And {
      left: node(Or { left: less(one, one), right: less(one, one) }),
      right: less(one, one),
    }),
  ]), Dict {})
  assert text == "fn f() {\n  [\n    (1 + 2) * 3,\n    1 + 2 * 3,\n    1 + 2 + 3,\n    1 + (2 + 3),\n    -(1 + 1),\n    (1 < 2) < 3,\n    !(1 < 2 && 3 < 1),\n    1 != 2,\n    1 < 2 && 3 < 1 || 1 < 1,\n    (1 < 1 || 1 < 1) && 1 < 1,\n  ]\n}\n"
}

/// handlers are read back from their core forms
test handlers_are_read_back_from_their_core_forms {
  assert value_text(propagated(), Dict {}) == in_body("sqrt(1)!")
  assert value_text(or_else(value_block(number(0))), Dict {}) == in_body("sqrt(1) or 0")
  assert value_text(
    or_else(value_block(add(number(1), number(2)))),
    Dict {},
  ) == in_body("sqrt(1) or { 1 + 2 }")
  named: Dict[NodeKey, String] = Dict { NodeKey { definition: 100, node: 4 }: "v" }
  assert value_text(or_else(value_block(number(0))), named) == "fn f() {\n  match sqrt(1) {\n    Some(v) => v,\n    None => {\n      0\n    },\n  }\n}\n"
}

/// a handler as a field's base is parenthesized
test a_handler_as_a_fields_base_is_parenthesized {
  access := node(FieldAccess {
    record: or_else(value_block(number(0))),
    field: own(109),
  })
  assert value_text(access, Dict {}) == in_body("(sqrt(1) or 0).r")
}

/// f-strings, collections and pipes
test f_strings_collections_and_pipes {
  formatted := core_call(200, [list_of(
    [text("a {b} "), operator_call(101, [number(1)]), text("!")],
  )])
  assert value_text(formatted, Dict {}) == in_body("f\"a \\{b\\} {1}!\"")
  dict := core_call(
    210,
    [list_of([node(Tuple { elements: [text("a"), number(1)] })])],
  )
  assert value_text(dict, Dict {}) == in_body("Dict { \"a\": 1 }")
  assert value_text(
    core_call(220, [list_of([number(1), number(2)])]),
    Dict {},
  ) == in_body("Set { 1, 2 }")
  piped := core_call(
    260,
    [core_call(240, [core_call(250, [number(1)])]), number(5)],
  )
  assert value_text(piped, Dict {}) == in_body("sum(1) |> sqrt |> max(5)")
  assert value_text(add(piped, number(1)), Dict {}) == in_body("max(sqrt(sum(1)), 5) + 1")
  assert value_text(core_call(230, [number(1), number(2)]), Dict {}) == in_body("1..2")
}

/// method calls, indexing and comprehensions
test method_calls_indexing_and_comprehensions {
  named: Dict[NodeKey, String] = Dict { NodeKey { definition: 100, node: 4 }: "x" }
  // nodes: 2 the list's 1, 3 the list, 4 the lambda's type, 5 its parameter
  mapped := operator_call(
    111,
    [list_of([number(1)]), lambda(multiply(local(5), local(5)))],
  )
  lambda_named: Dict[NodeKey, String] = Dict { NodeKey { definition: 100, node: 5 }: "x" }
  assert value_text(mapped, lambda_named) == in_body("[x * x for x in [1]]")
  pushed := operator_call(125, [list_of([]), number(3)])
  assert value_text(pushed, Dict {}) == in_body("mut [].push(3)")
  assert value_text(
    operator_call(91, [list_of([number(7)]), number(0)]),
    named,
  ) == in_body("[7][0]")
  assert value_text(add(pushed, number(1)), Dict {}) == in_body("mut [].push(3) + 1")
  assert value_text(core_call(240, [add(pushed, number(1))]), Dict {}) == in_body("sqrt((mut [].push(3) + 1))")
  assert value_text(
    node(FieldAccess { record: pushed, field: own(109) }),
    Dict {},
  ) == in_body("(mut [].push(3)).r")
}

/// types: records, sums with shared fields, refinements
test types_records_sums_with_shared_fields_refinements {
  s64 := core_type(4)
  point := Definition { id: 103, public: true, form: TypeDefinition {
    is_distinct: false,
    type_parameters: [],
    value: node(RecordType {
      fields: [Field {
        id: 101,
        public: false,
        _type: s64,
        default: number(0),
      }, Field { id: 102, public: true, _type: s64, default: None }],
      open: false,
    }),
  } }
  shape := Definition { id: 104, public: false, form: TypeDefinition {
    is_distinct: false,
    type_parameters: [],
    value: node(SumType {
      members: [node(Named { id: 105, inner: node(RecordType {
        fields: [field(108, s64), field(109, s64)],
        open: false,
      }) }), node(Named {
        id: 106,
        inner: node(RecordType { fields: [field(108, s64)], open: false }),
      })],
    }),
  } }
  positive := Definition { id: 110, public: false, form: TypeDefinition {
    is_distinct: true,
    type_parameters: [],
    value: node(Refinement {
      base: s64,
      predicate: greater(node(It), number(0)),
    }),
  } }
  optional := Definition { id: 107, public: false, form: TypeDefinition {
    is_distinct: false,
    type_parameters: [],
    value: node(TypeApplication { generic: core_type(8), arguments: [node(
      TypeApplication { generic: core_type(14), arguments: [s64] },
    )] }),
  } }
  names: Dict[Id, String] = Dict { 101: "x", 102: "y", 103: "Point", 104: "Shape", 105: "Circle", 106: "Square", 107: "Maybe", 108: "id", 109: "r", 110: "Positive" }
  module := demo([point, shape, positive, optional], names, Dict {})
  assert printed(module) == "pub type Point = { x: s64 = 0, pub y: s64 }\n\ntype Shape =\n  | Circle { r: s64 }\n  | Square\n  with { id: s64 }\n\ndistinct type Positive = s64 where it > 0\n\ntype Maybe = Option[List[s64]]\n"
  short := Settings {
    ...default_settings(),
    short_option: true,
    short_list: true,
  }
  assert print_definition(module, [small_core()], short, optional) == "type Maybe = ([]s64)?"
}

/// statements: bindings, compound assignment, loop
test statements_bindings_compound_assignment_loop {
  int := core_type(2)
  // nodes: 2 the binding `total`, 3 its value, 4 the statement
  bind := Bind {
    pattern: Pattern { _type: core_type(4), form: Binding { mutable: true } },
    value: Expression {
      _type: core_type(4),
      form: Integer { value: Small(0) },
    },
  }
  // nodes: 5 the binding `n`, 6 its value, 7 the statement
  inferred := Bind {
    pattern: Pattern { _type: int, form: Binding { mutable: false } },
    value: Expression { _type: int, form: Integer { value: Small(5) } },
  }
  compound := Assign { place: local(2), value: add(local(2), local(5)) }
  endless := While {
    condition: core_type(6),
    invariants: [],
    _decreases: [],
    body: node(Block {
      statements: [Evaluate { value: node(Break { loops: 2 }) }],
      result: unit(),
    }),
  }
  local_names: Dict[NodeKey, String] = Dict { NodeKey { definition: 100, node: 2 }: "total", NodeKey { definition: 100, node: 5 }: "n" }
  names: Dict[Id, String] = Dict { 100: "f" }
  text := printed(demo(
    [statement_body([bind, inferred, compound, endless])],
    names,
    local_names,
  ))
  assert text == "fn f() {\n  mut total: s64 = 0\n  n := 5\n  total += n\n  loop {\n    break break\n    ()\n  }\n}\n"
}

/// a line too long breaks one item per line, an operator first
test a_line_too_long_breaks_one_item_per_line_an_operator_first {
  long := text("a text long enough to fill a good part of the line")
  call := core_call(260, [long, long])
  assert value_text(call, Dict {}) == "fn f() {\n  max(\n    \"a text long enough to fill a good part of the line\",\n    \"a text long enough to fill a good part of the line\",\n  )\n}\n"
  sum := add(add(long, long), long)
  assert value_text(sum, Dict {}) == "fn f() {\n  \"a text long enough to fill a good part of the line\"\n    + \"a text long enough to fill a good part of the line\"\n    + \"a text long enough to fill a good part of the line\"\n}\n"
}

/// traits, impls, tests, constants and externs
test traits_impls_tests_constants_and_externs {
  s64 := core_type(4)
  area := Definition {
    id: 200,
    public: false,
    form: Trait { type_parameters: [TypeParameter {
      _type: core_type(1),
      bounds: [],
      variance: Invariant,
      default: None,
    }], supertraits: [], models: [], contracts: [], laws: [], methods: [
      method(201, 202, s64, None),
      method(203, 204, core_type(3), value_block(text("x"))),
    ] },
  }
  // the impl's method: its `self` is node 3, its body starts at 7
  circle_area := Definition { id: 210, public: false, form: Impl {
    type_parameters: [],
    _trait: node(Global { key: own(200) }),
    target: node(Global { key: own(105) }),
    models: [],
    laws: [],
    derived: None,
    methods: [method(211, 212, s64, value_block(
      node(FieldAccess { record: local(3), field: own(109) }),
    ))],
  } }
  checked := Definition {
    id: 220,
    public: false,
    form: Test { parameters: [], body: node(Block {
      statements: [Assert { condition: core_type(6), proof: None }],
      result: unit(),
    }) },
  }
  limit := Definition {
    id: 230,
    public: true,
    form: Constant { _type: s64, value: number(3) },
  }
  step := Definition { id: 240, public: false, form: Extern {
    language: C,
    _blocking: true,
    _pure: false,
    parameters: [parameter(241, s64)],
    result: s64,
    contracts: [],
  } }
  names: Dict[Id, String] = Dict { 200: "Area", 201: "area", 202: "self", 203: "describe", 204: "self", 105: "Circle", 109: "r", 210: "", 211: "area", 212: "self", 220: "clamps_high", 230: "limit", 240: "step", 241: "statement" }
  module := PackageModule { path: here(), module: Module {
    doc: ["Shapes."],
    imports: [WholeModule {
      module: ModulePath { package: "std", path: ["time"] },
      alias: "t",
    }],
    definitions: [area, circle_area, checked, limit, step],
    names,
    local_names: Dict {},
    docs: Dict { NodeKey { definition: 200, node: 5 }: ["The area."] },
    comments: Dict { NodeKey { definition: 220, node: 2 }: ["always"] },
  } }
  assert printed(module) == "//! Shapes.\n\nuse std.time as t\n\ntrait Area {\n  /// The area.\n  fn area(self) -> s64\n  fn describe(self) -> String {\n    \"x\"\n  }\n}\n\nimpl Area for Circle {\n  fn area(self) -> s64 {\n    self.r\n  }\n}\n\ntest clamps_high {\n  // always\n  assert true\n}\n\npub let limit: s64 = 3\n\nextern c blocking fn step(statement: s64) -> s64\n"
}
