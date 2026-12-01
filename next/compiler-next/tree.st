//! The stored tree of SPEC.md section 3: every node and its fields.

/// A module: its definitions, and the tables holding every name, doc and
/// comment.
pub type Module = {
  pub doc: List[String],
  pub imports: List[Import],
  pub definitions: List[Definition],
  pub names: Dict[Id, String],
  pub local_names: Dict[NodeKey, String],
  pub docs: Dict[NodeKey, List[String]],
  pub comments: Dict[NodeKey, List[String]],
}

pub type Import =
  | WholeModule { pub module: ModulePath, pub alias: Option[String] }
  | Names { pub module: ModulePath, pub names: List[ImportedName] }

/// A module's package and its path within it.
pub type ModulePath = { pub package: String, pub path: List[String] }

/// A name an import lists: a definition of the module, or a module below it.
pub type ImportedName =
  | ImportedDefinition { pub key: Key, pub alias: Option[String] }
  | ImportedModule { pub name: String, pub alias: Option[String] }

/// What an id names, in any module.
pub type Key = { pub module: ModulePath, pub id: Id }

/// The id of a definition, field, parameter, member, model or law within its
/// module.
pub type Id = Int where it > 0 && it < 4294967296

/// A definition; `id` and `public` are the fields every form shares.
pub type Definition = { pub id: Id, pub public: Bool, pub form: DefinitionForm }

pub type DefinitionForm =
  | Function {
    pub type_parameters: List[TypeParameter],
    pub parameters: List[Parameter],
    pub result: Expression,
    pub contracts: List[Contract],
    pub body: Option[Expression],
  }
  | Extern {
    pub language: ForeignLanguage,
    pub blocking_: Bool,
    pub pure_: Bool,
    pub parameters: List[Parameter],
    pub result: Expression,
    pub contracts: List[Contract],
  }
  | TypeDefinition {
    pub distinct_: Bool,
    pub type_parameters: List[TypeParameter],
    pub value: Expression,
  }
  | Trait {
    pub type_parameters: List[TypeParameter],
    pub supertraits: List[Expression],
    pub models: List[ModelDeclaration],
    pub contracts: List[Contract],
    pub laws: List[Definition],
    pub methods: List[Definition],
  }
  | Impl {
    pub type_parameters: List[TypeParameter],
    pub trait_: Option[Expression],
    pub target: Expression,
    pub models: List[ModelValue],
    pub laws: List[LawProof],
    pub derived: Option[Key],
    pub methods: List[Definition],
  }
  | Test { pub parameters: List[Parameter], pub body: Expression }
  | Conflict { pub ours: Definition, pub theirs: Definition }
  | Constant { pub type_: Expression, pub value: Expression }
  | Law {
    pub type_parameters: List[TypeParameter],
    pub parameters: List[Parameter],
    pub requires_: Option[Expression],
    pub holds_: Expression,
    pub proof: Option[Expression],
  }

pub type TypeParameter = {
  pub type_: Expression,
  pub bounds: List[Expression],
  pub variance: Variance,
  pub default: Option[Expression],
}

/// An expression with its type; only core's `Type` itself has none.
pub type Expression = {
  pub type_: Option[Expression],
  pub form: ExpressionForm,
}

pub type ExpressionForm =
  | Integer { pub value: LiteralNumber }
  | Decimal { pub digits: LiteralNumber, pub exponent: Int }
  | Text { pub value: String }
  | Local { pub binder: NodeIndex }
  | Global { pub key: Key }
  | SelfType
  | Call { pub target: Target, pub arguments: List[Argument] }
  | Lambda { pub parameters: List[Parameter], pub body: Expression }
  | Construct { pub named: Key, pub value: Expression }
  | RecordLiteral { pub base: Option[Expression], pub fields: List[FieldValue] }
  | Tuple { pub elements: List[Expression] }
  | ListLiteral { pub elements: List[Expression] }
  | FieldAccess { pub record: Expression, pub field: Key }
  | TupleElement { pub tuple: Expression, pub index: Int }
  | Block { pub statements: List[Statement], pub result: Expression }
  | If {
    pub condition: Expression,
    pub then: Expression,
    pub otherwise: Expression,
  }
  | Match {
    pub subject: Expression,
    pub name: Option[Pattern],
    pub arms: List[Arm],
  }
  | Return { pub value: Expression }
  | Break { pub loops: Int }
  | Continue
  | And { pub left: Expression, pub right: Expression }
  | Or { pub left: Expression, pub right: Expression }
  | Implies { pub left: Expression, pub right: Expression }
  | Iff { pub left: Expression, pub right: Expression }
  | Not { pub value: Expression }
  | Is { pub subject: Expression, pub pattern: Pattern }
  | Scope { pub body: Expression }
  | Spawn {
    pub supervised_: Bool,
    pub stack: Option[Expression],
    pub on: Option[Expression],
    pub task: Expression,
  }
  | Await { pub tasks: Expression }
  | Select { pub arms: List[SelectArm] }
  | Race { pub arms: List[RaceArm] }
  | Arena { pub body: Expression }
  | Frozen { pub value: Expression, pub binding: Pattern, pub body: Expression }
  // `move e`: an `Owned` value given away (SPEC.md 10.7, to try)
  | Move { pub value: Expression }
  | It
  // `self` where no parameter declares it: in a trait's own `ensures` and in an impl's ghost value
  | SelfValue
  | Mock { pub mocked: Expression, pub behaviour: MockBehaviour }
  | Old { pub value: Expression }
  | Comptime { pub value: Expression }
  | RecordType { pub fields: List[Field], pub open: Bool }
  | TupleType { pub elements: List[Expression] }
  | Named { pub id: Id, pub inner: Expression }
  | Atom { pub id: Id }
  | SumType { pub members: List[Expression] }
  | FunctionType { pub parameters: List[Parameter], pub result: Expression }
  | Refinement { pub base: Expression, pub predicate: Expression }
  | TypeApplication { pub generic: Expression, pub arguments: List[Expression] }
  | Hole { pub choices: List[Expression] }

/// A natural number: below 2^64 in `Small`, else its bytes, least significant
/// first.
pub type LiteralNumber =
  | Small(Int)
  | Large(List[Int])

/// A node's postorder index within its definition.
pub type NodeIndex = Int where it >= 0 && it < 4294967296

pub type Target =
  | Static { pub definition: Key, pub written_as: Option[Key] }
  | Bound { pub type_parameter: NodeIndex, pub method: Key }
  | Dynamic { pub method: Key }
  | Value { pub function: Expression }

pub type Argument = { pub parameter: Key, pub value: Expression }

pub type Parameter = {
  pub id: Option[Id],
  pub type_: Expression,
  pub mode: ParameterMode,
  pub default: Option[Expression],
}

pub type ParameterMode =
  | Plain
  | Mutable
  | Capability
  | AtComptime

pub type FieldValue = { pub field: Key, pub value: Expression }

pub type Statement =
  | Bind { pub pattern: Pattern, pub value: Expression }
  | Assign { pub place: Expression, pub value: Expression }
  | While {
    pub condition: Expression,
    pub invariants: List[Expression],
    pub decreases_: List[Expression],
    pub body: Expression,
  }
  | For {
    pub pattern: Pattern,
    pub iterable: Expression,
    pub invariants: List[Expression],
    pub decreases_: List[Expression],
    pub unrolled: Bool,
    pub body: Expression,
  }
  | Assert { pub condition: Expression, pub proof: Option[Expression] }
  | Debug { pub value: Expression }
  | Evaluate { pub value: Expression }
  | Simplify { pub laws: List[Expression], pub once_: Bool }
  | Fact { pub law_: Expression }
  | Unfold { pub functions: List[Key] }
  | Witness { pub value: Expression }
  | Assume { pub condition: Option[Expression] }
  | Lemma { pub condition: Expression, pub proof: Expression }
  | Calc { pub first: Expression, pub steps: List[CalcStep] }
  | Decide { pub procedure: Procedure }

pub type Pattern = { pub type_: Option[Expression], pub form: PatternForm }

pub type PatternForm =
  | Wildcard
  | Binding { pub mutable: Bool }
  | LiteralPattern { pub value: Expression }
  | NamedPattern { pub named: Key, pub inner: Pattern }
  | RecordPattern { pub fields: List[FieldPattern], pub rest: Bool }
  | ListPattern { pub elements: List[Pattern], pub rest: Option[Pattern] }
  | TuplePattern { pub elements: List[Pattern] }
  | TypeTest { pub tested: Expression, pub binding: Option[Pattern] }
  | Alternatives { pub patterns: List[Pattern] }

pub type FieldPattern = { pub field: Key, pub pattern: Pattern }

pub type CalcStep = {
  pub relation: Key,
  pub value: Expression,
  pub proof: Option[Expression],
}

pub type Procedure =
  | Arithmetic
  | Nonlinear
  | Bits
  | Compute
  | Auto

pub type Arm = {
  pub pattern: Pattern,
  pub condition: Option[Expression],
  pub body: Expression,
}

pub type SelectArm = {
  pub operation: Expression,
  pub binding: Option[Pattern],
  pub body: Expression,
}

pub type RaceArm = {
  pub supervised_: Bool,
  pub task: Expression,
  pub binding: Option[Pattern],
  pub body: Expression,
}

pub type MockBehaviour =
  | DoesNothing
  | Ghost
  | Generated

pub type Field = {
  pub id: Id,
  pub public: Bool,
  pub type_: Expression,
  pub default: Option[Expression],
}

pub type Variance =
  | Covariant
  | Contravariant
  | Invariant

pub type Contract = { pub assumed_: Bool, pub form: ContractForm }

pub type ContractForm =
  | Requires { pub condition: Expression }
  | Ensures { pub condition: Expression }
  | Decreases { pub measures: List[Expression] }

pub type ForeignLanguage =
  | C
  | Rust
  | Python
  | TypeScript

pub type ModelDeclaration = { pub id: Id, pub type_: Expression }

pub type ModelValue = { pub model: Key, pub value: Expression }

pub type LawProof = { pub law_: Key, pub proof: Option[Expression] }

/// A node of a module: its definition's id and its index.
pub type NodeKey = { pub definition: Id, pub node: NodeIndex }
