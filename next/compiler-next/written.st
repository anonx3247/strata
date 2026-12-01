//! The tree as written: what `parse` gives before names and types are settled. Every sugar is already its core form; what stays by name here is resolved by `elaborate`, which gives the stored tree of `tree`.

use tree.{
  LiteralNumber,
  ForeignLanguage,
  ParameterMode,
  MockBehaviour,
  Procedure,
}

pub type WrittenModule = {
  pub doc: List[String],
  pub imports: List[WrittenImport],
  pub definitions: List[WrittenDefinition],
}

/// `use a.b` (names: None; the last part may be a module or a name of `a`),
/// `use a.b as c`, or `use a.b.{x, y as z}`.
pub type WrittenImport = {
  pub position: Int,
  pub path: List[String],
  pub alias: Option[String],
  pub names: Option[List[WrittenImportedName]],
}

pub type WrittenImportedName = {
  pub position: Int,
  pub name: String,
  pub alias: Option[String],
}

/// A definition as written. An impl's `name` is empty.
pub type WrittenDefinition = {
  pub position: Int,
  pub name: String,
  pub public: Bool,
  pub doc: List[String],
  pub comments: List[String],
  pub derives: List[WrittenExpression],
  pub form: WrittenDefinitionForm,
}

/// An expression as written, at its byte offset. `annotation` is the type
/// written for it, `(e: T)`.
pub type WrittenExpression = {
  pub position: Int,
  pub annotation: Option[WrittenExpression],
  pub form: WrittenExpressionForm,
}

pub type WrittenExpressionForm =
  | WrittenInteger { pub value: LiteralNumber }
  | WrittenDecimal { pub digits: LiteralNumber, pub exponent: Int }
  | WrittenText { pub value: String }
  // an identifier, `self` included: a local, a definition, a module, a type
  | WrittenName { pub name: String }
  | WrittenSelfType
  | WrittenIt
  // `base.name`: a field, a method, a module's name
  | WrittenMember { pub base: WrittenExpression, pub name: String }
  // `function(arguments)`: a call, a method call, a constructor, a conversion
  | WrittenApply {
    pub function: WrittenExpression,
    pub arguments: List[WrittenArgument],
  }
  // `base[items]`: an index or a type application
  | WrittenBracket {
    pub base: WrittenExpression,
    pub items: List[WrittenExpression],
  }
  // an operator that is a call of one of core's traits or range functions
  | WrittenOperator {
    pub operator: Operator,
    pub operands: List[WrittenExpression],
  }
  // a definition of core that a sugar's core form names
  | WrittenCore { pub item: CoreItem }
  // prefix `mut e` or `move e`
  | WrittenMarked { pub mark: ArgumentMark, pub value: WrittenExpression }
  | WrittenLambda {
    pub parameters: List[WrittenParameter],
    pub body: WrittenExpression,
  }
  | WrittenRecord {
    pub named: Option[WrittenExpression],
    pub fields: List[WrittenFieldValue],
  }
  | WrittenTuple { pub elements: List[WrittenExpression] }
  | WrittenList { pub elements: List[WrittenExpression] }
  | WrittenTupleElement { pub tuple: WrittenExpression, pub index: Int }
  | WrittenBlock {
    pub statements: List[WrittenStatement],
    pub result: Option[WrittenExpression],
  }
  | WrittenIf {
    pub condition: WrittenExpression,
    pub then: WrittenExpression,
    pub otherwise: Option[WrittenExpression],
  }
  | WrittenMatch {
    pub subject: WrittenExpression,
    pub name: Option[String],
    pub arms: List[WrittenArm],
  }
  | WrittenReturn { pub value: Option[WrittenExpression] }
  | WrittenBreak { pub loops: Int }
  | WrittenContinue
  | WrittenAnd { pub left: WrittenExpression, pub right: WrittenExpression }
  | WrittenOr { pub left: WrittenExpression, pub right: WrittenExpression }
  | WrittenImplies { pub left: WrittenExpression, pub right: WrittenExpression }
  | WrittenIff { pub left: WrittenExpression, pub right: WrittenExpression }
  | WrittenNot { pub value: WrittenExpression }
  | WrittenIs { pub subject: WrittenExpression, pub pattern: WrittenPattern }
  | WrittenScope { pub body: WrittenExpression }
  | WrittenSpawn {
    pub supervised_: Bool,
    pub stack: Option[WrittenExpression],
    pub on: Option[WrittenExpression],
    pub task: WrittenExpression,
  }
  | WrittenAwait { pub tasks: WrittenExpression }
  | WrittenSelect { pub arms: List[WrittenSelectArm] }
  | WrittenRace { pub arms: List[WrittenRaceArm] }
  | WrittenArena { pub body: WrittenExpression }
  | WrittenFrozen {
    pub value: WrittenExpression,
    pub name: String,
    pub body: WrittenExpression,
  }
  | WrittenMock { pub mocked: WrittenExpression, pub behaviour: MockBehaviour }
  | WrittenOld { pub value: WrittenExpression }
  | WrittenComptime { pub value: WrittenExpression }
  | WrittenRecordType { pub fields: List[WrittenField], pub open: Bool }
  | WrittenTupleType { pub elements: List[WrittenExpression] }
  // `| A { … } | B(T) | C with { … }`, or `A | B`: each member a type, or a `WrittenDeclared`
  | WrittenSumType {
    pub members: List[WrittenExpression],
    pub shared: List[WrittenField],
  }
  // a member a sum declares: a record, a tuple or one type under a name, or with no payload an atom (or a type in scope: `elaborate` decides)
  | WrittenDeclared {
    pub name: String,
    pub doc: List[String],
    pub comments: List[String],
    pub payload: Option[WrittenExpression],
  }
  | WrittenFunctionType {
    pub parameters: List[WrittenParameter],
    pub result: WrittenExpression,
  }
  | WrittenRefinement {
    pub base: WrittenExpression,
    pub predicate: WrittenExpression,
  }
  | WrittenHole { pub name: String }

/// One argument: `value`, `name: value`, with a mark (`mut`, `cap`, `move`),
/// or `...value`.
pub type WrittenArgument = {
  pub position: Int,
  pub name: Option[String],
  pub mark: ArgumentMark,
  pub spread: Bool,
  pub value: WrittenExpression,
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
  pub position: Int,
  pub name: String,
  pub doc: List[String],
  pub comments: List[String],
  pub type_: Option[WrittenExpression],
  pub mode: ParameterMode,
  pub default: Option[WrittenExpression],
}

pub type WrittenFieldValue =
  // `name: value`, or the pun `name`
  | WrittenFieldGiven {
    pub position: Int,
    pub name: String,
    pub value: Option[WrittenExpression],
  }
  // `...value`
  | WrittenFieldSpread { pub position: Int, pub value: WrittenExpression }

pub type WrittenStatement = {
  pub position: Int,
  pub comments: List[String],
  pub form: WrittenStatementForm,
}

pub type WrittenStatementForm =
  | WrittenBind { pub pattern: WrittenPattern, pub value: WrittenExpression }
  // `place = value`; `marked` when written with `mut` (a part of a value changes)
  | WrittenAssign {
    pub marked: Bool,
    pub place: WrittenExpression,
    pub value: WrittenExpression,
  }
  | WrittenWhile {
    pub condition: WrittenExpression,
    pub invariants: List[WrittenExpression],
    pub decreases_: List[WrittenExpression],
    pub body: WrittenExpression,
  }
  | WrittenFor {
    pub pattern: WrittenPattern,
    pub iterable: WrittenExpression,
    pub invariants: List[WrittenExpression],
    pub decreases_: List[WrittenExpression],
    pub unrolled: Bool,
    pub body: WrittenExpression,
  }
  | WrittenAssert {
    pub condition: WrittenExpression,
    pub proof: Option[WrittenExpression],
  }
  | WrittenDebug { pub value: WrittenExpression }
  | WrittenEvaluate { pub value: WrittenExpression }
  | WrittenSimplify { pub laws: List[WrittenExpression], pub once_: Bool }
  | WrittenFact { pub law_: WrittenExpression }
  | WrittenUnfold { pub functions: List[WrittenExpression] }
  | WrittenWitness { pub value: WrittenExpression }
  | WrittenAssume { pub condition: Option[WrittenExpression] }
  | WrittenLemma {
    pub name: String,
    pub condition: WrittenExpression,
    pub proof: WrittenExpression,
  }
  | WrittenCalc {
    pub first: WrittenExpression,
    pub steps: List[WrittenCalcStep],
  }
  | WrittenDecide { pub procedure: Procedure }

pub type WrittenPattern = {
  pub position: Int,
  pub annotation: Option[WrittenExpression],
  pub form: WrittenPatternForm,
}

pub type WrittenPatternForm =
  | WrittenWildcard
  // a bare name: a new binding, or a constant when the name refers to an atom or a value in scope
  | WrittenBinding { pub name: String, pub mutable: Bool }
  | WrittenLiteralPattern { pub value: WrittenExpression }
  // `Some(x)`, `Pair(a, b)`
  | WrittenNamedPattern {
    pub named: WrittenExpression,
    pub arguments: List[WrittenPattern],
  }
  // `Circle { r }`, `{ x, y: p, .. }`
  | WrittenRecordPattern {
    pub named: Option[WrittenExpression],
    pub fields: List[WrittenFieldPattern],
    pub rest: Bool,
  }
  | WrittenListPattern {
    pub elements: List[WrittenPattern],
    pub rest: Option[WrittenPattern],
  }
  | WrittenTuplePattern { pub elements: List[WrittenPattern] }
  // `e: NotFound`
  | WrittenTypeTest { pub name: String, pub tested: WrittenExpression }
  | WrittenAlternatives { pub patterns: List[WrittenPattern] }

pub type WrittenFieldPattern = {
  pub position: Int,
  pub name: String,
  pub pattern: Option[WrittenPattern],
}

pub type WrittenCalcStep = {
  pub relation: Operator,
  pub value: WrittenExpression,
  pub proof: Option[WrittenExpression],
}

/// A match arm; with no pattern it is a `where` arm.
pub type WrittenArm = {
  pub position: Int,
  pub comments: List[String],
  pub pattern: Option[WrittenPattern],
  pub condition: Option[WrittenExpression],
  pub body: WrittenExpression,
}

pub type WrittenSelectArm = {
  pub position: Int,
  pub operation: WrittenExpression,
  pub binding: Option[WrittenPattern],
  pub body: WrittenExpression,
}

pub type WrittenRaceArm = {
  pub position: Int,
  pub supervised_: Bool,
  pub task: WrittenExpression,
  pub binding: Option[WrittenPattern],
  pub body: WrittenExpression,
}

pub type WrittenField = {
  pub position: Int,
  pub name: String,
  pub doc: List[String],
  pub comments: List[String],
  pub public: Bool,
  pub type_: WrittenExpression,
  pub default: Option[WrittenExpression],
}

pub type WrittenDefinitionForm =
  | WrittenFunction {
    pub type_parameters: List[WrittenTypeParameter],
    pub parameters: List[WrittenParameter],
    pub result: WrittenExpression,
    pub result_names: List[String],
    pub contracts: List[WrittenContract],
    pub body: Option[WrittenExpression],
  }
  | WrittenExtern {
    pub language: ForeignLanguage,
    pub blocking_: Bool,
    pub pure_: Bool,
    pub parameters: List[WrittenParameter],
    pub result: WrittenExpression,
    pub contracts: List[WrittenContract],
  }
  | WrittenTypeDefinition {
    pub distinct_: Bool,
    pub type_parameters: List[WrittenTypeParameter],
    pub value: WrittenExpression,
  }
  | WrittenTrait {
    pub type_parameters: List[WrittenTypeParameter],
    pub supertraits: List[WrittenExpression],
    pub models: List[WrittenModelDeclaration],
    pub contracts: List[WrittenContract],
    pub laws: List[WrittenDefinition],
    pub methods: List[WrittenDefinition],
  }
  | WrittenImpl {
    pub type_parameters: List[WrittenTypeParameter],
    pub trait_: Option[WrittenExpression],
    pub target: WrittenExpression,
    pub models: List[WrittenModelValue],
    pub laws: List[WrittenLawProof],
    pub methods: List[WrittenDefinition],
  }
  | WrittenTest {
    pub parameters: List[WrittenParameter],
    pub body: WrittenExpression,
  }
  | WrittenConstant {
    pub type_: WrittenExpression,
    pub value: WrittenExpression,
  }
  | WrittenLaw {
    pub type_parameters: List[WrittenTypeParameter],
    pub parameters: List[WrittenParameter],
    pub requires_: Option[WrittenExpression],
    pub holds_: WrittenExpression,
    pub proof: Option[WrittenExpression],
  }

pub type WrittenTypeParameter = {
  pub position: Int,
  pub name: String,
  pub bounds: List[WrittenExpression],
  pub default: Option[WrittenExpression],
}

pub type WrittenContract = {
  pub position: Int,
  pub assumed_: Bool,
  pub form: WrittenContractForm,
}

pub type WrittenContractForm =
  | WrittenRequires { pub condition: WrittenExpression }
  | WrittenEnsures { pub condition: WrittenExpression }
  | WrittenDecreases { pub measures: List[WrittenExpression] }

pub type WrittenModelDeclaration = {
  pub position: Int,
  pub name: String,
  pub doc: List[String],
  pub type_: WrittenExpression,
}

pub type WrittenModelValue = {
  pub position: Int,
  pub name: String,
  pub value: WrittenExpression,
}

pub type WrittenLawProof = {
  pub position: Int,
  pub name: String,
  pub proof: WrittenExpression,
}

/// The first error in a token list, at its byte offset.
pub type ParseError = { pub position: Int, pub message: String }
