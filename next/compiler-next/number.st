//! Node indices (SPEC.md 3.1): a definition's nodes in postorder, bodies last, found through `walk.children`.

use tree.{
  Definition,
  DefinitionForm,
  Function,
  Test,
  Law,
  Impl,
  LawProof,
  Expression,
  Id,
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

/// The number of nodes of a definition.
pub fn node_count(_definition: Definition) -> Int {
  len(nodes(_definition))
}

/// A definition's nodes, each at its index: the definition with every body
/// left out, in postorder, ending with the definition itself; then each body,
/// in postorder, in the order of the functions that have them.
pub fn nodes(_definition: Definition) -> List[Node] {
  mut ordered: List[Node] = []
  mut bodies: List[Expression] = []
  collect(DefinitionNode(_definition), mut ordered, mut bodies)
  for body in bodies {
    mut none: List[Expression] = []
    collect(ExpressionNode(body), mut ordered, mut none)
  }
  ordered
}

/// Appends the nodes below `node` and then `node`, in postorder, to
/// `ordered`. Each body is left out and appended to `bodies`.
fn collect(_node: Node, mut _ordered: List[Node], mut _bodies: List[Expression]) {
  match _node {
    DefinitionNode(definition) => {
      for child in interface_children(definition, mut _bodies) {
        collect(child, mut _ordered, mut _bodies)
      }
    },
    _ => {
      for child in children(_node) {
        collect(child, mut _ordered, mut _bodies)
      }
    },
  }
  mut _ordered.push(_node)
}

/// A definition's children with each body left out, and those bodies in
/// order. A body is a function's or a test's `body`, a law's proof, and an
/// impl's proof of a law (SPEC.md 4.4).
fn interface_children(
  _definition: Definition,
  mut _bodies: List[Expression],
) -> List[Node] {
  match _definition.form {
    Function { type_parameters, parameters, result, contracts, body } => {
      match body {
        Some(expression) => mut _bodies.push(expression),
        None => (),
      }
      children(DefinitionNode(Definition {
        id: _definition.id,
        public: _definition.public,
        form: Function {
          type_parameters,
          parameters,
          result,
          contracts,
          body: None,
        },
      }))
    },
    Test { parameters, body } => {
      mut _bodies.push(body)
      mut kept: List[Node] = []
      for parameter in parameters {
        mut kept.push(ParameterNode(parameter))
      }
      kept
    },
    Law { type_parameters, parameters, _requires: required, _holds: held, proof } => {
      match proof {
        Some(expression) => mut _bodies.push(expression),
        None => (),
      }
      children(DefinitionNode(Definition {
        id: _definition.id,
        public: _definition.public,
        form: Law {
          type_parameters,
          parameters,
          _requires: required,
          _holds: held,
          proof: None,
        },
      }))
    },
    Impl { type_parameters, _trait: implemented, target, models, laws, derived, methods } => {
      mut unproven: List[LawProof] = []
      for stated in laws {
        match stated.proof {
          Some(expression) => mut _bodies.push(expression),
          None => (),
        }
        mut unproven.push(
          LawProof { _law: stated._law, proof: None },
        )
      }
      children(DefinitionNode(Definition {
        id: _definition.id,
        public: _definition.public,
        form: Impl {
          type_parameters,
          _trait: implemented,
          target,
          models,
          laws: unproven,
          derived,
          methods,
        },
      }))
    },
    _ => children(DefinitionNode(_definition)),
  }
}

/// The index of the definition's own node: the last of its interface.
pub fn own_index(_definition: Definition) -> Int {
  mut ordered: List[Node] = []
  mut bodies: List[Expression] = []
  collect(DefinitionNode(_definition), mut ordered, mut bodies)
  len(ordered) - 1
}

/// The indices of a definition's type parameters, in the order of the nodes.
pub fn type_parameter_indices(_ordered: List[Node]) -> List[Int] {
  mut indices: List[Int] = []
  mut index := 0
  for node in _ordered {
    match node {
      TypeParameterNode(_) => mut indices.push(index),
      _ => (),
    }
    index += 1
  }
  indices
}

/// The index of each parameter that has an id, by that id.
pub fn parameter_indices(_ordered: List[Node]) -> Dict[Id, Int] {
  mut indices: Dict[Id, Int] = Dict {}
  mut index := 0
  for node in _ordered {
    match node {
      ParameterNode(parameter) => match parameter.id {
        Some(id) => mut indices.insert(id, index),
        None => (),
      },
      _ => (),
    }
    index += 1
  }
  indices
}
