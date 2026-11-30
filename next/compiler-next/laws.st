//! The laws of SPEC.md section 3 as checks of a stored package: what `elaborate` gives is tested against them.

use tree

use tree.{
  Module,
  ModulePath,
  Key,
  Id,
  NodeKey,
  Definition,
  Function,
  TypeDefinition,
  Trait,
  Impl,
  Expression,
  Static,
  Extern,
  Law,
}

use program.{Package, WrittenPackage}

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
  children,
  size,
}

use number.{nodes, own_index}

use state.{deferred_module}

use elaborate.{elaborate_package}

/// What the checks look up in every package: the key of core's `Type`, each
/// function's parameter ids in order, and each record's field ids in order.
type Known = {
  type_of_types: Key,
  parameters: Dict[Key, List[Id]],
  fields: Dict[Key, List[Id]],
}

/// The laws of SPEC.md section 3 hold of every package `elaborate` stores.
law stored_keeps_laws(_written: WrittenPackage, _dependencies: List[Package])
  holds elaborated_keeps_laws(_written, _dependencies)

/// Whether what `elaborate` gives for a package keeps the laws: true when it
/// gives problems, since nothing is stored then.
pub fn elaborated_keeps_laws(
  _written: WrittenPackage,
  _dependencies: List[Package],
) -> Bool {
  match elaborate_package(_written, _dependencies) {
    Ok(stored) => len(violations(_dependencies, stored)) == 0,
    Err(_) => true,
  }
}

/// Where a stored package breaks a law of SPEC.md section 3:
/// `children_first`, `bodies_last`, `binder_in_scope`, `types_end`,
/// `stored_has_no_markers`, `arguments_in_order`, `fields_in_order`,
/// `ids_unique`, `every_id_named`, `every_binder_named`. `dependencies` are
/// the packages its keys may name.
pub fn violations(_dependencies: List[Package], _stored: Package) -> List[String] {
  known := known_of(_dependencies + [_stored])
  mut problems: List[String] = []
  for module in _stored.modules {
    for problem in id_problems(module.path, module.module) {
      mut problems.push(problem)
    }
    for definition in module.module.definitions {
      for problem in definition_problems(
        known,
        module.path,
        module.module,
        definition,
      ) {
        mut problems.push(problem)
      }
    }
  }
  problems
}

fn known_of(_packages: List[Package]) -> Known {
  mut type_of_types := Key { module: ModulePath { package: "", path: [] }, id: 1 }
  mut parameters: Dict[Key, List[Id]] = Dict {}
  mut fields: Dict[Key, List[Id]] = Dict {}
  for package in _packages {
    for module in package.modules {
      for definition in module.module.definitions {
        key := Key { module: module.path, id: definition.id }
        if module.path.package == "core"
          && module.path.path == ["types"]
          && module.module.names.get(definition.id) == Some("Type") {
          type_of_types = key
        }
        for node in nodes(definition) {
          match node {
            DefinitionNode(inner) => match inner.form {
              Function { parameters: declared, .. } => mut parameters.insert(
                Key { module: module.path, id: inner.id },
                parameter_ids(declared),
              ),
              Extern { parameters: declared, .. } => mut parameters.insert(
                Key { module: module.path, id: inner.id },
                parameter_ids(declared),
              ),
              Law { parameters: declared, .. } => mut parameters.insert(
                Key { module: module.path, id: inner.id },
                parameter_ids(declared),
              ),
              TypeDefinition { value, .. } => match value.form {
                tree.RecordType { fields: declared, .. } => mut fields.insert(key, field_ids(declared)),
                tree.Refinement { base: refined, .. } => match refined.form {
                  tree.RecordType { fields: declared, .. } => mut fields.insert(key, field_ids(declared)),
                  _ => (),
                },
                _ => (),
              },
              _ => (),
            },
            ExpressionNode(expression) => match expression.form {
              tree.Named { id, inner } => match inner.form {
                tree.RecordType { fields: declared, .. } => mut fields.insert(
                  Key { module: module.path, id },
                  field_ids(declared),
                ),
                _ => (),
              },
              _ => (),
            },
            _ => (),
          }
        }
      }
    }
  }
  Known { type_of_types, parameters, fields }
}

fn parameter_ids(_declared: List[tree.Parameter]) -> List[Id] {
  mut ids: List[Id] = []
  for parameter in _declared {
    mut ids.push(parameter.id or 1)
  }
  ids
}

fn field_ids(_declared: List[tree.Field]) -> List[Id] {
  mut ids: List[Id] = []
  for field in _declared {
    mut ids.push(field.id)
  }
  ids
}

/// `ids_unique` and `every_id_named` for one module: no id is drawn for two
/// things (a shared field has one id in each member of its sum), and each has
/// a name, an impl apart.
fn id_problems(_path: ModulePath, _module: Module) -> List[String] {
  mut problems: List[String] = []
  mut seen: List[Id] = []
  for definition in _module.definitions {
    mut fields_here: List[Id] = []
    for node in nodes(definition) {
      mut declared: Option[Id] = None
      mut needs_name := true
      match node {
        DefinitionNode(inner) => {
          declared = inner.id
          needs_name = match inner.form {
            Impl { .. } => false,
            _ => true,
          }
        },
        ParameterNode(parameter) => match parameter.id {
          Some(id) => if id < 2147483648 {
            declared = id
          },
          None => (),
        },
        FieldNode(field) => if field.id < 2147483648 && !contains(fields_here, field.id) {
          declared = field.id
          mut fields_here.push(field.id)
        },
        ExpressionNode(expression) => match expression.form {
          tree.Named { id, .. } => {
            declared = id
          },
          tree.Atom { id } => {
            declared = id
          },
          _ => (),
        },
        _ => (),
      }
      match declared {
        Some(id) => {
          if contains(seen, id) {
            mut problems.push(
              f"{join(_path.path, ".")}: ids_unique: the id {id} is drawn twice",
            )
          }
          mut seen.push(id)
          if needs_name && !_module.names.contains(id) {
            mut problems.push(
              f"{join(_path.path, ".")}: every_id_named: the id {id} has no name",
            )
          }
        },
        None => (),
      }
    }
  }
  problems
}

fn definition_problems(
  _known: Known,
  _path: ModulePath,
  _module: Module,
  _definition: Definition,
) -> List[String] {
  mut problems: List[String] = []
  ordered := nodes(_definition)
  own := own_index(_definition)
  mut index := 0
  for node in ordered {
    match node {
      DefinitionNode(inner) => match inner.form {
        Function { body, .. } => if inner.id == _definition.id && body is Some(_) && index != own {
          mut problems.push(
            "bodies_last: a function's own node is not the last of its interface",
          )
        },
        _ => (),
      },
      _ => {
        mut place := 0
        ends := child_indices(node, index)
        for child in children(node) {
          expected := get(ends, place) or -1
          if expected >= index || get(ordered, expected) != Some(child) {
            mut problems.push(
              f"children_first: node {index}'s child {place} is not at index {expected}",
            )
          }
          place += 1
        }
      },
    }
    match node {
      ExpressionNode(expression) => {
        match expression._type {
          Some(declared) => {
            found := type_problem(_known, declared)
            if found != "" {
              mut problems.push(f"node {index}: {found}")
            }
          },
          None => {
            is_kind := match expression.form {
              tree.Global { key } => key == _known.type_of_types,
              _ => false,
            }
            if !is_kind {
              mut problems.push(
                f"types_end: node {index} has no type and is not `Type`",
              )
            }
          },
        }
        match expression.form {
          tree.Local { binder } => {
            match get(ordered, binder) {
              Some(bound) => if !is_binder(bound) {
                mut problems.push(
                  f"binder_in_scope: node {index} refers to node {binder}, which binds nothing",
                )
              },
              None => mut problems.push(
                f"binder_in_scope: node {index} refers to node {binder}, which the definition lacks",
              ),
            }
            if binder >= index {
              mut problems.push(
                f"binder_in_scope: node {index} is used before its binder {binder}",
              )
            }
          },
          tree.Global { key } => if key.module == deferred_module() {
            mut problems.push(
              f"stored_has_no_markers: node {index} is a deferred type",
            )
          },
          tree.Call { target, arguments } => match target {
            Static { definition: called, .. } => {
              if called.module == deferred_module() {
                mut problems.push(
                  f"stored_has_no_markers: node {index} is a call with no target",
                )
              }
              match _known.parameters.get(called) {
                Some(ids) => {
                  mut last := -1
                  for argument in arguments {
                    place := place_of(ids, argument.parameter.id)
                    if place <= last {
                      mut problems.push(
                        f"arguments_in_order: node {index}'s arguments are not in parameter order",
                      )
                    }
                    last = place
                  }
                },
                None => mut problems.push(
                  f"node {index} calls a definition that is no function of these packages",
                ),
              }
            },
            _ => (),
          },
          tree.Construct { named, value } => match value.form {
            tree.RecordLiteral { fields, .. } => match _known.fields.get(named) {
              Some(ids) => {
                mut last := -1
                for field in fields {
                  place := place_of(ids, field.field.id)
                  if place <= last {
                    mut problems.push(
                      f"fields_in_order: node {index}'s fields are not in declared order",
                    )
                  }
                  last = place
                }
              },
              None => mut problems.push(
                f"fields_in_order: node {index} builds a record of a type with no record",
              ),
            },
            _ => (),
          },
          tree.Hole { .. } => if index >= 0
            && index < 4294967296
            && !_module.local_names.contains(
              NodeKey { definition: _definition.id, node: index },
            ) {
            mut problems.push(
              f"every_binder_named: the hole at node {index} has no name",
            )
          },
          _ => (),
        }
      },
      PatternNode(pattern) => match pattern._type {
        Some(declared) => {
          found := type_problem(_known, declared)
          if found != "" {
            mut problems.push(f"node {index}: {found}")
          }
        },
        None => mut problems.push(f"node {index}: a pattern has no type"),
      },
      TypeParameterNode(_) => {
        is_self := match _definition.form {
          Trait { .. } => index == 1,
          _ => false,
        }
        if !is_self
          && index >= 0
          && index < 4294967296
          && !_module.local_names.contains(
            NodeKey { definition: _definition.id, node: index },
          ) {
          mut problems.push(
            f"every_binder_named: the type parameter at node {index} has no name",
          )
        }
      },
      _ => (),
    }
    index += 1
  }
  for key in keys(_module.local_names) {
    if key.definition == _definition.id {
      named_node := get(ordered, key.node)
      valid := match named_node {
        Some(StatementNode(_)) => true,
        Some(PatternNode(_)) => true,
        Some(ParameterNode(_)) => true,
        Some(TypeParameterNode(_)) => true,
        Some(ExpressionNode(_)) => true,
        _ => false,
      }
      if !valid {
        mut problems.push(
          f"local_names names node {key.node}, which binds nothing",
        )
      }
    }
  }
  for key in keys(_module.docs) {
    if key.definition == _definition.id {
      valid := match get(ordered, key.node) {
        Some(DefinitionNode(_)) => true,
        Some(FieldNode(_)) => true,
        Some(ParameterNode(_)) => true,
        Some(ExpressionNode(_)) => true,
        _ => false,
      }
      if !valid {
        mut problems.push(
          f"docs documents node {key.node}, which takes no doc",
        )
      }
    }
  }
  for key in keys(_module.comments) {
    if key.definition == _definition.id {
      valid := match get(ordered, key.node) {
        Some(DefinitionNode(_)) => true,
        Some(FieldNode(_)) => true,
        Some(ParameterNode(_)) => true,
        Some(StatementNode(_)) => true,
        Some(ArmNode(_)) => true,
        Some(ExpressionNode(_)) => true,
        _ => false,
      }
      if !valid {
        mut problems.push(
          f"comments has a comment on node {key.node}, which takes none",
        )
      }
    }
  }
  mut named: List[String] = []
  for problem in problems {
    mut named.push(
      f"{join(_path.path, ".")}.{_module.names.get(_definition.id) or "impl"}: {problem}",
    )
  }
  named
}

/// The index of each child of the node at `index`, when the node's subtree is
/// numbered in postorder with the node last.
fn child_indices(_node: Node, _index: Int) -> List[Int] {
  mut ends: List[Int] = []
  mut last := _index - 1
  for child in reversed(children(_node)) {
    mut ends.insert(0, last)
    last -= size(child)
  }
  ends
}

/// `types_end` and `stored_has_no_markers` for one type: it is core's `Type`
/// with no type, or it has a type that is core's `Type`, and it holds no
/// slot, no unknown and no deferred key.
fn type_problem(_known: Known, _declared: Expression) -> String {
  is_kind := match _declared.form {
    tree.Global { key } => key == _known.type_of_types,
    _ => false,
  }
  match _declared._type {
    None => if is_kind {
      ""
    } else {
      "a type other than `Type` has no type"
    },
    Some(kind) => {
      if is_kind {
        return "`Type` has a type"
      }
      match _declared.form {
        tree.Atom { .. } => return "a slot is left where a type is",
        tree.Hole { .. } => return "a type was not found",
        tree.Global { key } => if key.module == deferred_module() {
          return "a deferred type is left"
        },
        _ => (),
      }
      match kind.form {
        tree.Global { key } => if key == _known.type_of_types && kind._type is None {
          ""
        } else {
          "a type's type is not `Type`"
        },
        _ => "a type's type is not `Type`",
      }
    },
  }
}

fn is_binder(_node: Node) -> Bool {
  match _node {
    StatementNode(statement) => match statement {
      tree.Lemma { .. } => true,
      _ => false,
    },
    PatternNode(pattern) => match pattern.form {
      tree.Binding { .. } => true,
      _ => false,
    },
    ParameterNode(_) => true,
    TypeParameterNode(_) => true,
    _ => false,
  }
}

fn place_of(_ids: List[Id], _id: Id) -> Int {
  mut place := 0
  for candidate in _ids {
    if candidate == _id {
      return place
    }
    place += 1
  }
  -1
}
