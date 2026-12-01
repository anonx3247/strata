//! Stored modules made from a seed, of every node form, for the tests of
//! the binary format.

use tree.{
  Definition,
  Function,
  Extern,
  TypeDefinition,
  Trait,
  Impl,
  Test,
  Conflict,
  Constant,
  Law,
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
  Statement,
  Bind,
  Assign,
  While,
  For,
  Assert,
  Debug,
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
  Contract,
  Requires,
  Ensures,
  Decreases,
  Target,
  Static,
  Bound,
  Dynamic,
  Value,
  Parameter,
  TypeParameter,
  Field,
  Arm,
  SelectArm,
  RaceArm,
  Key,
  Id,
  ModulePath,
  LiteralNumber,
  Small,
  Large,
  Plain,
  Mutable,
  Capability,
  AtComptime,
  Covariant,
  Contravariant,
  Invariant,
  C,
  Rust,
  Python,
  TypeScript,
  DoesNothing,
  Ghost,
  Generated,
  Arithmetic,
  Nonlinear,
  Bits,
  Compute,
  Auto,
  Module,
  Import,
  WholeModule,
  Names,
  ImportedDefinition,
  ImportedModule,
  NodeKey,
  NodeIndex,
  Argument,
  FieldValue,
  FieldPattern,
  CalcStep,
  ModelDeclaration,
  ModelValue,
  LawProof,
}

use bytes.{Byte}

use nodes.{definition_node_count}

use file_layout.{
  Hash,
  Check,
  ReferenceName,
  StoredModule,
  id_table,
  impl_ids,
  references,
  sorted_keys, Dependency}

/// A source of numbers that follow from a seed, and the ids drawn so far.
pub type Generator = { pub state: Int, pub last_id: Int, pub ids: List[Int] }

/// A generator for a seed whose ids come after `last_id`.
pub fn generator_after(_seed: Int, _last_id: Int where it >= 0) -> Generator {
  Generator { ...generator(_seed), last_id: _last_id }
}

/// A generator for a seed.
pub fn generator(_seed: Int) -> Generator {
  Generator {
    state: (_seed * 2654435761 + 88172645463325252) % 18446744073709551616,
    last_id: 0,
    ids: [],
  }
}

/// A module that follows from a seed: up to five definitions of any forms.
pub fn random_stored(_seed: Int) -> StoredModule {
  mut source := generator(_seed)
  mut definitions: List[Definition] = []
  count := pick(mut source, 6)
  mut index := 0
  while index < count {
    mut definitions.push(random_definition(mut source, 2, true))
    index += 1
  }
  stored_with(mut source, definitions)
}

/// The next number below `bound`.
pub fn pick(mut _source: Generator, _bound: Int where it >= 1) -> Int where it >= 0 {
  mut _source.state = (_source.state * 6364136223846793005 + 1442695040888963407) % 18446744073709551616
  _source.state / 8589934592 % _bound
}

/// A definition of any form, with a new id; a conflict when `conflicts`
/// allows one.
pub fn random_definition(
  mut _source: Generator,
  _depth: Int,
  _conflicts: Bool,
) -> Definition {
  which := pick(mut _source, if _conflicts {
    9
  } else {
    8
  })
  if which == 0 {
    return random_function(mut _source, _depth, true)
  }
  if which == 1 {
    return random_law(mut _source, _depth)
  }
  id := fresh_id(mut _source)
  public := chance(mut _source, 2)
  if which == 2 {
    kind := pick(mut _source, 4)
    language := if kind == 0 {
      C
    } else if kind == 1 {
      Rust
    } else if kind == 2 {
      Python
    } else {
      TypeScript
    }
    return Definition { id, public, form: Extern {
      language,
      _blocking: chance(mut _source, 2),
      _pure: chance(mut _source, 2),
      parameters: random_parameters(mut _source, _depth, true),
      result: random_expression(mut _source, _depth),
      contracts: random_contracts(mut _source, _depth),
    } }
  }
  if which == 3 {
    return Definition { id, public, form: TypeDefinition {
      is_distinct: chance(mut _source, 2),
      type_parameters: random_type_parameters(mut _source, _depth),
      value: random_expression(mut _source, _depth + 1),
    } }
  }
  if which == 4 {
    type_parameters := random_type_parameters(mut _source, _depth)
    supertraits := random_expressions(mut _source, _depth, 2)
    mut models: List[ModelDeclaration] = []
    if chance(mut _source, 2) {
      mut models.push(
        ModelDeclaration {
          id: fresh_id(mut _source),
          _type: random_expression(mut _source, _depth),
        },
      )
    }
    contracts := random_contracts(mut _source, _depth)
    mut laws: List[Definition] = []
    if chance(mut _source, 2) {
      mut laws.push(random_law(mut _source, _depth))
    }
    return Definition { id, public, form: Trait {
      type_parameters,
      supertraits,
      models,
      contracts,
      laws,
      methods: random_methods(mut _source, _depth, false),
    } }
  }
  if which == 5 {
    type_parameters := random_type_parameters(mut _source, _depth)
    implemented := random_optional(mut _source, _depth)
    target := random_expression(mut _source, _depth)
    mut models: List[ModelValue] = []
    if chance(mut _source, 2) {
      mut models.push(
        ModelValue {
          model: random_key(mut _source),
          value: random_expression(mut _source, _depth),
        },
      )
    }
    mut laws: List[LawProof] = []
    count := pick(mut _source, 3)
    mut index := 0
    while index < count {
      mut laws.push(
        LawProof {
          _law: random_key(mut _source),
          proof: random_optional(mut _source, _depth),
        },
      )
      index += 1
    }
    mut derived: Option[Key] = None
    if chance(mut _source, 3) {
      derived = random_key(mut _source)
    }
    return Definition { id, public, form: Impl {
      type_parameters,
      _trait: implemented,
      target,
      models,
      laws,
      derived,
      methods: random_methods(mut _source, _depth, true),
    } }
  }
  if which == 6 {
    return Definition { id, public, form: Test {
      parameters: random_parameters(mut _source, _depth, true),
      body: random_expression(mut _source, _depth + 1),
    } }
  }
  if which == 7 {
    return Definition { id, public, form: Constant {
      _type: random_expression(mut _source, _depth),
      value: random_expression(mut _source, _depth),
    } }
  }
  ours := random_definition(mut _source, _depth, false)
  theirs := random_definition(mut _source, _depth, false)
  Definition { id, public, form: Conflict { ours, theirs } }
}

/// A function with a new id; with `must_have_body`, it has a body.
fn random_function(
  mut _source: Generator,
  _depth: Int,
  _must_have_body: Bool,
) -> Definition {
  id := fresh_id(mut _source)
  mut body: Option[Expression] = None
  type_parameters := random_type_parameters(mut _source, _depth)
  parameters := random_parameters(mut _source, _depth, true)
  result := random_expression(mut _source, _depth)
  contracts := random_contracts(mut _source, _depth)
  if _must_have_body || chance(mut _source, 2) {
    body = random_expression(mut _source, _depth + 1)
  }
  Definition {
    id,
    public: chance(mut _source, 2),
    form: Function {
      type_parameters,
      parameters,
      result,
      contracts,
      body,
    },
  }
}

/// A new id, declared by the node that takes it.
fn fresh_id(mut _source: Generator) -> Id {
  step := 1 + pick(mut _source, 5)
  next := _source.last_id + step
  mut _source.last_id = next
  id := if next > 0 && next < 4294967296 {
    next
  } else {
    1
  }
  mut _source.ids.push(id)
  id
}

/// Up to two type parameters.
fn random_type_parameters(
  mut _source: Generator,
  _depth: Int,
) -> List[TypeParameter] {
  mut parameters: List[TypeParameter] = []
  count := pick(mut _source, 3)
  mut index := 0
  while index < count {
    which := pick(mut _source, 3)
    variance := if which == 0 {
      Covariant
    } else if which == 1 {
      Contravariant
    } else {
      Invariant
    }
    mut parameters.push(
      TypeParameter {
        _type: random_expression(mut _source, _depth),
        bounds: random_expressions(mut _source, _depth, 2),
        variance,
        default: random_optional(mut _source, _depth),
      },
    )
    index += 1
  }
  parameters
}

/// An expression of any form, at most `depth` levels of expressions deep.
pub fn random_expression(mut _source: Generator, _depth: Int) -> Expression {
  form := random_form(mut _source, _depth)
  Expression { _type: random_type(mut _source, _depth), form }
}

/// An expression's form: one with no child when `depth` is spent.
fn random_form(mut _source: Generator, _depth: Int) -> ExpressionForm {
  below := _depth - 1
  which := if _depth <= 0 {
    pick(mut _source, 10)
  } else {
    pick(mut _source, 46)
  }
  if which == 0 {
    Integer { value: random_number(mut _source, false) }
  } else if which == 1 {
    digits := random_number(mut _source, true)
    exponent := if digits == Small(0) {
      0
    } else {
      pick(mut _source, 4294967296) - 2147483648
    }
    Decimal { digits, exponent }
  } else if which == 2 {
    Text { value: random_text(mut _source) }
  } else if which == 3 {
    Local { binder: random_index(mut _source) }
  } else if which == 4 {
    Global { key: random_key(mut _source) }
  } else if which == 5 {
    SelfType
  } else if which == 6 {
    Break { loops: 1 + pick(mut _source, 3) }
  } else if which == 7 {
    Continue
  } else if which == 8 {
    It
  } else if which == 9 {
    Atom { id: fresh_id(mut _source) }
  } else if which == 10 {
    kind := pick(mut _source, 4)
    mut target: Target = Dynamic { method: random_key(mut _source) }
    if kind == 0 {
      definition := random_key(mut _source)
      mut written_as: Option[Key] = None
      if chance(mut _source, 2) {
        written_as = random_key(mut _source)
      }
      target = Static { definition, written_as }
    } else if kind == 1 {
      target = Bound {
        type_parameter: random_index(mut _source),
        method: random_key(mut _source),
      }
    } else if kind == 2 {
      target = Value { function: random_expression(mut _source, below) }
    }
    mut arguments: List[Argument] = []
    count := pick(mut _source, 3)
    mut index := 0
    while index < count {
      mut arguments.push(
        Argument {
          parameter: random_key(mut _source),
          value: random_expression(mut _source, below),
        },
      )
      index += 1
    }
    Call { target, arguments }
  } else if which == 11 {
    Lambda {
      parameters: random_parameters(mut _source, below, false),
      body: random_expression(mut _source, below),
    }
  } else if which == 12 {
    Construct {
      named: random_key(mut _source),
      value: random_expression(mut _source, below),
    }
  } else if which == 13 {
    base := random_optional(mut _source, below)
    mut fields: List[FieldValue] = []
    count := pick(mut _source, 3)
    mut index := 0
    while index < count {
      mut fields.push(
        FieldValue {
          field: random_key(mut _source),
          value: random_expression(mut _source, below),
        },
      )
      index += 1
    }
    RecordLiteral { base, fields }
  } else if which == 14 {
    Tuple { elements: random_expressions(mut _source, below, 3) }
  } else if which == 15 {
    ListLiteral {
      elements: random_expressions(mut _source, below, 3),
    }
  } else if which == 16 {
    FieldAccess {
      record: random_expression(mut _source, below),
      field: random_key(mut _source),
    }
  } else if which == 17 {
    TupleElement {
      tuple: random_expression(mut _source, below),
      index: pick(mut _source, 5),
    }
  } else if which == 18 {
    mut statements: List[Statement] = []
    count := pick(mut _source, 4)
    mut index := 0
    while index < count {
      mut statements.push(random_statement(mut _source, below))
      index += 1
    }
    Block {
      statements,
      result: random_expression(mut _source, below),
    }
  } else if which == 19 {
    If {
      condition: random_expression(mut _source, below),
      then: random_expression(mut _source, below),
      otherwise: random_expression(mut _source, below),
    }
  } else if which == 20 {
    subject := random_expression(mut _source, below)
    name := random_optional_pattern(mut _source, below)
    mut arms: List[Arm] = []
    count := pick(mut _source, 3)
    mut index := 0
    while index < count {
      mut arms.push(
        Arm {
          pattern: random_pattern(mut _source, below),
          condition: random_optional(mut _source, below),
          body: random_expression(mut _source, below),
        },
      )
      index += 1
    }
    Match { subject, name, arms }
  } else if which == 21 {
    Return { value: random_expression(mut _source, below) }
  } else if which == 22 {
    And {
      left: random_expression(mut _source, below),
      right: random_expression(mut _source, below),
    }
  } else if which == 23 {
    Or {
      left: random_expression(mut _source, below),
      right: random_expression(mut _source, below),
    }
  } else if which == 24 {
    Implies {
      left: random_expression(mut _source, below),
      right: random_expression(mut _source, below),
    }
  } else if which == 25 {
    Iff {
      left: random_expression(mut _source, below),
      right: random_expression(mut _source, below),
    }
  } else if which == 26 {
    Not { value: random_expression(mut _source, below) }
  } else if which == 27 {
    Is {
      subject: random_expression(mut _source, below),
      pattern: random_pattern(mut _source, below),
    }
  } else if which == 28 {
    Scope { body: random_expression(mut _source, below) }
  } else if which == 29 {
    Spawn {
      _supervised: chance(mut _source, 2),
      stack: random_optional(mut _source, below),
      on: random_optional(mut _source, below),
      task: random_expression(mut _source, below),
    }
  } else if which == 30 {
    Await { tasks: random_expression(mut _source, below) }
  } else if which == 31 {
    mut arms: List[SelectArm] = []
    count := pick(mut _source, 3)
    mut index := 0
    while index < count {
      mut arms.push(
        SelectArm {
          operation: random_expression(mut _source, below),
          binding: random_optional_pattern(mut _source, below),
          body: random_expression(mut _source, below),
        },
      )
      index += 1
    }
    Select { arms }
  } else if which == 32 {
    mut arms: List[RaceArm] = []
    count := pick(mut _source, 3)
    mut index := 0
    while index < count {
      mut arms.push(
        RaceArm {
          _supervised: chance(mut _source, 2),
          task: random_expression(mut _source, below),
          binding: random_optional_pattern(mut _source, below),
          body: random_expression(mut _source, below),
        },
      )
      index += 1
    }
    Race { arms }
  } else if which == 33 {
    Arena { body: random_expression(mut _source, below) }
  } else if which == 34 {
    Frozen {
      value: random_expression(mut _source, below),
      binding: random_pattern(mut _source, below),
      body: random_expression(mut _source, below),
    }
  } else if which == 35 {
    kind := pick(mut _source, 3)
    behaviour := if kind == 0 {
      DoesNothing
    } else if kind == 1 {
      Ghost
    } else {
      Generated
    }
    Mock { mocked: random_expression(mut _source, below), behaviour }
  } else if which == 36 {
    Old { value: random_expression(mut _source, below) }
  } else if which == 37 {
    Comptime { value: random_expression(mut _source, below) }
  } else if which == 38 {
    mut fields: List[Field] = []
    count := pick(mut _source, 3)
    mut index := 0
    while index < count {
      mut fields.push(
        Field {
          id: fresh_id(mut _source),
          public: chance(mut _source, 2),
          _type: random_expression(mut _source, below),
          default: random_optional(mut _source, below),
        },
      )
      index += 1
    }
    RecordType { fields, open: chance(mut _source, 2) }
  } else if which == 39 {
    TupleType { elements: random_expressions(mut _source, below, 3) }
  } else if which == 40 {
    Named {
      id: fresh_id(mut _source),
      inner: random_expression(mut _source, below),
    }
  } else if which == 41 {
    SumType { members: random_expressions(mut _source, below, 3) }
  } else if which == 42 {
    FunctionType {
      parameters: random_parameters(mut _source, below, true),
      result: random_expression(mut _source, below),
    }
  } else if which == 43 {
    Refinement {
      base: random_expression(mut _source, below),
      predicate: random_expression(mut _source, below),
    }
  } else if which == 44 {
    TypeApplication {
      generic: random_expression(mut _source, below),
      arguments: random_expressions(mut _source, below, 2),
    }
  } else {
    Hole { choices: random_expressions(mut _source, below, 2) }
  }
}

/// A literal number: small ones of every size, and large ones.
fn random_number(mut _source: Generator, _for_decimal: Bool) -> LiteralNumber {
  which := pick(mut _source, 6)
  if which == 5 {
    mut content: List[Int] = []
    count := 9 + pick(mut _source, 4)
    mut index := 0
    while index < count {
      mut content.push(pick(mut _source, 256))
      index += 1
    }
    mut content.push(1 + pick(mut _source, 255))
    if _for_decimal {
      mut content[0] = content[0] / 2 * 2 + 1
    }
    return Large(content)
  }
  mut value := 0
  if which == 1 {
    value = pick(mut _source, 200)
  } else if which == 2 {
    value = pick(mut _source, 4294967296) * 4294967296
      + pick(mut _source, 4294967296)
  } else if which == 3 {
    value = 18446744073709551615 - pick(mut _source, 3)
  } else if which == 4 {
    value = 1 + pick(mut _source, 1000000)
  }
  if _for_decimal && value % 10 == 0 {
    value += 1
  }
  Small(value)
}

/// A short text, with other alphabets too.
fn random_text(mut _source: Generator) -> String {
  which := pick(mut _source, 8)
  if which == 0 {
    ""
  } else if which == 1 {
    "héllo wörld"
  } else if which == 2 {
    "日本語 🙂"
  } else if which == 3 {
    "line\none"
  } else {
    f"text {pick(mut _source, 12)}"
  }
}

/// A node index.
fn random_index(mut _source: Generator) -> NodeIndex {
  pick(mut _source, 300)
}

/// A key: of the sample module when it has ids and one time in two, else of
/// another module.
fn random_key(mut _source: Generator) -> Key {
  if len(_source.ids) > 0 && chance(mut _source, 2) {
    bound := len(_source.ids)
    place := pick(mut _source, bound)
    if place < len(_source.ids)
      && _source.ids[place] > 0
      && _source.ids[place] < 4294967296 {
      return Key { module: sample_path(), id: _source.ids[place] }
    }
  }
  Key {
    module: other_path(pick(mut _source, 4)),
    id: 1 + pick(mut _source, 40),
  }
}

/// True once in `one_in` times.
fn chance(mut _source: Generator, _one_in: Int where it >= 1) -> Bool {
  pick(mut _source, _one_in) == 0
}

/// The path the sample modules are at.
pub fn sample_path() -> ModulePath {
  ModulePath { package: "sample", path: ["shapes", "area"] }
}

/// The path of another module, one of four.
fn other_path(_which: Int) -> ModulePath {
  if _which == 0 {
    ModulePath { package: "core", path: [] }
  } else if _which == 1 {
    ModulePath { package: "core", path: ["ops"] }
  } else if _which == 2 {
    ModulePath { package: "std", path: ["time"] }
  } else {
    ModulePath { package: "sample", path: ["shapes"] }
  }
}

/// Up to two parameters; with `named`, each has an id.
fn random_parameters(
  mut _source: Generator,
  _depth: Int,
  _named: Bool,
) -> List[Parameter] {
  mut parameters: List[Parameter] = []
  count := pick(mut _source, 3)
  mut index := 0
  while index < count {
    mut id: Option[Id] = None
    if _named {
      id = fresh_id(mut _source)
    }
    which := pick(mut _source, 4)
    mode := if which == 0 {
      Plain
    } else if which == 1 {
      Mutable
    } else if which == 2 {
      Capability
    } else {
      AtComptime
    }
    mut parameters.push(
      Parameter {
        id,
        _type: random_expression(mut _source, _depth),
        mode,
        default: random_optional(mut _source, _depth),
      },
    )
    index += 1
  }
  parameters
}

/// An expression that may be absent.
fn random_optional(mut _source: Generator, _depth: Int) -> Option[Expression] {
  if chance(mut _source, 2) {
    random_expression(mut _source, _depth)
  } else {
    None
  }
}

/// Up to `most` expressions.
fn random_expressions(
  mut _source: Generator,
  _depth: Int,
  _most: Int where it >= 0,
) -> List[Expression] {
  mut expressions: List[Expression] = []
  count := pick(mut _source, _most + 1)
  mut index := 0
  while index < count {
    mut expressions.push(random_expression(mut _source, _depth))
    index += 1
  }
  expressions
}

/// A statement of any form.
fn random_statement(mut _source: Generator, _depth: Int) -> Statement {
  which := pick(mut _source, 15)
  if which == 0 {
    Bind {
      pattern: random_pattern(mut _source, _depth),
      value: random_expression(mut _source, _depth),
    }
  } else if which == 1 {
    Assign {
      place: random_expression(mut _source, _depth),
      value: random_expression(mut _source, _depth),
    }
  } else if which == 2 {
    While {
      condition: random_expression(mut _source, _depth),
      invariants: random_expressions(mut _source, _depth, 2),
      _decreases: random_expressions(mut _source, _depth, 2),
      body: random_expression(mut _source, _depth),
    }
  } else if which == 3 {
    For {
      pattern: random_pattern(mut _source, _depth),
      iterable: random_expression(mut _source, _depth),
      invariants: random_expressions(mut _source, _depth, 2),
      _decreases: random_expressions(mut _source, _depth, 2),
      unrolled: chance(mut _source, 2),
      body: random_expression(mut _source, _depth),
    }
  } else if which == 4 {
    Assert {
      condition: random_expression(mut _source, _depth),
      proof: random_optional(mut _source, _depth),
    }
  } else if which == 5 {
    Debug { value: random_expression(mut _source, _depth) }
  } else if which == 6 {
    Evaluate { value: random_expression(mut _source, _depth) }
  } else if which == 7 {
    Simplify {
      laws: random_expressions(mut _source, _depth, 2),
      _once: chance(mut _source, 2),
    }
  } else if which == 8 {
    Fact { _law: random_expression(mut _source, _depth) }
  } else if which == 9 {
    mut functions: List[Key] = []
    count := pick(mut _source, 3)
    mut index := 0
    while index < count {
      mut functions.push(random_key(mut _source))
      index += 1
    }
    Unfold { functions }
  } else if which == 10 {
    Witness { value: random_expression(mut _source, _depth) }
  } else if which == 11 {
    Assume { condition: Some(random_expression(mut _source, _depth)) }
  } else if which == 12 {
    Lemma {
      condition: random_expression(mut _source, _depth),
      proof: random_expression(mut _source, _depth),
    }
  } else if which == 13 {
    first := random_expression(mut _source, _depth)
    mut steps: List[CalcStep] = []
    count := pick(mut _source, 4)
    mut index := 0
    while index < count {
      mut steps.push(
        CalcStep {
          relation: random_key(mut _source),
          value: random_expression(mut _source, _depth),
          proof: random_optional(mut _source, _depth),
        },
      )
      index += 1
    }
    Calc { first, steps }
  } else {
    kind := pick(mut _source, 5)
    procedure := if kind == 0 {
      Arithmetic
    } else if kind == 1 {
      Nonlinear
    } else if kind == 2 {
      Bits
    } else if kind == 3 {
      Compute
    } else {
      Auto
    }
    Decide { procedure }
  }
}

/// A pattern of any form.
fn random_pattern(mut _source: Generator, _depth: Int) -> Pattern {
  below := _depth - 1
  which := if _depth <= 0 {
    pick(mut _source, 2)
  } else {
    pick(mut _source, 9)
  }
  form := if which == 0 {
    Wildcard
  } else if which == 1 {
    Binding { mutable: chance(mut _source, 2) }
  } else if which == 2 {
    LiteralPattern { value: random_expression(mut _source, below) }
  } else if which == 3 {
    NamedPattern {
      named: random_key(mut _source),
      inner: random_pattern(mut _source, below),
    }
  } else if which == 4 {
    mut fields: List[FieldPattern] = []
    count := pick(mut _source, 3)
    mut index := 0
    while index < count {
      mut fields.push(
        FieldPattern {
          field: random_key(mut _source),
          pattern: random_pattern(mut _source, below),
        },
      )
      index += 1
    }
    RecordPattern { fields, rest: chance(mut _source, 2) }
  } else if which == 5 {
    ListPattern {
      elements: random_patterns(mut _source, below),
      rest: random_optional_pattern(mut _source, below),
    }
  } else if which == 6 {
    TuplePattern { elements: random_patterns(mut _source, below) }
  } else if which == 7 {
    TypeTest {
      tested: random_expression(mut _source, below),
      binding: random_optional_pattern(mut _source, below),
    }
  } else {
    Alternatives { patterns: random_patterns(mut _source, below) }
  }
  Pattern { _type: random_type(mut _source, _depth), form }
}

/// Up to three patterns.
fn random_patterns(mut _source: Generator, _depth: Int) -> List[Pattern] {
  mut patterns: List[Pattern] = []
  count := pick(mut _source, 4)
  mut index := 0
  while index < count {
    mut patterns.push(random_pattern(mut _source, _depth))
    index += 1
  }
  patterns
}

/// A pattern that may be absent.
fn random_optional_pattern(
  mut _source: Generator,
  _depth: Int,
) -> Option[Pattern] {
  if chance(mut _source, 2) {
    random_pattern(mut _source, _depth)
  } else {
    None
  }
}

/// A type for an expression or a pattern: none, `Type`, a plain type, a
/// type built of any forms, or one that refers to a node of the definition.
fn random_type(mut _source: Generator, _depth: Int) -> Option[Expression] {
  which := pick(mut _source, 12)
  if which == 0 {
    None
  } else if which < 5 {
    type_of_types()
  } else if which < 9 {
    plain_type(pick(mut _source, 4))
  } else if which < 11 && _depth > 0 {
    random_expression(mut _source, 1)
  } else if which == 11 {
    Expression { _type: type_of_types(), form: TypeApplication {
      generic: plain_type(5),
      arguments: [Expression {
        _type: plain_type(0),
        form: Local { binder: random_index(mut _source) },
      }],
    } }
  } else {
    plain_type(4)
  }
}

/// The expression naming core's `Type`, which has no type.
pub fn type_of_types() -> Expression {
  Expression {
    _type: None,
    form: Global { key: Key { module: other_path(0), id: 1 } },
  }
}

/// A type that names a definition of core.
fn plain_type(_which: Int) -> Expression {
  id := if _which >= 0 && _which < 1000 {
    _which + 2
  } else {
    2
  }
  Expression {
    _type: type_of_types(),
    form: Global { key: Key { module: other_path(0), id } },
  }
}

/// Up to two contracts.
fn random_contracts(mut _source: Generator, _depth: Int) -> List[Contract] {
  mut contracts: List[Contract] = []
  count := pick(mut _source, 3)
  mut index := 0
  while index < count {
    which := pick(mut _source, 3)
    form := if which == 0 {
      Requires { condition: random_expression(mut _source, _depth) }
    } else if which == 1 {
      Ensures { condition: random_expression(mut _source, _depth) }
    } else {
      Decreases {
        measures: random_expressions(mut _source, _depth, 2),
      }
    }
    mut contracts.push(
      Contract { _assumed: chance(mut _source, 2), form },
    )
    index += 1
  }
  contracts
}

/// A law with a new id.
fn random_law(mut _source: Generator, _depth: Int) -> Definition {
  id := fresh_id(mut _source)
  Definition { id, public: chance(mut _source, 2), form: Law {
    type_parameters: random_type_parameters(mut _source, _depth),
    parameters: random_parameters(mut _source, _depth, true),
    _requires: random_optional(mut _source, _depth),
    _holds: random_expression(mut _source, _depth),
    proof: random_optional(mut _source, _depth),
  } }
}

/// Up to two methods.
fn random_methods(
  mut _source: Generator,
  _depth: Int,
  _must_have_body: Bool,
) -> List[Definition] {
  mut methods: List[Definition] = []
  count := pick(mut _source, 3)
  mut index := 0
  while index < count {
    mut methods.push(random_function(mut _source, _depth, _must_have_body))
    index += 1
  }
  methods
}

/// A module of these definitions as a file holds it, at `sample_path`: a
/// name for every id but an impl's, the names of the other modules' keys
/// used, and local names, docs, comments, imports and checks that follow
/// from the generator.
pub fn stored_with(
  mut _source: Generator,
  _definitions: List[Definition],
) -> StoredModule {
  table := id_table(_definitions)
  impls := impl_ids(_definitions)
  mut names: Dict[Id, String] = Dict {}
  for id in table.ids {
    if !impls.contains(id) && id > 0 && id < 4294967296 {
      mut names.insert(id, f"name_{id % 7}")
    }
  }
  mut local_names: Dict[NodeKey, String] = Dict {}
  mut docs: Dict[NodeKey, List[String]] = Dict {}
  mut comments: Dict[NodeKey, List[String]] = Dict {}
  for definition in _definitions {
    count := definition_node_count(definition)
    mut index := pick(mut _source, 4)
    while index > 0 {
      node := pick(mut _source, count)
      if node < 4294967296 {
        mut local_names.insert(
          NodeKey { definition: definition.id, node },
          f"local_{pick(mut _source, 9)}",
        )
      }
      index -= 1
    }
    if chance(mut _source, 2) {
      mut docs.insert(
        NodeKey { definition: definition.id, node: count - 1 },
        [random_text(mut _source), "second line"],
      )
    }
    if chance(mut _source, 3) {
      node := pick(mut _source, count)
      if node < 4294967296 {
        mut comments.insert(
          NodeKey { definition: definition.id, node },
          [random_text(mut _source)],
        )
      }
    }
  }
  mut imports: List[Import] = []
  if chance(mut _source, 2) {
    mut imports.push(WholeModule { module: other_path(2), alias: "t" })
  }
  if chance(mut _source, 2) {
    mut imports.push(
      Names { module: other_path(1), names: [ImportedDefinition {
        key: Key { module: other_path(1), id: 7 },
        alias: None,
      }, ImportedDefinition {
        key: Key { module: other_path(1), id: 3 },
        alias: "plus",
      }, ImportedModule { name: "below", alias: "under" }] },
    )
  }
  if chance(mut _source, 4) {
    mut imports.push(
      WholeModule {
        module: ModulePath { package: "zeta", path: ["a", "b", "c"] },
        alias: None,
      },
    )
  }
  mut checks: List[Check] = []
  for _ in _definitions {
    mut dependencies: List[Key] = []
    mut index := pick(mut _source, 4)
    while index > 0 {
      key := random_key(mut _source)
      if !dependencies.contains(key) {
        mut dependencies.push(key)
      }
      index -= 1
    }
    mut relied: List[Dependency] = []
    for key in sorted_keys(dependencies) {
      mut relied.push(Dependency { key, on_body: pick(mut _source, 3) == 0 })
    }
    mut checks.push(Check { dependencies: relied, stamp: random_hash(mut _source) })
  }
  doc := if chance(mut _source, 2) {
    ["A sample module.", ""]
  } else {
    []
  }
  module := Module {
    doc,
    imports,
    definitions: _definitions,
    names,
    local_names,
    docs,
    comments,
  }
  mut reference_names: List[ReferenceName] = []
  match references(sample_path(), module, checks, table.positions) {
    Ok(used) => {
      for key in used.keys {
        mut reference_names.push(
          ReferenceName { key, name: f"other_{key.id}" },
        )
      }
    },
    Err(_) => (),
  }
  StoredModule {
    path: sample_path(),
    module,
    references: reference_names,
    checks,
  }
}

/// A hash that follows from the generator.
fn random_hash(mut _source: Generator) -> Hash {
  mut hash: List[Byte] = []
  mut index := 0
  while index < 16
    invariant index >= 0 && index <= 16 && len(hash) == index {
    mut hash.push(pick(mut _source, 256) % 256)
    index += 1
  }
  hash
}
