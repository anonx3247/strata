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
use bytes.Byte
use nodes.definition_node_count
use file_layout.{
  Hash,
  Check,
  ReferenceName,
  StoredModule,
  id_table,
  impl_ids,
  references,
  sorted_keys,
  Dependency,
}

/// A source of numbers that follow from a seed, and the ids drawn so far.
pub type Generator = { pub state: Int, pub last_id: Int, pub ids: List[Int] }

/// A generator for a seed whose ids come after `last_id`.
pub fn generator_after(seed: Int, last_id: Int where it >= 0) -> Generator {
  Generator { ...generator(seed), last_id }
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
  count := pick(mut source, bound: 6)
  mut index := 0
  while index < count {
    mut definitions.push(
      random_definition(mut source, depth: 2, conflicts: true),
    )
    index += 1
  }
  stored_with(mut source, definitions)
}

/// The next number below `bound`.
pub fn pick(
  mut source: Generator,
  bound: Int where it >= 1,
) -> Int where it >= 0 {
  mut source.state = (source.state * 6364136223846793005 + 1442695040888963407)
    % 18446744073709551616
  source.state / 8589934592 % bound
}

/// A definition of any form, with a new id; a conflict when `conflicts`
/// allows one.
pub fn random_definition(
  mut source: Generator,
  depth: Int,
  conflicts: Bool,
) -> Definition {
  which := pick(
    mut source,
    bound: if conflicts {
      9
    } else {
      8
    },
  )
  if which == 0 {
    return random_function(mut source, depth, must_have_body: true)
  }
  if which == 1 {
    return random_law(mut source, depth)
  }
  id := fresh_id(mut source)
  public := chance(mut source, one_in: 2)
  if which == 2 {
    kind := pick(mut source, bound: 4)
    language := if kind == 0 {
      C
    } else if kind == 1 {
      Rust
    } else if kind == 2 {
      Python
    } else {
      TypeScript
    }
    return Definition {
      id,
      public,
      form: Extern {
        language,
        blocking_: chance(mut source, one_in: 2),
        pure_: chance(mut source, one_in: 2),
        parameters: random_parameters(mut source, depth, named: true),
        result: random_expression(mut source, depth),
        contracts: random_contracts(mut source, depth),
      },
    }
  }
  if which == 3 {
    return Definition {
      id,
      public,
      form: TypeDefinition {
        distinct_: chance(mut source, one_in: 2),
        type_parameters: random_type_parameters(mut source, depth),
        value: random_expression(mut source, depth: depth + 1),
      },
    }
  }
  if which == 4 {
    type_parameters := random_type_parameters(mut source, depth)
    supertraits := random_expressions(mut source, depth, most: 2)
    mut models: List[ModelDeclaration] = []
    if chance(mut source, one_in: 2) {
      mut models.push(
        ModelDeclaration {
          id: fresh_id(mut source),
          type_: random_expression(mut source, depth),
        },
      )
    }
    contracts := random_contracts(mut source, depth)
    mut laws: List[Definition] = []
    if chance(mut source, one_in: 2) {
      mut laws.push(random_law(mut source, depth))
    }
    return Definition {
      id,
      public,
      form: Trait {
        type_parameters,
        supertraits,
        models,
        contracts,
        laws,
        methods: random_methods(mut source, depth, must_have_body: false),
      },
    }
  }
  if which == 5 {
    type_parameters := random_type_parameters(mut source, depth)
    implemented := random_optional(mut source, depth)
    target := random_expression(mut source, depth)
    mut models: List[ModelValue] = []
    if chance(mut source, one_in: 2) {
      mut models.push(
        ModelValue {
          model: random_key(mut source),
          value: random_expression(mut source, depth),
        },
      )
    }
    mut laws: List[LawProof] = []
    count := pick(mut source, bound: 3)
    mut index := 0
    while index < count {
      mut laws.push(
        LawProof {
          law_: random_key(mut source),
          proof: random_optional(mut source, depth),
        },
      )
      index += 1
    }
    mut derived: Option[Key] = None
    if chance(mut source, one_in: 3) {
      derived = Some(random_key(mut source))
    }
    return Definition {
      id,
      public,
      form: Impl {
        type_parameters,
        trait_: implemented,
        target,
        models,
        laws,
        derived,
        methods: random_methods(mut source, depth, must_have_body: true),
      },
    }
  }
  if which == 6 {
    return Definition {
      id,
      public,
      form: Test {
        parameters: random_parameters(mut source, depth, named: true),
        body: random_expression(mut source, depth: depth + 1),
      },
    }
  }
  if which == 7 {
    return Definition {
      id,
      public,
      form: Constant {
        type_: random_expression(mut source, depth),
        value: random_expression(mut source, depth),
      },
    }
  }
  ours := random_definition(mut source, depth, conflicts: false)
  theirs := random_definition(mut source, depth, conflicts: false)
  Definition { id, public, form: Conflict { ours, theirs } }
}

/// A function with a new id; with `must_have_body`, it has a body.
fn random_function(
  mut source: Generator,
  depth: Int,
  must_have_body: Bool,
) -> Definition {
  id := fresh_id(mut source)
  mut body: Option[Expression] = None
  type_parameters := random_type_parameters(mut source, depth)
  parameters := random_parameters(mut source, depth, named: true)
  result := random_expression(mut source, depth)
  contracts := random_contracts(mut source, depth)
  if must_have_body || chance(mut source, one_in: 2) {
    body = Some(random_expression(mut source, depth: depth + 1))
  }
  Definition {
    id,
    public: chance(mut source, one_in: 2),
    form: Function { type_parameters, parameters, result, contracts, body },
  }
}

/// A new id, declared by the node that takes it.
fn fresh_id(mut _source: Generator) -> Id {
  step := 1 + pick(source: mut _source, bound: 5)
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
  mut source: Generator,
  depth: Int,
) -> List[TypeParameter] {
  mut parameters: List[TypeParameter] = []
  count := pick(mut source, bound: 3)
  mut index := 0
  while index < count {
    which := pick(mut source, bound: 3)
    variance := if which == 0 {
      Covariant
    } else if which == 1 {
      Contravariant
    } else {
      Invariant
    }
    mut parameters.push(
      TypeParameter {
        type_: random_expression(mut source, depth),
        bounds: random_expressions(mut source, depth, most: 2),
        variance,
        default: random_optional(mut source, depth),
      },
    )
    index += 1
  }
  parameters
}

/// An expression of any form, at most `depth` levels of expressions deep.
pub fn random_expression(mut source: Generator, depth: Int) -> Expression {
  form := random_form(mut source, depth)
  Expression { type_: random_type(mut source, depth), form }
}

/// An expression's form: one with no child when `depth` is spent.
fn random_form(mut source: Generator, depth: Int) -> ExpressionForm {
  below := depth - 1
  which := if depth <= 0 {
    pick(mut source, bound: 10)
  } else {
    pick(mut source, bound: 46)
  }
  if which == 0 {
    Integer { value: random_number(mut source, for_decimal: false) }
  } else if which == 1 {
    digits := random_number(mut source, for_decimal: true)
    exponent := if digits == Small(0) {
      0
    } else {
      pick(mut source, bound: 4294967296) - 2147483648
    }
    Decimal { digits, exponent }
  } else if which == 2 {
    Text { value: random_text(mut source) }
  } else if which == 3 {
    Local { binder: random_index(mut source) }
  } else if which == 4 {
    Global { key: random_key(mut source) }
  } else if which == 5 {
    SelfType
  } else if which == 6 {
    Break { loops: 1 + pick(mut source, bound: 3) }
  } else if which == 7 {
    Continue
  } else if which == 8 {
    It
  } else if which == 9 {
    Atom { id: fresh_id(mut source) }
  } else if which == 10 {
    kind := pick(mut source, bound: 4)
    mut target: Target = Dynamic { method: random_key(mut source) }
    if kind == 0 {
      definition := random_key(mut source)
      mut written_as: Option[Key] = None
      if chance(mut source, one_in: 2) {
        written_as = Some(random_key(mut source))
      }
      target = Static { definition, written_as }
    } else if kind == 1 {
      target = Bound {
        type_parameter: random_index(mut source),
        method: random_key(mut source),
      }
    } else if kind == 2 {
      target = Value { function: random_expression(mut source, depth: below) }
    }
    mut arguments: List[Argument] = []
    count := pick(mut source, bound: 3)
    mut index := 0
    while index < count {
      mut arguments.push(
        Argument {
          parameter: random_key(mut source),
          value: random_expression(mut source, depth: below),
        },
      )
      index += 1
    }
    Call { target, arguments }
  } else if which == 11 {
    Lambda {
      parameters: random_parameters(mut source, depth: below, named: false),
      body: random_expression(mut source, depth: below),
    }
  } else if which == 12 {
    Construct {
      named: random_key(mut source),
      value: random_expression(mut source, depth: below),
    }
  } else if which == 13 {
    base := random_optional(mut source, depth: below)
    mut fields: List[FieldValue] = []
    count := pick(mut source, bound: 3)
    mut index := 0
    while index < count {
      mut fields.push(
        FieldValue {
          field: random_key(mut source),
          value: random_expression(mut source, depth: below),
        },
      )
      index += 1
    }
    RecordLiteral { base, fields }
  } else if which == 14 {
    Tuple { elements: random_expressions(mut source, depth: below, most: 3) }
  } else if which == 15 {
    ListLiteral {
      elements: random_expressions(mut source, depth: below, most: 3),
    }
  } else if which == 16 {
    FieldAccess {
      record: random_expression(mut source, depth: below),
      field: random_key(mut source),
    }
  } else if which == 17 {
    TupleElement {
      tuple: random_expression(mut source, depth: below),
      index: pick(mut source, bound: 5),
    }
  } else if which == 18 {
    mut statements: List[Statement] = []
    count := pick(mut source, bound: 4)
    mut index := 0
    while index < count {
      mut statements.push(random_statement(mut source, depth: below))
      index += 1
    }
    Block { statements, result: random_expression(mut source, depth: below) }
  } else if which == 19 {
    If {
      condition: random_expression(mut source, depth: below),
      then: random_expression(mut source, depth: below),
      otherwise: random_expression(mut source, depth: below),
    }
  } else if which == 20 {
    subject := random_expression(mut source, depth: below)
    name := random_optional_pattern(mut source, depth: below)
    mut arms: List[Arm] = []
    count := pick(mut source, bound: 3)
    mut index := 0
    while index < count {
      mut arms.push(
        Arm {
          pattern: random_pattern(mut source, depth: below),
          condition: random_optional(mut source, depth: below),
          body: random_expression(mut source, depth: below),
        },
      )
      index += 1
    }
    Match { subject, name, arms }
  } else if which == 21 {
    Return { value: random_expression(mut source, depth: below) }
  } else if which == 22 {
    And {
      left: random_expression(mut source, depth: below),
      right: random_expression(mut source, depth: below),
    }
  } else if which == 23 {
    Or {
      left: random_expression(mut source, depth: below),
      right: random_expression(mut source, depth: below),
    }
  } else if which == 24 {
    Implies {
      left: random_expression(mut source, depth: below),
      right: random_expression(mut source, depth: below),
    }
  } else if which == 25 {
    Iff {
      left: random_expression(mut source, depth: below),
      right: random_expression(mut source, depth: below),
    }
  } else if which == 26 {
    Not { value: random_expression(mut source, depth: below) }
  } else if which == 27 {
    Is {
      subject: random_expression(mut source, depth: below),
      pattern: random_pattern(mut source, depth: below),
    }
  } else if which == 28 {
    Scope { body: random_expression(mut source, depth: below) }
  } else if which == 29 {
    Spawn {
      supervised_: chance(mut source, one_in: 2),
      stack: random_optional(mut source, depth: below),
      on: random_optional(mut source, depth: below),
      task: random_expression(mut source, depth: below),
    }
  } else if which == 30 {
    Await { tasks: random_expression(mut source, depth: below) }
  } else if which == 31 {
    mut arms: List[SelectArm] = []
    count := pick(mut source, bound: 3)
    mut index := 0
    while index < count {
      mut arms.push(
        SelectArm {
          operation: random_expression(mut source, depth: below),
          binding: random_optional_pattern(mut source, depth: below),
          body: random_expression(mut source, depth: below),
        },
      )
      index += 1
    }
    Select { arms }
  } else if which == 32 {
    mut arms: List[RaceArm] = []
    count := pick(mut source, bound: 3)
    mut index := 0
    while index < count {
      mut arms.push(
        RaceArm {
          supervised_: chance(mut source, one_in: 2),
          task: random_expression(mut source, depth: below),
          binding: random_optional_pattern(mut source, depth: below),
          body: random_expression(mut source, depth: below),
        },
      )
      index += 1
    }
    Race { arms }
  } else if which == 33 {
    Arena { body: random_expression(mut source, depth: below) }
  } else if which == 34 {
    Frozen {
      value: random_expression(mut source, depth: below),
      binding: random_pattern(mut source, depth: below),
      body: random_expression(mut source, depth: below),
    }
  } else if which == 35 {
    kind := pick(mut source, bound: 3)
    behaviour := if kind == 0 {
      DoesNothing
    } else if kind == 1 {
      Ghost
    } else {
      Generated
    }
    Mock { mocked: random_expression(mut source, depth: below), behaviour }
  } else if which == 36 {
    Old { value: random_expression(mut source, depth: below) }
  } else if which == 37 {
    Comptime { value: random_expression(mut source, depth: below) }
  } else if which == 38 {
    mut fields: List[Field] = []
    count := pick(mut source, bound: 3)
    mut index := 0
    while index < count {
      mut fields.push(
        Field {
          id: fresh_id(mut source),
          public: chance(mut source, one_in: 2),
          type_: random_expression(mut source, depth: below),
          default: random_optional(mut source, depth: below),
        },
      )
      index += 1
    }
    RecordType { fields, open: chance(mut source, one_in: 2) }
  } else if which == 39 {
    TupleType {
      elements: random_expressions(mut source, depth: below, most: 3),
    }
  } else if which == 40 {
    Named {
      id: fresh_id(mut source),
      inner: random_expression(mut source, depth: below),
    }
  } else if which == 41 {
    SumType { members: random_expressions(mut source, depth: below, most: 3) }
  } else if which == 42 {
    FunctionType {
      parameters: random_parameters(mut source, depth: below, named: true),
      result: random_expression(mut source, depth: below),
    }
  } else if which == 43 {
    Refinement {
      base: random_expression(mut source, depth: below),
      predicate: random_expression(mut source, depth: below),
    }
  } else if which == 44 {
    TypeApplication {
      generic: random_expression(mut source, depth: below),
      arguments: random_expressions(mut source, depth: below, most: 2),
    }
  } else {
    Hole { choices: random_expressions(mut source, depth: below, most: 2) }
  }
}

/// A literal number: small ones of every size, and large ones.
fn random_number(mut source: Generator, for_decimal: Bool) -> LiteralNumber {
  which := pick(mut source, bound: 6)
  if which == 5 {
    mut content: List[Int] = []
    count := 9 + pick(mut source, bound: 4)
    mut index := 0
    while index < count {
      mut content.push(pick(mut source, bound: 256))
      index += 1
    }
    mut content.push(1 + pick(mut source, bound: 255))
    if for_decimal {
      mut content[0] = content[0] / 2 * 2 + 1
      ()
    }
    return Large(content)
  }
  mut value := 0
  if which == 1 {
    value = pick(mut source, bound: 200)
  } else if which == 2 {
    value = pick(mut source, bound: 4294967296) * 4294967296
      + pick(mut source, bound: 4294967296)
  } else if which == 3 {
    value = 18446744073709551615 - pick(mut source, bound: 3)
  } else if which == 4 {
    value = 1 + pick(mut source, bound: 1000000)
  }
  if for_decimal && value % 10 == 0 {
    value += 1
  }
  Small(value)
}

/// A short text, with other alphabets too.
fn random_text(mut _source: Generator) -> String {
  which := pick(source: mut _source, bound: 8)
  if which == 0 {
    ""
  } else if which == 1 {
    "héllo wörld"
  } else if which == 2 {
    "日本語 🙂"
  } else if which == 3 {
    "line\none"
  } else {
    f"text {pick(source: mut _source, bound: 12)}"
  }
}

/// A node index.
fn random_index(mut _source: Generator) -> NodeIndex {
  pick(source: mut _source, bound: 300)
}

/// A key: of the sample module when it has ids and one time in two, else of
/// another module.
fn random_key(mut _source: Generator) -> Key {
  if _source.ids.len() > 0 && chance(source: mut _source, one_in: 2) {
    bound := _source.ids.len()
    place := pick(source: mut _source, bound)
    if place < _source.ids.len()
      && _source.ids[place] > 0
      && _source.ids[place] < 4294967296 {
      return Key { module: sample_path(), id: _source.ids[place] }
    }
  }
  Key {
    module: other_path(pick(source: mut _source, bound: 4)),
    id: 1 + pick(source: mut _source, bound: 40),
  }
}

/// True once in `one_in` times.
fn chance(mut source: Generator, one_in: Int where it >= 1) -> Bool {
  pick(mut source, bound: one_in) == 0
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
  mut source: Generator,
  depth: Int,
  named: Bool,
) -> List[Parameter] {
  mut parameters: List[Parameter] = []
  count := pick(mut source, bound: 3)
  mut index := 0
  while index < count {
    mut id: Option[Id] = None
    if named {
      id = Some(fresh_id(mut source))
    }
    which := pick(mut source, bound: 4)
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
        type_: random_expression(mut source, depth),
        mode,
        default: random_optional(mut source, depth),
      },
    )
    index += 1
  }
  parameters
}

/// An expression that may be absent.
fn random_optional(mut source: Generator, depth: Int) -> Option[Expression] {
  if chance(mut source, one_in: 2) {
    random_expression(mut source, depth)
  } else {
    None
  }
}

/// Up to `most` expressions.
fn random_expressions(
  mut source: Generator,
  depth: Int,
  most: Int where it >= 0,
) -> List[Expression] {
  mut expressions: List[Expression] = []
  count := pick(mut source, bound: most + 1)
  mut index := 0
  while index < count {
    mut expressions.push(random_expression(mut source, depth))
    index += 1
  }
  expressions
}

/// A statement of any form.
fn random_statement(mut source: Generator, depth: Int) -> Statement {
  which := pick(mut source, bound: 15)
  if which == 0 {
    Bind {
      pattern: random_pattern(mut source, depth),
      value: random_expression(mut source, depth),
    }
  } else if which == 1 {
    Assign {
      place: random_expression(mut source, depth),
      value: random_expression(mut source, depth),
    }
  } else if which == 2 {
    While {
      condition: random_expression(mut source, depth),
      invariants: random_expressions(mut source, depth, most: 2),
      decreases_: random_expressions(mut source, depth, most: 2),
      body: random_expression(mut source, depth),
    }
  } else if which == 3 {
    For {
      pattern: random_pattern(mut source, depth),
      iterable: random_expression(mut source, depth),
      invariants: random_expressions(mut source, depth, most: 2),
      decreases_: random_expressions(mut source, depth, most: 2),
      unrolled: chance(mut source, one_in: 2),
      body: random_expression(mut source, depth),
    }
  } else if which == 4 {
    Assert {
      condition: random_expression(mut source, depth),
      proof: random_optional(mut source, depth),
    }
  } else if which == 5 {
    Debug { value: random_expression(mut source, depth) }
  } else if which == 6 {
    Evaluate { value: random_expression(mut source, depth) }
  } else if which == 7 {
    Simplify {
      laws: random_expressions(mut source, depth, most: 2),
      once_: chance(mut source, one_in: 2),
    }
  } else if which == 8 {
    Fact { law_: random_expression(mut source, depth) }
  } else if which == 9 {
    mut functions: List[Key] = []
    count := pick(mut source, bound: 3)
    mut index := 0
    while index < count {
      mut functions.push(random_key(mut source))
      index += 1
    }
    Unfold { functions }
  } else if which == 10 {
    Witness { value: random_expression(mut source, depth) }
  } else if which == 11 {
    Assume { condition: random_expression(mut source, depth) }
  } else if which == 12 {
    Lemma {
      condition: random_expression(mut source, depth),
      proof: random_expression(mut source, depth),
    }
  } else if which == 13 {
    first := random_expression(mut source, depth)
    mut steps: List[CalcStep] = []
    count := pick(mut source, bound: 4)
    mut index := 0
    while index < count {
      mut steps.push(
        CalcStep {
          relation: random_key(mut source),
          value: random_expression(mut source, depth),
          proof: random_optional(mut source, depth),
        },
      )
      index += 1
    }
    Calc { first, steps }
  } else {
    kind := pick(mut source, bound: 5)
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
fn random_pattern(mut source: Generator, depth: Int) -> Pattern {
  below := depth - 1
  which := if depth <= 0 {
    pick(mut source, bound: 2)
  } else {
    pick(mut source, bound: 9)
  }
  form := if which == 0 {
    Wildcard
  } else if which == 1 {
    Binding { mutable: chance(mut source, one_in: 2) }
  } else if which == 2 {
    LiteralPattern { value: random_expression(mut source, depth: below) }
  } else if which == 3 {
    NamedPattern {
      named: random_key(mut source),
      inner: random_pattern(mut source, depth: below),
    }
  } else if which == 4 {
    mut fields: List[FieldPattern] = []
    count := pick(mut source, bound: 3)
    mut index := 0
    while index < count {
      mut fields.push(
        FieldPattern {
          field: random_key(mut source),
          pattern: random_pattern(mut source, depth: below),
        },
      )
      index += 1
    }
    RecordPattern { fields, rest: chance(mut source, one_in: 2) }
  } else if which == 5 {
    ListPattern {
      elements: random_patterns(mut source, depth: below),
      rest: random_optional_pattern(mut source, depth: below),
    }
  } else if which == 6 {
    TuplePattern { elements: random_patterns(mut source, depth: below) }
  } else if which == 7 {
    TypeTest {
      tested: random_expression(mut source, depth: below),
      binding: random_optional_pattern(mut source, depth: below),
    }
  } else {
    Alternatives { patterns: random_patterns(mut source, depth: below) }
  }
  Pattern { type_: random_type(mut source, depth), form }
}

/// Up to three patterns.
fn random_patterns(mut source: Generator, depth: Int) -> List[Pattern] {
  mut patterns: List[Pattern] = []
  count := pick(mut source, bound: 4)
  mut index := 0
  while index < count {
    mut patterns.push(random_pattern(mut source, depth))
    index += 1
  }
  patterns
}

/// A pattern that may be absent.
fn random_optional_pattern(
  mut source: Generator,
  depth: Int,
) -> Option[Pattern] {
  if chance(mut source, one_in: 2) {
    random_pattern(mut source, depth)
  } else {
    None
  }
}

/// A type for an expression or a pattern: none, `Type`, a plain type, a
/// type built of any forms, or one that refers to a node of the definition.
fn random_type(mut source: Generator, depth: Int) -> Option[Expression] {
  which := pick(mut source, bound: 12)
  if which == 0 {
    None
  } else if which < 5 {
    type_of_types()
  } else if which < 9 {
    plain_type(pick(mut source, bound: 4))
  } else if which < 11 && depth > 0 {
    random_expression(mut source, depth: 1)
  } else if which == 11 {
    Expression {
      type_: type_of_types(),
      form: TypeApplication {
        generic: plain_type(5),
        arguments: [
          Expression {
            type_: plain_type(0),
            form: Local { binder: random_index(mut source) },
          },
        ],
      },
    }
  } else {
    plain_type(4)
  }
}

/// The expression naming core's `Type`, which has no type.
pub fn type_of_types() -> Expression {
  Expression {
    type_: None,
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
    type_: type_of_types(),
    form: Global { key: Key { module: other_path(0), id } },
  }
}

/// Up to two contracts.
fn random_contracts(mut source: Generator, depth: Int) -> List[Contract] {
  mut contracts: List[Contract] = []
  count := pick(mut source, bound: 3)
  mut index := 0
  while index < count {
    which := pick(mut source, bound: 3)
    form := if which == 0 {
      Requires { condition: random_expression(mut source, depth) }
    } else if which == 1 {
      Ensures { condition: random_expression(mut source, depth) }
    } else {
      Decreases { measures: random_expressions(mut source, depth, most: 2) }
    }
    mut contracts.push(
      Contract { assumed_: chance(mut source, one_in: 2), form },
    )
    index += 1
  }
  contracts
}

/// A law with a new id.
fn random_law(mut source: Generator, depth: Int) -> Definition {
  id := fresh_id(mut source)
  Definition {
    id,
    public: chance(mut source, one_in: 2),
    form: Law {
      type_parameters: random_type_parameters(mut source, depth),
      parameters: random_parameters(mut source, depth, named: true),
      requires_: random_optional(mut source, depth),
      holds_: random_expression(mut source, depth),
      proof: random_optional(mut source, depth),
    },
  }
}

/// Up to two methods.
fn random_methods(
  mut source: Generator,
  depth: Int,
  must_have_body: Bool,
) -> List[Definition] {
  mut methods: List[Definition] = []
  count := pick(mut source, bound: 3)
  mut index := 0
  while index < count {
    mut methods.push(random_function(mut source, depth, must_have_body))
    index += 1
  }
  methods
}

/// A module of these definitions as a file holds it, at `sample_path`: a
/// name for every id but an impl's, the names of the other modules' keys
/// used, and local names, docs, comments, imports and checks that follow
/// from the generator.
pub fn stored_with(
  mut source: Generator,
  definitions: List[Definition],
) -> StoredModule {
  table := id_table(definitions)
  impls := impl_ids(definitions)
  mut names: Dict[Id, String] = Dict {}
  for id in table.ids {
    if !impls.contains(id) && id > 0 && id < 4294967296 {
      mut names.insert(key: id, value: f"name_{id % 7}")
    }
  }
  mut local_names: Dict[NodeKey, String] = Dict {}
  mut docs: Dict[NodeKey, List[String]] = Dict {}
  mut comments: Dict[NodeKey, List[String]] = Dict {}
  for definition in definitions {
    count := definition_node_count(definition)
    mut index := pick(mut source, bound: 4)
    while index > 0 {
      node := pick(mut source, bound: count)
      if node < 4294967296 {
        mut local_names.insert(
          key: NodeKey { definition: definition.id, node },
          value: f"local_{pick(mut source, bound: 9)}",
        )
      }
      index -= 1
    }
    if chance(mut source, one_in: 2) {
      mut docs.insert(
        key: NodeKey { definition: definition.id, node: count - 1 },
        value: [random_text(mut source), "second line"],
      )
    }
    if chance(mut source, one_in: 3) {
      node := pick(mut source, bound: count)
      if node < 4294967296 {
        mut comments.insert(
          key: NodeKey { definition: definition.id, node },
          value: [random_text(mut source)],
        )
      }
    }
  }
  mut imports: List[Import] = []
  if chance(mut source, one_in: 2) {
    mut imports.push(WholeModule { module: other_path(2), alias: "t" })
  }
  if chance(mut source, one_in: 2) {
    mut imports.push(
      Names {
        module: other_path(1),
        names: [
          ImportedDefinition {
            key: Key { module: other_path(1), id: 7 },
            alias: None,
          },
          ImportedDefinition {
            key: Key { module: other_path(1), id: 3 },
            alias: "plus",
          },
          ImportedModule { name: "below", alias: "under" },
        ],
      },
    )
  }
  if chance(mut source, one_in: 4) {
    mut imports.push(
      WholeModule {
        module: ModulePath { package: "zeta", path: ["a", "b", "c"] },
        alias: None,
      },
    )
  }
  mut checks: List[Check] = []
  for _ in definitions {
    mut dependencies: List[Key] = []
    mut index := pick(mut source, bound: 4)
    while index > 0 {
      key := random_key(mut source)
      if !dependencies.contains(key) {
        mut dependencies.push(key)
      }
      index -= 1
    }
    mut relied: List[Dependency] = []
    for key in sorted_keys(dependencies) {
      mut relied.push(
        Dependency { key, on_body: pick(mut source, bound: 3) == 0 },
      )
    }
    mut checks.push(
      Check { dependencies: relied, stamp: random_hash(mut source) },
    )
  }
  doc := if chance(mut source, one_in: 2) {
    ["A sample module.", ""]
  } else {
    []
  }
  module := Module {
    doc,
    imports,
    definitions,
    names,
    local_names,
    docs,
    comments,
  }
  mut reference_names: List[ReferenceName] = []
  match references(
    own: sample_path(),
    module,
    checks,
    declared: table.positions,
  ) {
    Ok(used) => {
      for key in used.keys {
        mut reference_names.push(ReferenceName { key, name: f"other_{key.id}" })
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
    invariant index >= 0 && index <= 16 && hash.len() == index {
    mut hash.push(pick(source: mut _source, bound: 256) % 256)
    index += 1
  }
  hash
}
