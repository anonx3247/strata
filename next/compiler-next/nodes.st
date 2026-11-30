//! What the binary format reads off a node of `walk`: its children with
//! each body left out, a definition's bodies, and a node's ids, keys and
//! type (SPEC.md sections 3.1 and 4.4).

use tree.{
  Definition,
  DefinitionForm,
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
  PatternForm,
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
  ContractForm,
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
  Module,
}

use walk.{
  Node,
  DefinitionNode,
  ExpressionNode,
  PatternNode,
  StatementNode,
  ParameterNode,
  TypeParameterNode,
  FieldNode,
  ArmNode,
  SelectArmNode,
  RaceArmNode,
  ContractNode,
  children,
}

/// The ids a node declares, in the order of its fields.
pub fn declared_ids(_node: Node) -> List[Id] {
  match _node {
    DefinitionNode(definition) => match definition.form {
      Trait { models, .. } => {
        mut ids: List[Id] = [definition.id]
        for model in models {
          mut ids.push(model.id)
        }
        ids
      },
      _ => [definition.id],
    },
    ExpressionNode(expression) => match expression.form {
      Named { id, .. } => [id],
      Atom { id } => [id],
      _ => [],
    },
    ParameterNode(parameter) => match parameter.id {
      Some(id) => [id],
      None => [],
    },
    FieldNode(field) => [field.id],
    _ => [],
  }
}

/// The keys a node's own fields hold, in the order of its fields.
pub fn own_keys(_node: Node) -> List[Key] {
  mut keys: List[Key] = []
  match _node {
    DefinitionNode(definition) => match definition.form {
      Impl { models, laws, derived, .. } => {
        for model in models {
          mut keys.push(model.model)
        }
        for stated in laws {
          mut keys.push(stated._law)
        }
        match derived {
          Some(key) => mut keys.push(key),
          None => (),
        }
      },
      _ => (),
    },
    ExpressionNode(expression) => match expression.form {
      Global { key } => mut keys.push(key),
      Call { target, arguments } => {
        match target {
          Static { definition, written_as } => {
            mut keys.push(definition)
            match written_as {
              Some(key) => mut keys.push(key),
              None => (),
            }
          },
          Bound { method, .. } => mut keys.push(method),
          Dynamic { method } => mut keys.push(method),
          Value { .. } => (),
        }
        for argument in arguments {
          mut keys.push(argument.parameter)
        }
      },
      Construct { named, .. } => mut keys.push(named),
      RecordLiteral { fields, .. } => {
        for field in fields {
          mut keys.push(field.field)
        }
      },
      FieldAccess { field, .. } => mut keys.push(field),
      _ => (),
    },
    StatementNode(statement) => match statement {
      Unfold { functions } => {
        for function in functions {
          mut keys.push(function)
        }
      },
      Calc { steps, .. } => {
        for step in steps {
          mut keys.push(step.relation)
        }
      },
      _ => (),
    },
    PatternNode(pattern) => match pattern.form {
      NamedPattern { named, .. } => mut keys.push(named),
      RecordPattern { fields, .. } => {
        for field in fields {
          mut keys.push(field.field)
        }
      },
      _ => (),
    },
    _ => (),
  }
  keys
}

/// Whether a type refers to a node of a definition, in its own nodes or in
/// their types: such a type is stored with that definition.
pub fn is_local_type(_stored: Expression) -> Bool {
  refers_to_nodes(ExpressionNode(_stored))
}

/// Whether a node, one below it, or one of their types names a node by index.
fn refers_to_nodes(_node: Node) -> Bool {
  if names_a_node(_node) {
    return true
  }
  match stored_type(_node) {
    Some(stored) => if refers_to_nodes(ExpressionNode(stored)) {
      return true
    },
    None => (),
  }
  for child in interface_children(_node) {
    if refers_to_nodes(child) {
      return true
    }
  }
  false
}

/// Whether a node refers to another node of its definition by index.
pub fn names_a_node(_node: Node) -> Bool {
  match _node {
    ExpressionNode(expression) => match expression.form {
      Local { .. } => true,
      Call { target, .. } => target is (Bound { .. }),
      _ => false,
    },
    _ => false,
  }
}

/// The type stored in a node's `typed` field: an expression's or a
/// pattern's, when it has one.
pub fn stored_type(_node: Node) -> Option[Expression] {
  match _node {
    ExpressionNode(expression) => expression._type,
    PatternNode(pattern) => pattern._type,
    _ => None,
  }
}

/// A node's children in the order of section 3.1, each body left out: the
/// order nodes are numbered and written in. `walk.children` but for a
/// definition, whose bodies are numbered after its other nodes.
pub fn interface_children(_node: Node) -> List[Node] {
  match _node {
    DefinitionNode(definition) => definition_children(definition),
    _ => children(_node),
  }
}

/// A definition's children, its bodies left out.
fn definition_children(_definition: Definition) -> List[Node] {
  mut nodes: List[Node] = []
  match _definition.form {
    Function { type_parameters, parameters, result, contracts, .. } => {
      add_type_parameters(mut nodes, type_parameters)
      add_parameters(mut nodes, parameters)
      mut nodes.push(ExpressionNode(result))
      add_contracts(mut nodes, contracts)
    },
    Extern { parameters, result, contracts, .. } => {
      add_parameters(mut nodes, parameters)
      mut nodes.push(ExpressionNode(result))
      add_contracts(mut nodes, contracts)
    },
    TypeDefinition { type_parameters, value, .. } => {
      add_type_parameters(mut nodes, type_parameters)
      mut nodes.push(ExpressionNode(value))
    },
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      add_type_parameters(mut nodes, type_parameters)
      add_expressions(mut nodes, supertraits)
      for model in models {
        mut nodes.push(ExpressionNode(model._type))
      }
      add_contracts(mut nodes, contracts)
      add_definitions(mut nodes, laws)
      add_definitions(mut nodes, methods)
    },
    Impl { type_parameters, _trait: implemented, target, models, methods, .. } => {
      add_type_parameters(mut nodes, type_parameters)
      add_optional(mut nodes, implemented)
      mut nodes.push(ExpressionNode(target))
      for model in models {
        mut nodes.push(ExpressionNode(model.value))
      }
      add_definitions(mut nodes, methods)
    },
    Test { parameters, .. } => add_parameters(mut nodes, parameters),
    Conflict { ours, theirs } => {
      mut nodes.push(DefinitionNode(ours))
      mut nodes.push(DefinitionNode(theirs))
    },
    Constant { _type: declared, value } => {
      mut nodes.push(ExpressionNode(declared))
      mut nodes.push(ExpressionNode(value))
    },
    Law { type_parameters, parameters, _requires: required, _holds: held, .. } => {
      add_type_parameters(mut nodes, type_parameters)
      add_parameters(mut nodes, parameters)
      add_optional(mut nodes, required)
      mut nodes.push(ExpressionNode(held))
    },
  }
  nodes
}

/// Adds each type parameter as a node.
fn add_type_parameters(mut _nodes: List[Node], _parameters: List[TypeParameter]) {
  for parameter in _parameters {
    mut _nodes.push(TypeParameterNode(parameter))
  }
}

/// Adds each parameter as a node.
fn add_parameters(mut _nodes: List[Node], _parameters: List[Parameter]) {
  for parameter in _parameters {
    mut _nodes.push(ParameterNode(parameter))
  }
}

/// Adds each contract as a node.
fn add_contracts(mut _nodes: List[Node], _contracts: List[Contract]) {
  for contract in _contracts {
    mut _nodes.push(ContractNode(contract))
  }
}

/// Adds each expression as a node.
fn add_expressions(mut _nodes: List[Node], _expressions: List[Expression]) {
  for expression in _expressions {
    mut _nodes.push(ExpressionNode(expression))
  }
}

/// Adds each definition as a node.
fn add_definitions(mut _nodes: List[Node], _definitions: List[Definition]) {
  for definition in _definitions {
    mut _nodes.push(DefinitionNode(definition))
  }
}

/// Adds an expression that may be absent.
fn add_optional(mut _nodes: List[Node], _expression: Option[Expression]) {
  match _expression {
    Some(present) => mut _nodes.push(ExpressionNode(present)),
    None => (),
  }
}

/// The number of nodes of a definition: its interface's, then its bodies'.
pub fn definition_node_count(_definition: Definition) -> Int where it >= 1 {
  mut count := node_count(DefinitionNode(_definition))
  for body in bodies(_definition) {
    count += node_count(ExpressionNode(body))
  }
  count
}

/// The number of nodes at and below a node, bodies and types left out.
pub fn node_count(_node: Node) -> Int where it >= 1 {
  mut count := 1
  for child in interface_children(_node) {
    count += node_count(child)
  }
  count
}

/// A definition's bodies, in the order of the functions that have them:
/// a function's or a test's body, a law's proof, an impl's proofs of its
/// trait's laws.
pub fn bodies(_definition: Definition) -> List[Expression] {
  mut found: List[Expression] = []
  add_bodies(mut found, _definition)
  found
}

/// Adds a definition's bodies to `found`.
fn add_bodies(mut _found: List[Expression], _definition: Definition) {
  match _definition.form {
    Function { body, .. } => add_body(mut _found, body),
    Test { body, .. } => mut _found.push(body),
    Law { proof, .. } => add_body(mut _found, proof),
    Trait { laws, methods, .. } => {
      for stated in laws {
        add_bodies(mut _found, stated)
      }
      for method in methods {
        add_bodies(mut _found, method)
      }
    },
    Impl { laws, methods, .. } => {
      for stated in laws {
        add_body(mut _found, stated.proof)
      }
      for method in methods {
        add_bodies(mut _found, method)
      }
    },
    Conflict { ours, theirs } => {
      add_bodies(mut _found, ours)
      add_bodies(mut _found, theirs)
    },
    Extern { .. } => (),
    TypeDefinition { .. } => (),
    Constant { .. } => (),
  }
}

/// Adds a body that may be absent.
fn add_body(mut _found: List[Expression], _body: Option[Expression]) {
  match _body {
    Some(present) => mut _found.push(present),
    None => (),
  }
}
