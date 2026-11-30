//! The stored tree's nodes, their children in the order of SPEC.md section 3, and the one map over them. Every pass reads and changes trees through `children` and `map_children`.

use tree.{
  Definition,
  DefinitionForm,
  Expression,
  ExpressionForm,
  Pattern,
  PatternForm,
  Statement,
  Parameter,
  TypeParameter,
  Field,
  Arm,
  SelectArm,
  RaceArm,
  Contract,
  ContractForm,
  Argument,
  FieldValue,
  FieldPattern,
  CalcStep,
  Target,
  ModelDeclaration,
  ModelValue,
  LawProof,
  Alternatives,
  And,
  Arena,
  Assert,
  Assign,
  Assume,
  Atom,
  Await,
  Bind,
  Binding,
  Block,
  Bound,
  Break,
  Calc,
  Call,
  Comptime,
  Conflict,
  Constant,
  Construct,
  Continue,
  Debug,
  Decide,
  Decimal,
  Decreases,
  Dynamic,
  Ensures,
  Evaluate,
  Extern,
  Fact,
  FieldAccess,
  For,
  Frozen,
  Function,
  FunctionType,
  Global,
  Hole,
  If,
  Iff,
  Impl,
  Implies,
  Integer,
  Is,
  It,
  Lambda,
  Law,
  Lemma,
  ListLiteral,
  ListPattern,
  LiteralPattern,
  Local,
  Match,
  Mock,
  Named,
  NamedPattern,
  Not,
  Old,
  Or,
  Race,
  RecordLiteral,
  RecordPattern,
  RecordType,
  Refinement,
  Requires,
  Return,
  Scope,
  Select,
  SelfType,
  Simplify,
  Spawn,
  Static,
  SumType,
  Test,
  Text,
  Trait,
  Tuple,
  TupleElement,
  TuplePattern,
  TupleType,
  TypeApplication,
  TypeDefinition,
  TypeTest,
  Unfold,
  Value,
  While,
  Wildcard,
  Witness,
}

/// A node of a definition, of any kind.
pub type Node =
  | DefinitionNode(Definition)
  | ExpressionNode(Expression)
  | PatternNode(Pattern)
  | StatementNode(Statement)
  | ParameterNode(Parameter)
  | TypeParameterNode(TypeParameter)
  | FieldNode(Field)
  | ArmNode(Arm)
  | SelectArmNode(SelectArm)
  | RaceArmNode(RaceArm)
  | ContractNode(Contract)

/// SPEC.md 3.1 `map_identity`: mapping the identity changes nothing.
law map_identity(_node: Node)
  holds map_children(_node, child -> child) == _node

/// `node` with `change` applied to each of its children, in the order
/// `children` gives them. A child `change` turns into a node of another kind
/// is left as it was.
pub fn map_children(_node: Node, _change: (Node) -> Node) -> Node {
  match _node {
    DefinitionNode(definition) => DefinitionNode(map_definition(definition, _change)),
    ExpressionNode(expression) => ExpressionNode(map_expression(expression, _change)),
    PatternNode(pattern) => PatternNode(map_pattern(pattern, _change)),
    StatementNode(statement) => StatementNode(map_statement(statement, _change)),
    ParameterNode(parameter) => ParameterNode(Parameter {
      id: parameter.id,
      _type: through(_change, parameter._type),
      mode: parameter.mode,
      default: through_optional(_change, parameter.default),
    }),
    TypeParameterNode(type_parameter) => TypeParameterNode(TypeParameter {
      _type: through(_change, type_parameter._type),
      bounds: through_all(_change, type_parameter.bounds),
      variance: type_parameter.variance,
      default: through_optional(_change, type_parameter.default),
    }),
    FieldNode(field) => FieldNode(Field {
      id: field.id,
      public: field.public,
      _type: through(_change, field._type),
      default: through_optional(_change, field.default),
    }),
    ArmNode(arm) => ArmNode(Arm {
      pattern: through_pattern(_change, arm.pattern),
      condition: through_optional(_change, arm.condition),
      body: through(_change, arm.body),
    }),
    SelectArmNode(arm) => SelectArmNode(SelectArm {
      operation: through(_change, arm.operation),
      binding: through_optional_pattern(_change, arm.binding),
      body: through(_change, arm.body),
    }),
    RaceArmNode(arm) => RaceArmNode(RaceArm {
      _supervised: arm._supervised,
      task: through(_change, arm.task),
      binding: through_optional_pattern(_change, arm.binding),
      body: through(_change, arm.body),
    }),
    ContractNode(contract) => ContractNode(
      Contract {
        _assumed: contract._assumed,
        form: match contract.form {
          Requires { condition } => Requires { condition: through(_change, condition) },
          Ensures { condition } => Ensures { condition: through(_change, condition) },
          Decreases { measures } => Decreases { measures: through_all(_change, measures) },
        },
      },
    ),
  }
}

fn map_definition(
  _definition: Definition,
  _change: (Node) -> Node,
) -> Definition {
  form := match _definition.form {
    Function { type_parameters, parameters, result, contracts, body } => Function {
      type_parameters: through_type_parameters(_change, type_parameters),
      parameters: through_parameters(_change, parameters),
      result: through(_change, result),
      contracts: through_contracts(_change, contracts),
      body: through_optional(_change, body),
    },
    Extern { language, _blocking: blocking_, _pure: is_pure, parameters, result, contracts } => Extern {
      language,
      _blocking: blocking_,
      _pure: is_pure,
      parameters: through_parameters(_change, parameters),
      result: through(_change, result),
      contracts: through_contracts(_change, contracts),
    },
    TypeDefinition { is_distinct, type_parameters, value } => TypeDefinition {
      is_distinct,
      type_parameters: through_type_parameters(_change, type_parameters),
      value: through(_change, value),
    },
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      changed_type_parameters := through_type_parameters(_change, type_parameters)
      changed_supertraits := through_all(_change, supertraits)
      mut changed_models: List[ModelDeclaration] = []
      for model_declaration in models {
        mut changed_models.push(
          ModelDeclaration {
            id: model_declaration.id,
            _type: through(_change, model_declaration._type),
          },
        )
      }
      Trait {
        type_parameters: changed_type_parameters,
        supertraits: changed_supertraits,
        models: changed_models,
        contracts: through_contracts(_change, contracts),
        laws: through_definitions(_change, laws),
        methods: through_definitions(_change, methods),
      }
    },
    Impl { type_parameters, _trait: implemented, target, models, laws, derived, methods } => {
      changed_type_parameters := through_type_parameters(_change, type_parameters)
      changed_implemented := through_optional(_change, implemented)
      changed_target := through(_change, target)
      mut changed_models: List[ModelValue] = []
      for model_value in models {
        mut changed_models.push(
          ModelValue {
            model: model_value.model,
            value: through(_change, model_value.value),
          },
        )
      }
      mut changed_laws: List[LawProof] = []
      for law_proof in laws {
        mut changed_laws.push(
          LawProof {
            _law: law_proof._law,
            proof: through_optional(_change, law_proof.proof),
          },
        )
      }
      Impl {
        type_parameters: changed_type_parameters,
        _trait: changed_implemented,
        target: changed_target,
        models: changed_models,
        laws: changed_laws,
        derived,
        methods: through_definitions(_change, methods),
      }
    },
    Test { parameters, body } => Test {
      parameters: through_parameters(_change, parameters),
      body: through(_change, body),
    },
    Conflict { ours, theirs } => Conflict {
      ours: through_definition(_change, ours),
      theirs: through_definition(_change, theirs),
    },
    Constant { _type: declared, value } => Constant {
      _type: through(_change, declared),
      value: through(_change, value),
    },
    Law { type_parameters, parameters, _requires: required, _holds: held, proof } => Law {
      type_parameters: through_type_parameters(_change, type_parameters),
      parameters: through_parameters(_change, parameters),
      _requires: through_optional(_change, required),
      _holds: through(_change, held),
      proof: through_optional(_change, proof),
    },
  }
  Definition { id: _definition.id, public: _definition.public, form }
}

fn through_type_parameters(
  _change: (Node) -> Node,
  _items: List[TypeParameter],
) -> List[TypeParameter] {
  mut changed: List[TypeParameter] = []
  for item in _items {
    mut changed.push(
      match _change(TypeParameterNode(item)) {
        TypeParameterNode(type_parameter) => type_parameter,
        _ => item,
      },
    )
  }
  changed
}

fn through_parameters(
  _change: (Node) -> Node,
  _items: List[Parameter],
) -> List[Parameter] {
  mut changed: List[Parameter] = []
  for item in _items {
    mut changed.push(
      match _change(ParameterNode(item)) {
        ParameterNode(parameter) => parameter,
        _ => item,
      },
    )
  }
  changed
}

/// `change` applied to an expression; a result of another kind leaves the
/// expression as it was.
pub fn through(_change: (Node) -> Node, _expression: Expression) -> Expression {
  match _change(ExpressionNode(_expression)) {
    ExpressionNode(changed) => changed,
    _ => _expression,
  }
}

fn through_contracts(
  _change: (Node) -> Node,
  _items: List[Contract],
) -> List[Contract] {
  mut changed: List[Contract] = []
  for item in _items {
    mut changed.push(
      match _change(ContractNode(item)) {
        ContractNode(contract) => contract,
        _ => item,
      },
    )
  }
  changed
}

fn through_optional(
  _change: (Node) -> Node,
  _item: Option[Expression],
) -> Option[Expression] {
  match _item {
    Some(expression) => through(_change, expression),
    None => None,
  }
}

fn through_all(
  _change: (Node) -> Node,
  _items: List[Expression],
) -> List[Expression] {
  mut changed: List[Expression] = []
  for item in _items {
    mut changed.push(through(_change, item))
  }
  changed
}

fn through_definitions(
  _change: (Node) -> Node,
  _items: List[Definition],
) -> List[Definition] {
  mut changed: List[Definition] = []
  for item in _items {
    mut changed.push(through_definition(_change, item))
  }
  changed
}

/// `change` applied to a definition; a result of another kind leaves the
/// definition as it was.
pub fn through_definition(
  _change: (Node) -> Node,
  _definition: Definition,
) -> Definition {
  match _change(DefinitionNode(_definition)) {
    DefinitionNode(changed) => changed,
    _ => _definition,
  }
}

fn map_expression(
  _expression: Expression,
  _change: (Node) -> Node,
) -> Expression {
  form := match _expression.form {
    Integer { value } => Integer { value },
    Decimal { digits, exponent } => Decimal { digits, exponent },
    Text { value } => Text { value },
    Local { binder } => Local { binder },
    Global { key } => Global { key },
    SelfType => SelfType,
    Call { target, arguments } => {
      changed_target := match target {
        Value { function } => Value { function: through(_change, function) },
        Static { definition, written_as } => Static { definition, written_as },
        Bound { type_parameter, method } => Bound { type_parameter, method },
        Dynamic { method } => Dynamic { method },
      }
      mut changed: List[Argument] = []
      for argument in arguments {
        mut changed.push(
          Argument {
            parameter: argument.parameter,
            value: through(_change, argument.value),
          },
        )
      }
      Call { target: changed_target, arguments: changed }
    },
    Lambda { parameters, body } => Lambda {
      parameters: through_parameters(_change, parameters),
      body: through(_change, body),
    },
    Construct { named, value } => Construct { named, value: through(_change, value) },
    RecordLiteral { base, fields } => {
      changed_base := through_optional(_change, base)
      mut changed: List[FieldValue] = []
      for field_value in fields {
        mut changed.push(
          FieldValue {
            field: field_value.field,
            value: through(_change, field_value.value),
          },
        )
      }
      RecordLiteral { base: changed_base, fields: changed }
    },
    Tuple { elements } => Tuple { elements: through_all(_change, elements) },
    ListLiteral { elements } => ListLiteral { elements: through_all(_change, elements) },
    FieldAccess { record, field } => FieldAccess { record: through(_change, record), field },
    TupleElement { tuple, index } => TupleElement { tuple: through(_change, tuple), index },
    Block { statements, result } => {
      mut changed: List[Statement] = []
      for statement in statements {
        mut changed.push(
          match _change(StatementNode(statement)) {
            StatementNode(changed_statement) => changed_statement,
            _ => statement,
          },
        )
      }
      Block { statements: changed, result: through(_change, result) }
    },
    If { condition, then, otherwise } => If {
      condition: through(_change, condition),
      then: through(_change, then),
      otherwise: through(_change, otherwise),
    },
    Match { subject, name, arms } => {
      changed_subject := through(_change, subject)
      changed_name := through_optional_pattern(_change, name)
      mut changed: List[Arm] = []
      for arm in arms {
        mut changed.push(
          match _change(ArmNode(arm)) {
            ArmNode(changed_arm) => changed_arm,
            _ => arm,
          },
        )
      }
      Match {
        subject: changed_subject,
        name: changed_name,
        arms: changed,
      }
    },
    Return { value } => Return { value: through(_change, value) },
    Break { loops } => Break { loops },
    Continue => Continue,
    And { left, right } => And {
      left: through(_change, left),
      right: through(_change, right),
    },
    Or { left, right } => Or {
      left: through(_change, left),
      right: through(_change, right),
    },
    Implies { left, right } => Implies {
      left: through(_change, left),
      right: through(_change, right),
    },
    Iff { left, right } => Iff {
      left: through(_change, left),
      right: through(_change, right),
    },
    Not { value } => Not { value: through(_change, value) },
    Is { subject, pattern } => Is {
      subject: through(_change, subject),
      pattern: through_pattern(_change, pattern),
    },
    Scope { body } => Scope { body: through(_change, body) },
    Spawn { _supervised: supervised_, stack, on, task } => Spawn {
      _supervised: supervised_,
      stack: through_optional(_change, stack),
      on: through_optional(_change, on),
      task: through(_change, task),
    },
    Await { tasks } => Await { tasks: through(_change, tasks) },
    Select { arms } => {
      mut changed: List[SelectArm] = []
      for arm in arms {
        mut changed.push(
          match _change(SelectArmNode(arm)) {
            SelectArmNode(changed_arm) => changed_arm,
            _ => arm,
          },
        )
      }
      Select { arms: changed }
    },
    Race { arms } => {
      mut changed: List[RaceArm] = []
      for arm in arms {
        mut changed.push(
          match _change(RaceArmNode(arm)) {
            RaceArmNode(changed_arm) => changed_arm,
            _ => arm,
          },
        )
      }
      Race { arms: changed }
    },
    Arena { body } => Arena { body: through(_change, body) },
    Frozen { value, body } => Frozen {
      value: through(_change, value),
      body: through(_change, body),
    },
    It => It,
    Mock { mocked, behaviour } => Mock { mocked: through(_change, mocked), behaviour },
    Old { value } => Old { value: through(_change, value) },
    Comptime { value } => Comptime { value: through(_change, value) },
    RecordType { fields, open } => {
      mut changed: List[Field] = []
      for field in fields {
        mut changed.push(
          match _change(FieldNode(field)) {
            FieldNode(changed_field) => changed_field,
            _ => field,
          },
        )
      }
      RecordType { fields: changed, open }
    },
    TupleType { elements } => TupleType { elements: through_all(_change, elements) },
    Named { id, inner } => Named { id, inner: through(_change, inner) },
    Atom { id } => Atom { id },
    SumType { members } => SumType { members: through_all(_change, members) },
    FunctionType { parameters, result } => FunctionType {
      parameters: through_parameters(_change, parameters),
      result: through(_change, result),
    },
    Refinement { base, predicate } => Refinement {
      base: through(_change, base),
      predicate: through(_change, predicate),
    },
    TypeApplication { generic, arguments } => TypeApplication {
      generic: through(_change, generic),
      arguments: through_all(_change, arguments),
    },
    Hole { choices } => Hole { choices: through_all(_change, choices) },
  }
  Expression { _type: _expression._type, form }
}

fn through_optional_pattern(
  _change: (Node) -> Node,
  _item: Option[Pattern],
) -> Option[Pattern] {
  match _item {
    Some(pattern) => through_pattern(_change, pattern),
    None => None,
  }
}

/// `change` applied to a pattern; a result of another kind leaves the pattern
/// as it was.
pub fn through_pattern(_change: (Node) -> Node, _pattern: Pattern) -> Pattern {
  match _change(PatternNode(_pattern)) {
    PatternNode(changed) => changed,
    _ => _pattern,
  }
}

fn map_pattern(_pattern: Pattern, _change: (Node) -> Node) -> Pattern {
  form := match _pattern.form {
    Wildcard => Wildcard,
    Binding { mutable } => Binding { mutable },
    LiteralPattern { value } => LiteralPattern { value: through(_change, value) },
    NamedPattern { named, inner } => NamedPattern { named, inner: through_pattern(_change, inner) },
    RecordPattern { fields, rest } => {
      mut changed: List[FieldPattern] = []
      for field_pattern in fields {
        mut changed.push(
          FieldPattern {
            field: field_pattern.field,
            pattern: through_pattern(_change, field_pattern.pattern),
          },
        )
      }
      RecordPattern { fields: changed, rest }
    },
    ListPattern { elements, rest } => ListPattern {
      elements: through_patterns(_change, elements),
      rest: through_optional_pattern(_change, rest),
    },
    TuplePattern { elements } => TuplePattern { elements: through_patterns(_change, elements) },
    TypeTest { tested, binding } => TypeTest {
      tested: through(_change, tested),
      binding: through_optional_pattern(_change, binding),
    },
    Alternatives { patterns: alternatives } => Alternatives {
      patterns: through_patterns(_change, alternatives),
    },
  }
  Pattern { _type: _pattern._type, form }
}

fn through_patterns(
  _change: (Node) -> Node,
  _items: List[Pattern],
) -> List[Pattern] {
  mut changed: List[Pattern] = []
  for item in _items {
    mut changed.push(through_pattern(_change, item))
  }
  changed
}

fn map_statement(_statement: Statement, _change: (Node) -> Node) -> Statement {
  match _statement {
    Bind { pattern, value } => Bind {
      pattern: through_pattern(_change, pattern),
      value: through(_change, value),
    },
    Assign { place, value } => Assign {
      place: through(_change, place),
      value: through(_change, value),
    },
    While { condition, invariants, _decreases: decreasing, body } => While {
      condition: through(_change, condition),
      invariants: through_all(_change, invariants),
      _decreases: through_all(_change, decreasing),
      body: through(_change, body),
    },
    For { pattern, iterable, invariants, _decreases: decreasing, unrolled, body } => For {
      pattern: through_pattern(_change, pattern),
      iterable: through(_change, iterable),
      invariants: through_all(_change, invariants),
      _decreases: through_all(_change, decreasing),
      unrolled,
      body: through(_change, body),
    },
    Assert { condition, proof } => Assert {
      condition: through(_change, condition),
      proof: through_optional(_change, proof),
    },
    Debug { value } => Debug { value: through(_change, value) },
    Evaluate { value } => Evaluate { value: through(_change, value) },
    Simplify { laws, _once: once_ } => Simplify { laws: through_all(_change, laws), _once: once_ },
    Fact { _law: used } => Fact { _law: through(_change, used) },
    Unfold { functions } => Unfold { functions },
    Witness { value } => Witness { value: through(_change, value) },
    Assume { condition } => Assume { condition: through(_change, condition) },
    Lemma { condition, proof } => Lemma {
      condition: through(_change, condition),
      proof: through(_change, proof),
    },
    Calc { first, steps } => {
      changed_first := through(_change, first)
      mut changed: List[CalcStep] = []
      for step in steps {
        mut changed.push(
          CalcStep {
            relation: step.relation,
            value: through(_change, step.value),
            proof: through_optional(_change, step.proof),
          },
        )
      }
      Calc { first: changed_first, steps: changed }
    },
    Decide { procedure } => Decide { procedure },
  }
}

/// SPEC.md 3.1 `map_children_maps`, for a change that keeps each child's
/// kind.
law map_children_maps(_node: Node, _change: (Node) -> Node)
  requires all(children(_node), child -> kind(_change(child)) == kind(child))
  holds children(map_children(_node, _change)) == map(children(_node), _change)

/// A node's children: its node-valued fields in the order SPEC.md section 3
/// lists them, each list's items in order. A type stored in a `typed` field
/// is not a child.
pub fn children(_node: Node) -> List[Node] {
  match _node {
    DefinitionNode(definition) => definition_children(definition),
    ExpressionNode(expression) => expression_children(expression),
    PatternNode(pattern) => pattern_children(pattern),
    StatementNode(statement) => statement_children(statement),
    ParameterNode(parameter) => one(ExpressionNode(parameter._type))
      + optional(parameter.default),
    TypeParameterNode(type_parameter) => one(ExpressionNode(type_parameter._type))
      + expressions(type_parameter.bounds)
      + optional(type_parameter.default),
    FieldNode(field) => one(ExpressionNode(field._type)) + optional(field.default),
    ArmNode(arm) => one(PatternNode(arm.pattern))
      + optional(arm.condition)
      + one(ExpressionNode(arm.body)),
    SelectArmNode(arm) => one(ExpressionNode(arm.operation))
      + optional_pattern(arm.binding)
      + one(ExpressionNode(arm.body)),
    RaceArmNode(arm) => one(ExpressionNode(arm.task))
      + optional_pattern(arm.binding)
      + one(ExpressionNode(arm.body)),
    ContractNode(contract) => match contract.form {
      Requires { condition } => one(ExpressionNode(condition)),
      Ensures { condition } => one(ExpressionNode(condition)),
      Decreases { measures } => expressions(measures),
    },
  }
}

fn definition_children(_definition: Definition) -> List[Node] {
  match _definition.form {
    Function { type_parameters, parameters, result, contracts, body } => type_parameters_of(type_parameters)
      + parameters_of(parameters)
      + one(ExpressionNode(result))
      + contracts_of(contracts)
      + optional(body),
    Extern { parameters, result, contracts, .. } => parameters_of(parameters)
      + one(ExpressionNode(result))
      + contracts_of(contracts),
    TypeDefinition { type_parameters, value, .. } => type_parameters_of(type_parameters) + one(ExpressionNode(value)),
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      mut nodes := type_parameters_of(type_parameters) + expressions(supertraits)
      for model_declaration in models {
        mut nodes.push(ExpressionNode(model_declaration._type))
      }
      nodes
        + contracts_of(contracts)
        + definitions_of(laws)
        + definitions_of(methods)
    },
    Impl { type_parameters, _trait: implemented, target, models, laws, methods, .. } => {
      mut nodes := type_parameters_of(type_parameters)
        + optional(implemented)
        + one(ExpressionNode(target))
      for model_value in models {
        mut nodes.push(ExpressionNode(model_value.value))
      }
      for law_proof in laws {
        nodes += optional(law_proof.proof)
      }
      nodes + definitions_of(methods)
    },
    Test { parameters, body } => parameters_of(parameters) + one(ExpressionNode(body)),
    Conflict { ours, theirs } => [DefinitionNode(ours), DefinitionNode(theirs)],
    Constant { _type: declared, value } => [ExpressionNode(declared), ExpressionNode(value)],
    Law { type_parameters, parameters, _requires: required, _holds: held, proof } => type_parameters_of(type_parameters)
      + parameters_of(parameters)
      + optional(required)
      + one(ExpressionNode(held))
      + optional(proof),
  }
}

fn type_parameters_of(_items: List[TypeParameter]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(TypeParameterNode(item))
  }
  nodes
}

fn parameters_of(_items: List[Parameter]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(ParameterNode(item))
  }
  nodes
}

fn contracts_of(_items: List[Contract]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(ContractNode(item))
  }
  nodes
}

fn optional(_item: Option[Expression]) -> List[Node] {
  match _item {
    Some(expression) => one(ExpressionNode(expression)),
    None => [],
  }
}

fn expressions(_items: List[Expression]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(ExpressionNode(item))
  }
  nodes
}

fn definitions_of(_items: List[Definition]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(DefinitionNode(item))
  }
  nodes
}

fn expression_children(_expression: Expression) -> List[Node] {
  match _expression.form {
    Integer { .. } => [],
    Decimal { .. } => [],
    Text { .. } => [],
    Local { .. } => [],
    Global { .. } => [],
    SelfType => [],
    Call { target, arguments } => {
      mut nodes: List[Node] = match target {
        Value { function } => one(ExpressionNode(function)),
        Static { .. } => [],
        Bound { .. } => [],
        Dynamic { .. } => [],
      }
      for argument in arguments {
        mut nodes.push(ExpressionNode(argument.value))
      }
      nodes
    },
    Lambda { parameters, body } => parameters_of(parameters) + one(ExpressionNode(body)),
    Construct { value, .. } => one(ExpressionNode(value)),
    RecordLiteral { base, fields } => {
      mut nodes := optional(base)
      for field_value in fields {
        mut nodes.push(ExpressionNode(field_value.value))
      }
      nodes
    },
    Tuple { elements } => expressions(elements),
    ListLiteral { elements } => expressions(elements),
    FieldAccess { record, .. } => one(ExpressionNode(record)),
    TupleElement { tuple, .. } => one(ExpressionNode(tuple)),
    Block { statements, result } => {
      mut nodes: List[Node] = []
      for statement in statements {
        mut nodes.push(StatementNode(statement))
      }
      mut nodes.push(ExpressionNode(result))
      nodes
    },
    If { condition, then, otherwise } => [
      ExpressionNode(condition),
      ExpressionNode(then),
      ExpressionNode(otherwise),
    ],
    Match { subject, name, arms } => {
      mut nodes: List[Node] = one(ExpressionNode(subject)) + optional_pattern(name)
      for arm in arms {
        mut nodes.push(ArmNode(arm))
      }
      nodes
    },
    Return { value } => one(ExpressionNode(value)),
    Break { .. } => [],
    Continue => [],
    And { left, right } => [ExpressionNode(left), ExpressionNode(right)],
    Or { left, right } => [ExpressionNode(left), ExpressionNode(right)],
    Implies { left, right } => [ExpressionNode(left), ExpressionNode(right)],
    Iff { left, right } => [ExpressionNode(left), ExpressionNode(right)],
    Not { value } => one(ExpressionNode(value)),
    Is { subject, pattern } => [ExpressionNode(subject), PatternNode(pattern)],
    Scope { body } => one(ExpressionNode(body)),
    Spawn { stack, on, task, .. } => optional(stack) + optional(on) + one(ExpressionNode(task)),
    Await { tasks } => one(ExpressionNode(tasks)),
    Select { arms } => {
      mut nodes: List[Node] = []
      for arm in arms {
        mut nodes.push(SelectArmNode(arm))
      }
      nodes
    },
    Race { arms } => {
      mut nodes: List[Node] = []
      for arm in arms {
        mut nodes.push(RaceArmNode(arm))
      }
      nodes
    },
    Arena { body } => one(ExpressionNode(body)),
    Frozen { value, body } => [ExpressionNode(value), ExpressionNode(body)],
    It => [],
    Mock { mocked, .. } => one(ExpressionNode(mocked)),
    Old { value } => one(ExpressionNode(value)),
    Comptime { value } => one(ExpressionNode(value)),
    RecordType { fields, .. } => {
      mut nodes: List[Node] = []
      for field in fields {
        mut nodes.push(FieldNode(field))
      }
      nodes
    },
    TupleType { elements } => expressions(elements),
    Named { inner, .. } => one(ExpressionNode(inner)),
    Atom { .. } => [],
    SumType { members } => expressions(members),
    FunctionType { parameters, result } => parameters_of(parameters) + one(ExpressionNode(result)),
    Refinement { base, predicate } => [ExpressionNode(base), ExpressionNode(predicate)],
    TypeApplication { generic, arguments } => one(ExpressionNode(generic)) + expressions(arguments),
    Hole { choices } => expressions(choices),
  }
}

fn optional_pattern(_item: Option[Pattern]) -> List[Node] {
  match _item {
    Some(pattern) => one(PatternNode(pattern)),
    None => [],
  }
}

fn pattern_children(_pattern: Pattern) -> List[Node] {
  match _pattern.form {
    Wildcard => [],
    Binding { .. } => [],
    LiteralPattern { value } => one(ExpressionNode(value)),
    NamedPattern { inner, .. } => one(PatternNode(inner)),
    RecordPattern { fields, .. } => {
      mut nodes: List[Node] = []
      for field_pattern in fields {
        mut nodes.push(PatternNode(field_pattern.pattern))
      }
      nodes
    },
    ListPattern { elements, rest } => patterns(elements) + optional_pattern(rest),
    TuplePattern { elements } => patterns(elements),
    TypeTest { tested, binding } => one(ExpressionNode(tested)) + optional_pattern(binding),
    Alternatives { patterns: alternatives } => patterns(alternatives),
  }
}

fn patterns(_items: List[Pattern]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(PatternNode(item))
  }
  nodes
}

fn statement_children(_statement: Statement) -> List[Node] {
  match _statement {
    Bind { pattern, value } => [PatternNode(pattern), ExpressionNode(value)],
    Assign { place, value } => [ExpressionNode(place), ExpressionNode(value)],
    While { condition, invariants, _decreases: decreasing, body } => one(ExpressionNode(condition))
      + expressions(invariants)
      + expressions(decreasing)
      + one(ExpressionNode(body)),
    For { pattern, iterable, invariants, _decreases: decreasing, body, .. } => [PatternNode(pattern), ExpressionNode(iterable)]
      + expressions(invariants)
      + expressions(decreasing)
      + one(ExpressionNode(body)),
    Assert { condition, proof } => one(ExpressionNode(condition)) + optional(proof),
    Debug { value } => one(ExpressionNode(value)),
    Evaluate { value } => one(ExpressionNode(value)),
    Simplify { laws, .. } => expressions(laws),
    Fact { _law: used } => one(ExpressionNode(used)),
    Unfold { .. } => [],
    Witness { value } => one(ExpressionNode(value)),
    Assume { condition } => one(ExpressionNode(condition)),
    Lemma { condition, proof } => [ExpressionNode(condition), ExpressionNode(proof)],
    Calc { first, steps } => {
      mut nodes: List[Node] = one(ExpressionNode(first))
      for step in steps {
        mut nodes.push(ExpressionNode(step.value))
        nodes += optional(step.proof)
      }
      nodes
    },
    Decide { .. } => [],
  }
}

/// The kind of a node, as a number: two nodes of one kind have the same.
pub fn kind(_node: Node) -> Int where 0 <= it && it <= 10 {
  match _node {
    DefinitionNode(_) => 0,
    ExpressionNode(_) => 1,
    PatternNode(_) => 2,
    StatementNode(_) => 3,
    ParameterNode(_) => 4,
    TypeParameterNode(_) => 5,
    FieldNode(_) => 6,
    ArmNode(_) => 7,
    SelectArmNode(_) => 8,
    RaceArmNode(_) => 9,
    ContractNode(_) => 10,
  }
}

/// SPEC.md 3.1 `children_smaller`: what termination over trees rests on.
law children_smaller(_node: Node, _child: Node)
  requires children(_node).contains(_child)
  holds size(_child) < size(_node)

/// The number of nodes in `node`: itself and everything below it.
pub fn size(_node: Node) -> Int where it >= 1 {
  mut total := 1
  for child in children(_node) {
    total += size(child)
  }
  total
}

/// A list of one node. In this trial's copy of the module it stands where the port's module writes `[node]` before a `+`.
fn one(_node: Node) -> List[Node] {
  [_node]
}
