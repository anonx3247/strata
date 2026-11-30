//! Purity (SPEC.md 6.9), worked out over the stored targets of calls, to a fixed point.

use walk

use tree

use tree.{Key, ModulePath, Definition, Function, Extern, Static, Capability}

use program.{Package}

use walk.{Node, DefinitionNode, ExpressionNode}

use number.{nodes}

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
        reach_of(module.path, definition, mut reaches, mut externs)
      }
    }
  }
  mut impure: List[Key] = externs
  for reach in reaches {
    if reach.impure {
      mut impure.push(reach.key)
    }
  }
  mut changed := true
  while changed {
    changed = false
    for reach in reaches {
      if !contains(impure, reach.key)
        && any(reach.calls, called -> contains(impure, called)) {
        mut impure.push(reach.key)
        changed = true
      }
    }
  }
  mut pure_keys: List[Key] = []
  for reach in reaches {
    if !contains(impure, reach.key) {
      mut pure_keys.push(reach.key)
    }
  }
  pure_keys
}

fn reach_of(
  _path: ModulePath,
  _definition: Definition,
  mut _reaches: List[Reach],
  mut _externs: List[Key],
) {
  for node in nodes(_definition) {
    match node {
      DefinitionNode(inner) => match inner.form {
        Function { parameters, body, .. } => {
          mut impure := any(parameters, parameter -> parameter.mode == Capability)
          mut calls: List[Key] = []
          match body {
            Some(expression) => {
              is_primitive := match expression.form {
                tree.Block { statements, result } => len(statements) == 0 && result.form is (tree.Hole { .. }),
                _ => false,
              }
              if is_primitive
                && _path.package == "core"
                && _path.path == ["interim"] {
                impure = true
              }
              scan(
                ExpressionNode(expression),
                mut calls,
                mut impure,
              )
            },
            None => (),
          }
          mut _reaches.push(
            Reach {
              key: Key { module: _path, id: inner.id },
              impure,
              calls,
            },
          )
        },
        Extern { _pure: is_pure, .. } => if !is_pure {
          mut _externs.push(Key { module: _path, id: inner.id })
        },
        _ => (),
      },
      _ => (),
    }
  }
}

fn scan(_node: Node, mut _calls: List[Key], mut _impure: Bool) {
  match _node {
    ExpressionNode(expression) => match expression.form {
      tree.Call { target, .. } => match target {
        Static { definition, .. } => if !contains(_calls, definition) {
          mut _calls.push(definition)
        },
        _ => (),
      },
      tree.Spawn { .. } => {
        _impure = true
      },
      tree.Await { .. } => {
        _impure = true
      },
      tree.Select { .. } => {
        _impure = true
      },
      tree.Race { .. } => {
        _impure = true
      },
      _ => (),
    },
    _ => (),
  }
  for child in walk.children(_node) {
    scan(child, mut _calls, mut _impure)
  }
}
