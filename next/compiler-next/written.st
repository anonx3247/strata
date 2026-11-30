//! The tree as written: what `parse` gives before names and types are settled. Every sugar is already its core form; what stays by name here is resolved by `elaborate`, which gives the stored tree of `tree`.

use tree.{
  LiteralNumber,
  ForeignLanguage,
  ParameterMode,
  MockBehaviour,
  Procedure,
}

pub type WrittenModule = {
  doc: List[String],
  imports: List[WrittenImport],
  definitions: List[WrittenDefinition],
}

/// `use a.b` (names: None; the last part may be a module or a name of `a`),
/// `use a.b as c`, or `use a.b.{x, y as z}`.
pub type WrittenImport = {
  position: Int,
  path: List[String],
  alias: Option[String],
  names: Option[List[WrittenImportedName]],
}

pub type WrittenImportedName = {
  position: Int,
  name: String,
  alias: Option[String],
}

/// A definition as written. An impl's `name` is empty.
pub type WrittenDefinition = {
  position: Int,
  name: String,
  public: Bool,
  doc: List[String],
  comments: List[String],
  derives: List[WrittenExpression],
  form: WrittenDefinitionForm,
}

/// An expression as written, at its byte offset. `annotation` is the type
/// written for it, `(e: T)`.
pub type WrittenExpression = {
  position: Int,
  annotation: Option[WrittenExpression],
  form: WrittenExpressionForm,
}

pub type WrittenExpressionForm =
  | WrittenInteger { value: LiteralNumber }
  | WrittenDecimal { digits: LiteralNumber, exponent: Int }
  | WrittenText { value: String }
  // an identifier, `self` included: a local, a definition, a module, a type
  | WrittenName { name: String }
  | WrittenSelfType
  | WrittenIt
  // `base.name`: a field, a method, a module's name
  | WrittenMember { base: WrittenExpression, name: String }
  // `function(arguments)`: a call, a method call, a constructor, a conversion
  | WrittenApply { function: WrittenExpression, arguments: List[WrittenArgument] }
  // `base[items]`: an index or a type application
  | WrittenBracket { base: WrittenExpression, items: List[WrittenExpression] }
  // an operator that is a call of one of core's traits or range functions
  | WrittenOperator { operator: Operator, operands: List[WrittenExpression] }
  // a definition of core that a sugar's core form names
  | WrittenCore { item: CoreItem }
  // prefix `mut e` or `move e`
  | WrittenMarked { mark: ArgumentMark, value: WrittenExpression }
  | WrittenLambda { parameters: List[WrittenParameter], body: WrittenExpression }
  | WrittenRecord { named: Option[WrittenExpression], fields: List[WrittenFieldValue] }
  | WrittenTuple { elements: List[WrittenExpression] }
  | WrittenList { elements: List[WrittenExpression] }
  | WrittenTupleElement { tuple: WrittenExpression, index: Int }
  | WrittenBlock { statements: List[WrittenStatement], result: Option[WrittenExpression] }
  | WrittenIf { condition: WrittenExpression, then: WrittenExpression, otherwise: Option[WrittenExpression] }
  | WrittenMatch { subject: WrittenExpression, name: Option[String], arms: List[WrittenArm] }
  | WrittenReturn { value: Option[WrittenExpression] }
  | WrittenBreak { loops: Int }
  | WrittenContinue
  | WrittenAnd { left: WrittenExpression, right: WrittenExpression }
  | WrittenOr { left: WrittenExpression, right: WrittenExpression }
  | WrittenImplies { left: WrittenExpression, right: WrittenExpression }
  | WrittenIff { left: WrittenExpression, right: WrittenExpression }
  | WrittenNot { value: WrittenExpression }
  | WrittenIs { subject: WrittenExpression, pattern: WrittenPattern }
  | WrittenScope { body: WrittenExpression }
  | WrittenSpawn { _supervised: Bool, stack: Option[WrittenExpression], on: Option[WrittenExpression], task: WrittenExpression }
  | WrittenAwait { tasks: WrittenExpression }
  | WrittenSelect { arms: List[WrittenSelectArm] }
  | WrittenRace { arms: List[WrittenRaceArm] }
  | WrittenArena { body: WrittenExpression }
  | WrittenFrozen { value: WrittenExpression, name: String, body: WrittenExpression }
  | WrittenMock { mocked: WrittenExpression, behaviour: MockBehaviour }
  | WrittenOld { value: WrittenExpression }
  | WrittenComptime { value: WrittenExpression }
  | WrittenRecordType { fields: List[WrittenField], open: Bool }
  | WrittenTupleType { elements: List[WrittenExpression] }
  // `| A { … } | B(T) | C with { … }`, or `A | B`: each member a type, or a `WrittenDeclared`
  | WrittenSumType { members: List[WrittenExpression], shared: List[WrittenField] }
  // a member a sum declares: a record, a tuple or one type under a name, or with no payload an atom (or a type in scope: `elaborate` decides)
  | WrittenDeclared { name: String, doc: List[String], comments: List[String], payload: Option[WrittenExpression] }
  | WrittenFunctionType { parameters: List[WrittenParameter], result: WrittenExpression }
  | WrittenRefinement { base: WrittenExpression, predicate: WrittenExpression }
  | WrittenHole { name: String }

/// One argument: `value`, `name: value`, with a mark (`mut`, `cap`, `move`),
/// or `...value`.
pub type WrittenArgument = {
  position: Int,
  name: Option[String],
  mark: ArgumentMark,
  spread: Bool,
  value: WrittenExpression,
}

pub type ArgumentMark =
  | Unmarked
  | MarkedMutable
  | MarkedCapability
  | MarkedMove

pub type Operator =
  | OperatorAdd
  | OperatorSubtract
  | OperatorMultiply
  | OperatorDivide
  | OperatorRemainder
  | OperatorPower
  | OperatorNegate
  | OperatorEqual
  | OperatorLess
  | OperatorLessOrEqual
  | OperatorGreater
  | OperatorGreaterOrEqual
  | OperatorBitAnd
  | OperatorBitOr
  | OperatorBitXor
  | OperatorShiftLeft
  | OperatorShiftRight
  | OperatorRange
  | OperatorRangeInclusive
  | OperatorRangeTo
  | OperatorRangeFrom

/// The definitions of core that sugar is stored as.
pub type CoreItem =
  | CoreOk
  | CoreErr
  | CoreSome
  | CoreNone
  | CoreTrue
  | CoreFalse
  | CoreConcat
  | CoreDisplayText
  | CoreDict
  | CoreSet
  | CoreOption
  | CoreList
  | CoreResult

/// A parameter; `declared` is None for `self` and for a lambda's parameter
/// with no type.
pub type WrittenParameter = {
  position: Int,
  name: String,
  doc: List[String],
  comments: List[String],
  _type: Option[WrittenExpression],
  mode: ParameterMode,
  default: Option[WrittenExpression],
}

pub type WrittenFieldValue =
  // `name: value`, or the pun `name`
  | WrittenFieldGiven { position: Int, name: String, value: Option[WrittenExpression] }
  // `...value`
  | WrittenFieldSpread { position: Int, value: WrittenExpression }

pub type WrittenStatement = {
  position: Int,
  comments: List[String],
  form: WrittenStatementForm,
}

pub type WrittenStatementForm =
  | WrittenBind { pattern: WrittenPattern, value: WrittenExpression }
  // `place = value`; `marked` when written with `mut` (a part of a value changes)
  | WrittenAssign { marked: Bool, place: WrittenExpression, value: WrittenExpression }
  | WrittenWhile { condition: WrittenExpression, invariants: List[WrittenExpression], _decreases: List[WrittenExpression], body: WrittenExpression }
  | WrittenFor { pattern: WrittenPattern, iterable: WrittenExpression, invariants: List[WrittenExpression], _decreases: List[WrittenExpression], unrolled: Bool, body: WrittenExpression }
  | WrittenAssert { condition: WrittenExpression, proof: Option[WrittenExpression] }
  | WrittenDebug { value: WrittenExpression }
  | WrittenEvaluate { value: WrittenExpression }
  | WrittenSimplify { laws: List[WrittenExpression], _once: Bool }
  | WrittenFact { _law: WrittenExpression }
  | WrittenUnfold { functions: List[WrittenExpression] }
  | WrittenWitness { value: WrittenExpression }
  | WrittenAssume { condition: WrittenExpression }
  | WrittenLemma { name: String, condition: WrittenExpression, proof: WrittenExpression }
  | WrittenCalc { first: WrittenExpression, steps: List[WrittenCalcStep] }
  | WrittenDecide { procedure: Procedure }

pub type WrittenPattern = {
  position: Int,
  annotation: Option[WrittenExpression],
  form: WrittenPatternForm,
}

pub type WrittenPatternForm =
  | WrittenWildcard
  // a bare name: a new binding, or a constant when the name refers to an atom or a value in scope
  | WrittenBinding { name: String, mutable: Bool }
  | WrittenLiteralPattern { value: WrittenExpression }
  // `Some(x)`, `Pair(a, b)`
  | WrittenNamedPattern { named: WrittenExpression, arguments: List[WrittenPattern] }
  // `Circle { r }`, `{ x, y: p, .. }`
  | WrittenRecordPattern { named: Option[WrittenExpression], fields: List[WrittenFieldPattern], rest: Bool }
  | WrittenListPattern { elements: List[WrittenPattern], rest: Option[WrittenPattern] }
  | WrittenTuplePattern { elements: List[WrittenPattern] }
  // `e: NotFound`
  | WrittenTypeTest { name: String, tested: WrittenExpression }
  | WrittenAlternatives { patterns: List[WrittenPattern] }

pub type WrittenFieldPattern = {
  position: Int,
  name: String,
  pattern: Option[WrittenPattern],
}

pub type WrittenCalcStep = {
  relation: Operator,
  value: WrittenExpression,
  proof: Option[WrittenExpression],
}

/// A match arm; with no pattern it is a `where` arm.
pub type WrittenArm = {
  position: Int,
  comments: List[String],
  pattern: Option[WrittenPattern],
  condition: Option[WrittenExpression],
  body: WrittenExpression,
}

pub type WrittenSelectArm = {
  position: Int,
  operation: WrittenExpression,
  binding: Option[WrittenPattern],
  body: WrittenExpression,
}

pub type WrittenRaceArm = {
  position: Int,
  _supervised: Bool,
  task: WrittenExpression,
  binding: Option[WrittenPattern],
  body: WrittenExpression,
}

pub type WrittenField = {
  position: Int,
  name: String,
  doc: List[String],
  comments: List[String],
  public: Bool,
  _type: WrittenExpression,
  default: Option[WrittenExpression],
}

pub type WrittenDefinitionForm =
  | WrittenFunction { type_parameters: List[WrittenTypeParameter], parameters: List[WrittenParameter], result: WrittenExpression, result_names: List[String], contracts: List[WrittenContract], body: Option[WrittenExpression] }
  | WrittenExtern { language: ForeignLanguage, _blocking: Bool, _pure: Bool, parameters: List[WrittenParameter], result: WrittenExpression, contracts: List[WrittenContract] }
  | WrittenTypeDefinition { is_distinct: Bool, type_parameters: List[WrittenTypeParameter], value: WrittenExpression }
  | WrittenTrait { type_parameters: List[WrittenTypeParameter], supertraits: List[WrittenExpression], models: List[WrittenModelDeclaration], contracts: List[WrittenContract], laws: List[WrittenDefinition], methods: List[WrittenDefinition] }
  | WrittenImpl { type_parameters: List[WrittenTypeParameter], _trait: Option[WrittenExpression], target: WrittenExpression, models: List[WrittenModelValue], laws: List[WrittenLawProof], methods: List[WrittenDefinition] }
  | WrittenTest { parameters: List[WrittenParameter], body: WrittenExpression }
  | WrittenConstant { _type: WrittenExpression, value: WrittenExpression }
  | WrittenLaw { type_parameters: List[WrittenTypeParameter], parameters: List[WrittenParameter], _requires: Option[WrittenExpression], _holds: WrittenExpression, proof: Option[WrittenExpression] }

pub type WrittenTypeParameter = {
  position: Int,
  name: String,
  bounds: List[WrittenExpression],
  default: Option[WrittenExpression],
}

pub type WrittenContract = {
  position: Int,
  _assumed: Bool,
  form: WrittenContractForm,
}

pub type WrittenContractForm =
  | WrittenRequires { condition: WrittenExpression }
  | WrittenEnsures { condition: WrittenExpression }
  | WrittenDecreases { measures: List[WrittenExpression] }

pub type WrittenModelDeclaration = {
  position: Int,
  name: String,
  doc: List[String],
  _type: WrittenExpression,
}

pub type WrittenModelValue = {
  position: Int,
  name: String,
  value: WrittenExpression,
}

pub type WrittenLawProof = { position: Int, name: String, proof: WrittenExpression }

/// The first error in a token list, at its byte offset.
pub type ParseError = { position: Int, message: String }
