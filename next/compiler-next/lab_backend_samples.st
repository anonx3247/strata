//! A small stored program built by hand, for testing `lab_backend` before `elaborate` gives stored trees.

use tree.{
  Module,
  ModulePath,
  Key,
  NodeKey,
  Definition,
  Expression,
  ExpressionForm,
  Argument,
  Parameter,
  Pattern,
  FieldPattern,
  Arm,
  Field,
  Atom,
  Bind,
  Binding,
  Block,
  Call,
  Construct,
  Evaluate,
  Function,
  FunctionType,
  Global,
  Hole,
  Impl,
  Integer,
  Lambda,
  LiteralPattern,
  Local,
  Match,
  Named,
  NamedPattern,
  Plain,
  RecordPattern,
  RecordType,
  Small,
  Static,
  SumType,
  Text,
  Trait,
  Tuple,
  TupleType,
  TypeDefinition,
  Value,
  Wildcard,
}

use program.{Package, PackageModule}

use lab_backend.{emit}

/// The second sample's lab text, or its problems' messages.
pub fn second_text() -> String {
  emit([
    Package { name: "core", modules: [sample_core()] },
    Package { name: "second", modules: [second_main()] },
  ]) except problems { join(map(problems, found -> found.message), "\n") }
}

/// Core: `s64` and `String` as primitive types, `impl Add for s64`,
/// `print_line` and `text`.
fn sample_core() -> PackageModule {
  s64 := core_name(1)
  string := core_name(2)
  definitions := [Definition { id: 1, public: true, form: TypeDefinition {
    is_distinct: false,
    type_parameters: [],
    value: primitive_hole(),
  } }, Definition { id: 2, public: true, form: TypeDefinition {
    is_distinct: false,
    type_parameters: [],
    value: primitive_hole(),
  } }, Definition { id: 3, public: true, form: Trait {
    type_parameters: [],
    supertraits: [],
    models: [],
    contracts: [],
    laws: [],
    methods: [],
  } }, Definition { id: 5, public: true, form: Impl {
    type_parameters: [],
    _trait: core_name(3),
    target: s64,
    models: [],
    laws: [],
    derived: None,
    methods: [function(
      6,
      [parameter(7, s64), parameter(8, s64)],
      s64,
      primitive_hole(),
    )],
  } }, function(
    9,
    [parameter(10, string)],
    unit_type(),
    primitive_hole(),
  ), function(11, [parameter(12, s64)], string, primitive_hole()), function(
    13,
    [parameter(14, string)],
    core_name(15),
    primitive_hole(),
  ), Definition { id: 15, public: true, form: TypeDefinition {
    is_distinct: false,
    type_parameters: [],
    value: primitive_hole(),
  } }]
  PackageModule {
    path: core_path(),
    module: Module {
      doc: [],
      imports: [],
      definitions,
      names: Dict { 1: "s64", 2: "String", 3: "Add", 6: "add", 7: "self", 8: "other", 9: "print_line", 10: "text", 11: "text", 12: "value", 13: "is_folder", 14: "path", 15: "Bool" },
      local_names: Dict {},
      docs: Dict {},
      comments: Dict {},
    },
  }
}

fn core_name(_id: Int where it > 0 && it < 4294967296) -> Expression {
  plain(Global { key: Key { module: core_path(), id: _id } })
}

fn plain(_form: ExpressionForm) -> Expression {
  Expression { _type: None, form: _form }
}

fn core_path() -> ModulePath {
  ModulePath { package: "core", path: ["interim"] }
}

fn primitive_hole() -> Expression {
  plain(Hole { choices: [] })
}

fn function(
  _id: Int where it > 0 && it < 4294967296,
  _parameters: List[Parameter],
  _result: Expression,
  _body: Expression,
) -> Definition {
  Definition { id: _id, public: true, form: Function {
    type_parameters: [],
    parameters: _parameters,
    result: _result,
    contracts: [],
    body: _body,
  } }
}

fn parameter(
  _id: Int where it > 0 && it < 4294967296,
  _declared: Expression,
) -> Parameter {
  Parameter { id: _id, _type: _declared, mode: Plain, default: None }
}

fn unit_type() -> Expression {
  plain(TupleType { elements: [] })
}

/// `fn check(path: String, strict: Bool = is_folder("x")) -> Bool`, `fn
/// pick(n: s64) -> s64` with a guarded arm, and a `main` that leaves out a
/// default and uses `pick` as a value: all three reach the outside world.
fn second_main() -> PackageModule {
  s64 := core_name(1)
  string := core_name(2)
  bool := core_name(15)
  path := ModulePath { package: "second", path: ["main"] }
  folder_test := (_value: Expression) -> call(core_path(), 13, [14], [_value], bool)
  check := function(1, [parameter(2, string), Parameter {
    id: 3,
    _type: bool,
    mode: Plain,
    default: folder_test(typed(Text { value: "x" }, string)),
  }], bool, folder_test(typed(Local { binder: 1 }, string)))
  pick := function(4, [parameter(5, s64)], s64, typed(Match {
    subject: typed(Local { binder: 1 }, s64),
    name: None,
    arms: [Arm {
      pattern: Pattern { _type: s64, form: Binding { mutable: false } },
      condition: folder_test(call(
        core_path(),
        11,
        [12],
        [typed(Local { binder: 5 }, s64)],
        string,
      )),
      body: typed(Integer { value: Small(1) }, s64),
    }, Arm {
      pattern: Pattern { _type: s64, form: Wildcard },
      condition: None,
      body: typed(Integer { value: Small(2) }, s64),
    }],
  }, s64))
  function_type := plain(FunctionType {
    parameters: [
      Parameter {
        id: 100,
        _type: s64,
        mode: Plain,
        default: None,
      },
    ],
    result: s64,
  })
  through := typed(Call {
    target: Value { function: typed(Local { binder: 6 }, function_type) },
    arguments: [Argument {
      parameter: Key { module: core_path(), id: 100 },
      value: typed(Integer { value: Small(5) }, s64),
    }],
  }, s64)
  main_body := typed(Block { statements: [Bind {
    pattern: Pattern { _type: bool, form: Wildcard },
    value: call(path, 1, [2], [typed(Text { value: "a" }, string)], bool),
  }, Bind {
    pattern: Pattern {
      _type: function_type,
      form: Binding { mutable: false },
    },
    value: typed(
      Global { key: Key { module: path, id: 4 } },
      function_type,
    ),
  }, Evaluate { value: call(
    core_path(),
    9,
    [10],
    [call(core_path(), 11, [12], [through], string)],
    unit_type(),
  ) }], result: typed(Tuple { elements: [] }, unit_type()) }, unit_type())
  PackageModule {
    path,
    module: Module {
      doc: [],
      imports: [],
      definitions: [check, pick, function(6, [], unit_type(), main_body)],
      names: Dict { 1: "check", 2: "path", 3: "strict", 4: "pick", 5: "n", 6: "main" },
      local_names: Dict { NodeKey { definition: 4, node: 5 }: "k", NodeKey { definition: 6, node: 6 }: "g" },
      docs: Dict {},
      comments: Dict {},
    },
  }
}

fn call(
  _module: ModulePath,
  _id: Int where it > 0 && it < 4294967296,
  _parameters: List[Int where it > 0 && it < 4294967296],
  _values: List[Expression],
  _of: Expression,
) -> Expression {
  mut arguments: List[Argument] = []
  for (name, value) in zip(_parameters, _values) {
    mut arguments.push(
      Argument { parameter: Key { module: _module, id: name }, value },
    )
  }
  typed(Call {
    target: Static { definition: Key { module: _module, id: _id }, written_as: None },
    arguments,
  }, _of)
}

fn typed(_form: ExpressionForm, _of: Expression) -> Expression {
  Expression { _type: _of, form: _form }
}

/// The sample program's lab text, or its problems' messages.
pub fn sample_text() -> String {
  emit(sample_program()) except problems {
    join(map(problems, found -> found.message), "\n")
  }
}

/// The sample program: core, then the program's package.
pub fn sample_program() -> List[Package] {
  [
    Package { name: "core", modules: [sample_core()] },
    Package { name: "sample", modules: [sample_main()] },
  ]
}

/// `type Shape = | Circle { r: s64 } | Square(s64) | Empty`, `fn area(s:
/// Shape) -> s64` matching on it, and a `main` that calls `area` through a
/// lambda and prints the result.
fn sample_main() -> PackageModule {
  s64 := core_name(1)
  shape := main_name(1)
  shape_type := Definition { id: 1, public: false, form: TypeDefinition {
    is_distinct: false,
    type_parameters: [],
    value: plain(SumType {
      members: [plain(Named { id: 2, inner: plain(RecordType {
        fields: [
          Field {
            id: 3,
            public: true,
            _type: s64,
            default: None,
          },
        ],
        open: false,
      }) }), plain(Named { id: 4, inner: s64 }), plain(Atom { id: 5 })],
    }),
  } }
  area_body := typed(Match {
    subject: typed(Local { binder: 1 }, shape),
    name: None,
    arms: [
      Arm { pattern: Pattern { _type: shape, form: NamedPattern {
        named: Key { module: main_path(), id: 2 },
        inner: Pattern {
          _type: None,
          form: RecordPattern { fields: [FieldPattern {
            field: Key { module: main_path(), id: 3 },
            pattern: Pattern { _type: s64, form: Binding { mutable: false } },
          }], rest: false },
        },
      } }, condition: None, body: call(core_path(), 6, [7, 8], [
        typed(Local { binder: 5 }, s64),
        typed(Local { binder: 5 }, s64),
      ], s64) },
      Arm { pattern: Pattern { _type: shape, form: NamedPattern {
        named: Key { module: main_path(), id: 4 },
        inner: Pattern { _type: s64, form: Binding { mutable: false } },
      } }, condition: None, body: typed(Local { binder: 12 }, s64) },
      Arm { pattern: Pattern {
        _type: shape,
        form: LiteralPattern { value: main_name(5) },
      }, condition: None, body: typed(Integer { value: Small(0) }, s64) },
    ],
  }, s64)
  function_type := plain(FunctionType {
    parameters: [
      Parameter {
        id: 100,
        _type: s64,
        mode: Plain,
        default: None,
      },
    ],
    result: s64,
  })
  lambda := typed(Lambda { parameters: [
    Parameter {
      id: None,
      _type: s64,
      mode: Plain,
      default: None,
    },
  ], body: call(core_path(), 6, [7, 8], [
    typed(Local { binder: 4 }, s64),
    typed(Integer { value: Small(1) }, s64),
  ], s64) }, function_type)
  squared := typed(Construct {
    named: Key { module: main_path(), id: 4 },
    value: typed(Integer { value: Small(3) }, s64),
  }, shape)
  through := typed(Call {
    target: Value { function: typed(Local { binder: 2 }, function_type) },
    arguments: [Argument {
      parameter: Key { module: core_path(), id: 100 },
      value: call(main_path(), 6, [7], [squared], s64),
    }],
  }, s64)
  main_body := typed(Block { statements: [Bind {
    pattern: Pattern {
      _type: function_type,
      form: Binding { mutable: false },
    },
    value: lambda,
  }, Evaluate { value: call(
    core_path(),
    9,
    [10],
    [call(core_path(), 11, [12], [through], core_name(2))],
    unit_type(),
  ) }], result: typed(Tuple { elements: [] }, unit_type()) }, unit_type())
  PackageModule {
    path: main_path(),
    module: Module {
      doc: [],
      imports: [],
      definitions: [
        shape_type,
        function(6, [parameter(7, shape)], s64, area_body),
        function(8, [], unit_type(), main_body),
      ],
      names: Dict { 1: "Shape", 2: "Circle", 3: "r", 4: "Square", 5: "Empty", 6: "area", 7: "s", 8: "main" },
      local_names: Dict { NodeKey { definition: 6, node: 5 }: "r", NodeKey { definition: 6, node: 12 }: "side", NodeKey { definition: 8, node: 2 }: "f", NodeKey { definition: 8, node: 4 }: "x" },
      docs: Dict {},
      comments: Dict {},
    },
  }
}

fn main_name(_id: Int where it > 0 && it < 4294967296) -> Expression {
  plain(Global { key: Key { module: main_path(), id: _id } })
}

fn main_path() -> ModulePath {
  ModulePath { package: "sample", path: ["main"] }
}

/// the outside world is passed to the functions that reach it
test the_outside_world_is_passed_to_the_functions_that_reach_it {
  text := second_text()
  assert contains(
    text,
    "fn main__check(world: Interim__World, path_1: String, strict_5: Bool) -> Bool",
  )
  assert contains(
    text,
    "_ := main__check(world, \"a\", interim__is_folder(world, \"x\"));",
  )
  assert contains(
    text,
    "let g_6: (Int) -> Int = ((a0: Int) -> main__pick(world, a0));",
  )
  assert contains(
    text,
    "where (match it { k_5 => {\n(interim__is_folder(world, to_string(k_5)))\n} }) => {",
  )
  assert contains(text, "main__main(world);")
}

/// the sample program prints as lab code
test the_sample_program_prints_as_lab_code {
  text := sample_text()
  assert contains(text, "type Main__Shape =")
  assert contains(text, "| Main__Circle { r: Int }")
  assert contains(text, "| Main__Square(Int)")
  assert contains(text, "fn main__area(s_1: Main__Shape) -> Int")
  assert contains(text, "Main__Circle { r: r_5 } => {\n(r_5 + r_5)\n}")
  assert contains(
    text,
    "let f_2: (Int) -> Int = ((x_4: Int) -> (x_4 + 1));",
  )
  assert contains(
    text,
    "print(to_string(f_2(main__area(Main__Square(3)))));",
  )
}
