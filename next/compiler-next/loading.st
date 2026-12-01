//! A package loaded from its folder: its stored modules read from their
//! module files, its text modules elaborated against them, every id settled
//! by its name (SPEC.md 3.1), and what a module's file holds made from a
//! loaded module.

use std.fs.Files
use tree.{Module, ModulePath, Key, Expression, Comptime, Unfold}
use program.{
  WrittenPackage,
  WrittenPackageModule,
  Package,
  PackageModule,
  Problem,
}
use files.{SourcePackage, SourceModule}
use lex.{lex, line_column}
use parse.parse_module
use written.WrittenModule
use elaborate.elaborate_package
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
  folder: String,
  name: Option[String],
  dependencies: List[Package],
  cap disk: Files,
) -> Result[Loaded, List[String]] {
  files := read_files(folder, name, cap disk) except problem {
    return Err([problem])
  }
  load_files(files, dependencies)
}

/// A package from its files read.
pub fn load_files(
  files: PackageFiles,
  dependencies: List[Package],
) -> Result[Loaded, List[String]] {
  source := SourcePackage { name: files.name, modules: files.texts }
  stored := restored(files)
  written := written_package(source)!
  elaborated := elaborate_among(written, stored, dependencies) except problems {
    mut messages: List[String] = []
    for found in problems {
      mut messages.push(problem_text(source, problem: found))
    }
    return messages
  }
  settled := settled_package(
    fresh: elaborated,
    around: dependencies + [Package { name: files.name, modules: stored }],
    stored: None,
    seed: "",
  )
  mut modules := stored
  for member in settled.modules {
    mut modules.push(member)
  }
  Loaded { files, package: Package { name: files.name, modules }, source }
}

/// The modules of a package's module files as stored modules.
pub fn restored(_files: PackageFiles) -> List[PackageModule] {
  mut modules: List[PackageModule] = []
  for file in _files.stored {
    mut modules.push(
      PackageModule { path: file.stored.path, module: file.stored.module },
    )
  }
  modules
}

/// The folder a module's file sits in, among the modules of its package: its
/// own path when a module is below it (its file is the folder's `module`),
/// else its path without its last name.
pub fn folder_among(
  path: ModulePath,
  modules: List[ModulePath],
) -> List[String] {
  count := path.path.len()
  for other in modules {
    if other.path.len() > count && other.path.take(count) == path.path {
      return path.path
    }
  }
  path.path.take((count - 1).max(0))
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
pub fn written_package(
  _source: SourcePackage,
) -> Result[WrittenPackage, List[String]] {
  mut messages: List[String] = []
  mut modules: List[WrittenPackageModule] = []
  for module in _source.modules {
    match written_module(module.text) {
      Ok(written) => mut modules.push(
        WrittenPackageModule {
          path: module.path,
          folder: module.folder,
          text: module.text,
          module: written,
        },
      ),
      Err(found) => mut messages.push(
        located(module, position: found.position, message: found.message),
      ),
    }
  }
  if messages.len() > 0 {
    return messages
  }
  WrittenPackage { name: _source.name, modules }
}

/// A module's text lexed and parsed, or the first problem, at its offset.
pub fn written_module(_text: String) -> Result[WrittenModule, Problem] {
  nowhere := ModulePath { package: "", path: [] }
  match lex(_text) {
    Ok(tokens) => match parse_module(tokens) {
      Ok(written) => written,
      Err(found) => Problem {
        module: nowhere,
        position: found.position,
        message: found.message,
      },
    },
    Err(found) => Problem {
      module: nowhere,
      position: found.position,
      message: found.message,
    },
  }
}

/// Elaborates written modules of a package whose other modules are stored:
/// the stored ones are read as a dependency's are.
pub fn elaborate_among(
  written: WrittenPackage,
  stored: List[PackageModule],
  dependencies: List[Package],
) -> Result[Package, List[Problem]] {
  if written.modules.len() == 0 {
    return Package { name: written.name, modules: [] }
  }
  if stored.len() == 0 {
    return elaborate_package(written, dependencies)
  }
  elaborate_package(
    written,
    dependencies: dependencies
      + [Package { name: written.name, modules: stored }],
  )
}

/// SPEC.md 2.11's `elaborate_into`: a module's text, as written, elaborated
/// into the place of its stored form: each id the stored form declares is
/// kept by its name in its own scope (3.1), and every other name draws one
/// from `seed`. `others` are the package's other modules, stored; `around`
/// its dependencies.
pub fn elaborate_into(
  stored: PackageModule,
  written: WrittenModule,
  others: List[PackageModule],
  around: List[Package],
  seed: String,
) -> Result[PackageModule, List[Problem]] {
  package := WrittenPackage {
    name: stored.path.package,
    modules: [
      WrittenPackageModule {
        path: stored.path,
        folder: folder_among(path: stored.path, modules: paths_of(others)),
        text: "",
        module: written,
      },
    ],
  }
  elaborated := elaborate_among(
    written: package,
    stored: others,
    dependencies: around,
  )!
  context := around + [Package { name: stored.path.package, modules: others }]
  settled := settled_package(
    fresh: elaborated,
    around: context,
    stored: Some([stored]),
    seed,
  )
  for member in settled.modules {
    if member.path == stored.path {
      return member
    }
  }
  Err(
    [
      Problem {
        module: stored.path,
        position: 0,
        message: "the text holds no module",
      },
    ],
  )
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
      for (id, name) in member.module.names.items() {
        mut keys.insert(key: Key { module: member.path, id }, value: name)
        if !ids.contains(id) {
          mut ids.insert(key: id, value: name)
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
      for (id, name) in member.module.names.items() {
        mut world.insert(key: Key { module: member.path, id }, value: name)
      }
    }
  }
  world
}

/// What settling a package's ids gave: the package, and for each module
/// the places whose ids are gone.
pub type Settled = {
  pub modules: List[PackageModule],
  pub removed: List[Removed],
}

/// A place of a module's stored form that its new form has no more.
pub type Removed = { pub module: ModulePath, pub place: String }

/// A package just elaborated, each id of its modules settled (SPEC.md 3.1):
/// a module with a stored form among `stored` takes that form's id for each
/// name that is still at its place, and every other name draws its id from
/// `seed`, its module and its place. `around` are the packages the modules
/// were elaborated against.
pub fn settled_package(
  fresh: Package,
  around: List[Package],
  stored: Option[List[PackageModule]],
  seed: String,
) -> Settled {
  fresh_world := names_world(around + [fresh])
  stored_world := names_world(
    around + [Package { name: fresh.name, modules: stored or [] }],
  )
  mut maps: Dict[ModulePath, Dict[Int, Int]] = Dict {}
  mut removed: List[Removed] = []
  for member in fresh.modules {
    mut earlier: Option[Module] = None
    for known in stored or [] {
      if known.path == member.path {
        earlier = Some(known.module)
      }
    }
    kept := kept_ids(
      path: member.path,
      fresh: member.module,
      fresh_world,
      stored: earlier,
      stored_world,
      seed,
    )
    mut maps.insert(key: member.path, value: kept.ids)
    for place in kept.removed {
      mut removed.push(Removed { module: member.path, place })
    }
  }
  mut modules: List[PackageModule] = []
  for member in fresh.modules {
    mut modules.push(
      PackageModule {
        path: member.path,
        module: renumbered(path: member.path, module: member.module, maps),
      },
    )
  }
  Settled { modules, removed }
}

/// `file:line:column: message` for a byte offset of a module's text.
pub fn located(module: SourceModule, position: Int, message: String) -> String {
  place := line_column(text: module.text, position)
  module.file
    + ":"
    + place.line.text()
    + ":"
    + place.column.text()
    + ": "
    + message
}

/// A problem as a message at its place in its module's file.
pub fn problem_text(source: SourcePackage, problem: Problem) -> String {
  for module in source.modules {
    if module.path == problem.module {
      return located(
        module,
        position: problem.position,
        message: problem.message,
      )
    }
  }
  join(parts: problem.module.path, separator: ".") + ": " + problem.message
}

/// Nothing computed yet, over these packages' modules.
pub fn stamps_over(_packages: List[Package]) -> Stamps {
  mut modules: Dict[ModulePath, Module] = Dict {}
  for package in _packages {
    for member in package.modules {
      mut modules.insert(key: member.path, value: member.module)
    }
  }
  Stamps { modules, tables: Dict {}, hashes: Dict {}, code_hashes: Dict {} }
}

/// Takes the hashes the entries of these stored modules hold as their
/// definitions' (SPEC.md 4.10: hashes are trusted on read), for the modules
/// among `unchanged`.
pub fn trust_entries(
  mut stamps: Stamps,
  files: PackageFiles,
  unchanged: List[ModulePath],
) {
  for file in files.stored {
    if unchanged.contains(file.stored.path) {
      mut index := 0
      for definition in file.stored.module.definitions {
        match file.hashes.get(index) {
          Some(held) => {
            key := Key { module: file.stored.path, id: definition.id }
            mut stamps.hashes.insert(key, value: held.interface_hash)
            mut stamps.code_hashes.insert(key, value: held.code_hash)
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
fn owner_of(mut stamps: Stamps, key: Key) -> Option[Key] {
  module := stamps.modules.get(key.module) or { return None }
  if !stamps.tables.contains(key.module) {
    mut stamps.tables.insert(
      key: key.module,
      value: id_table(module.definitions),
    )
  }
  table := stamps.tables.get(key.module) or { return None }
  place := table.positions.get(key.id) or { return None }
  owner := table.owners.get(place) or { return None }
  top := table.ids.get(owner) or { return None }
  if top > 0 && top < 4294967296 {
    Key { module: key.module, id: top }
  } else {
    None
  }
}

/// The interface hash of the definition a key names.
fn hash_of_key(mut stamps: Stamps, key: Key) -> Option[Hash] {
  match stamps.hashes.get(key) {
    Some(known) => return known,
    None => (),
  }
  module := stamps.modules.get(key.module) or { return None }
  for definition in module.definitions {
    if definition.id == key.id {
      found := interface_hash(own: key.module, definition)
      mut stamps.hashes.insert(key, value: found)
      return found
    }
  }
  None
}

/// The code hash of the definition a key names.
fn code_hash_of_key(mut stamps: Stamps, key: Key) -> Option[Hash] {
  match stamps.code_hashes.get(key) {
    Some(known) => return known,
    None => (),
  }
  module := stamps.modules.get(key.module) or { return None }
  for definition in module.definitions {
    if definition.id == key.id {
      found := code_hash(own: key.module, definition)
      mut stamps.code_hashes.insert(key, value: found)
      return found
    }
  }
  None
}

/// Adds the keys whose bodies a check of the node relies on (SPEC.md 4.7):
/// the functions an `unfold` names, and every key a `comptime` expression
/// names, since it is evaluated.
fn add_body_named(mut found: Dict[Key, Bool], node: Node) {
  match node {
    StatementNode(Unfold { functions }) => {
      for key in functions {
        mut found.insert(key, value: true)
      }
    },
    ExpressionNode(expression) => match expression.form {
      Comptime { value } => add_every_key(
        mut found,
        node: ExpressionNode(value),
      ),
      _ => (),
    },
    _ => (),
  }
  for child in children(node) {
    add_body_named(mut found, node: child)
  }
}

/// Adds every key named at and below a node.
fn add_every_key(mut found: Dict[Key, Bool], node: Node) {
  for key in own_keys(node) {
    mut found.insert(key, value: true)
  }
  for child in children(node) {
    add_every_key(mut found, node: child)
  }
}

/// Adds the keys named at and below a node, and in their types.
fn add_named(
  mut found: Dict[Key, Bool],
  mut seen: Dict[Expression, Bool],
  node: Node,
) {
  for key in own_keys(node) {
    mut found.insert(key, value: true)
  }
  match stored_type(node) {
    Some(stored) => if !seen.contains(stored) {
      mut seen.insert(key: stored, value: true)
      add_named(mut found, mut seen, node: ExpressionNode(stored))
    },
    None => (),
  }
  for child in interface_children(node) {
    add_named(mut found, mut seen, node: child)
  }
}

/// What each definition of a module relies on (SPEC.md 4.7): the
/// definitions, of any module, that declare the keys its nodes and their
/// types name, sorted by key, each on its body when an `unfold` or a
/// `comptime` evaluation reads it; and the stamp, the hash of their hashes
/// in that order: a body dependency's code hash, any other's interface hash.
pub fn checks_of(mut stamps: Stamps, member: PackageModule) -> List[Check] {
  mut checks: List[Check] = []
  mut seen: Dict[Expression, Bool] = Dict {}
  for definition in member.module.definitions {
    mut named: Dict[Key, Bool] = Dict {}
    add_named(found: mut named, mut seen, node: DefinitionNode(definition))
    for body in bodies(definition) {
      add_named(found: mut named, mut seen, node: ExpressionNode(body))
    }
    seen = Dict {}
    mut through_bodies: Dict[Key, Bool] = Dict {}
    add_body_named(found: mut through_bodies, node: DefinitionNode(definition))
    own := Key { module: member.path, id: definition.id }
    mut on_bodies: Dict[Key, Bool] = Dict {}
    for (key, _) in through_bodies.items() {
      mut named.insert(key, value: true)
      match owner_of(mut stamps, key) {
        Some(top) => mut on_bodies.insert(key: top, value: true),
        None => (),
      }
    }
    mut owners: Dict[Key, Bool] = Dict {}
    for (key, _) in named.items() {
      match owner_of(mut stamps, key) {
        Some(top) => if top != own {
          mut owners.insert(key: top, value: true)
        },
        None => (),
      }
    }
    mut keys: List[Key] = []
    for (key, _) in owners.items() {
      mut keys.push(key)
    }
    mut dependencies: List[Dependency] = []
    mut relied: List[Hash] = []
    for key in sorted_keys(keys) {
      on_body := on_bodies.contains(key)
      mut dependencies.push(Dependency { key, on_body })
      held := if on_body {
        code_hash_of_key(mut stamps, key)
      } else {
        hash_of_key(mut stamps, key)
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
  named: Named,
  member: PackageModule,
  checks: List[Check],
) -> Result[StoredModule, String] {
  table := module_ids(member.module)
  used := references(
    own: member.path,
    module: member.module,
    checks,
    declared: table.positions,
  ) except problem {
    return join(parts: member.path.path, separator: ".")
      + ": "
      + problem.message
  }
  mut names: List[ReferenceName] = []
  for key in used.keys {
    mut names.push(
      ReferenceName {
        key,
        name: named.keys.get(key) or { named.ids.get(key.id) or f"id_{key.id}" },
      },
    )
  }
  StoredModule {
    path: member.path,
    module: member.module,
    references: names,
    checks,
  }
}
