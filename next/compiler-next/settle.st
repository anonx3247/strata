//! Settles a definition once its types are found: every node's type goes from its slot into the tree as a stored expression, and each call left for later gets its target. Done through `walk.map_children`.

use tree.{
  Key,
  Expression,
  ExpressionForm,
  Atom,
  Global,
  Call,
  Static,
  Argument,
  Pattern,
  Definition,
}

use walk.{Node, DefinitionNode, ExpressionNode, PatternNode, map_children}

use world.{
  Type,
  TypeNamed,
  TypeRecord,
  TypeTuple,
  TypeSum,
  TypeFunction,
  TypeRefined,
  TypeGeneric,
  TypeVariable,
  RecordField,
  FunctionParameter,
}

use builtin_keys.{CoreKeys}

use types.{type_expression}

use state.{SettledTarget, deferred_module}

/// What settling needs: the type found for each slot, the node index of each
/// type parameter in scope, and the target found for each operator left for
/// later.
pub type SettleContext = {
  pub core: CoreKeys,
  pub slots: List[Type],
  pub binders: List[Int],
  pub self_generic: Bool,
  pub targets: List[Option[SettledTarget]],
}

pub fn settle_definition(
  _context: SettleContext,
  _definition: Definition,
) -> Definition {
  match settle_node(_context, DefinitionNode(_definition)) {
    DefinitionNode(settled) => settled,
    _ => _definition,
  }
}

/// A node with everything below it settled.
pub fn settle_node(_context: SettleContext, _node: Node) -> Node {
  match map_children(_node, child -> settle_node(_context, child)) {
    ExpressionNode(expression) => {
      form := settle_form(_context, expression.form)
      is_type_of_types := match form {
        Global { key } => key == _context.core.type_of_types,
        _ => false,
      }
      typed := if is_type_of_types {
        None
      } else {
        settle_typed(_context, expression._type)
      }
      ExpressionNode(Expression { _type: typed, form })
    },
    PatternNode(pattern) => PatternNode(Pattern {
      _type: settle_typed(_context, pattern._type),
      form: pattern.form,
    }),
    other => other,
  }
}

fn settle_form(_context: SettleContext, _form: ExpressionForm) -> ExpressionForm {
  match _form {
    Global { key } => {
      if key.module != deferred_module() {
        return _form
      }
      match get(_context.slots, key.id - 1) {
        Some(declared) => type_expression(
          _context.core,
          _context.binders,
          _context.self_generic,
          declared,
        ).form,
        None => _form,
      }
    },
    Call { target, arguments } => match target {
      Static { definition, written_as } => {
        if definition.module != deferred_module() {
          return _form
        }
        match get(_context.targets, definition.id - 1) {
          Some(Some(found)) => {
            mut settled_arguments: List[Argument] = []
            for argument in arguments {
              mut settled_arguments.push(
                Argument {
                  parameter: get(found.parameters, argument.parameter.id - 1) or {
                    argument.parameter
                  },
                  value: argument.value,
                },
              )
            }
            Call {
              target: Static { definition: found.definition, written_as },
              arguments: settled_arguments,
            }
          },
          _ => _form,
        }
      },
      _ => _form,
    },
    _ => _form,
  }
}

/// The type in a `typed` field: a slot's marker gives the slot's type as a
/// stored expression, anything else is a type already.
fn settle_typed(
  _context: SettleContext,
  _typed: Option[Expression],
) -> Option[Expression] {
  match _typed {
    Some(marker) => match marker.form {
      Atom { id } => {
        if marker._type is Some(_) {
          return _typed
        }
        match get(_context.slots, id - 1) {
          Some(declared) => settle_expression(_context, type_expression(
            _context.core,
            _context.binders,
            _context.self_generic,
            declared,
          )),
          None => _typed,
        }
      },
      _ => _typed,
    },
    None => None,
  }
}

pub fn settle_expression(
  _context: SettleContext,
  _expression: Expression,
) -> Expression {
  match settle_node(_context, ExpressionNode(_expression)) {
    ExpressionNode(settled) => settled,
    _ => _expression,
  }
}

/// A type with the expression of each refinement in it settled.
pub fn settle_type(_context: SettleContext, _declared: Type) -> Type {
  match _declared {
    TypeNamed { key, arguments } => TypeNamed { key, arguments: settle_types(_context, arguments) },
    TypeRecord { fields, open } => {
      mut changed: List[RecordField] = []
      for field in fields {
        mut changed.push(
          RecordField {
            name: field.name,
            _type: settle_type(_context, field._type),
          },
        )
      }
      TypeRecord { fields: changed, open }
    },
    TypeTuple { elements } => TypeTuple { elements: settle_types(_context, elements) },
    TypeSum { members } => TypeSum { members: settle_types(_context, members) },
    TypeFunction { parameters, result } => {
      mut changed: List[FunctionParameter] = []
      for parameter in parameters {
        mut changed.push(
          FunctionParameter {
            name: parameter.name,
            _type: settle_type(_context, parameter._type),
            mode: parameter.mode,
          },
        )
      }
      TypeFunction {
        parameters: changed,
        result: settle_type(_context, result),
      }
    },
    TypeRefined { base, source } => TypeRefined {
      base: settle_type(_context, base),
      source: settle_expression(_context, source),
    },
    TypeGeneric { index } => TypeGeneric { index },
    TypeVariable { index } => TypeVariable { index },
  }
}

fn settle_types(_context: SettleContext, _items: List[Type]) -> List[Type] {
  mut changed: List[Type] = []
  for item in _items {
    mut changed.push(settle_type(_context, item))
  }
  changed
}
