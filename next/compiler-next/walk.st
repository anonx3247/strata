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
  holds through(change: child -> child, expression: _expression) == _expression
  by compute

law through_all_identity(_items: List[Expression])
  holds through_all(change: child -> child, items: _items) == _items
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
  holds through_optional(change: child -> child, item: _item) == _item
  by {
    match _item {
      _ => compute,
    }
  }

law through_optional_pattern_identity(_item: Option[Pattern])
  holds through_optional_pattern(change: child -> child, item: _item) == _item
  by {
    match _item {
      _ => compute,
    }
  }

law through_type_parameters_identity(_items: List[TypeParameter])
  holds through_type_parameters(change: child -> child, items: _items) == _items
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
  holds through_parameters(change: child -> child, items: _items) == _items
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
  holds through_contracts(change: child -> child, items: _items) == _items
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
  holds through_definitions(change: child -> child, items: _items) == _items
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
  holds through_patterns(change: child -> child, items: _items) == _items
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
  holds mapped_model_declarations(change: child -> child, items: _items)
    == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        match head {
          _ => {
            mapped_model_declarations_identity(rest)
            simplify by through_optional_identity
          },
        }
      },
    }
  }

law mapped_model_values_identity(_items: List[ModelValue])
  holds mapped_model_values(change: child -> child, items: _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        match head {
          _ => {
            mapped_model_values_identity(rest)
            simplify by through_optional_identity
          },
        }
      },
    }
  }

law mapped_law_proofs_identity(_items: List[LawProof])
  holds mapped_law_proofs(change: child -> child, items: _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        match head {
          _ => {
            mapped_law_proofs_identity(rest)
            simplify by through_optional_identity
          },
        }
      },
    }
  }

law mapped_arguments_identity(_items: List[Argument])
  holds mapped_arguments(change: child -> child, items: _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        match head {
          _ => {
            mapped_arguments_identity(rest)
            simplify by through_optional_identity
          },
        }
      },
    }
  }

law mapped_field_values_identity(_items: List[FieldValue])
  holds mapped_field_values(change: child -> child, items: _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        match head {
          _ => {
            mapped_field_values_identity(rest)
            simplify by through_optional_identity
          },
        }
      },
    }
  }

law mapped_statements_identity(_items: List[Statement])
  holds mapped_statements(change: child -> child, items: _items) == _items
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
  holds mapped_arms(change: child -> child, items: _items) == _items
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
  holds mapped_select_arms(change: child -> child, items: _items) == _items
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
  holds mapped_race_arms(change: child -> child, items: _items) == _items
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
  holds mapped_fields(change: child -> child, items: _items) == _items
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
  holds mapped_field_patterns(change: child -> child, items: _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        match head {
          _ => {
            mapped_field_patterns_identity(rest)
            simplify by through_optional_identity
          },
        }
      },
    }
  }

law mapped_calc_steps_identity(_items: List[CalcStep])
  holds mapped_calc_steps(change: child -> child, items: _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        match head {
          _ => {
            mapped_calc_steps_identity(rest)
            simplify by through_optional_identity
          },
        }
      },
    }
  }

law map_statement_identity(_statement: Statement)
  holds map_statement(statement: _statement, change: child -> child)
    == _statement
  by {
    match _statement {
      _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
    }
  }

law map_pattern_identity(_pattern: Pattern)
  holds map_pattern(pattern: _pattern, change: child -> child) == _pattern
  by {
    match _pattern {
      { form, .. } => {
        match form {
          _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
        }
      },
    }
  }

law map_expression_identity(_expression: Expression)
  holds map_expression(expression: _expression, change: child -> child)
    == _expression
  by {
    match _expression {
      { form, .. } => {
        match form {
          Call { target, arguments } => {
            match target {
              _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
            }
          },
          _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
        }
      },
    }
  }

law map_definition_identity(_definition: Definition)
  holds map_definition(definition: _definition, change: child -> child)
    == _definition
  by {
    match _definition {
      { form, .. } => {
        match form {
          _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
        }
      },
    }
  }

/// SPEC.md 3.1 `map_identity`: mapping the identity changes nothing.
law map_identity(_node: Node)
  holds map_children(node: _node, change: child -> child) == _node
  by {
    match _node {
      DefinitionNode(definition) => simplify by map_statement_identity, map_pattern_identity, map_expression_identity, map_definition_identity,
      ExpressionNode(expression) => simplify by map_statement_identity, map_pattern_identity, map_expression_identity, map_definition_identity,
      PatternNode(pattern) => simplify by map_statement_identity, map_pattern_identity, map_expression_identity, map_definition_identity,
      StatementNode(statement) => simplify by map_statement_identity, map_pattern_identity, map_expression_identity, map_definition_identity,
      ParameterNode(parameter) => {
        match parameter {
          _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
        }
      },
      TypeParameterNode(type_parameter) => {
        match type_parameter {
          _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
        }
      },
      FieldNode(field) => {
        match field {
          _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
        }
      },
      ArmNode(arm) => {
        match arm {
          _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
        }
      },
      SelectArmNode(arm) => {
        match arm {
          _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
        }
      },
      RaceArmNode(arm) => {
        match arm {
          _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
        }
      },
      ContractNode(contract) => {
        match contract {
          { form, .. } => {
            match form {
              _ => simplify by through_all_identity, through_optional_identity, through_optional_pattern_identity, through_type_parameters_identity, through_parameters_identity, through_contracts_identity, through_definitions_identity, through_patterns_identity, mapped_model_declarations_identity, mapped_model_values_identity, mapped_law_proofs_identity, mapped_arguments_identity, mapped_field_values_identity, mapped_statements_identity, mapped_arms_identity, mapped_select_arms_identity, mapped_race_arms_identity, mapped_fields_identity, mapped_field_patterns_identity, mapped_calc_steps_identity,
            }
          },
        }
      },
    }
  }

/// `node` with `change` applied to each of its children, in the order
/// `children` gives them. A child `change` turns into a node of another kind
/// is left as it was.
pub fn map_children(node: Node, change: (Node) -> Node) -> Node {
  match node {
    DefinitionNode(definition) => DefinitionNode(
      map_definition(definition, change),
    ),
    ExpressionNode(expression) => ExpressionNode(
      map_expression(expression, change),
    ),
    PatternNode(pattern) => PatternNode(map_pattern(pattern, change)),
    StatementNode(statement) => StatementNode(map_statement(statement, change)),
    ParameterNode(parameter) => ParameterNode(
      Parameter {
        id: parameter.id,
        type_: through(change, expression: parameter.type_),
        mode: parameter.mode,
        default: through_optional(change, item: parameter.default),
      },
    ),
    TypeParameterNode(type_parameter) => TypeParameterNode(
      TypeParameter {
        type_: through(change, expression: type_parameter.type_),
        bounds: through_all(change, items: type_parameter.bounds),
        variance: type_parameter.variance,
        default: through_optional(change, item: type_parameter.default),
      },
    ),
    FieldNode(field) => FieldNode(
      Field {
        id: field.id,
        public: field.public,
        type_: through(change, expression: field.type_),
        default: through_optional(change, item: field.default),
      },
    ),
    ArmNode(arm) => ArmNode(
      Arm {
        pattern: through_pattern(change, pattern: arm.pattern),
        condition: through_optional(change, item: arm.condition),
        body: through(change, expression: arm.body),
      },
    ),
    SelectArmNode(arm) => SelectArmNode(
      SelectArm {
        operation: through(change, expression: arm.operation),
        binding: through_optional_pattern(change, item: arm.binding),
        body: through(change, expression: arm.body),
      },
    ),
    RaceArmNode(arm) => RaceArmNode(
      RaceArm {
        supervised_: arm.supervised_,
        task: through(change, expression: arm.task),
        binding: through_optional_pattern(change, item: arm.binding),
        body: through(change, expression: arm.body),
      },
    ),
    ContractNode(contract) => ContractNode(
      Contract {
        assumed_: contract.assumed_,
        form: match contract.form {
          Requires { condition } => Requires {
            condition: through(change, expression: condition),
          },
          Ensures { condition } => Ensures {
            condition: through(change, expression: condition),
          },
          Decreases { measures } => Decreases {
            measures: through_all(change, items: measures),
          },
        },
      },
    ),
  }
}

fn map_definition(
  definition: Definition,
  change: (Node) -> Node,
) -> Definition {
  form := match definition.form {
    Function { type_parameters, parameters, result, contracts, body } => Function {
      type_parameters: through_type_parameters(change, items: type_parameters),
      parameters: through_parameters(change, items: parameters),
      result: through(change, expression: result),
      contracts: through_contracts(change, items: contracts),
      body: through_optional(change, item: body),
    },
    Extern { language, blocking_, pure_: is_pure, parameters, result, contracts } => Extern {
      language,
      blocking_,
      pure_: is_pure,
      parameters: through_parameters(change, items: parameters),
      result: through(change, expression: result),
      contracts: through_contracts(change, items: contracts),
    },
    TypeDefinition { distinct_: is_distinct, type_parameters, value } => TypeDefinition {
      distinct_: is_distinct,
      type_parameters: through_type_parameters(change, items: type_parameters),
      value: through(change, expression: value),
    },
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      changed_type_parameters := through_type_parameters(
        change,
        items: type_parameters,
      )
      changed_supertraits := through_all(change, items: supertraits)
      changed_models := mapped_model_declarations(change, items: models)
      Trait {
        type_parameters: changed_type_parameters,
        supertraits: changed_supertraits,
        models: changed_models,
        contracts: through_contracts(change, items: contracts),
        laws: through_definitions(change, items: laws),
        methods: through_definitions(change, items: methods),
      }
    },
    Impl { type_parameters, trait_: implemented, target, models, laws, derived, methods } => {
      changed_type_parameters := through_type_parameters(
        change,
        items: type_parameters,
      )
      changed_implemented := through_optional(change, item: implemented)
      changed_target := through(change, expression: target)
      changed_models := mapped_model_values(change, items: models)
      changed_laws := mapped_law_proofs(change, items: laws)
      Impl {
        type_parameters: changed_type_parameters,
        trait_: changed_implemented,
        target: changed_target,
        models: changed_models,
        laws: changed_laws,
        derived,
        methods: through_definitions(change, items: methods),
      }
    },
    Test { parameters, body } => Test {
      parameters: through_parameters(change, items: parameters),
      body: through(change, expression: body),
    },
    Conflict { ours, theirs } => Conflict {
      ours: through_definition(change, definition: ours),
      theirs: through_definition(change, definition: theirs),
    },
    Constant { type_: declared, value } => Constant {
      type_: through(change, expression: declared),
      value: through(change, expression: value),
    },
    Law { type_parameters, parameters, requires_: required, holds_: held, proof } => Law {
      type_parameters: through_type_parameters(change, items: type_parameters),
      parameters: through_parameters(change, items: parameters),
      requires_: through_optional(change, item: required),
      holds_: through(change, expression: held),
      proof: through_optional(change, item: proof),
    },
  }
  Definition { id: definition.id, public: definition.public, form }
}

fn through_type_parameters(
  change: (Node) -> Node,
  items: List[TypeParameter],
) -> List[TypeParameter] {
  mut changed: List[TypeParameter] = []
  for item in items {
    mut changed.push(match change(TypeParameterNode(item)) {
      TypeParameterNode(type_parameter) => type_parameter,
      _ => item,
    })
  }
  changed
}

fn through_parameters(
  change: (Node) -> Node,
  items: List[Parameter],
) -> List[Parameter] {
  mut changed: List[Parameter] = []
  for item in items {
    mut changed.push(match change(ParameterNode(item)) {
      ParameterNode(parameter) => parameter,
      _ => item,
    })
  }
  changed
}

/// `change` applied to an expression; a result of another kind leaves the
/// expression as it was.
pub fn through(change: (Node) -> Node, expression: Expression) -> Expression {
  match change(ExpressionNode(expression)) {
    ExpressionNode(changed) => changed,
    _ => expression,
  }
}

fn through_contracts(
  change: (Node) -> Node,
  items: List[Contract],
) -> List[Contract] {
  mut changed: List[Contract] = []
  for item in items {
    mut changed.push(match change(ContractNode(item)) {
      ContractNode(contract) => contract,
      _ => item,
    })
  }
  changed
}

fn through_optional(
  change: (Node) -> Node,
  item: Option[Expression],
) -> Option[Expression] {
  match item {
    Some(expression) => through(change, expression),
    None => None,
  }
}

fn through_all(
  change: (Node) -> Node,
  items: List[Expression],
) -> List[Expression] {
  mut changed: List[Expression] = []
  for item in items {
    mut changed.push(through(change, expression: item))
  }
  changed
}

fn through_definitions(
  change: (Node) -> Node,
  items: List[Definition],
) -> List[Definition] {
  mut changed: List[Definition] = []
  for item in items {
    mut changed.push(through_definition(change, definition: item))
  }
  changed
}

/// `change` applied to a definition; a result of another kind leaves the
/// definition as it was.
pub fn through_definition(
  change: (Node) -> Node,
  definition: Definition,
) -> Definition {
  match change(DefinitionNode(definition)) {
    DefinitionNode(changed) => changed,
    _ => definition,
  }
}

fn map_expression(
  expression: Expression,
  change: (Node) -> Node,
) -> Expression {
  form := match expression.form {
    Integer { value } => Integer { value },
    Decimal { digits, exponent } => Decimal { digits, exponent },
    Text { value } => Text { value },
    Local { binder } => Local { binder },
    Global { key } => Global { key },
    SelfType => SelfType,
    Call { target, arguments } => {
      changed_target := match target {
        Value { function } => Value {
          function: through(change, expression: function),
        },
        Static { definition, written_as } => Static { definition, written_as },
        Bound { type_parameter, method } => Bound { type_parameter, method },
        Dynamic { method } => Dynamic { method },
      }
      changed := mapped_arguments(change, items: arguments)
      Call { target: changed_target, arguments: changed }
    },
    Lambda { parameters, body } => Lambda {
      parameters: through_parameters(change, items: parameters),
      body: through(change, expression: body),
    },
    Construct { named, value } => Construct {
      named,
      value: through(change, expression: value),
    },
    RecordLiteral { base, fields } => {
      changed_base := through_optional(change, item: base)
      changed := mapped_field_values(change, items: fields)
      RecordLiteral { base: changed_base, fields: changed }
    },
    Tuple { elements } => Tuple {
      elements: through_all(change, items: elements),
    },
    ListLiteral { elements } => ListLiteral {
      elements: through_all(change, items: elements),
    },
    FieldAccess { record, field } => FieldAccess {
      record: through(change, expression: record),
      field,
    },
    TupleElement { tuple, index } => TupleElement {
      tuple: through(change, expression: tuple),
      index,
    },
    Block { statements, result } => {
      changed := mapped_statements(change, items: statements)
      Block { statements: changed, result: through(change, expression: result) }
    },
    If { condition, then, otherwise } => If {
      condition: through(change, expression: condition),
      then: through(change, expression: then),
      otherwise: through(change, expression: otherwise),
    },
    Match { subject, name, arms } => {
      changed_subject := through(change, expression: subject)
      changed_name := through_optional_pattern(change, item: name)
      changed := mapped_arms(change, items: arms)
      Match { subject: changed_subject, name: changed_name, arms: changed }
    },
    Return { value } => Return { value: through(change, expression: value) },
    Break { loops } => Break { loops },
    Continue => Continue,
    And { left, right } => And {
      left: through(change, expression: left),
      right: through(change, expression: right),
    },
    Or { left, right } => Or {
      left: through(change, expression: left),
      right: through(change, expression: right),
    },
    Implies { left, right } => Implies {
      left: through(change, expression: left),
      right: through(change, expression: right),
    },
    Iff { left, right } => Iff {
      left: through(change, expression: left),
      right: through(change, expression: right),
    },
    Not { value } => Not { value: through(change, expression: value) },
    Is { subject, pattern } => Is {
      subject: through(change, expression: subject),
      pattern: through_pattern(change, pattern),
    },
    Scope { body } => Scope { body: through(change, expression: body) },
    Spawn { supervised_, stack, on, task } => Spawn {
      supervised_,
      stack: through_optional(change, item: stack),
      on: through_optional(change, item: on),
      task: through(change, expression: task),
    },
    Await { tasks } => Await { tasks: through(change, expression: tasks) },
    Select { arms } => {
      changed := mapped_select_arms(change, items: arms)
      Select { arms: changed }
    },
    Race { arms } => {
      changed := mapped_race_arms(change, items: arms)
      Race { arms: changed }
    },
    Arena { body } => Arena { body: through(change, expression: body) },
    Frozen { value, binding, body } => Frozen {
      value: through(change, expression: value),
      binding: through_pattern(change, pattern: binding),
      body: through(change, expression: body),
    },
    Move { value } => Move { value: through(change, expression: value) },
    It => It,
    SelfValue => SelfValue,
    Mock { mocked, behaviour } => Mock {
      mocked: through(change, expression: mocked),
      behaviour,
    },
    Old { value } => Old { value: through(change, expression: value) },
    Comptime { value } => Comptime {
      value: through(change, expression: value),
    },
    RecordType { fields, open } => {
      changed := mapped_fields(change, items: fields)
      RecordType { fields: changed, open }
    },
    TupleType { elements } => TupleType {
      elements: through_all(change, items: elements),
    },
    Named { id, inner } => Named {
      id,
      inner: through(change, expression: inner),
    },
    Atom { id } => Atom { id },
    SumType { members } => SumType {
      members: through_all(change, items: members),
    },
    FunctionType { parameters, result } => FunctionType {
      parameters: through_parameters(change, items: parameters),
      result: through(change, expression: result),
    },
    Refinement { base, predicate } => Refinement {
      base: through(change, expression: base),
      predicate: through(change, expression: predicate),
    },
    TypeApplication { generic, arguments } => TypeApplication {
      generic: through(change, expression: generic),
      arguments: through_all(change, items: arguments),
    },
    Hole { choices } => Hole { choices: through_all(change, items: choices) },
  }
  Expression { type_: expression.type_, form }
}

fn through_optional_pattern(
  change: (Node) -> Node,
  item: Option[Pattern],
) -> Option[Pattern] {
  match item {
    Some(pattern) => through_pattern(change, pattern),
    None => None,
  }
}

/// `change` applied to a pattern; a result of another kind leaves the pattern
/// as it was.
pub fn through_pattern(change: (Node) -> Node, pattern: Pattern) -> Pattern {
  match change(PatternNode(pattern)) {
    PatternNode(changed) => changed,
    _ => pattern,
  }
}

fn map_pattern(pattern: Pattern, change: (Node) -> Node) -> Pattern {
  form := match pattern.form {
    Wildcard => Wildcard,
    Binding { mutable } => Binding { mutable },
    LiteralPattern { value } => LiteralPattern {
      value: through(change, expression: value),
    },
    NamedPattern { named, inner } => NamedPattern {
      named,
      inner: through_pattern(change, pattern: inner),
    },
    RecordPattern { fields, rest } => {
      changed := mapped_field_patterns(change, items: fields)
      RecordPattern { fields: changed, rest }
    },
    ListPattern { elements, rest } => ListPattern {
      elements: through_patterns(change, items: elements),
      rest: through_optional_pattern(change, item: rest),
    },
    TuplePattern { elements } => TuplePattern {
      elements: through_patterns(change, items: elements),
    },
    TypeTest { tested, binding } => TypeTest {
      tested: through(change, expression: tested),
      binding: through_optional_pattern(change, item: binding),
    },
    Alternatives { patterns: alternatives } => Alternatives {
      patterns: through_patterns(change, items: alternatives),
    },
  }
  Pattern { type_: pattern.type_, form }
}

fn through_patterns(
  change: (Node) -> Node,
  items: List[Pattern],
) -> List[Pattern] {
  mut changed: List[Pattern] = []
  for item in items {
    mut changed.push(through_pattern(change, pattern: item))
  }
  changed
}

fn map_statement(statement: Statement, change: (Node) -> Node) -> Statement {
  match statement {
    Bind { pattern, value } => Bind {
      pattern: through_pattern(change, pattern),
      value: through(change, expression: value),
    },
    Assign { place, value } => Assign {
      place: through(change, expression: place),
      value: through(change, expression: value),
    },
    While { condition, invariants, decreases_: decreasing, body } => While {
      condition: through(change, expression: condition),
      invariants: through_all(change, items: invariants),
      decreases_: through_all(change, items: decreasing),
      body: through(change, expression: body),
    },
    For { pattern, iterable, invariants, decreases_: decreasing, unrolled, body } => For {
      pattern: through_pattern(change, pattern),
      iterable: through(change, expression: iterable),
      invariants: through_all(change, items: invariants),
      decreases_: through_all(change, items: decreasing),
      unrolled,
      body: through(change, expression: body),
    },
    Assert { condition, proof } => Assert {
      condition: through(change, expression: condition),
      proof: through_optional(change, item: proof),
    },
    Debug { value } => Debug { value: through(change, expression: value) },
    Evaluate { value } => Evaluate {
      value: through(change, expression: value),
    },
    Simplify { laws, once_ } => Simplify {
      laws: through_all(change, items: laws),
      once_,
    },
    Fact { law_: used } => Fact { law_: through(change, expression: used) },
    Unfold { functions } => Unfold { functions },
    Witness { value } => Witness { value: through(change, expression: value) },
    Assume { condition } => Assume {
      condition: through_optional(change, item: condition),
    },
    Lemma { condition, proof } => Lemma {
      condition: through(change, expression: condition),
      proof: through(change, expression: proof),
    },
    Calc { first, steps } => {
      changed_first := through(change, expression: first)
      changed := mapped_calc_steps(change, items: steps)
      Calc { first: changed_first, steps: changed }
    },
    Decide { procedure } => Decide { procedure },
  }
}

/// `change` applied to a node when that keeps the node's kind, the node itself otherwise: what `map_children` does to each child.
fn kept(change: (Node) -> Node, node: Node) -> Node {
  if kind(change(node)) == kind(node) {
    change(node)
  } else {
    node
  }
}

law through_kept(change: (Node) -> Node, expression: Expression)
  holds ExpressionNode(through(change, expression))
    == kept(change, node: ExpressionNode(expression))
  by {
    match change(ExpressionNode(expression)) {
      _ => simplify,
    }
  }

/// Where every node keeps its kind, `kept` is the change itself.
law map_kept_agrees(nodes: List[Node], change: (Node) -> Node)
  requires nodes.all(child -> kind(change(child)) == kind(child))
  holds [kept(change, node: child) for child in nodes] == nodes.map(change)
  by {
    match nodes {
      [] => compute,
      [head, ..rest] => {
        map_kept_agrees(nodes: rest, change)
        simplify
      },
    }
  }

/// Mapping over two lists joined is mapping over each.
law map_append(left, right: List[Node], change: (Node) -> Node)
  holds (left + right).map(change) == left.map(change) + right.map(change)
  by {
    match left {
      [] => compute,
      [head, ..rest] => {
        map_append(left: rest, right, change)
        simplify
      },
    }
  }

law through_pattern_kept(change: (Node) -> Node, pattern: Pattern)
  holds PatternNode(through_pattern(change, pattern))
    == kept(change, node: PatternNode(pattern))
  by {
    match change(PatternNode(pattern)) {
      _ => simplify,
    }
  }

law through_definition_kept(change: (Node) -> Node, definition: Definition)
  holds DefinitionNode(through_definition(change, definition))
    == kept(change, node: DefinitionNode(definition))
  by {
    match change(DefinitionNode(definition)) {
      _ => simplify,
    }
  }

law optional_kept(change: (Node) -> Node, item: Option[Expression])
  holds optional(through_optional(change, item))
    == [kept(change, node: child) for child in optional(item)]
  by {
    match item {
      _ => simplify by through_kept,
    }
  }

law optional_pattern_kept(change: (Node) -> Node, item: Option[Pattern])
  holds optional_pattern(through_optional_pattern(change, item))
    == [kept(change, node: child) for child in optional_pattern(item)]
  by {
    match item {
      _ => simplify by through_pattern_kept,
    }
  }

/// Each list helper of `map_children` against its list of children.
law expressions_kept(change: (Node) -> Node, items: List[Expression])
  holds expressions(through_all(change, items))
    == [kept(change, node: child) for child in expressions(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        expressions_kept(change, items: rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law type_parameters_kept(change: (Node) -> Node, items: List[TypeParameter])
  holds type_parameters_of(through_type_parameters(change, items))
    == [kept(change, node: child) for child in type_parameters_of(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        type_parameters_kept(change, items: rest)
        match change(TypeParameterNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law parameters_kept(change: (Node) -> Node, items: List[Parameter])
  holds parameters_of(through_parameters(change, items))
    == [kept(change, node: child) for child in parameters_of(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        parameters_kept(change, items: rest)
        match change(ParameterNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law contracts_kept(change: (Node) -> Node, items: List[Contract])
  holds contracts_of(through_contracts(change, items))
    == [kept(change, node: child) for child in contracts_of(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        contracts_kept(change, items: rest)
        match change(ContractNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law definitions_kept(change: (Node) -> Node, items: List[Definition])
  holds definitions_of(through_definitions(change, items))
    == [kept(change, node: child) for child in definitions_of(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        definitions_kept(change, items: rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law patterns_kept(change: (Node) -> Node, items: List[Pattern])
  holds patterns(through_patterns(change, items))
    == [kept(change, node: child) for child in patterns(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        patterns_kept(change, items: rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law model_declarations_kept(
  change: (Node) -> Node,
  items: List[ModelDeclaration],
)
  holds model_declaration_nodes(mapped_model_declarations(change, items))
    == [kept(change, node: child) for child in model_declaration_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        model_declarations_kept(change, items: rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law model_values_kept(change: (Node) -> Node, items: List[ModelValue])
  holds model_value_nodes(mapped_model_values(change, items))
    == [kept(change, node: child) for child in model_value_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        model_values_kept(change, items: rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law law_proofs_kept(change: (Node) -> Node, items: List[LawProof])
  holds law_proof_nodes(mapped_law_proofs(change, items))
    == [kept(change, node: child) for child in law_proof_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        law_proofs_kept(change, items: rest)
        match head.proof {
          _ => simplify by through_kept,
        }
      },
    }
  }

law arguments_kept(change: (Node) -> Node, items: List[Argument])
  holds argument_nodes(mapped_arguments(change, items))
    == [kept(change, node: child) for child in argument_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        arguments_kept(change, items: rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law field_values_kept(change: (Node) -> Node, items: List[FieldValue])
  holds field_value_nodes(mapped_field_values(change, items))
    == [kept(change, node: child) for child in field_value_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        field_values_kept(change, items: rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law statements_kept(change: (Node) -> Node, items: List[Statement])
  holds statement_nodes(mapped_statements(change, items))
    == [kept(change, node: child) for child in statement_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        statements_kept(change, items: rest)
        match change(StatementNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law arms_kept(change: (Node) -> Node, items: List[Arm])
  holds arm_nodes(mapped_arms(change, items))
    == [kept(change, node: child) for child in arm_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        arms_kept(change, items: rest)
        match change(ArmNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law select_arms_kept(change: (Node) -> Node, items: List[SelectArm])
  holds select_arm_nodes(mapped_select_arms(change, items))
    == [kept(change, node: child) for child in select_arm_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        select_arms_kept(change, items: rest)
        match change(SelectArmNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law race_arms_kept(change: (Node) -> Node, items: List[RaceArm])
  holds race_arm_nodes(mapped_race_arms(change, items))
    == [kept(change, node: child) for child in race_arm_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        race_arms_kept(change, items: rest)
        match change(RaceArmNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law fields_kept(change: (Node) -> Node, items: List[Field])
  holds field_nodes(mapped_fields(change, items))
    == [kept(change, node: child) for child in field_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        fields_kept(change, items: rest)
        match change(FieldNode(head)) {
          _ => simplify,
        }
      },
    }
  }

law field_patterns_kept(change: (Node) -> Node, items: List[FieldPattern])
  holds field_pattern_nodes(mapped_field_patterns(change, items))
    == [kept(change, node: child) for child in field_pattern_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        field_patterns_kept(change, items: rest)
        simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, map_append
      },
    }
  }

law calc_steps_kept(change: (Node) -> Node, items: List[CalcStep])
  holds calc_step_nodes(mapped_calc_steps(change, items))
    == [kept(change, node: child) for child in calc_step_nodes(items)]
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        calc_steps_kept(change, items: rest)
        match head.proof {
          _ => simplify by through_kept,
        }
      },
    }
  }

/// The children of a definition with its children changed are its children, each kept or changed.
law definition_children_kept(change: (Node) -> Node, definition: Definition)
  holds definition_children(map_definition(definition, change))
    == [kept(change, node: child) for child in definition_children(definition)]
  by {
    match definition {
      { form, .. } => {
        match form {
          _ => simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append,
        }
      },
    }
  }

law expression_children_kept(change: (Node) -> Node, expression: Expression)
  holds expression_children(map_expression(expression, change))
    == [kept(change, node: child) for child in expression_children(expression)]
  by {
    match expression {
      { form, .. } => {
        match form {
          Call { target, arguments } => {
            match target {
              _ => simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append,
            }
          },
          _ => simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append,
        }
      },
    }
  }

law pattern_children_kept(change: (Node) -> Node, pattern: Pattern)
  holds pattern_children(map_pattern(pattern, change))
    == [kept(change, node: child) for child in pattern_children(pattern)]
  by {
    match pattern {
      { form, .. } => {
        match form {
          _ => simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append,
        }
      },
    }
  }

law statement_children_kept(change: (Node) -> Node, statement: Statement)
  holds statement_children(map_statement(statement, change))
    == [kept(change, node: child) for child in statement_children(statement)]
  by {
    match statement {
      _ => simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append,
    }
  }

/// A node's children after `map_children` are its children, each kept or changed: `map_children_maps` for any change.
law children_map_kept(change: (Node) -> Node, node: Node)
  holds children(map_children(node, change))
    == [kept(change, node: child) for child in children(node)]
  by {
    match node {
      DefinitionNode(definition) => simplify by definition_children_kept,
      ExpressionNode(expression) => simplify by expression_children_kept,
      PatternNode(pattern) => simplify by pattern_children_kept,
      StatementNode(statement) => simplify by statement_children_kept,
      ContractNode(contract) => {
        match contract {
          { form, .. } => {
            match form {
              _ => simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append,
            }
          },
        }
      },
      _ => simplify by through_kept, through_pattern_kept, through_definition_kept, optional_kept, optional_pattern_kept, expressions_kept, type_parameters_kept, parameters_kept, contracts_kept, definitions_kept, patterns_kept, model_declarations_kept, model_values_kept, law_proofs_kept, arguments_kept, field_values_kept, statements_kept, arms_kept, select_arms_kept, race_arms_kept, fields_kept, field_patterns_kept, calc_steps_kept, map_append,
    }
  }

/// SPEC.md 3.1 `map_children_maps`, for a change that keeps each child's
/// kind.
law map_children_maps(node: Node, change: (Node) -> Node)
  requires children(node).all(child -> kind(change(child)) == kind(child))
  holds children(map_children(node, change)) == children(node).map(change)
  by {
    children_map_kept(change, node)
    map_kept_agrees(nodes: children(node), change)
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
    ParameterNode(parameter) => [ExpressionNode(parameter.type_)]
      + optional(parameter.default),
    TypeParameterNode(type_parameter) => [ExpressionNode(type_parameter.type_)]
      + expressions(type_parameter.bounds)
      + optional(type_parameter.default),
    FieldNode(field) => [ExpressionNode(field.type_)] + optional(field.default),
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
    Function { type_parameters, parameters, result, contracts, body } => type_parameters_of(
      type_parameters,
    )
      + parameters_of(parameters)
      + [ExpressionNode(result)]
      + contracts_of(contracts)
      + optional(body),
    Extern { parameters, result, contracts, .. } => parameters_of(parameters)
      + [ExpressionNode(result)]
      + contracts_of(contracts),
    TypeDefinition { type_parameters, value, .. } => type_parameters_of(
      type_parameters,
    )
      + [ExpressionNode(value)],
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => type_parameters_of(
      type_parameters,
    )
      + expressions(supertraits)
      + model_declaration_nodes(models)
      + contracts_of(contracts)
      + definitions_of(laws)
      + definitions_of(methods),
    Impl { type_parameters, trait_: implemented, target, models, laws, methods, .. } => type_parameters_of(
      type_parameters,
    )
      + optional(implemented)
      + [ExpressionNode(target)]
      + model_value_nodes(models)
      + law_proof_nodes(laws)
      + definitions_of(methods),
    Test { parameters, body } => parameters_of(parameters)
      + [ExpressionNode(body)],
    Conflict { ours, theirs } => [DefinitionNode(ours), DefinitionNode(theirs)],
    Constant { type_: declared, value } => [
      ExpressionNode(declared),
      ExpressionNode(value),
    ],
    Law { type_parameters, parameters, requires_: required, holds_: held, proof } => type_parameters_of(
      type_parameters,
    )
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
    mut nodes.push(ExpressionNode(item.type_))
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
    [first, ..rest] => [ExpressionNode(first.value)]
      + optional(first.proof)
      + calc_step_nodes(rest),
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
      Value { function } => [ExpressionNode(function)]
        + argument_nodes(arguments),
      Static { .. } => argument_nodes(arguments),
      Bound { .. } => argument_nodes(arguments),
      Dynamic { .. } => argument_nodes(arguments),
    },
    Lambda { parameters, body } => parameters_of(parameters)
      + [ExpressionNode(body)],
    Construct { value, .. } => [ExpressionNode(value)],
    RecordLiteral { base, fields } => optional(base)
      + field_value_nodes(fields),
    Tuple { elements } => expressions(elements),
    ListLiteral { elements } => expressions(elements),
    FieldAccess { record, .. } => [ExpressionNode(record)],
    TupleElement { tuple, .. } => [ExpressionNode(tuple)],
    Block { statements, result } => statement_nodes(statements)
      + [ExpressionNode(result)],
    If { condition, then, otherwise } => [
      ExpressionNode(condition),
      ExpressionNode(then),
      ExpressionNode(otherwise),
    ],
    Match { subject, name, arms } => [ExpressionNode(subject)]
      + optional_pattern(name)
      + arm_nodes(arms),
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
    Spawn { stack, on, task, .. } => optional(stack)
      + optional(on)
      + [ExpressionNode(task)],
    Await { tasks } => [ExpressionNode(tasks)],
    Select { arms } => select_arm_nodes(arms),
    Race { arms } => race_arm_nodes(arms),
    Arena { body } => [ExpressionNode(body)],
    Frozen { value, binding, body } => [
      ExpressionNode(value),
      PatternNode(binding),
      ExpressionNode(body),
    ],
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
    FunctionType { parameters, result } => parameters_of(parameters)
      + [ExpressionNode(result)],
    Refinement { base, predicate } => [
      ExpressionNode(base),
      ExpressionNode(predicate),
    ],
    TypeApplication { generic, arguments } => [ExpressionNode(generic)]
      + expressions(arguments),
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
    ListPattern { elements, rest } => patterns(elements)
      + optional_pattern(rest),
    TuplePattern { elements } => patterns(elements),
    TypeTest { tested, binding } => [ExpressionNode(tested)]
      + optional_pattern(binding),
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
    While { condition, invariants, decreases_: decreasing, body } => [
      ExpressionNode(condition),
    ]
      + expressions(invariants)
      + expressions(decreasing)
      + [ExpressionNode(body)],
    For { pattern, iterable, invariants, decreases_: decreasing, body, .. } => [
      PatternNode(pattern),
      ExpressionNode(iterable),
    ]
      + expressions(invariants)
      + expressions(decreasing)
      + [ExpressionNode(body)],
    Assert { condition, proof } => [ExpressionNode(condition)]
      + optional(proof),
    Debug { value } => [ExpressionNode(value)],
    Evaluate { value } => [ExpressionNode(value)],
    Simplify { laws, .. } => expressions(laws),
    Fact { law_: used } => [ExpressionNode(used)],
    Unfold { .. } => [],
    Witness { value } => [ExpressionNode(value)],
    Assume { condition } => optional(condition),
    Lemma { condition, proof } => [
      ExpressionNode(condition),
      ExpressionNode(proof),
    ],
    Calc { first, steps } => [ExpressionNode(first)] + calc_step_nodes(steps),
    Decide { .. } => [],
  }
}

/// The kind of a node, as a number: two nodes of one kind have the same.
pub fn kind(_node: Node) -> Int where 0 <= it <= 10 {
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
law children_smaller(node, child: Node)
  requires children(node).contains(child)
  holds size(child) < size(node)

/// The number of nodes in `node`: itself and everything below it.
pub fn size(_node: Node) -> Int where it >= 1 {
  mut total := 1
  for child in children(_node) {
    total += size(child)
  }
  total
}

/// `change` applied to what each item of a list holds.
fn mapped_model_declarations(
  change: (Node) -> Node,
  items: List[ModelDeclaration],
) -> List[ModelDeclaration] {
  mut changed: List[ModelDeclaration] = []
  for model_declaration in items {
    mut changed.push(
      ModelDeclaration {
        id: model_declaration.id,
        type_: through(change, expression: model_declaration.type_),
      },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_model_values(
  change: (Node) -> Node,
  items: List[ModelValue],
) -> List[ModelValue] {
  mut changed: List[ModelValue] = []
  for model_value in items {
    mut changed.push(
      ModelValue {
        model: model_value.model,
        value: through(change, expression: model_value.value),
      },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_law_proofs(
  change: (Node) -> Node,
  items: List[LawProof],
) -> List[LawProof] {
  mut changed: List[LawProof] = []
  for law_proof in items {
    mut changed.push(
      LawProof {
        law_: law_proof.law_,
        proof: through_optional(change, item: law_proof.proof),
      },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_arguments(
  change: (Node) -> Node,
  items: List[Argument],
) -> List[Argument] {
  mut changed: List[Argument] = []
  for argument in items {
    mut changed.push(
      Argument {
        parameter: argument.parameter,
        value: through(change, expression: argument.value),
      },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_field_values(
  change: (Node) -> Node,
  items: List[FieldValue],
) -> List[FieldValue] {
  mut changed: List[FieldValue] = []
  for field_value in items {
    mut changed.push(
      FieldValue {
        field: field_value.field,
        value: through(change, expression: field_value.value),
      },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_statements(
  change: (Node) -> Node,
  items: List[Statement],
) -> List[Statement] {
  mut changed: List[Statement] = []
  for statement in items {
    mut changed.push(match change(StatementNode(statement)) {
      StatementNode(changed_statement) => changed_statement,
      _ => statement,
    })
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_arms(change: (Node) -> Node, items: List[Arm]) -> List[Arm] {
  mut changed: List[Arm] = []
  for arm in items {
    mut changed.push(match change(ArmNode(arm)) {
      ArmNode(changed_arm) => changed_arm,
      _ => arm,
    })
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_select_arms(
  change: (Node) -> Node,
  items: List[SelectArm],
) -> List[SelectArm] {
  mut changed: List[SelectArm] = []
  for arm in items {
    mut changed.push(match change(SelectArmNode(arm)) {
      SelectArmNode(changed_arm) => changed_arm,
      _ => arm,
    })
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_race_arms(
  change: (Node) -> Node,
  items: List[RaceArm],
) -> List[RaceArm] {
  mut changed: List[RaceArm] = []
  for arm in items {
    mut changed.push(match change(RaceArmNode(arm)) {
      RaceArmNode(changed_arm) => changed_arm,
      _ => arm,
    })
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_fields(change: (Node) -> Node, items: List[Field]) -> List[Field] {
  mut changed: List[Field] = []
  for field in items {
    mut changed.push(match change(FieldNode(field)) {
      FieldNode(changed_field) => changed_field,
      _ => field,
    })
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_field_patterns(
  change: (Node) -> Node,
  items: List[FieldPattern],
) -> List[FieldPattern] {
  mut changed: List[FieldPattern] = []
  for field_pattern in items {
    mut changed.push(
      FieldPattern {
        field: field_pattern.field,
        pattern: through_pattern(change, pattern: field_pattern.pattern),
      },
    )
  }
  changed
}

/// `change` applied to what each item of a list holds.
fn mapped_calc_steps(
  change: (Node) -> Node,
  items: List[CalcStep],
) -> List[CalcStep] {
  mut changed: List[CalcStep] = []
  for step in items {
    mut changed.push(
      CalcStep {
        relation: step.relation,
        value: through(change, expression: step.value),
        proof: through_optional(change, item: step.proof),
      },
    )
  }
  changed
}
