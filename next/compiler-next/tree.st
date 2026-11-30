//! The stored tree of SPEC.md section 3: every node and its fields.

/// A module: its definitions, and the tables holding every name, doc and
/// comment.
pub type Module = {
  doc: List[String],
  imports: List[Import],
  definitions: List[Definition],
  names: Dict[Id, String],
  local_names: Dict[NodeKey, String],
  docs: Dict[NodeKey, List[String]],
  comments: Dict[NodeKey, List[String]],
}

pub type Import =
  | WholeModule { module: ModulePath, alias: Option[String] }
  | Names { module: ModulePath, names: List[ImportedName] }

/// A module's package and its path within it.
pub type ModulePath = { package: String, path: List[String] }

pub type ImportedName = { key: Key, alias: Option[String] }

/// What an id names, in any module.
pub type Key = { module: ModulePath, id: Id }

/// The id of a definition, field, parameter, member, model or law within its
/// module.
pub type Id = Int
  where it > 0 && it < 4294967296

/// A definition; `id` and `public` are the fields every form shares.
pub type Definition = { id: Id, public: Bool, form: DefinitionForm }

pub type DefinitionForm =
  | Function { type_parameters: List[TypeParameter], parameters: List[Parameter], result: Expression, contracts: List[Contract], body: Option[Expression] }
  | Extern { language: ForeignLanguage, _blocking: Bool, _pure: Bool, parameters: List[Parameter], result: Expression, contracts: List[Contract] }
  | TypeDefinition { is_distinct: Bool, type_parameters: List[TypeParameter], value: Expression }
  | Trait { type_parameters: List[TypeParameter], supertraits: List[Expression], models: List[ModelDeclaration], contracts: List[Contract], laws: List[Definition], methods: List[Definition] }
  | Impl { type_parameters: List[TypeParameter], _trait: Option[Expression], target: Expression, models: List[ModelValue], laws: List[LawProof], derived: Option[Key], methods: List[Definition] }
  | Test { parameters: List[Parameter], body: Expression }
  | Conflict { ours: Definition, theirs: Definition }
  | Constant { _type: Expression, value: Expression }
  | Law { type_parameters: List[TypeParameter], parameters: List[Parameter], _requires: Option[Expression], _holds: Expression, proof: Option[Expression] }

pub type TypeParameter = {
  _type: Expression,
  bounds: List[Expression],
  variance: Variance,
  default: Option[Expression],
}

/// An expression with its type; only core's `Type` itself has none.
pub type Expression = { _type: Option[Expression], form: ExpressionForm }

pub type ExpressionForm =
  | Integer { value: LiteralNumber }
  | Decimal { digits: LiteralNumber, exponent: Int }
  | Text { value: String }
  | Local { binder: NodeIndex }
  | Global { key: Key }
  | SelfType
  | Call { target: Target, arguments: List[Argument] }
  | Lambda { parameters: List[Parameter], body: Expression }
  | Construct { named: Key, value: Expression }
  | RecordLiteral { base: Option[Expression], fields: List[FieldValue] }
  | Tuple { elements: List[Expression] }
  | ListLiteral { elements: List[Expression] }
  | FieldAccess { record: Expression, field: Key }
  | TupleElement { tuple: Expression, index: Int }
  | Block { statements: List[Statement], result: Expression }
  | If { condition: Expression, then: Expression, otherwise: Expression }
  | Match { subject: Expression, name: Option[Pattern], arms: List[Arm] }
  | Return { value: Expression }
  | Break { loops: Int }
  | Continue
  | And { left: Expression, right: Expression }
  | Or { left: Expression, right: Expression }
  | Implies { left: Expression, right: Expression }
  | Iff { left: Expression, right: Expression }
  | Not { value: Expression }
  | Is { subject: Expression, pattern: Pattern }
  | Scope { body: Expression }
  | Spawn { _supervised: Bool, stack: Option[Expression], on: Option[Expression], task: Expression }
  | Await { tasks: Expression }
  | Select { arms: List[SelectArm] }
  | Race { arms: List[RaceArm] }
  | Arena { body: Expression }
  | Frozen { value: Expression, body: Expression }
  | It
  | Mock { mocked: Expression, behaviour: MockBehaviour }
  | Old { value: Expression }
  | Comptime { value: Expression }
  | RecordType { fields: List[Field], open: Bool }
  | TupleType { elements: List[Expression] }
  | Named { id: Id, inner: Expression }
  | Atom { id: Id }
  | SumType { members: List[Expression] }
  | FunctionType { parameters: List[Parameter], result: Expression }
  | Refinement { base: Expression, predicate: Expression }
  | TypeApplication { generic: Expression, arguments: List[Expression] }
  | Hole { choices: List[Expression] }

/// A natural number: below 2^64 in `Small`, else its bytes, least significant
/// first.
pub type LiteralNumber =
  | Small(Int)
  | Large(List[Int])

/// A node's postorder index within its definition.
pub type NodeIndex = Int
  where it >= 0 && it < 4294967296

pub type Target =
  | Static { definition: Key, written_as: Option[Key] }
  | Bound { type_parameter: NodeIndex, method: Key }
  | Dynamic { method: Key }
  | Value { function: Expression }

pub type Argument = { parameter: Key, value: Expression }

pub type Parameter = {
  id: Option[Id],
  _type: Expression,
  mode: ParameterMode,
  default: Option[Expression],
}

pub type ParameterMode =
  | Plain
  | Mutable
  | Capability
  | Comptime

pub type FieldValue = { field: Key, value: Expression }

pub type Statement =
  | Bind { pattern: Pattern, value: Expression }
  | Assign { place: Expression, value: Expression }
  | While { condition: Expression, invariants: List[Expression], _decreases: List[Expression], body: Expression }
  | For { pattern: Pattern, iterable: Expression, invariants: List[Expression], _decreases: List[Expression], unrolled: Bool, body: Expression }
  | Assert { condition: Expression, proof: Option[Expression] }
  | Debug { value: Expression }
  | Evaluate { value: Expression }
  | Simplify { laws: List[Expression], _once: Bool }
  | Fact { _law: Expression }
  | Unfold { functions: List[Key] }
  | Witness { value: Expression }
  | Assume { condition: Expression }
  | Lemma { condition: Expression, proof: Expression }
  | Calc { first: Expression, steps: List[CalcStep] }
  | Decide { procedure: Procedure }

pub type Pattern = { _type: Option[Expression], form: PatternForm }

pub type PatternForm =
  | Wildcard
  | Binding { mutable: Bool }
  | LiteralPattern { value: Expression }
  | NamedPattern { named: Key, inner: Pattern }
  | RecordPattern { fields: List[FieldPattern], rest: Bool }
  | ListPattern { elements: List[Pattern], rest: Option[Pattern] }
  | TuplePattern { elements: List[Pattern] }
  | TypeTest { tested: Expression, binding: Option[Pattern] }
  | Alternatives { patterns: List[Pattern] }

pub type FieldPattern = { field: Key, pattern: Pattern }

pub type CalcStep = { relation: Key, value: Expression, proof: Option[Expression] }

pub type Procedure =
  | Arithmetic
  | Nonlinear
  | Bits
  | Compute
  | Auto

pub type Arm = { pattern: Pattern, condition: Option[Expression], body: Expression }

pub type SelectArm = {
  operation: Expression,
  binding: Option[Pattern],
  body: Expression,
}

pub type RaceArm = {
  _supervised: Bool,
  task: Expression,
  binding: Option[Pattern],
  body: Expression,
}

pub type MockBehaviour =
  | DoesNothing
  | Ghost
  | Generated

pub type Field = {
  id: Id,
  public: Bool,
  _type: Expression,
  default: Option[Expression],
}

pub type Variance =
  | Covariant
  | Contravariant
  | Invariant

pub type Contract = { _assumed: Bool, form: ContractForm }

pub type ContractForm =
  | Requires { condition: Expression }
  | Ensures { condition: Expression }
  | Decreases { measures: List[Expression] }

pub type ForeignLanguage =
  | C
  | Rust
  | Python
  | TypeScript

pub type ModelDeclaration = { id: Id, _type: Expression }

pub type ModelValue = { model: Key, value: Expression }

pub type LawProof = { _law: Key, proof: Option[Expression] }

/// A node of a module: its definition's id and its index.
pub type NodeKey = { definition: Id, node: NodeIndex }
