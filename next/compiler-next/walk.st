//! The stored tree's nodes, their children in the order of SPEC.md section 3, and the one map over them. Every pass reads and changes trees through `children` and `map_children`.

use tree.{
  Definition,
  Expression,
  Pattern,
  Statement,
  Parameter,
  TypeParameter,
  Field,
  Arm,
  SelectArm,
  RaceArm,
  Contract,
  Argument,
  FieldValue,
  FieldPattern,
  CalcStep,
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
  Move,
  SelfValue,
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

/// An expression passed through the identity is itself.
law through_identity(_expression: Expression)
  holds through(child -> child, _expression) == _expression
  by compute

law through_all_identity(_items: List[Expression])
  holds through_all(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        through_all_identity(rest)
        simplify
      },
    }
  }

law through_optional_identity(_item: Option[Expression])
  holds through_optional(child -> child, _item) == _item
  by {
    match _item {
      _ => compute,
    }
  }

law through_optional_pattern_identity(_item: Option[Pattern])
  holds through_optional_pattern(child -> child, _item) == _item
  by {
    match _item {
      _ => compute,
    }
  }

law through_type_parameters_identity(_items: List[TypeParameter])
  holds through_type_parameters(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        through_type_parameters_identity(rest)
        simplify
      },
    }
  }

law through_parameters_identity(_items: List[Parameter])
  holds through_parameters(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        through_parameters_identity(rest)
        simplify
      },
    }
  }

law through_contracts_identity(_items: List[Contract])
  holds through_contracts(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        through_contracts_identity(rest)
        simplify
      },
    }
  }

law through_definitions_identity(_items: List[Definition])
  holds through_definitions(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        through_definitions_identity(rest)
        simplify
      },
    }
  }

law through_patterns_identity(_items: List[Pattern])
  holds through_patterns(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        through_patterns_identity(rest)
        simplify
      },
    }
  }

law mapped_model_declarations_identity(_items: List[ModelDeclaration])
  holds mapped_model_declarations(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => match head {
        _ => {
          mapped_model_declarations_identity(rest)
          simplify by through_optional_identity
        },
      },
    }
  }

law mapped_model_values_identity(_items: List[ModelValue])
  holds mapped_model_values(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => match head {
        _ => {
          mapped_model_values_identity(rest)
          simplify by through_optional_identity
        },
      },
    }
  }

law mapped_law_proofs_identity(_items: List[LawProof])
  holds mapped_law_proofs(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => match head {
        _ => {
          mapped_law_proofs_identity(rest)
          simplify by through_optional_identity
        },
      },
    }
  }

law mapped_arguments_identity(_items: List[Argument])
  holds mapped_arguments(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => match head {
        _ => {
          mapped_arguments_identity(rest)
          simplify by through_optional_identity
        },
      },
    }
  }

law mapped_field_values_identity(_items: List[FieldValue])
  holds mapped_field_values(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => match head {
        _ => {
          mapped_field_values_identity(rest)
          simplify by through_optional_identity
        },
      },
    }
  }

law mapped_statements_identity(_items: List[Statement])
  holds mapped_statements(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        mapped_statements_identity(rest)
        simplify
      },
    }
  }

law mapped_arms_identity(_items: List[Arm])
  holds mapped_arms(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        mapped_arms_identity(rest)
        simplify
      },
    }
  }

law mapped_select_arms_identity(_items: List[SelectArm])
  holds mapped_select_arms(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        mapped_select_arms_identity(rest)
        simplify
      },
    }
  }

law mapped_race_arms_identity(_items: List[RaceArm])
  holds mapped_race_arms(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        mapped_race_arms_identity(rest)
        simplify
      },
    }
  }

law mapped_fields_identity(_items: List[Field])
  holds mapped_fields(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        mapped_fields_identity(rest)
        simplify
      },
    }
  }

law mapped_field_patterns_identity(_items: List[FieldPattern])
  holds mapped_field_patterns(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => match head {
        _ => {
          mapped_field_patterns_identity(rest)
          simplify by through_optional_identity
        },
      },
    }
  }

law mapped_calc_steps_identity(_items: List[CalcStep])
  holds mapped_calc_steps(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => match head {
        _ => {
          mapped_calc_steps_identity(rest)
          simplify by through_optional_identity
        },
      },
    }
  }

law map_statement_identity(_statement: Statement)
  holds map_statement(_statement, child -> child) == _statement
  by {
    match _statement {
      _ => {
        simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
      },
    }
  }

law map_pattern_identity(_pattern: Pattern)
  holds map_pattern(_pattern, child -> child) == _pattern
  by {
    match _pattern {
      Pattern { form, .. } => match form {
        _ => {
          simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
        },
      },
    }
  }

law map_expression_identity(_expression: Expression)
  holds map_expression(_expression, child -> child) == _expression
  by {
    match _expression {
      Expression { form, .. } => match form {
        Call { target, arguments } => match target {
          _ => {
            simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
          },
        },
        _ => {
          simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
        },
      },
    }
  }

law map_definition_identity(_definition: Definition)
  holds map_definition(_definition, child -> child) == _definition
  by {
    match _definition {
      Definition { form, .. } => match form {
        _ => {
          simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
        },
      },
    }
  }

/// SPEC.md 3.1 `map_identity`: mapping the identity changes nothing.
law map_identity(_node: Node)
  holds map_children(_node, child -> child) == _node
  by {
    match _node {
      DefinitionNode(definition) => {
        simplify by map_statement_identity, map_pattern_identity, map_expression_identity, map_definition_identity
      },
      ExpressionNode(expression) => {
        simplify by map_statement_identity, map_pattern_identity, map_expression_identity, map_definition_identity
      },
      PatternNode(pattern) => {
        simplify by map_statement_identity, map_pattern_identity, map_expression_identity, map_definition_identity
      },
      StatementNode(statement) => {
        simplify by map_statement_identity, map_pattern_identity, map_expression_identity, map_definition_identity
      },
      ParameterNode(parameter) => match parameter {
        _ => {
          simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
        },
      },
      TypeParameterNode(type_parameter) => match type_parameter {
        _ => {
          simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
        },
      },
      FieldNode(field) => match field {
        _ => {
          simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
        },
      },
      ArmNode(arm) => match arm {
        _ => {
          simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
        },
      },
      SelectArmNode(arm) => match arm {
        _ => {
          simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
        },
      },
      RaceArmNode(arm) => match arm {
        _ => {
          simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
        },
      },
      ContractNode(contract) => match contract {
        Contract { form, .. } => match form {
          _ => {
            simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity
          },
        },
      },
    }
  }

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
      changed_models := mapped_model_declarations(_change, models)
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
      changed_models := mapped_model_values(_change, models)
      changed_laws := mapped_law_proofs(_change, laws)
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
      changed := mapped_arguments(_change, arguments)
      Call { target: changed_target, arguments: changed }
    },
    Lambda { parameters, body } => Lambda {
      parameters: through_parameters(_change, parameters),
      body: through(_change, body),
    },
    Construct { named, value } => Construct { named, value: through(_change, value) },
    RecordLiteral { base, fields } => {
      changed_base := through_optional(_change, base)
      changed := mapped_field_values(_change, fields)
      RecordLiteral { base: changed_base, fields: changed }
    },
    Tuple { elements } => Tuple { elements: through_all(_change, elements) },
    ListLiteral { elements } => ListLiteral { elements: through_all(_change, elements) },
    FieldAccess { record, field } => FieldAccess { record: through(_change, record), field },
    TupleElement { tuple, index } => TupleElement { tuple: through(_change, tuple), index },
    Block { statements, result } => {
      changed := mapped_statements(_change, statements)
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
      changed := mapped_arms(_change, arms)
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
      changed := mapped_select_arms(_change, arms)
      Select { arms: changed }
    },
    Race { arms } => {
      changed := mapped_race_arms(_change, arms)
      Race { arms: changed }
    },
    Arena { body } => Arena { body: through(_change, body) },
    Frozen { value, binding, body } => Frozen {
      value: through(_change, value),
      binding: through_pattern(_change, binding),
      body: through(_change, body),
    },
    Move { value } => Move { value: through(_change, value) },
    It => It,
    SelfValue => SelfValue,
    Mock { mocked, behaviour } => Mock { mocked: through(_change, mocked), behaviour },
    Old { value } => Old { value: through(_change, value) },
    Comptime { value } => Comptime { value: through(_change, value) },
    RecordType { fields, open } => {
      changed := mapped_fields(_change, fields)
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
      changed := mapped_field_patterns(_change, fields)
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
    Assume { condition } => Assume { condition: through_optional(_change, condition) },
    Lemma { condition, proof } => Lemma {
      condition: through(_change, condition),
      proof: through(_change, proof),
    },
    Calc { first, steps } => {
      changed_first := through(_change, first)
      changed := mapped_calc_steps(_change, steps)
      Calc { first: changed_first, steps: changed }
    },
    Decide { procedure } => Decide { procedure },
  }
}

/// `change` applied to a node when that keeps the node's kind, the node itself otherwise: what `map_children` does to each child.
fn kept(_change: (Node) -> Node, _node: Node) -> Node {
  if kind(_change(_node)) == kind(_node) {
    _change(_node)
  } else {
    _node
  }
}

law through_kept(_change: (Node) -> Node, _expression: Expression)
  holds ExpressionNode(through(_change, _expression)) == kept(_change, ExpressionNode(_expression))
  by {
    match _change(ExpressionNode(_expression)) {
      _ => simplify,
    }
  }

/// Where every node keeps its kind, `kept` is the change itself.
law map_kept_agrees(_nodes: List[Node], _change: (Node) -> Node)
  requires all(_nodes, child -> kind(_change(child)) == kind(child))
  holds map(_nodes, child -> kept(_change, child)) == map(_nodes, _change)
  by {
    match _nodes {
      [] => compute,
      [head, ..rest] => {
        map_kept_agrees(rest, _change)
        simplify
      },
    }
  }

/// Mapping over two lists joined is mapping over each.
law map_append(_left: List[Node], _right: List[Node], _change: (Node) -> Node)
  holds map(_left + _right, _change) == map(_left, _change) + map(_right, _change)
  by {
    match _left {
      [] => compute,
      [head, ..rest] => {
        map_append(rest, _right, _change)
        simplify
      },
    }
  }

law through_pattern_kept(_change: (Node) -> Node, _pattern: Pattern)
  holds PatternNode(through_pattern(_change, _pattern)) == kept(_change, PatternNode(_pattern))
  by {
    match _change(PatternNode(_pattern)) {
      _ => simplify,
    }
  }

law through_definition_kept(_change: (Node) -> Node, _definition: Definition)
  holds DefinitionNode(through_definition(_change, _definition)) == kept(_change, DefinitionNode(_definition))
  by {
    match _change(DefinitionNode(_definition)) {
      _ => simplify,
    }
  }

law optional_kept(_change: (Node) -> Node, _item: Option[Expression])
  holds optional(through_optional(_change, _item)) == map(optional(_item), child -> kept(_change, child))
  by {
    match _item {
      _ => simplify by through_kept,
    }
  }

law optional_pattern_kept(_change: (Node) -> Node, _item: Option[Pattern])
  holds optional_pattern(through_optional_pattern(_change, _item)) == map(optional_pattern(_item), child -> kept(_change, child))
  by {
    match _item {
      _ => simplify by through_pattern_kept,
    }
  }

/// Each list helper of `map_children` against its list of children.
law expressions_kept(_change: (Node) -> Node, _items: List[Expression])
  holds expressions(through_all(_change, _items)) == map(expressions(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        expressions_kept(_change, rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law type_parameters_kept(_change: (Node) -> Node, _items: List[TypeParameter])
  holds type_parameters_of(through_type_parameters(_change, _items)) == map(type_parameters_of(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        type_parameters_kept(_change, rest)
        match _change(TypeParameterNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law parameters_kept(_change: (Node) -> Node, _items: List[Parameter])
  holds parameters_of(through_parameters(_change, _items)) == map(parameters_of(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        parameters_kept(_change, rest)
        match _change(ParameterNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law contracts_kept(_change: (Node) -> Node, _items: List[Contract])
  holds contracts_of(through_contracts(_change, _items)) == map(contracts_of(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        contracts_kept(_change, rest)
        match _change(ContractNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law definitions_kept(_change: (Node) -> Node, _items: List[Definition])
  holds definitions_of(through_definitions(_change, _items)) == map(definitions_of(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        definitions_kept(_change, rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law patterns_kept(_change: (Node) -> Node, _items: List[Pattern])
  holds patterns(through_patterns(_change, _items)) == map(patterns(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        patterns_kept(_change, rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law model_declarations_kept(_change: (Node) -> Node, _items: List[ModelDeclaration])
  holds model_declaration_nodes(mapped_model_declarations(_change, _items)) == map(model_declaration_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        model_declarations_kept(_change, rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law model_values_kept(_change: (Node) -> Node, _items: List[ModelValue])
  holds model_value_nodes(mapped_model_values(_change, _items)) == map(model_value_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        model_values_kept(_change, rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law law_proofs_kept(_change: (Node) -> Node, _items: List[LawProof])
  holds law_proof_nodes(mapped_law_proofs(_change, _items)) == map(law_proof_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        law_proofs_kept(_change, rest)
        match head.proof {
          _ => simplify by through_kept,
        }
      },
    }
  }

law arguments_kept(_change: (Node) -> Node, _items: List[Argument])
  holds argument_nodes(mapped_arguments(_change, _items)) == map(argument_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        arguments_kept(_change, rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law field_values_kept(_change: (Node) -> Node, _items: List[FieldValue])
  holds field_value_nodes(mapped_field_values(_change, _items)) == map(field_value_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        field_values_kept(_change, rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law statements_kept(_change: (Node) -> Node, _items: List[Statement])
  holds statement_nodes(mapped_statements(_change, _items)) == map(statement_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        statements_kept(_change, rest)
        match _change(StatementNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law arms_kept(_change: (Node) -> Node, _items: List[Arm])
  holds arm_nodes(mapped_arms(_change, _items)) == map(arm_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        arms_kept(_change, rest)
        match _change(ArmNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law select_arms_kept(_change: (Node) -> Node, _items: List[SelectArm])
  holds select_arm_nodes(mapped_select_arms(_change, _items)) == map(select_arm_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        select_arms_kept(_change, rest)
        match _change(SelectArmNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law race_arms_kept(_change: (Node) -> Node, _items: List[RaceArm])
  holds race_arm_nodes(mapped_race_arms(_change, _items)) == map(race_arm_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        race_arms_kept(_change, rest)
        match _change(RaceArmNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law fields_kept(_change: (Node) -> Node, _items: List[Field])
  holds field_nodes(mapped_fields(_change, _items)) == map(field_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        fields_kept(_change, rest)
        match _change(FieldNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law field_patterns_kept(_change: (Node) -> Node, _items: List[FieldPattern])
  holds field_pattern_nodes(mapped_field_patterns(_change, _items)) == map(field_pattern_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        field_patterns_kept(_change, rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law calc_steps_kept(_change: (Node) -> Node, _items: List[CalcStep])
  holds calc_step_nodes(mapped_calc_steps(_change, _items)) == map(calc_step_nodes(_items), child -> kept(_change, child))
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        calc_steps_kept(_change, rest)
        match head.proof {
          _ => simplify by through_kept,
        }
      },
    }
  }

/// The children of a definition with its children changed are its children, each kept or changed.
law definition_children_kept(_change: (Node) -> Node, _definition: Definition)
  holds definition_children(map_definition(_definition, _change)) == map(definition_children(_definition), child -> kept(_change, child))
  by {
    match _definition {
      Definition { form, .. } => match form {
        _ => {
          simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append
        },
      },
    }
  }

law expression_children_kept(_change: (Node) -> Node, _expression: Expression)
  holds expression_children(map_expression(_expression, _change)) == map(expression_children(_expression), child -> kept(_change, child))
  by {
    match _expression {
      Expression { form, .. } => match form {
        Call { target, arguments } => match target {
          _ => {
            simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append
          },
        },
        _ => {
          simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append
        },
      },
    }
  }

law pattern_children_kept(_change: (Node) -> Node, _pattern: Pattern)
  holds pattern_children(map_pattern(_pattern, _change)) == map(pattern_children(_pattern), child -> kept(_change, child))
  by {
    match _pattern {
      Pattern { form, .. } => match form {
        _ => {
          simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append
        },
      },
    }
  }

law statement_children_kept(_change: (Node) -> Node, _statement: Statement)
  holds statement_children(map_statement(_statement, _change)) == map(statement_children(_statement), child -> kept(_change, child))
  by {
    match _statement {
      _ => {
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append
      },
    }
  }

/// A node's children after `map_children` are its children, each kept or changed: `map_children_maps` for any change.
law children_map_kept(_change: (Node) -> Node, _node: Node)
  holds children(map_children(_node, _change)) == map(children(_node), child -> kept(_change, child))
  by {
    match _node {
      DefinitionNode(definition) => {
        simplify by definition_children_kept
      },
      ExpressionNode(expression) => {
        simplify by expression_children_kept
      },
      PatternNode(pattern) => {
        simplify by pattern_children_kept
      },
      StatementNode(statement) => {
        simplify by statement_children_kept
      },
      ContractNode(contract) => match contract {
        Contract { form, .. } => match form {
          _ => {
            simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append
          },
        },
      },
      _ => {
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append
      },
    }
  }

/// SPEC.md 3.1 `map_children_maps`, for a change that keeps each child's
/// kind.
law map_children_maps(_node: Node, _change: (Node) -> Node)
  requires all(children(_node), child -> kind(_change(child)) == kind(child))
  holds children(map_children(_node, _change)) == map(children(_node), _change)
  by {
    children_map_kept(_change, _node)
    map_kept_agrees(children(_node), _change)
    simplify
  }

/// A node's children: its node-valued fields in the order SPEC.md section 3
/// lists them, each list's items in order. A type stored in a `typed` field
/// is not a child.
pub fn children(_node: Node) -> List[Node] {
  match _node {
    DefinitionNode(definition) => definition_children(definition),
    ExpressionNode(expression) => expression_children(expression),
    PatternNode(pattern) => pattern_children(pattern),
    StatementNode(statement) => statement_children(statement),
    ParameterNode(parameter) => [ExpressionNode(parameter._type)]
      + optional(parameter.default),
    TypeParameterNode(type_parameter) => [ExpressionNode(type_parameter._type)]
      + expressions(type_parameter.bounds)
      + optional(type_parameter.default),
    FieldNode(field) => [ExpressionNode(field._type)] + optional(field.default),
    ArmNode(arm) => [PatternNode(arm.pattern)]
      + optional(arm.condition)
      + [ExpressionNode(arm.body)],
    SelectArmNode(arm) => [ExpressionNode(arm.operation)]
      + optional_pattern(arm.binding)
      + [ExpressionNode(arm.body)],
    RaceArmNode(arm) => [ExpressionNode(arm.task)]
      + optional_pattern(arm.binding)
      + [ExpressionNode(arm.body)],
    ContractNode(contract) => match contract.form {
      Requires { condition } => [ExpressionNode(condition)],
      Ensures { condition } => [ExpressionNode(condition)],
      Decreases { measures } => expressions(measures),
    },
  }
}

fn definition_children(_definition: Definition) -> List[Node] {
  match _definition.form {
    Function { type_parameters, parameters, result, contracts, body } => type_parameters_of(type_parameters)
      + parameters_of(parameters)
      + [ExpressionNode(result)]
      + contracts_of(contracts)
      + optional(body),
    Extern { parameters, result, contracts, .. } => parameters_of(parameters)
      + [ExpressionNode(result)]
      + contracts_of(contracts),
    TypeDefinition { type_parameters, value, .. } => type_parameters_of(type_parameters) + [ExpressionNode(value)],
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => type_parameters_of(type_parameters)
      + expressions(supertraits)
      + model_declaration_nodes(models)
      + contracts_of(contracts)
      + definitions_of(laws)
      + definitions_of(methods),
    Impl { type_parameters, _trait: implemented, target, models, laws, methods, .. } => type_parameters_of(type_parameters)
      + optional(implemented)
      + [ExpressionNode(target)]
      + model_value_nodes(models)
      + law_proof_nodes(laws)
      + definitions_of(methods),
    Test { parameters, body } => parameters_of(parameters) + [ExpressionNode(body)],
    Conflict { ours, theirs } => [DefinitionNode(ours), DefinitionNode(theirs)],
    Constant { _type: declared, value } => [ExpressionNode(declared), ExpressionNode(value)],
    Law { type_parameters, parameters, _requires: required, _holds: held, proof } => type_parameters_of(type_parameters)
      + parameters_of(parameters)
      + optional(required)
      + [ExpressionNode(held)]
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
    Some(expression) => [ExpressionNode(expression)],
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

fn model_declaration_nodes(_items: List[ModelDeclaration]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(ExpressionNode(item._type))
  }
  nodes
}

fn model_value_nodes(_items: List[ModelValue]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(ExpressionNode(item.value))
  }
  nodes
}

fn law_proof_nodes(_items: List[LawProof]) -> List[Node] {
  match _items {
    [] => [],
    [first, ..rest] => optional(first.proof) + law_proof_nodes(rest),
  }
}

fn argument_nodes(_items: List[Argument]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(ExpressionNode(item.value))
  }
  nodes
}

fn field_value_nodes(_items: List[FieldValue]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(ExpressionNode(item.value))
  }
  nodes
}

fn statement_nodes(_items: List[Statement]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(StatementNode(item))
  }
  nodes
}

fn arm_nodes(_items: List[Arm]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(ArmNode(item))
  }
  nodes
}

fn select_arm_nodes(_items: List[SelectArm]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(SelectArmNode(item))
  }
  nodes
}

fn race_arm_nodes(_items: List[RaceArm]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(RaceArmNode(item))
  }
  nodes
}

fn field_nodes(_items: List[Field]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(FieldNode(item))
  }
  nodes
}

fn field_pattern_nodes(_items: List[FieldPattern]) -> List[Node] {
  mut nodes: List[Node] = []
  for item in _items {
    mut nodes.push(PatternNode(item.pattern))
  }
  nodes
}

fn calc_step_nodes(_items: List[CalcStep]) -> List[Node] {
  match _items {
    [] => [],
    [first, ..rest] => [ExpressionNode(first.value)] + optional(first.proof) + calc_step_nodes(rest),
  }
}

fn expression_children(_expression: Expression) -> List[Node] {
  match _expression.form {
    Integer { .. } => [],
    Decimal { .. } => [],
    Text { .. } => [],
    Local { .. } => [],
    Global { .. } => [],
    SelfType => [],
    Call { target, arguments } => match target {
      Value { function } => [ExpressionNode(function)] + argument_nodes(arguments),
      Static { .. } => argument_nodes(arguments),
      Bound { .. } => argument_nodes(arguments),
      Dynamic { .. } => argument_nodes(arguments),
    },
    Lambda { parameters, body } => parameters_of(parameters) + [ExpressionNode(body)],
    Construct { value, .. } => [ExpressionNode(value)],
    RecordLiteral { base, fields } => optional(base) + field_value_nodes(fields),
    Tuple { elements } => expressions(elements),
    ListLiteral { elements } => expressions(elements),
    FieldAccess { record, .. } => [ExpressionNode(record)],
    TupleElement { tuple, .. } => [ExpressionNode(tuple)],
    Block { statements, result } => statement_nodes(statements) + [ExpressionNode(result)],
    If { condition, then, otherwise } => [
      ExpressionNode(condition),
      ExpressionNode(then),
      ExpressionNode(otherwise),
    ],
    Match { subject, name, arms } => [ExpressionNode(subject)] + optional_pattern(name) + arm_nodes(arms),
    Return { value } => [ExpressionNode(value)],
    Break { .. } => [],
    Continue => [],
    And { left, right } => [ExpressionNode(left), ExpressionNode(right)],
    Or { left, right } => [ExpressionNode(left), ExpressionNode(right)],
    Implies { left, right } => [ExpressionNode(left), ExpressionNode(right)],
    Iff { left, right } => [ExpressionNode(left), ExpressionNode(right)],
    Not { value } => [ExpressionNode(value)],
    Is { subject, pattern } => [ExpressionNode(subject), PatternNode(pattern)],
    Scope { body } => [ExpressionNode(body)],
    Spawn { stack, on, task, .. } => optional(stack) + optional(on) + [ExpressionNode(task)],
    Await { tasks } => [ExpressionNode(tasks)],
    Select { arms } => select_arm_nodes(arms),
    Race { arms } => race_arm_nodes(arms),
    Arena { body } => [ExpressionNode(body)],
    Frozen { value, binding, body } => [ExpressionNode(value), PatternNode(binding), ExpressionNode(body)],
    Move { value } => [ExpressionNode(value)],
    It => [],
    SelfValue => [],
    Mock { mocked, .. } => [ExpressionNode(mocked)],
    Old { value } => [ExpressionNode(value)],
    Comptime { value } => [ExpressionNode(value)],
    RecordType { fields, .. } => field_nodes(fields),
    TupleType { elements } => expressions(elements),
    Named { inner, .. } => [ExpressionNode(inner)],
    Atom { .. } => [],
    SumType { members } => expressions(members),
    FunctionType { parameters, result } => parameters_of(parameters) + [ExpressionNode(result)],
    Refinement { base, predicate } => [ExpressionNode(base), ExpressionNode(predicate)],
    TypeApplication { generic, arguments } => [ExpressionNode(generic)] + expressions(arguments),
    Hole { choices } => expressions(choices),
  }
}

fn optional_pattern(_item: Option[Pattern]) -> List[Node] {
  match _item {
    Some(pattern) => [PatternNode(pattern)],
    None => [],
  }
}

fn pattern_children(_pattern: Pattern) -> List[Node] {
  match _pattern.form {
    Wildcard => [],
    Binding { .. } => [],
    LiteralPattern { value } => [ExpressionNode(value)],
    NamedPattern { inner, .. } => [PatternNode(inner)],
    RecordPattern { fields, .. } => field_pattern_nodes(fields),
    ListPattern { elements, rest } => patterns(elements) + optional_pattern(rest),
    TuplePattern { elements } => patterns(elements),
    TypeTest { tested, binding } => [ExpressionNode(tested)] + optional_pattern(binding),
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
    While { condition, invariants, _decreases: decreasing, body } => [ExpressionNode(condition)]
      + expressions(invariants)
      + expressions(decreasing)
      + [ExpressionNode(body)],
    For { pattern, iterable, invariants, _decreases: decreasing, body, .. } => [PatternNode(pattern), ExpressionNode(iterable)]
      + expressions(invariants)
      + expressions(decreasing)
      + [ExpressionNode(body)],
    Assert { condition, proof } => [ExpressionNode(condition)] + optional(proof),
    Debug { value } => [ExpressionNode(value)],
    Evaluate { value } => [ExpressionNode(value)],
    Simplify { laws, .. } => expressions(laws),
    Fact { _law: used } => [ExpressionNode(used)],
    Unfold { .. } => [],
    Witness { value } => [ExpressionNode(value)],
    Assume { condition } => optional(condition),
    Lemma { condition, proof } => [ExpressionNode(condition), ExpressionNode(proof)],
    Calc { first, steps } => [ExpressionNode(first)] + calc_step_nodes(steps),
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

/// `change` applied to what each item of a list holds.
fn mapped_model_declarations(_change: (Node) -> Node, _items: List[ModelDeclaration]) -> List[ModelDeclaration] {
  mut changed: List[ModelDeclaration] = []
  for model_declaration in _items {
    mut changed.push(
    ModelDeclaration {
      id: model_declaration.id,
      _type: through(_change, model_declaration._type),
    },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_model_values(_change: (Node) -> Node, _items: List[ModelValue]) -> List[ModelValue] {
  mut changed: List[ModelValue] = []
  for model_value in _items {
    mut changed.push(
    ModelValue {
      model: model_value.model,
      value: through(_change, model_value.value),
    },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_law_proofs(_change: (Node) -> Node, _items: List[LawProof]) -> List[LawProof] {
  mut changed: List[LawProof] = []
  for law_proof in _items {
    mut changed.push(
    LawProof {
      _law: law_proof._law,
      proof: through_optional(_change, law_proof.proof),
    },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_arguments(_change: (Node) -> Node, _items: List[Argument]) -> List[Argument] {
  mut changed: List[Argument] = []
  for argument in _items {
    mut changed.push(
    Argument {
      parameter: argument.parameter,
      value: through(_change, argument.value),
    },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_field_values(_change: (Node) -> Node, _items: List[FieldValue]) -> List[FieldValue] {
  mut changed: List[FieldValue] = []
  for field_value in _items {
    mut changed.push(
    FieldValue {
      field: field_value.field,
      value: through(_change, field_value.value),
    },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_statements(_change: (Node) -> Node, _items: List[Statement]) -> List[Statement] {
  mut changed: List[Statement] = []
  for statement in _items {
    mut changed.push(
    match _change(StatementNode(statement)) {
      StatementNode(changed_statement) => changed_statement,
      _ => statement,
    },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_arms(_change: (Node) -> Node, _items: List[Arm]) -> List[Arm] {
  mut changed: List[Arm] = []
  for arm in _items {
    mut changed.push(
    match _change(ArmNode(arm)) {
      ArmNode(changed_arm) => changed_arm,
      _ => arm,
    },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_select_arms(_change: (Node) -> Node, _items: List[SelectArm]) -> List[SelectArm] {
  mut changed: List[SelectArm] = []
  for arm in _items {
    mut changed.push(
    match _change(SelectArmNode(arm)) {
      SelectArmNode(changed_arm) => changed_arm,
      _ => arm,
    },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_race_arms(_change: (Node) -> Node, _items: List[RaceArm]) -> List[RaceArm] {
  mut changed: List[RaceArm] = []
  for arm in _items {
    mut changed.push(
    match _change(RaceArmNode(arm)) {
      RaceArmNode(changed_arm) => changed_arm,
      _ => arm,
    },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_fields(_change: (Node) -> Node, _items: List[Field]) -> List[Field] {
  mut changed: List[Field] = []
  for field in _items {
    mut changed.push(
    match _change(FieldNode(field)) {
      FieldNode(changed_field) => changed_field,
      _ => field,
    },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_field_patterns(_change: (Node) -> Node, _items: List[FieldPattern]) -> List[FieldPattern] {
  mut changed: List[FieldPattern] = []
  for field_pattern in _items {
    mut changed.push(
    FieldPattern {
      field: field_pattern.field,
      pattern: through_pattern(_change, field_pattern.pattern),
    },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_calc_steps(_change: (Node) -> Node, _items: List[CalcStep]) -> List[CalcStep] {
  mut changed: List[CalcStep] = []
  for step in _items {
    mut changed.push(
    CalcStep {
      relation: step.relation,
      value: through(_change, step.value),
      proof: through_optional(_change, step.proof),
    },
    )
  }
  changed
}
