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
pub fn drawn(_seed: String, _path: ModulePath, _place: String, mut _taken: Dict[Int, Bool]) -> Id {
  text := f"{_seed}:{_path.package}:{join(_path.path, ".")}:{_place}"
  mut candidate := mixed(text, 1)
  mut attempt := 1
  while candidate <= 0 || _taken.contains(candidate) {
    attempt += 1
    candidate = mixed(text, attempt)
  }
  mut _taken.insert(candidate, true)
  if candidate > 0 && candidate < 2147483648 {
    candidate
  } else {
    1
  }
}

/// A number below 2^31 - 1 that follows from a text and an attempt: the
/// text's bytes as the digits of a number in base 257, modulo that prime.
fn mixed(_text: String, _attempt: Int) -> Int {
  mut value := _attempt % 2147483647
  mut index := 0
  while index < byte_len(_text) {
    value = (value * 257 + Int(byte_at(_text, index)) + 1) % 2147483647
    index += 1
  }
  value = (value * 257 + _attempt) % 2147483647
  value
}

/// Every id a module's nodes declare, each once, with its place. `world`
/// gives the names of the keys an impl's trait and target hold.
pub fn placed_ids(_path: ModulePath, _module: Module, _world: Dict[Key, String]) -> List[Placed] {
  mut found: List[Placed] = []
  mut seen: Dict[Int, Bool] = Dict {}
  mut places: Dict[String, Int] = Dict {}
  for definition in _module.definitions {
    top := match definition.form {
      Impl { _trait: implemented, target, .. } => impl_place(_path, _module, _world, implemented, target),
      _ => _module.names.get(definition.id) or "",
    }
    add_placed(mut found, mut seen, mut places, _module, "", top, DefinitionNode(definition))
    inner := unique_place(places, top)
    for body in bodies(definition) {
      add_placed(mut found, mut seen, mut places, _module, inner + ".{}", "", ExpressionNode(body))
    }
  }
  found
}

/// The place of a top-level definition: its name, or an impl's trait and
/// target.
pub fn definition_place(
  _path: ModulePath,
  _module: Module,
  _world: Dict[Key, String],
  _definition: Definition,
) -> String {
  match _definition.form {
    Impl { _trait: implemented, target, .. } => impl_place(_path, _module, _world, implemented, target),
    _ => _module.names.get(_definition.id) or "",
  }
}

/// The place a new id of this name would take: the name, or with `#n` when
/// the place is taken `n - 1` times already.
fn unique_place(_places: Dict[String, Int], _place: String) -> String {
  count := _places.get(_place) or 0
  if count <= 1 {
    _place
  } else {
    f"{_place}#{count}"
  }
}

/// Adds the ids declared at and below a node. `top` names the node itself
/// when it is a top-level definition; any other id is named by the module.
fn add_placed(
  mut _found: List[Placed],
  mut _seen: Dict[Int, Bool],
  mut _places: Dict[String, Int],
  _module: Module,
  _scope: String,
  _top: String,
  _node: Node,
) {
  mut inner := _scope
  mut first := true
  for id in declared_ids(_node) {
    if !_seen.contains(id) {
      mut _seen.insert(id, true)
      name := if first && _top != "" {
        _top
      } else {
        _module.names.get(id) or ""
      }
      base := if _scope == "" {
        name
      } else {
        _scope + "." + name
      }
      count := (_places.get(base) or 0) + 1
      mut _places.insert(base, count)
      place := if count <= 1 {
        base
      } else {
        f"{base}#{count}"
      }
      mut _found.push(Placed { place, id })
      if first {
        inner = place
      }
    } else if first {
      name := _module.names.get(id) or ""
      inner = if _scope == "" {
        name
      } else {
        _scope + "." + name
      }
    }
    first = false
  }
  for child in interface_children(_node) {
    add_placed(mut _found, mut _seen, mut _places, _module, inner, "", child)
  }
}

/// An impl's place: `impl TRAIT for TARGET`, each written as the names of
/// the keys it holds.
fn impl_place(
  _path: ModulePath,
  _module: Module,
  _world: Dict[Key, String],
  _implemented: Option[Expression],
  _target: Expression,
) -> String {
  of_trait := match _implemented {
    Some(named) => key_names(_path, _module, _world, named) + " for ",
    None => "",
  }
  "impl " + of_trait + key_names(_path, _module, _world, _target)
}

/// The names of the keys an expression holds, in order, between spaces.
fn key_names(_path: ModulePath, _module: Module, _world: Dict[Key, String], _expression: Expression) -> String {
  mut names: List[String] = []
  add_key_names(mut names, _path, _module, _world, ExpressionNode(_expression))
  join(names, " ")
}

fn add_key_names(
  mut _names: List[String],
  _path: ModulePath,
  _module: Module,
  _world: Dict[Key, String],
  _node: Node,
) {
  for key in own_keys(_node) {
    name := if key.module == _path {
      _module.names.get(key.id) or (_world.get(key) or f"#{key.id}")
    } else {
      _world.get(key) or f"#{key.id}"
    }
    mut _names.push(name)
  }
  for child in interface_children(_node) {
    add_key_names(mut _names, _path, _module, _world, child)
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
  _path: ModulePath,
  _fresh: Module,
  _fresh_world: Dict[Key, String],
  _stored: Option[Module],
  _stored_world: Dict[Key, String],
  _seed: String,
) -> Kept {
  mut earlier: Dict[String, Int] = Dict {}
  mut taken: Dict[Int, Bool] = Dict {}
  mut old_places: List[Placed] = []
  match _stored {
    Some(module) => {
      for placed in placed_ids(_path, module, _stored_world) {
        if !is_derived(placed.id) {
          mut old_places.push(placed)
        }
      }
      for placed in old_places {
        mut earlier.insert(placed.place, placed.id)
        mut taken.insert(placed.id, true)
      }
      for (id, _) in items(module.names) {
        mut taken.insert(id, true)
      }
    },
    None => (),
  }
  mut new_places: List[Placed] = []
  for placed in placed_ids(_path, _fresh, _fresh_world) {
    if !is_derived(placed.id) {
      mut new_places.push(placed)
    }
  }
  mut declared: Dict[Int, Bool] = Dict {}
  for placed in new_places {
    mut declared.insert(placed.id, true)
  }
  for (id, _) in items(_fresh.names) {
    if !declared.contains(id) {
      mut taken.insert(id, true)
    }
  }
  mut ids: Dict[Int, Int] = Dict {}
  mut still: Dict[String, Bool] = Dict {}
  for placed in new_places {
    mut still.insert(placed.place, true)
    match earlier.get(placed.place) {
      Some(id) => mut ids.insert(placed.id, id),
      None => (),
    }
  }
  for placed in new_places {
    if !ids.contains(placed.id) {
      mut ids.insert(placed.id, drawn(_seed, _path, placed.place, mut taken))
    }
  }
  mut removed: List[String] = []
  for placed in old_places {
    if !still.contains(placed.place) && !contains(placed.place, ".{}") {
      mut removed.push(placed.place)
    }
  }
  Kept { module: _fresh, ids, removed }
}

/// A module with every id and key changed as `maps` says: for a module's
/// path, the new id of each of its ids. An id no map names stays.
pub fn renumbered(_path: ModulePath, _module: Module, _maps: Dict[ModulePath, Dict[Int, Int]]) -> Module {
  own := _maps.get(_path) or Dict {}
  mut types: Dict[Expression, Expression] = Dict {}
  for definition in _module.definitions {
    gather_types(mut types, DefinitionNode(definition), _path, _maps)
  }
  mut definitions: List[Definition] = []
  for definition in _module.definitions {
    match rekeyed(DefinitionNode(definition), _path, _maps, types) {
      DefinitionNode(changed) => mut definitions.push(changed),
      _ => mut definitions.push(definition),
    }
  }
  mut imports: List[Import] = []
  for imported in _module.imports {
    match imported {
      WholeModule { .. } => mut imports.push(imported),
      Names { module, names } => {
        mut changed: List[ImportedName] = []
        for name in names {
          match name {
            ImportedDefinition { key, alias } => mut changed.push(
              ImportedDefinition { key: new_key(key, _maps), alias },
            ),
            ImportedModule { .. } => mut changed.push(name),
          }
        }
        mut imports.push(Names { module, names: changed })
      },
    }
  }
  mut names: Dict[Id, String] = Dict {}
  for (id, name) in items(_module.names) {
    mut names.insert(new_id(id, own), name)
  }
  mut local_names: Dict[NodeKey, String] = Dict {}
  for (key, name) in items(_module.local_names) {
    mut local_names.insert(NodeKey { definition: new_id(key.definition, own), node: key.node }, name)
  }
  mut docs: Dict[NodeKey, List[String]] = Dict {}
  for (key, lines) in items(_module.docs) {
    mut docs.insert(NodeKey { definition: new_id(key.definition, own), node: key.node }, lines)
  }
  mut comments: Dict[NodeKey, List[String]] = Dict {}
  for (key, lines) in items(_module.comments) {
    mut comments.insert(NodeKey { definition: new_id(key.definition, own), node: key.node }, lines)
  }
  Module { doc: _module.doc, imports, definitions, names, local_names, docs, comments }
}

/// The id an id becomes.
fn new_id(_id: Id, _map: Dict[Int, Int]) -> Id {
  changed := _map.get(_id) or _id
  if changed > 0 && changed < 4294967296 {
    changed
  } else {
    _id
  }
}

/// The key a key becomes.
fn new_key(_key: Key, _maps: Dict[ModulePath, Dict[Int, Int]]) -> Key {
  match _maps.get(_key.module) {
    Some(map) => Key { module: _key.module, id: new_id(_key.id, map) },
    None => _key,
  }
}

fn new_keys(_keys: List[Key], _maps: Dict[ModulePath, Dict[Int, Int]]) -> List[Key] {
  mut changed: List[Key] = []
  for key in _keys {
    mut changed.push(new_key(key, _maps))
  }
  changed
}

/// Enters each type of the nodes at and below a node, changed, in
/// `types`: a type is changed once, after the types its own nodes have.
fn gather_types(
  mut _types: Dict[Expression, Expression],
  _node: Node,
  _path: ModulePath,
  _maps: Dict[ModulePath, Dict[Int, Int]],
) {
  for child in children(_node) {
    gather_types(mut _types, child, _path, _maps)
  }
  match stored_type(_node) {
    Some(found) => if !_types.contains(found) {
      gather_types(mut _types, ExpressionNode(found), _path, _maps)
      match rekeyed(ExpressionNode(found), _path, _maps, _types) {
        ExpressionNode(changed) => mut _types.insert(found, changed),
        _ => (),
      }
    },
    None => (),
  }
}

/// A type that is no node of a definition, changed: as `types` holds it.
fn rekeyed_type(_stored: Option[Expression], _types: Dict[Expression, Expression]) -> Option[Expression] {
  match _stored {
    Some(found) => Some(_types.get(found) or found),
    None => None,
  }
}

/// A node with the ids and keys at and below it changed, its types included.
fn rekeyed(
  _node: Node,
  _path: ModulePath,
  _maps: Dict[ModulePath, Dict[Int, Int]],
  _types: Dict[Expression, Expression],
) -> Node {
  below := map_children(_node, child -> rekeyed(child, _path, _maps, _types))
  own := _maps.get(_path) or Dict {}
  match below {
    DefinitionNode(definition) => {
      form := match definition.form {
        Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
          mut changed: List[ModelDeclaration] = []
          for model in models {
            mut changed.push(ModelDeclaration { id: new_id(model.id, own), _type: model._type })
          }
          Trait { type_parameters, supertraits, models: changed, contracts, laws, methods }
        },
        Impl { type_parameters, _trait: implemented, target, models, laws, derived, methods } => {
          mut changed: List[ModelValue] = []
          for model in models {
            mut changed.push(ModelValue { model: new_key(model.model, _maps), value: model.value })
          }
          mut proofs: List[LawProof] = []
          for stated in laws {
            mut proofs.push(LawProof { _law: new_key(stated._law, _maps), proof: stated.proof })
          }
          Impl {
            type_parameters,
            _trait: implemented,
            target,
            models: changed,
            laws: proofs,
            derived: match derived {
              Some(key) => Some(new_key(key, _maps)),
              None => None,
            },
            methods,
          }
        },
        _ => definition.form,
      }
      DefinitionNode(Definition { id: new_id(definition.id, own), public: definition.public, form })
    },
    ExpressionNode(expression) => {
      form := match expression.form {
        Global { key } => Global { key: new_key(key, _maps) },
        Call { target, arguments } => {
          mut changed: List[Argument] = []
          for argument in arguments {
            mut changed.push(Argument { parameter: new_key(argument.parameter, _maps), value: argument.value })
          }
          Call { target: new_target(target, _maps), arguments: changed }
        },
        Construct { named, value } => Construct { named: new_key(named, _maps), value },
        RecordLiteral { base, fields } => {
          mut changed: List[FieldValue] = []
          for field in fields {
            mut changed.push(FieldValue { field: new_key(field.field, _maps), value: field.value })
          }
          RecordLiteral { base, fields: changed }
        },
        FieldAccess { record, field } => FieldAccess { record, field: new_key(field, _maps) },
        Named { id, inner } => Named { id: new_id(id, own), inner },
        Atom { id } => Atom { id: new_id(id, own) },
        _ => expression.form,
      }
      ExpressionNode(Expression { _type: rekeyed_type(expression._type, _types), form })
    },
    PatternNode(pattern) => {
      form := match pattern.form {
        NamedPattern { named, inner } => NamedPattern { named: new_key(named, _maps), inner },
        RecordPattern { fields, rest } => {
          mut changed: List[FieldPattern] = []
          for field in fields {
            mut changed.push(FieldPattern { field: new_key(field.field, _maps), pattern: field.pattern })
          }
          RecordPattern { fields: changed, rest }
        },
        _ => pattern.form,
      }
      PatternNode(Pattern { _type: rekeyed_type(pattern._type, _types), form })
    },
    StatementNode(statement) => match statement {
      Unfold { functions } => StatementNode(Unfold { functions: new_keys(functions, _maps) }),
      Calc { first, steps } => {
        mut changed: List[CalcStep] = []
        for step in steps {
          mut changed.push(CalcStep { relation: new_key(step.relation, _maps), value: step.value, proof: step.proof })
        }
        StatementNode(Calc { first, steps: changed })
      },
      _ => below,
    },
    ParameterNode(parameter) => ParameterNode(Parameter {
      id: match parameter.id {
        Some(id) => Some(new_id(id, own)),
        None => None,
      },
      _type: parameter._type,
      mode: parameter.mode,
      default: parameter.default,
    }),
    FieldNode(field) => FieldNode(Field {
      id: new_id(field.id, own),
      public: field.public,
      _type: field._type,
      default: field.default,
    }),
    _ => below,
  }
}

fn new_target(_target: Target, _maps: Dict[ModulePath, Dict[Int, Int]]) -> Target {
  match _target {
    Static { definition, written_as } => Static {
      definition: new_key(definition, _maps),
      written_as: match written_as {
        Some(key) => Some(new_key(key, _maps)),
        None => None,
      },
    },
    Bound { type_parameter, method } => Bound { type_parameter, method: new_key(method, _maps) },
    Dynamic { method } => Dynamic { method: new_key(method, _maps) },
    Value { .. } => _target,
  }
}
