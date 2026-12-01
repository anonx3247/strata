//! Where the parts of a definition sit among its nodes (SPEC.md sections 3.1 and 4.4): the indices lowering needs before it walks a body.

use tree.{
  Definition, Expression, Parameter, TypeParameter, Contract,
  Function, Impl, Trait, Law, TypeDefinition, Constant, Test,
  RecordType, SumType, Named, Refinement,
}
use walk.{size, ExpressionNode, ParameterNode, TypeParameterNode, ContractNode, FieldNode}

/// A function among its definition's nodes: the node of each type parameter (an impl's first, then its own) and of each parameter, the first node of each parameter's type, of its default (-1 with none), of the result type and of each contract, and the first node of its body.
pub type FunctionLayout = {
  pub type_parameters: List[Int],
  pub parameters: List[Int],
  pub parameter_types: List[Int],
  pub result: Int,
  pub defaults: List[Int],
  pub contracts: List[Int],
  pub body: Int,
}

/// The parts of a function's interface.
pub type Interface = {
  pub type_parameters: List[TypeParameter],
  pub parameters: List[Parameter],
  pub result: Expression,
  pub contracts: List[Contract],
  pub body: Expression?,
}

/// The node of each type parameter that starts at `start`, and the index after them.
fn type_parameter_nodes(_type_parameters: List[TypeParameter], _start: Int, mut _nodes: List[Int]) -> Int {
  mut next := _start
  for type_parameter in _type_parameters {
    next += size(TypeParameterNode(type_parameter))
    mut _nodes.push(next - 1)
  }
  next
}

/// A function's interface laid out from `start`, its body left at -1; the index after the function's own node.
fn lay_interface(_interface: Interface, _outer: List[Int], _start: Int, mut _layouts: List[FunctionLayout]) -> Int {
  mut type_parameters := _outer
  mut next := type_parameter_nodes(_interface.type_parameters, _start, mut type_parameters)
  mut parameters: List[Int] = []
  mut parameter_types: List[Int] = []
  mut defaults: List[Int] = []
  for parameter in _interface.parameters {
    mut parameter_types.push(next)
    if parameter.default is Some {
      mut defaults.push(next + size(ExpressionNode(parameter._type)))
    } else {
      mut defaults.push(-1)
    }
    next += size(ParameterNode(parameter))
    mut parameters.push(next - 1)
  }
  result := next
  next += size(ExpressionNode(_interface.result))
  mut contracts: List[Int] = []
  for contract in _interface.contracts {
    mut contracts.push(next)
    next += size(ContractNode(contract))
  }
  mut _layouts.push(FunctionLayout { type_parameters, parameters, parameter_types, result, defaults, contracts, body: -1 })
  next + 1
}

fn body_size(_body: Expression?) -> Int {
  match _body {
    Some(expression) => size(ExpressionNode(expression)),
    None => 0,
  }
}

fn methods_interfaces(_methods: List[Definition]) -> List[Interface] {
  mut found: List[Interface] = []
  for method in _methods {
    match method.form {
      Function { type_parameters, parameters, result, contracts, body } => {
        mut found.push(Interface { type_parameters, parameters, result, contracts, body })
      },
      _ => {},
    }
  }
  found
}

/// The interfaces of the functions a definition holds: a function's own, or each method's of an impl or a trait.
pub fn interfaces(_top: Definition) -> List[Interface] {
  match _top.form {
    Function { type_parameters, parameters, result, contracts, body } => [Interface { type_parameters, parameters, result, contracts, body }],
    Test { parameters, body } => [Interface { type_parameters: [], parameters, result: body._type or body, contracts: [], body: Some(body) }],
    Trait { methods, .. } => methods_interfaces(methods),
    Impl { methods, .. } => {
      mut found: List[Interface] = []
      for method in methods {
        match method.form {
          Function { type_parameters, parameters, result, contracts, body } => {
            mut found.push(Interface { type_parameters, parameters, result, contracts, body })
          },
          _ => {},
        }
      }
      found
    },
    _ => [],
  }
}

/// A test laid out as a function: its parameters, the test's own node, then its body. It has no result node.
fn test_layout(_parameters: List[Parameter]) -> FunctionLayout {
  mut next := 0
  mut parameters: List[Int] = []
  mut parameter_types: List[Int] = []
  mut defaults: List[Int] = []
  for parameter in _parameters {
    mut parameter_types.push(next)
    mut defaults.push(-1)
    next += size(ParameterNode(parameter))
    mut parameters.push(next - 1)
  }
  FunctionLayout { type_parameters: [], parameters, parameter_types, result: -1, defaults, contracts: [], body: next + 1 }
}

/// The layout of each function a definition holds, in the order of `interfaces`.
pub fn function_layouts(_top: Definition) -> List[FunctionLayout] {
  match _top.form {
    Test { parameters, .. } => {
      return [test_layout(parameters)]
    },
    _ => {},
  }
  mut drafts: List[FunctionLayout] = []
  mut next := 0
  mut proofs := 0
  mut outer: List[Int] = []
  match _top.form {
    Impl { type_parameters, _trait, target, models, laws, .. } => {
      next = type_parameter_nodes(type_parameters, 0, mut outer)
      match _trait {
        Some(implemented) => {
          next += size(ExpressionNode(implemented))
        },
        None => {},
      }
      next += size(ExpressionNode(target))
      for given in models {
        next += size(ExpressionNode(given.value))
      }
      for proven in laws {
        proofs += body_size(proven.proof)
      }
    },
    Trait { type_parameters, supertraits, models, contracts, laws, .. } => {
      next = type_parameter_nodes(type_parameters, 0, mut outer)
      for above in supertraits {
        next += size(ExpressionNode(above))
      }
      for declared in models {
        next += size(ExpressionNode(declared._type))
      }
      for contract in contracts {
        next += size(ContractNode(contract))
      }
      for stated in laws {
        match stated.form {
          Law { type_parameters: own, parameters, _requires, _holds, proof } => {
            for type_parameter in own {
              next += size(TypeParameterNode(type_parameter))
            }
            for parameter in parameters {
              next += size(ParameterNode(parameter))
            }
            next += body_size(_requires) + size(ExpressionNode(_holds)) + 1
            proofs += body_size(proof)
          },
          _ => {},
        }
      }
    },
    _ => {},
  }
  found := interfaces(_top)
  for interface in found {
    next = lay_interface(interface, outer, next, mut drafts)
  }
  match _top.form {
    Impl { .. } => {
      next += 1
    },
    Trait { .. } => {
      next += 1
    },
    _ => {},
  }
  next += proofs
  mut layouts: List[FunctionLayout] = []
  mut position := 0
  for draft in drafts {
    mut placed := draft
    mut placed.body = next
    mut layouts.push(placed)
    match found.get(position) {
      Some(interface) => {
        next += body_size(interface.body)
      },
      None => {},
    }
    position += 1
  }
  layouts
}

/// The node of each type parameter of a type definition.
pub fn type_definition_parameters(_top: Definition) -> List[Int] {
  mut nodes: List[Int] = []
  match _top.form {
    TypeDefinition { type_parameters, .. } => {
      _ := type_parameter_nodes(type_parameters, 0, mut nodes)
    },
    _ => {},
  }
  nodes
}

/// The first node of a constant's value.
pub fn constant_value_start(_top: Definition) -> Int {
  match _top.form {
    Constant { _type, .. } => size(ExpressionNode(_type)),
    _ => 0,
  }
}

/// The node of each type parameter of an impl.
pub fn impl_type_parameters(_top: Definition) -> List[Int] {
  mut nodes: List[Int] = []
  match _top.form {
    Impl { type_parameters, .. } => {
      _ := type_parameter_nodes(type_parameters, 0, mut nodes)
    },
    _ => {},
  }
  nodes
}

/// A field's type as written in a definition: the type, its first node, and the field's default, whose nodes follow the type's.
pub type PlacedType = { pub declared: Expression, pub start: Int, pub default: Expression? }

/// The first node of a type definition's value.
pub fn type_value_start(_top: Definition) -> Int {
  mut nodes: List[Int] = []
  match _top.form {
    TypeDefinition { type_parameters, .. } => type_parameter_nodes(type_parameters, 0, mut nodes),
    _ => 0,
  }
}

fn place_fields(_type: Expression, _start: Int, mut _found: Dict[Int, PlacedType]) {
  match _type.form {
    RecordType { fields, .. } => {
      mut next := _start
      for field in fields {
        mut _found.insert(field.id, PlacedType { declared: field._type, start: next, default: field.default })
        next += size(FieldNode(field))
      }
    },
    SumType { members } => {
      mut next := _start
      for member in members {
        place_fields(member, next, mut _found)
        next += size(ExpressionNode(member))
      }
    },
    Named { inner, .. } => place_fields(inner, _start, mut _found),
    Refinement { base, .. } => place_fields(base, _start, mut _found),
    _ => {},
  }
}

/// The type each field of a type definition is declared with, by the field's id, as written in the definition.
pub fn field_types(_top: Definition) -> Dict[Int, PlacedType] {
  mut found: Dict[Int, PlacedType] = Dict {}
  match _top.form {
    TypeDefinition { value, .. } => place_fields(value, type_value_start(_top), mut found),
    _ => {},
  }
  found
}
