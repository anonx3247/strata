//! Purity (SPEC.md 6.9), worked out over the stored targets of calls, to a fixed point.

use walk
use tree
use tree.{Key, ModulePath, Definition, Function, Extern, Static, Capability}
use program.Package
use walk.{Node, DefinitionNode, ExpressionNode}
use number.nodes

/// What is known of one function: whether it is impure by itself, and the
/// definitions it calls.
type Reach = { key: Key, impure: Bool, calls: List[Key] }

/// The functions of these packages that are pure: no capability parameter, no
/// call of an extern that isn't `pure`, no `spawn` and no channel operation,
/// by themselves or through what they call. A call through a bound, a trait
/// value or a function value reaches the outside world only through a
/// capability, which its caller holds. Interim: the `?primitive` functions of
/// `core.interim` reach the outside world with no capability, and are not
/// pure.
pub fn pure_functions(_packages: List[Package]) -> List[Key] {
  mut reaches: List[Reach] = []
  mut externs: List[Key] = []
  for package in _packages {
    for module in package.modules {
      for definition in module.module.definitions {
        reach_of(path: module.path, definition, mut reaches, mut externs)
      }
    }
  }
  mut impure := externs
  for reach in reaches {
    if reach.impure {
      mut impure.push(reach.key)
    }
  }
  mut changed := true
  while changed {
    changed = false
    for reach in reaches {
      if !impure.contains(reach.key)
        && reach.calls.any(called -> impure.contains(called)) {
        mut impure.push(reach.key)
        changed = true
      }
    }
  }
  mut pure_keys: List[Key] = []
  for reach in reaches {
    if !impure.contains(reach.key) {
      mut pure_keys.push(reach.key)
    }
  }
  pure_keys
}

fn reach_of(
  path: ModulePath,
  definition: Definition,
  mut reaches: List[Reach],
  mut externs: List[Key],
) {
  for node in nodes(definition) {
    match node {
      DefinitionNode(inner) => match inner.form {
        Function { parameters, body, .. } => {
          mut impure := parameters.any(
            parameter -> parameter.mode == Capability,
          )
          mut calls: List[Key] = []
          match body {
            Some(expression) => {
              is_primitive := match expression.form {
                tree.Block { statements, result } => statements.len() == 0
                  && result.form is tree.Hole { .. },
                _ => false,
              }
              if is_primitive
                && path.package == "core"
                && path.path == ["interim"] {
                impure = true
              }
              scan(node: ExpressionNode(expression), mut calls, mut impure)
            },
            None => (),
          }
          mut reaches.push(
            Reach { key: Key { module: path, id: inner.id }, impure, calls },
          )
        },
        Extern { pure_: is_pure, .. } => if !is_pure {
          mut externs.push(Key { module: path, id: inner.id })
        },
        _ => (),
      },
      _ => (),
    }
  }
}

fn scan(node: Node, mut calls: List[Key], mut impure: Bool) {
  match node {
    ExpressionNode(expression) => match expression.form {
      tree.Call { target, .. } => match target {
        Static { definition, .. } => if !calls.contains(definition) {
          mut calls.push(definition)
        },
        _ => (),
      },
      tree.Spawn { .. } => {
        impure = true
      },
      tree.Await { .. } => {
        impure = true
      },
      tree.Select { .. } => {
        impure = true
      },
      tree.Race { .. } => {
        impure = true
      },
      _ => (),
    },
    _ => (),
  }
  for child in walk.children(node) {
    scan(node: child, mut calls, mut impure)
  }
}
