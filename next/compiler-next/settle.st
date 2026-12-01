//! Settles a definition once its types are found: every node's type goes from its slot into the tree as a stored expression, and each call left for later gets its target. Done through `map_children`.

use tree.{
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
use builtin_keys.CoreKeys
use types.type_expression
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
  context: SettleContext,
  definition: Definition,
) -> Definition {
  match settle_node(context, node: DefinitionNode(definition)) {
    DefinitionNode(settled) => settled,
    _ => definition,
  }
}

/// A node with everything below it settled.
pub fn settle_node(context: SettleContext, node: Node) -> Node {
  match map_children(node, change: child -> settle_node(context, node: child)) {
    ExpressionNode(expression) => {
      form := settle_form(context, form: expression.form)
      is_type_of_types := match form {
        Global { key } => key == context.core.type_of_types,
        _ => false,
      }
      typed := if is_type_of_types {
        None
      } else {
        settle_typed(context, typed: expression.type_)
      }
      ExpressionNode(Expression { type_: typed, form })
    },
    PatternNode(pattern) => PatternNode(
      Pattern {
        type_: settle_typed(context, typed: pattern.type_),
        form: pattern.form,
      },
    ),
    other => other,
  }
}

fn settle_form(context: SettleContext, form: ExpressionForm) -> ExpressionForm {
  match form {
    Global { key } => {
      if key.module != deferred_module() {
        return form
      }
      match context.slots.get(key.id - 1) {
        Some(declared) => type_expression(
          core: context.core,
          binders: context.binders,
          self_generic: context.self_generic,
          declared,
        ).form,
        None => form,
      }
    },
    Call { target, arguments } => match target {
      Static { definition, written_as } => {
        if definition.module != deferred_module() {
          return form
        }
        match context.targets.get(definition.id - 1) {
          Some(Some(found)) => {
            mut settled_arguments: List[Argument] = []
            for argument in arguments {
              mut settled_arguments.push(
                Argument {
                  parameter: found.parameters.get(
                    argument.parameter.id - 1,
                  ) or argument.parameter,
                  value: argument.value,
                },
              )
            }
            Call {
              target: Static { definition: found.definition, written_as },
              arguments: settled_arguments,
            }
          },
          _ => form,
        }
      },
      _ => form,
    },
    _ => form,
  }
}

/// The type in a `typed` field: a slot's marker gives the slot's type as a
/// stored expression, anything else is a type already.
fn settle_typed(
  context: SettleContext,
  typed: Option[Expression],
) -> Option[Expression] {
  match typed {
    Some(marker) => match marker.form {
      Atom { id } => {
        if marker.type_ is Some(_) {
          return typed
        }
        match context.slots.get(id - 1) {
          Some(declared) => settle_expression(
            context,
            expression: type_expression(
              core: context.core,
              binders: context.binders,
              self_generic: context.self_generic,
              declared,
            ),
          ),
          None => typed,
        }
      },
      _ => typed,
    },
    None => None,
  }
}

pub fn settle_expression(
  context: SettleContext,
  expression: Expression,
) -> Expression {
  match settle_node(context, node: ExpressionNode(expression)) {
    ExpressionNode(settled) => settled,
    _ => expression,
  }
}

/// A type with the expression of each refinement in it settled.
pub fn settle_type(context: SettleContext, declared: Type) -> Type {
  match declared {
    TypeNamed { key, arguments } => TypeNamed {
      key,
      arguments: settle_types(context, items: arguments),
    },
    TypeRecord { fields, open } => {
      mut changed: List[RecordField] = []
      for field in fields {
        mut changed.push(
          RecordField {
            name: field.name,
            type_: settle_type(context, declared: field.type_),
          },
        )
      }
      TypeRecord { fields: changed, open }
    },
    TypeTuple { elements } => TypeTuple {
      elements: settle_types(context, items: elements),
    },
    TypeSum { members } => TypeSum {
      members: settle_types(context, items: members),
    },
    TypeFunction { parameters, result } => {
      mut changed: List[FunctionParameter] = []
      for parameter in parameters {
        mut changed.push(
          FunctionParameter {
            name: parameter.name,
            type_: settle_type(context, declared: parameter.type_),
            mode: parameter.mode,
          },
        )
      }
      TypeFunction {
        parameters: changed,
        result: settle_type(context, declared: result),
      }
    },
    TypeRefined { base, source } => TypeRefined {
      base: settle_type(context, declared: base),
      source: settle_expression(context, expression: source),
    },
    TypeGeneric { index } => TypeGeneric { index },
    TypeVariable { index } => TypeVariable { index },
  }
}

fn settle_types(context: SettleContext, items: List[Type]) -> List[Type] {
  mut changed: List[Type] = []
  for item in items {
    mut changed.push(settle_type(context, declared: item))
  }
  changed
}
