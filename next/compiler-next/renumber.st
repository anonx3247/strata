//! How text keeps its ids (SPEC.md 3.1): each id a module declares is found
//! by its name within its own scope, and a module read again from text takes
//! the ids its stored form had for the same names. A new name draws an id.

use tree.{
  Module,
  ModulePath,
  Import,
  WholeModule,
  Names,
  ImportedName,
  ImportedDefinition,
  ImportedModule,
  Key,
  Id,
  NodeKey,
  Definition,
  Trait,
  Impl,
  ModelDeclaration,
  ModelValue,
  LawProof,
  Expression,
  Global,
  Call,
  Construct,
  RecordLiteral,
  FieldAccess,
  Named,
  Atom,
  Target,
  Static,
  Bound,
  Dynamic,
  Value,
  Argument,
  FieldValue,
  Pattern,
  NamedPattern,
  RecordPattern,
  FieldPattern,
  Unfold,
  Calc,
  CalcStep,
  Parameter,
  Field,
}
use walk.{
  Node,
  DefinitionNode,
  ExpressionNode,
  PatternNode,
  StatementNode,
  ParameterNode,
  FieldNode,
  map_children,
  children,
}
use nodes.{interface_children, bodies, declared_ids, own_keys, stored_type}

/// An id and where its name stands: the names around it, outermost first,
/// then its own, joined by `.` (`Shape.Circle.radius`, `area.shape`). An impl
/// stands by its trait and its target (`impl Add for Money`), and a second
/// id of one place takes `#2`.
pub type Placed = { pub place: String, pub id: Id }

/// What a module read from text became once it took its stored form's ids:
/// the module, the old id of each drawn one, and the places whose ids are
/// gone.
pub type Kept = {
  pub module: Module,
  pub ids: Dict[Int, Int],
  pub removed: List[String],
}

/// The id a new name draws: it follows from the seed, the module and the
/// place, is never 0 and is not among `taken`; it is taken then.
pub fn drawn(
  seed: String,
  path: ModulePath,
  place: String,
  mut taken: Dict[Int, Bool],
) -> Id {
  text := f"{seed}:{path.package}:{join(parts: path.path, separator: ".")}:{place}"
  mut candidate := mixed(text, attempt: 1)
  mut attempt := 1
  while candidate <= 0 || taken.contains(candidate) {
    attempt += 1
    candidate = mixed(text, attempt)
  }
  mut taken.insert(key: candidate, value: true)
  if candidate > 0 && candidate < 2147483648 {
    candidate
  } else {
    1
  }
}

/// A number below 2^31 - 1 that follows from a text and an attempt: the
/// text's bytes as the digits of a number in base 257, modulo that prime.
fn mixed(text: String, attempt: Int) -> Int {
  mut value := attempt % 2147483647
  mut index := 0
  while index < text.byte_len() {
    value = (value * 257 + Int(text.byte_at(index)) + 1) % 2147483647
    index += 1
  }
  value = (value * 257 + attempt) % 2147483647
  value
}

/// Every id a module's nodes declare, each once, with its place. `world`
/// gives the names of the keys an impl's trait and target hold.
pub fn placed_ids(
  path: ModulePath,
  module: Module,
  world: Dict[Key, String],
) -> List[Placed] {
  mut found: List[Placed] = []
  mut seen: Dict[Int, Bool] = Dict {}
  mut places: Dict[String, Int] = Dict {}
  for definition in module.definitions {
    top := match definition.form {
      Impl { trait_: implemented, target, .. } => impl_place(
        path,
        module,
        world,
        implemented,
        target,
      ),
      _ => module.names.get(definition.id) or "",
    }
    add_placed(
      mut found,
      mut seen,
      mut places,
      module,
      scope_: "",
      top,
      node: DefinitionNode(definition),
    )
    inner := unique_place(places, place: top)
    for body in bodies(definition) {
      add_placed(
        mut found,
        mut seen,
        mut places,
        module,
        scope_: inner + ".{}",
        top: "",
        node: ExpressionNode(body),
      )
    }
  }
  found
}

/// The place of a top-level definition: its name, or an impl's trait and
/// target.
pub fn definition_place(
  path: ModulePath,
  module: Module,
  world: Dict[Key, String],
  definition: Definition,
) -> String {
  match definition.form {
    Impl { trait_: implemented, target, .. } => impl_place(
      path,
      module,
      world,
      implemented,
      target,
    ),
    _ => module.names.get(definition.id) or "",
  }
}

/// The place a new id of this name would take: the name, or with `#n` when
/// the place is taken `n - 1` times already.
fn unique_place(places: Dict[String, Int], place: String) -> String {
  count := places.get(place) or 0
  if count <= 1 {
    place
  } else {
    f"{place}#{count}"
  }
}

/// Adds the ids declared at and below a node. `top` names the node itself
/// when it is a top-level definition; any other id is named by the module.
fn add_placed(
  mut found: List[Placed],
  mut seen: Dict[Int, Bool],
  mut places: Dict[String, Int],
  module: Module,
  scope_, top: String,
  node: Node,
) {
  mut inner := scope_
  mut first := true
  for id in declared_ids(node) {
    if !seen.contains(id) {
      mut seen.insert(key: id, value: true)
      name := if first && top != "" {
        top
      } else {
        module.names.get(id) or ""
      }
      base := if scope_ == "" {
        name
      } else {
        scope_ + "." + name
      }
      count := (places.get(base) or 0) + 1
      mut places.insert(key: base, value: count)
      place := if count <= 1 {
        base
      } else {
        f"{base}#{count}"
      }
      mut found.push(Placed { place, id })
      if first {
        inner = place
      }
    } else if first {
      name := module.names.get(id) or ""
      inner = if scope_ == "" {
        name
      } else {
        scope_ + "." + name
      }
    }
    first = false
  }
  for child in interface_children(node) {
    add_placed(
      mut found,
      mut seen,
      mut places,
      module,
      scope_: inner,
      top: "",
      node: child,
    )
  }
}

/// An impl's place: `impl TRAIT for TARGET`, each written as the names of
/// the keys it holds.
fn impl_place(
  path: ModulePath,
  module: Module,
  world: Dict[Key, String],
  implemented: Option[Expression],
  target: Expression,
) -> String {
  of_trait := match implemented {
    Some(named) => key_names(path, module, world, expression: named) + " for ",
    None => "",
  }
  "impl " + of_trait + key_names(path, module, world, expression: target)
}

/// The names of the keys an expression holds, in order, between spaces.
fn key_names(
  path: ModulePath,
  module: Module,
  world: Dict[Key, String],
  expression: Expression,
) -> String {
  mut names: List[String] = []
  add_key_names(
    mut names,
    path,
    module,
    world,
    node: ExpressionNode(expression),
  )
  join(parts: names, separator: " ")
}

fn add_key_names(
  mut names: List[String],
  path: ModulePath,
  module: Module,
  world: Dict[Key, String],
  node: Node,
) {
  for key in own_keys(node) {
    name := if key.module == path {
      module.names.get(key.id) or { world.get(key) or f"#{key.id}" }
    } else {
      world.get(key) or f"#{key.id}"
    }
    mut names.push(name)
  }
  for child in interface_children(node) {
    add_key_names(mut names, path, module, world, node: child)
  }
}

/// Whether an id follows from its name alone: the id of a structural
/// record's field or of a function type's parameter (`world.structural_id`
/// gives those from 2^31 up). Such an id is the same in every module and is
/// never drawn or changed.
pub fn is_derived(_id: Int) -> Bool {
  _id >= 2147483648
}

/// For a module read from text (`fresh`, its ids just drawn) and its stored
/// form when it has one: for each id of `fresh`, the id it takes. A place
/// the stored form has keeps its id; any other draws one that neither form
/// has, from the seed, the module and the place. Also the places of the stored form that `fresh` has no more.
pub fn kept_ids(
  path: ModulePath,
  fresh: Module,
  fresh_world: Dict[Key, String],
  stored: Option[Module],
  stored_world: Dict[Key, String],
  seed: String,
) -> Kept {
  mut earlier: Dict[String, Int] = Dict {}
  mut taken: Dict[Int, Bool] = Dict {}
  mut old_places: List[Placed] = []
  match stored {
    Some(module) => {
      for placed in placed_ids(path, module, world: stored_world) {
        if !is_derived(placed.id) {
          mut old_places.push(placed)
        }
      }
      for placed in old_places {
        mut earlier.insert(key: placed.place, value: placed.id)
        mut taken.insert(key: placed.id, value: true)
      }
      for (id, _) in module.names.items() {
        mut taken.insert(key: id, value: true)
      }
    },
    None => (),
  }
  mut new_places: List[Placed] = []
  for placed in placed_ids(path, module: fresh, world: fresh_world) {
    if !is_derived(placed.id) {
      mut new_places.push(placed)
    }
  }
  mut declared: Dict[Int, Bool] = Dict {}
  for placed in new_places {
    mut declared.insert(key: placed.id, value: true)
  }
  for (id, _) in fresh.names.items() {
    if !declared.contains(id) {
      mut taken.insert(key: id, value: true)
    }
  }
  mut ids: Dict[Int, Int] = Dict {}
  mut still: Dict[String, Bool] = Dict {}
  for placed in new_places {
    mut still.insert(key: placed.place, value: true)
    match earlier.get(placed.place) {
      Some(id) => mut ids.insert(key: placed.id, value: id),
      None => (),
    }
  }
  for placed in new_places {
    if !ids.contains(placed.id) {
      mut ids.insert(
        key: placed.id,
        value: drawn(seed, path, place: placed.place, mut taken),
      )
    }
  }
  mut removed: List[String] = []
  for placed in old_places {
    if !still.contains(placed.place) && !placed.place.contains(".{}") {
      mut removed.push(placed.place)
    }
  }
  Kept { module: fresh, ids, removed }
}

/// A module with every id and key changed as `maps` says: for a module's
/// path, the new id of each of its ids. An id no map names stays.
pub fn renumbered(
  path: ModulePath,
  module: Module,
  maps: Dict[ModulePath, Dict[Int, Int]],
) -> Module {
  own: Dict[Int, Int] = maps.get(path) or { Dict {} }
  mut types: Dict[Expression, Expression] = Dict {}
  for definition in module.definitions {
    gather_types(mut types, node: DefinitionNode(definition), path, maps)
  }
  mut definitions: List[Definition] = []
  for definition in module.definitions {
    match rekeyed(node: DefinitionNode(definition), path, maps, types) {
      DefinitionNode(changed) => mut definitions.push(changed),
      _ => mut definitions.push(definition),
    }
  }
  mut imports: List[Import] = []
  for imported in module.imports {
    match imported {
      WholeModule { .. } => mut imports.push(imported),
      Names { module: module_, names } => {
        mut changed: List[ImportedName] = []
        for name in names {
          match name {
            ImportedDefinition { key, alias } => mut changed.push(
              ImportedDefinition { key: new_key(key, maps), alias },
            ),
            ImportedModule { .. } => mut changed.push(name),
          }
        }
        mut imports.push(Names { module: module_, names: changed })
      },
    }
  }
  mut names: Dict[Id, String] = Dict {}
  for (id, name) in module.names.items() {
    mut names.insert(key: new_id(id, map: own), value: name)
  }
  mut local_names: Dict[NodeKey, String] = Dict {}
  for (key, name) in module.local_names.items() {
    mut local_names.insert(
      key: NodeKey {
        definition: new_id(id: key.definition, map: own),
        node: key.node,
      },
      value: name,
    )
  }
  mut docs: Dict[NodeKey, List[String]] = Dict {}
  for (key, lines) in module.docs.items() {
    mut docs.insert(
      key: NodeKey {
        definition: new_id(id: key.definition, map: own),
        node: key.node,
      },
      value: lines,
    )
  }
  mut comments: Dict[NodeKey, List[String]] = Dict {}
  for (key, lines) in module.comments.items() {
    mut comments.insert(
      key: NodeKey {
        definition: new_id(id: key.definition, map: own),
        node: key.node,
      },
      value: lines,
    )
  }
  Module {
    doc: module.doc,
    imports,
    definitions,
    names,
    local_names,
    docs,
    comments,
  }
}

/// The id an id becomes.
fn new_id(id: Id, map: Dict[Int, Int]) -> Id {
  changed: Int = map.get(id) or id
  if changed > 0 && changed < 4294967296 {
    changed
  } else {
    id
  }
}

/// The key a key becomes.
fn new_key(key: Key, maps: Dict[ModulePath, Dict[Int, Int]]) -> Key {
  match maps.get(key.module) {
    Some(map) => Key { module: key.module, id: new_id(id: key.id, map) },
    None => key,
  }
}

fn new_keys(
  keys: List[Key],
  maps: Dict[ModulePath, Dict[Int, Int]],
) -> List[Key] {
  mut changed: List[Key] = []
  for key in keys {
    mut changed.push(new_key(key, maps))
  }
  changed
}

/// Enters each type of the nodes at and below a node, changed, in
/// `types`: a type is changed once, after the types its own nodes have.
fn gather_types(
  mut types: Dict[Expression, Expression],
  node: Node,
  path: ModulePath,
  maps: Dict[ModulePath, Dict[Int, Int]],
) {
  for child in children(node) {
    gather_types(mut types, node: child, path, maps)
  }
  match stored_type(node) {
    Some(found) => if !types.contains(found) {
      gather_types(mut types, node: ExpressionNode(found), path, maps)
      match rekeyed(node: ExpressionNode(found), path, maps, types) {
        ExpressionNode(changed) => mut types.insert(key: found, value: changed),
        _ => (),
      }
    },
    None => (),
  }
}

/// A type that is no node of a definition, changed: as `types` holds it.
fn rekeyed_type(
  stored: Option[Expression],
  types: Dict[Expression, Expression],
) -> Option[Expression] {
  match stored {
    Some(found) => Some(types.get(found) or found),
    None => None,
  }
}

/// A node with the ids and keys at and below it changed, its types included.
fn rekeyed(
  node: Node,
  path: ModulePath,
  maps: Dict[ModulePath, Dict[Int, Int]],
  types: Dict[Expression, Expression],
) -> Node {
  below := map_children(
    node,
    change: child -> rekeyed(node: child, path, maps, types),
  )
  own: Dict[Int, Int] = maps.get(path) or { Dict {} }
  match below {
    DefinitionNode(definition) => {
      form := match definition.form {
        Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
          mut changed: List[ModelDeclaration] = []
          for model in models {
            mut changed.push(
              ModelDeclaration {
                id: new_id(id: model.id, map: own),
                type_: model.type_,
              },
            )
          }
          Trait {
            type_parameters,
            supertraits,
            models: changed,
            contracts,
            laws,
            methods,
          }
        },
        Impl { type_parameters, trait_: implemented, target, models, laws, derived, methods } => {
          mut changed: List[ModelValue] = []
          for model in models {
            mut changed.push(
              ModelValue {
                model: new_key(key: model.model, maps),
                value: model.value,
              },
            )
          }
          mut proofs: List[LawProof] = []
          for stated in laws {
            mut proofs.push(
              LawProof {
                law_: new_key(key: stated.law_, maps),
                proof: stated.proof,
              },
            )
          }
          Impl {
            type_parameters,
            trait_: implemented,
            target,
            models: changed,
            laws: proofs,
            derived: match derived {
              Some(key) => new_key(key, maps),
              None => None,
            },
            methods,
          }
        },
        _ => definition.form,
      }
      DefinitionNode(
        Definition {
          id: new_id(id: definition.id, map: own),
          public: definition.public,
          form,
        },
      )
    },
    ExpressionNode(expression) => {
      form := match expression.form {
        Global { key } => Global { key: new_key(key, maps) },
        Call { target, arguments } => {
          mut changed: List[Argument] = []
          for argument in arguments {
            mut changed.push(
              Argument {
                parameter: new_key(key: argument.parameter, maps),
                value: argument.value,
              },
            )
          }
          Call { target: new_target(target, maps), arguments: changed }
        },
        Construct { named, value } => Construct {
          named: new_key(key: named, maps),
          value,
        },
        RecordLiteral { base, fields } => {
          mut changed: List[FieldValue] = []
          for field in fields {
            mut changed.push(
              FieldValue {
                field: new_key(key: field.field, maps),
                value: field.value,
              },
            )
          }
          RecordLiteral { base, fields: changed }
        },
        FieldAccess { record, field } => FieldAccess {
          record,
          field: new_key(key: field, maps),
        },
        Named { id, inner } => Named { id: new_id(id, map: own), inner },
        Atom { id } => Atom { id: new_id(id, map: own) },
        _ => expression.form,
      }
      ExpressionNode(
        Expression {
          type_: rekeyed_type(stored: expression.type_, types),
          form,
        },
      )
    },
    PatternNode(pattern) => {
      form := match pattern.form {
        NamedPattern { named, inner } => NamedPattern {
          named: new_key(key: named, maps),
          inner,
        },
        RecordPattern { fields, rest } => {
          mut changed: List[FieldPattern] = []
          for field in fields {
            mut changed.push(
              FieldPattern {
                field: new_key(key: field.field, maps),
                pattern: field.pattern,
              },
            )
          }
          RecordPattern { fields: changed, rest }
        },
        _ => pattern.form,
      }
      PatternNode(
        Pattern { type_: rekeyed_type(stored: pattern.type_, types), form },
      )
    },
    StatementNode(statement) => match statement {
      Unfold { functions } => StatementNode(
        Unfold { functions: new_keys(keys: functions, maps) },
      ),
      Calc { first, steps } => {
        mut changed: List[CalcStep] = []
        for step in steps {
          mut changed.push(
            CalcStep {
              relation: new_key(key: step.relation, maps),
              value: step.value,
              proof: step.proof,
            },
          )
        }
        StatementNode(Calc { first, steps: changed })
      },
      _ => below,
    },
    ParameterNode(parameter) => ParameterNode(
      Parameter {
        id: match parameter.id {
          Some(id) => new_id(id, map: own),
          None => None,
        },
        type_: parameter.type_,
        mode: parameter.mode,
        default: parameter.default,
      },
    ),
    FieldNode(field) => FieldNode(
      Field {
        id: new_id(id: field.id, map: own),
        public: field.public,
        type_: field.type_,
        default: field.default,
      },
    ),
    _ => below,
  }
}

fn new_target(
  target: Target,
  maps: Dict[ModulePath, Dict[Int, Int]],
) -> Target {
  match target {
    Static { definition, written_as } => Static {
      definition: new_key(key: definition, maps),
      written_as: match written_as {
        Some(key) => new_key(key, maps),
        None => None,
      },
    },
    Bound { type_parameter, method } => Bound {
      type_parameter,
      method: new_key(key: method, maps),
    },
    Dynamic { method } => Dynamic { method: new_key(key: method, maps) },
    Value { .. } => target,
  }
}
