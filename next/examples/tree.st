type Definition =
  | Function {
      type_parameters: List[TypeParameter],
      parameters: List[Parameter],
      result: Expression,
      contracts: List[Clause],
      body: Option[Expression],
    }
  | Extern {
      language: ForeignLanguage,
      _blocking: Bool,
      _pure: Bool,
      parameters: List[Parameter],
      result: Expression,
      contracts: List[Clause],
    }
  | TypeDefinition {
      type_parameters: List[TypeParameter],
      value: Expression,
    }
  | Contract {
      type_parameters: List[TypeParameter],
      supercontracts: List[Expression],
      models: List[ModelDeclaration],
      contracts: List[Clause],
      laws: List[Definition.Law],
      methods: List[Definition.Function],
    }
  | Impl {
      type_parameters: List[TypeParameter],
      _contract: Option[Expression],
      target: Expression,
      models: List[ModelValue],
      laws: List[LawProof],
      derived: Option[Key],
      methods: List[Definition.Function],
    }
  | Test { parameters: List[Parameter], body: Expression }
  // a merge conflict that no smaller node can hold (section 4.9)
  | Conflict { ours: Definition, theirs: Definition }
  | Constant { _type: Expression, value: Expression }
with {
  id: Id,
  public: Bool,
}

type ForeignLanguage = | C | Rust | Python | TypeScript

type ModelDeclaration = { id: Id, _type: Expression }
type ModelValue = { model: Key, value: Expression }

type Expression =
  // literals
  | Integer { value: LiteralNumber }
  | Decimal { digits: LiteralNumber, exponent: s32 }
  | Text { value: String }
  // names
  | Local { binder: NodeIndex }
  | Global { key: Key }
  | SelfType
  // calls
  | Call { target: Target, arguments: List[Argument] }
  | Lambda { parameters: List[Parameter], body: Expression }
  // values made of parts
  | Construct { named: Key, value: Expression }
  | RecordLiteral { base: Option[Expression], fields: List[FieldValue] }
  | Tuple { elements: List[Expression] }
  | ListLiteral { elements: List[Expression] }
  | FieldAccess { record: Expression, field: Key }
  | TupleElement { tuple: Expression, index: u32 }
  // control
  | Block { statements: List[Statement], result: Expression }
  | If { condition: Expression, then: Expression, otherwise: Expression }
  | Match { subject: Expression, name: Option[Pattern], arms: List[Arm] }
  | Return { value: Expression }
  | Break { loops: u32 where it >= 1 }
  | Continue
  // logic that skips its right side
  | And { left: Expression, right: Expression }
  | Or { left: Expression, right: Expression }
  | Implies { left: Expression, right: Expression }
  | Iff { left: Expression, right: Expression }
  | Not { value: Expression }
  | Is { subject: Expression, pattern: Pattern }
  // tasks (section 9)
  | Scope { body: Expression }
  | Spawn { _supervised: Bool, stack: Option[Expression], on: Option[Expression], task: Expression }
  | Await { tasks: Expression }
  | Select { arms: List[SelectArm] }
  | Race { arms: List[RaceArm] }
  // memory (section 10)
  | Arena { body: Expression }
  | Frozen { value: Expression, body: Expression }
  // the value a refinement, an ensures or a where-arm is about
  | It
  // tests
  | Mock { _contract: Expression, behaviour: MockBehaviour }
  // contracts and compile time
  | Old { value: Expression }
  | Comptime { value: Expression }
  // types
  | RecordType { fields: List[Field], open: Bool }
  | TupleType { elements: List[Expression] }
  | Named { id: Id, _type: Expression }
  | Atom { id: Id }
  | SumType { members: List[Expression] }
  | FunctionType { parameters: List[Parameter], result: Expression }
  | Refinement { base: Expression, predicate: Expression }
  | TypeApplication { generic: Expression, arguments: List[Expression] }
  // unfinished code
  | Hole { choices: List[Expression] }
  // a marker, never stored (section 3.7)
  | Inferred
with {
  _type: Option[Expression],
}

type LiteralNumber = | Small(u64) | Large(Bytes)

type Target =
  | Static { definition: Key, written_as: Option[Key] }
  | Bound { type_parameter: NodeIndex, method: Key }
  | Dynamic { method: Key }
  | Value { function: Expression }

type Argument = { parameter: Key, value: Expression }
type FieldValue = { field: Key, value: Expression }
type MockBehaviour = | DoesNothing | Ghost | Generated
type SelectArm = { operation: Expression, binding: Option[Pattern], body: Expression }
type RaceArm = { _supervised: Bool, task: Expression, binding: Option[Pattern], body: Expression }

