//! A package loaded from its folder: its stored modules read from their
//! module files, its text modules elaborated against them, every id settled
//! by its name (SPEC.md 3.1), and what a module's file holds made from a
//! loaded module.

use std.fs.{Files}

use tree.{Module, ModulePath, Key, Expression, Comptime, Unfold}

use program.{WrittenPackage, WrittenPackageModule, Package, PackageModule, Problem}

use files.{SourcePackage, SourceModule}

use lex.{lex, line_column}

use parse.{parse_module}

use written.{WrittenModule}

use elaborate.{elaborate_package}

use walk.{Node, DefinitionNode, ExpressionNode, StatementNode, children}

use nodes.{interface_children, bodies, stored_type, own_keys}

use file_layout.{
  StoredModule,
  Check,
  ReferenceName,
  Dependency,
  Hash,
  IdTable,
  id_table,
  module_ids,
  references,
  sorted_keys,
}

use hashes.{interface_hash, code_hash, stamp_of}

use renumber.{kept_ids, renumbered}

use store.{PackageFiles, read_files}

/// A package as its commands use it: its files, every module stored (those
/// of module files as read, those of text as elaborated), and the text
/// modules for the places of their problems.
pub type Loaded = {
  pub files: PackageFiles,
  pub package: Package,
  pub source: SourcePackage,
}

/// What computing stamps keeps: each module by its path, its id table, and
/// the interface hash and the code hash of each definition asked for.
pub type Stamps = {
  pub modules: Dict[ModulePath, Module],
  pub tables: Dict[ModulePath, IdTable],
  pub hashes: Dict[Key, Hash],
  pub code_hashes: Dict[Key, Hash],
}

/// The package in `folder`, against its dependencies.
pub fn load_package(
  _folder: String,
  _name: Option[String],
  _dependencies: List[Package],
  cap disk: Files,
) -> Result[Loaded, List[String]] {
  files := read_files(_folder, _name, cap disk) except problem {
    return Err([problem])
  }
  load_files(files, _dependencies)
}

/// A package from its files read.
pub fn load_files(_files: PackageFiles, _dependencies: List[Package]) -> Result[Loaded, List[String]] {
  source := SourcePackage { name: _files.name, modules: _files.texts }
  stored := restored(_files)
  written := written_package(source)!
  elaborated := elaborate_among(written, stored, _dependencies) except problems {
    mut messages: List[String] = []
    for found in problems {
      mut messages.push(problem_text(source, found))
    }
    return Err(messages)
  }
  settled := settled_package(elaborated, _dependencies + [Package { name: _files.name, modules: stored }], None, "")
  mut modules: List[PackageModule] = stored
  for member in settled.modules {
    mut modules.push(member)
  }
  Ok(Loaded { files: _files, package: Package { name: _files.name, modules }, source })
}

/// The modules of a package's module files as stored modules.
pub fn restored(_files: PackageFiles) -> List[PackageModule] {
  mut modules: List[PackageModule] = []
  for file in _files.stored {
    mut modules.push(PackageModule { path: file.stored.path, module: file.stored.module })
  }
  modules
}

/// The folder a module's file sits in, among the modules of its package: its
/// own path when a module is below it (its file is the folder's `module`),
/// else its path without its last name.
pub fn folder_among(path: ModulePath, modules: List[ModulePath]) -> List[String] {
  count := len(path.path)
  for other in modules {
    if len(other.path) > count && take(other.path, count) == path.path {
      return path.path
    }
  }
  take(path.path, max(count - 1, 0))
}

/// The paths of these modules.
pub fn paths_of(_modules: List[PackageModule]) -> List[ModulePath] {
  mut paths: List[ModulePath] = []
  for module in _modules {
    mut paths.push(module.path)
  }
  paths
}

/// A package's texts lexed and parsed, or the problems found, each at its
/// place.
pub fn written_package(_source: SourcePackage) -> Result[WrittenPackage, List[String]] {
  mut messages: List[String] = []
  mut modules: List[WrittenPackageModule] = []
  for module in _source.modules {
    match written_module(module.text) {
      Ok(written) => mut modules.push(
        WrittenPackageModule { path: module.path, folder: module.folder, text: module.text, module: written },
      ),
      Err(found) => mut messages.push(located(module, found.position, found.message)),
    }
  }
  if len(messages) > 0 {
    return Err(messages)
  }
  Ok(WrittenPackage { name: _source.name, modules })
}

/// A module's text lexed and parsed, or the first problem, at its offset.
pub fn written_module(_text: String) -> Result[WrittenModule, Problem] {
  nowhere := ModulePath { package: "", path: [] }
  match lex(_text) {
    Ok(tokens) => match parse_module(tokens) {
      Ok(written) => Ok(written),
      Err(found) => Err(Problem { module: nowhere, position: found.position, message: found.message }),
    },
    Err(found) => Err(Problem { module: nowhere, position: found.position, message: found.message }),
  }
}

/// Elaborates written modules of a package whose other modules are stored:
/// the stored ones are read as a dependency's are.
pub fn elaborate_among(
  _written: WrittenPackage,
  _stored: List[PackageModule],
  _dependencies: List[Package],
) -> Result[Package, List[Problem]] {
  if len(_written.modules) == 0 {
    return Ok(Package { name: _written.name, modules: [] })
  }
  if len(_stored) == 0 {
    return elaborate_package(_written, _dependencies)
  }
  elaborate_package(_written, _dependencies + [Package { name: _written.name, modules: _stored }])
}

/// SPEC.md 2.11's `elaborate_into`: a module's text, as written, elaborated
/// into the place of its stored form: each id the stored form declares is
/// kept by its name in its own scope (3.1), and every other name draws one
/// from `seed`. `others` are the package's other modules, stored; `around`
/// its dependencies.
pub fn elaborate_into(
  _stored: PackageModule,
  _written: WrittenModule,
  _others: List[PackageModule],
  _around: List[Package],
  _seed: String,
) -> Result[PackageModule, List[Problem]] {
  package := WrittenPackage {
    name: _stored.path.package,
    modules: [
      WrittenPackageModule {
        path: _stored.path,
        folder: folder_among(path: _stored.path, modules: paths_of(_others)),
        text: "",
        module: _written,
      },
    ],
  }
  elaborated := elaborate_among(package, _others, _around)!
  context := _around + [Package { name: _stored.path.package, modules: _others }]
  settled := settled_package(elaborated, context, Some([_stored]), _seed)
  for member in settled.modules {
    if member.path == _stored.path {
      return Ok(member)
    }
  }
  Err([Problem { module: _stored.path, position: 0, message: "the text holds no module" }])
}

/// The names these packages' modules give: of each key, and of each id
/// whatever its module (the id of a structural field or parameter follows
/// from its name alone, so every module that names it gives it one name).
pub type Named = { pub keys: Dict[Key, String], pub ids: Dict[Int, String] }

/// The names of these packages' modules.
pub fn named_in(_packages: List[Package]) -> Named {
  mut keys: Dict[Key, String] = Dict {}
  mut ids: Dict[Int, String] = Dict {}
  for package in _packages {
    for member in package.modules {
      for (id, name) in items(member.module.names) {
        mut keys.insert(Key { module: member.path, id }, name)
        if !ids.contains(id) {
          mut ids.insert(id, name)
        }
      }
    }
  }
  Named { keys, ids }
}

/// The name of every key these packages' modules name.
pub fn names_world(_packages: List[Package]) -> Dict[Key, String] {
  mut world: Dict[Key, String] = Dict {}
  for package in _packages {
    for member in package.modules {
      for (id, name) in items(member.module.names) {
        mut world.insert(Key { module: member.path, id }, name)
      }
    }
  }
  world
}

/// What settling a package's ids gave: the package, and for each module
/// the places whose ids are gone.
pub type Settled = { pub modules: List[PackageModule], pub removed: List[Removed] }

/// A place of a module's stored form that its new form has no more.
pub type Removed = { pub module: ModulePath, pub place: String }

/// A package just elaborated, each id of its modules settled (SPEC.md 3.1):
/// a module with a stored form among `stored` takes that form's id for each
/// name that is still at its place, and every other name draws its id from
/// `seed`, its module and its place. `around` are the packages the modules
/// were elaborated against.
pub fn settled_package(
  _fresh: Package,
  _around: List[Package],
  _stored: Option[List[PackageModule]],
  _seed: String,
) -> Settled {
  fresh_world := names_world(_around + [_fresh])
  stored_world := names_world(_around + [Package { name: _fresh.name, modules: _stored or [] }])
  mut maps: Dict[ModulePath, Dict[Int, Int]] = Dict {}
  mut removed: List[Removed] = []
  for member in _fresh.modules {
    mut earlier: Option[Module] = None
    for known in _stored or [] {
      if known.path == member.path {
        earlier = Some(known.module)
      }
    }
    kept := kept_ids(member.path, member.module, fresh_world, earlier, stored_world, _seed)
    mut maps.insert(member.path, kept.ids)
    for place in kept.removed {
      mut removed.push(Removed { module: member.path, place })
    }
  }
  mut modules: List[PackageModule] = []
  for member in _fresh.modules {
    mut modules.push(
      PackageModule { path: member.path, module: renumbered(member.path, member.module, maps) },
    )
  }
  Settled { modules, removed }
}

/// `file:line:column: message` for a byte offset of a module's text.
pub fn located(_module: SourceModule, _position: Int, _message: String) -> String {
  place := line_column(_module.text, _position)
  _module.file
    + ":"
    + Display.text(place.line)
    + ":"
    + Display.text(place.column)
    + ": "
    + _message
}

/// A problem as a message at its place in its module's file.
pub fn problem_text(_source: SourcePackage, _problem: Problem) -> String {
  for module in _source.modules {
    if module.path == _problem.module {
      return located(module, _problem.position, _problem.message)
    }
  }
  join(_problem.module.path, ".") + ": " + _problem.message
}

/// Nothing computed yet, over these packages' modules.
pub fn stamps_over(_packages: List[Package]) -> Stamps {
  mut modules: Dict[ModulePath, Module] = Dict {}
  for package in _packages {
    for member in package.modules {
      mut modules.insert(member.path, member.module)
    }
  }
  Stamps { modules, tables: Dict {}, hashes: Dict {}, code_hashes: Dict {} }
}

/// Takes the hashes the entries of these stored modules hold as their
/// definitions' (SPEC.md 4.10: hashes are trusted on read), for the modules
/// among `unchanged`.
pub fn trust_entries(mut _stamps: Stamps, _files: PackageFiles, _unchanged: List[ModulePath]) {
  for file in _files.stored {
    if contains(_unchanged, file.stored.path) {
      mut index := 0
      for definition in file.stored.module.definitions {
        match get(file.hashes, index) {
          Some(held) => {
            key := Key { module: file.stored.path, id: definition.id }
            mut _stamps.hashes.insert(key, held.interface_hash)
            mut _stamps.code_hashes.insert(key, held.code_hash)
          },
          None => (),
        }
        index += 1
      }
    }
  }
}

/// The top-level definition that declares a key's id: its key, when the
/// key's module is among the stamps' and declares the id.
fn owner_of(mut _stamps: Stamps, _key: Key) -> Option[Key] {
  module := _stamps.modules.get(_key.module) or {
    return None
  }
  if !_stamps.tables.contains(_key.module) {
    mut _stamps.tables.insert(_key.module, id_table(module.definitions))
  }
  table := _stamps.tables.get(_key.module) or {
    return None
  }
  place := table.positions.get(_key.id) or {
    return None
  }
  owner := get(table.owners, place) or {
    return None
  }
  top := get(table.ids, owner) or {
    return None
  }
  if top > 0 && top < 4294967296 {
    Some(Key { module: _key.module, id: top })
  } else {
    None
  }
}

/// The interface hash of the definition a key names.
fn hash_of_key(mut _stamps: Stamps, _key: Key) -> Option[Hash] {
  match _stamps.hashes.get(_key) {
    Some(known) => return Some(known),
    None => (),
  }
  module := _stamps.modules.get(_key.module) or {
    return None
  }
  for definition in module.definitions {
    if definition.id == _key.id {
      found := interface_hash(_key.module, definition)
      mut _stamps.hashes.insert(_key, found)
      return Some(found)
    }
  }
  None
}

/// The code hash of the definition a key names.
fn code_hash_of_key(mut _stamps: Stamps, _key: Key) -> Option[Hash] {
  match _stamps.code_hashes.get(_key) {
    Some(known) => return Some(known),
    None => (),
  }
  module := _stamps.modules.get(_key.module) or {
    return None
  }
  for definition in module.definitions {
    if definition.id == _key.id {
      found := code_hash(_key.module, definition)
      mut _stamps.code_hashes.insert(_key, found)
      return Some(found)
    }
  }
  None
}

/// Adds the keys whose bodies a check of the node relies on (SPEC.md 4.7):
/// the functions an `unfold` names, and every key a `comptime` expression
/// names, since it is evaluated.
fn add_body_named(mut _found: Dict[Key, Bool], _node: Node) {
  match _node {
    StatementNode(Unfold { functions }) => {
      for key in functions {
        mut _found.insert(key, true)
      }
    },
    ExpressionNode(expression) => match expression.form {
      Comptime { value } => add_every_key(mut _found, ExpressionNode(value)),
      _ => (),
    },
    _ => (),
  }
  for child in children(_node) {
    add_body_named(mut _found, child)
  }
}

/// Adds every key named at and below a node.
fn add_every_key(mut _found: Dict[Key, Bool], _node: Node) {
  for key in own_keys(_node) {
    mut _found.insert(key, true)
  }
  for child in children(_node) {
    add_every_key(mut _found, child)
  }
}

/// Adds the keys named at and below a node, and in their types.
fn add_named(mut _found: Dict[Key, Bool], mut _seen: Dict[Expression, Bool], _node: Node) {
  for key in own_keys(_node) {
    mut _found.insert(key, true)
  }
  match stored_type(_node) {
    Some(stored) => if !_seen.contains(stored) {
      mut _seen.insert(stored, true)
      add_named(mut _found, mut _seen, ExpressionNode(stored))
    },
    None => (),
  }
  for child in interface_children(_node) {
    add_named(mut _found, mut _seen, child)
  }
}

/// What each definition of a module relies on (SPEC.md 4.7): the
/// definitions, of any module, that declare the keys its nodes and their
/// types name, sorted by key, each on its body when an `unfold` or a
/// `comptime` evaluation reads it; and the stamp, the hash of their hashes
/// in that order: a body dependency's code hash, any other's interface hash.
pub fn checks_of(mut _stamps: Stamps, _member: PackageModule) -> List[Check] {
  mut checks: List[Check] = []
  mut seen: Dict[Expression, Bool] = Dict {}
  for definition in _member.module.definitions {
    mut named: Dict[Key, Bool] = Dict {}
    add_named(mut named, mut seen, DefinitionNode(definition))
    for body in bodies(definition) {
      add_named(mut named, mut seen, ExpressionNode(body))
    }
    seen = Dict {}
    mut through_bodies: Dict[Key, Bool] = Dict {}
    add_body_named(mut through_bodies, DefinitionNode(definition))
    own := Key { module: _member.path, id: definition.id }
    mut on_bodies: Dict[Key, Bool] = Dict {}
    for (key, _) in items(through_bodies) {
      mut named.insert(key, true)
      match owner_of(mut _stamps, key) {
        Some(top) => mut on_bodies.insert(top, true),
        None => (),
      }
    }
    mut owners: Dict[Key, Bool] = Dict {}
    for (key, _) in items(named) {
      match owner_of(mut _stamps, key) {
        Some(top) => if top != own {
          mut owners.insert(top, true)
        },
        None => (),
      }
    }
    mut keys: List[Key] = []
    for (key, _) in items(owners) {
      mut keys.push(key)
    }
    mut dependencies: List[Dependency] = []
    mut relied: List[Hash] = []
    for key in sorted_keys(keys) {
      on_body := on_bodies.contains(key)
      mut dependencies.push(Dependency { key, on_body })
      held := if on_body {
        code_hash_of_key(mut _stamps, key)
      } else {
        hash_of_key(mut _stamps, key)
      }
      match held {
        Some(found) => mut relied.push(found),
        None => (),
      }
    }
    mut checks.push(Check { dependencies, stamp: stamp_of(relied) })
  }
  checks
}

/// A loaded module as its file holds it, with these checks: each key of
/// another module takes the name its module gives it.
pub fn stored_form(
  _named: Named,
  _member: PackageModule,
  _checks: List[Check],
) -> Result[StoredModule, String] {
  table := module_ids(_member.module)
  used := references(_member.path, _member.module, _checks, table.positions) except problem {
    return Err(join(_member.path.path, ".") + ": " + problem.message)
  }
  mut names: List[ReferenceName] = []
  for key in used.keys {
    mut names.push(
      ReferenceName {
        key,
        name: _named.keys.get(key) or (_named.ids.get(key.id) or f"id_{key.id}"),
      },
    )
  }
  Ok(StoredModule { path: _member.path, module: _member.module, references: names, checks: _checks })
}
