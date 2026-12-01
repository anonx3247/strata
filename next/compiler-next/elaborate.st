//! `elaborate`: names and types, from the written tree to the stored tree (SPEC.md sections 5 and 6). A package's modules are opened in the order of their imports; then every interface is elaborated, twice (first for the types alone, so that an interface's contracts, defaults and refinements may use any definition of the package); then every body.

use tree
use types
use tree.{
  Module,
  ModulePath,
  Key,
  Id,
  Import,
  WholeModule,
  Names,
  ImportedName,
  ImportedDefinition,
  ImportedModule,
  Definition,
  Global,
  Call,
  Static,
  Bound,
  Dynamic,
  Construct,
  FieldAccess,
  RecordLiteral,
  NamedPattern,
  RecordPattern,
  Impl,
  TypeDefinition,
  Trait,
}
use written.{
  WrittenModule,
  WrittenImport,
  WrittenDefinitionForm,
  WrittenFunction,
  WrittenExtern,
  WrittenTypeDefinition,
  WrittenTrait,
  WrittenImpl,
  WrittenTest,
  WrittenConstant,
  WrittenLaw,
  WrittenSumType,
  WrittenDeclared,
}
use program.{
  WrittenPackage,
  WrittenPackageModule,
  Package,
  PackageModule,
  Problem,
}
use world.{
  World,
  empty_world,
  Entry,
  EntryKind,
  TypeEntry,
  MemberEntry,
  FunctionEntry,
  TraitEntry,
  ConstantEntry,
  TestEntry,
  LawEntry,
  index_methods,
  module_text,
  module_or_prefix,
  Type,
  TypeNamed,
  SumShape,
  flattened_members,
  ImplInfo,
  substitute,
  no_key,
  RecordShape,
  TupleShape,
  RefinementShape,
  DistinctShape,
  PrimitiveShape,
  RecordPayload,
  TuplePayload,
  WrapperPayload,
  AtomPayload,
  TypeRecord,
  TypeTuple,
  TypeSum,
  TypeFunction,
  TypeRefined,
  TypeGeneric,
  TypeVariable,
  FunctionInfo,
  TypeInfo,
}
use builtin_keys.{CoreKeys, find_builtin_keys}
use read.{read_names, read_module}
use number.{nodes, node_count}
use walk.{ExpressionNode, PatternNode}
use state.{
  State,
  ModuleScope,
  ImportedEntry,
  ModuleAlias,
  new_state,
  is_snake_case,
  is_upper_camel,
  to_snake_case,
  to_upper_camel,
}
use declare.{Declared, interface, whole, bodies}

/// A module being elaborated: its text's tree, its state, the id of each of
/// its definitions, and what its interfaces gave.
type Work = {
  path: ModulePath,
  written: WrittenModule,
  state: State,
  definition_ids: List[Id],
  first_free_id: Int,
  opened_names: Dict[Id, String],
  opened_problems: List[Problem],
  imports: List[Import],
  type_: List[Option[Declared]],
  module: Module,
}

/// Elaborates core, then a package against it: core's stored modules and the
/// package's.
pub fn elaborate_with_core(
  core, package: WrittenPackage,
) -> Result[List[Package], List[Problem]] {
  stored_core := elaborate_package(written: core, dependencies: [])!
  stored := elaborate_package(written: package, dependencies: [stored_core])!
  Ok([stored_core, stored])
}

/// Elaborates a package against its dependencies, core among them: each
/// written module becomes its stored module. Every problem found is given,
/// each at its module and byte offset; a package with a problem gives no
/// stored module.
pub fn elaborate_package(
  written: WrittenPackage,
  dependencies: List[Package],
) -> Result[Package, List[Problem]] {
  mut problems: List[Problem] = []
  mut base := empty_world()
  for dependency in dependencies {
    for module in dependency.modules {
      read_names(world: mut base, path: module.path, module: module.module)
    }
  }
  for dependency in dependencies {
    for module in dependency.modules {
      for message in read_module(
        world: mut base,
        path: module.path,
        module: module.module,
      ) {
        mut problems.push(
          problem(
            path: module.path,
            position: 0,
            message: f"internal: {message}",
          ),
        )
      }
    }
  }
  index_methods(mut base)
  if written.name != "core" && !is_snake_case(written.name) {
    mut problems.push(
      Problem {
        module: ModulePath { package: written.name, path: [] },
        position: 0,
        message: f"a package is named in snake_case: `{to_snake_case(written.name)}`",
      },
    )
  }
  mut known := base.modules
  for module in written.modules {
    if known.contains(module.path) {
      mut problems.push(
        problem(
          path: module.path,
          position: 0,
          message: f"two modules are `{module_text(module.path)}`",
        ),
      )
    } else {
      mut known.push(module.path)
    }
  }
  for found in layout_problems(written, known) {
    mut problems.push(found)
  }
  ordered := import_order(known, package: written, mut problems)
  mut opening := base
  for source in ordered {
    _ := open_module(world: mut opening, package: written.name, known, source)
  }
  mut works: List[Work] = []
  for source in ordered {
    mut works.push(
      open_module(world: mut opening, package: written.name, known, source),
    )
  }
  is_core := written.name == "core"
  mut core := find_builtin_keys(if is_core {
    opening
  } else {
    base
  })
  if !is_core {
    for missing in core.missing {
      mut problems.push(
        Problem {
          module: ModulePath { package: "core", path: [] },
          position: 0,
          message: f"core has no `{missing}`: a package is elaborated against core",
        },
      )
    }
  }
  mut first: List[Work] = []
  for work in works {
    mut first.push(
      declare_module(work, seen: opening, core, expressions: false),
    )
  }
  mut unread: List[Problem] = []
  first_world := read_works(base, works: first, problems: mut unread)
  if is_core {
    core = find_builtin_keys(first_world)
  }
  mut second: List[Work] = []
  for work in first {
    mut second.push(
      declare_module(work, seen: first_world, core, expressions: true),
    )
  }
  mut unread_second: List[Problem] = []
  second_world := read_works(base, works: second, problems: mut unread_second)
  if is_core {
    core = find_builtin_keys(second_world)
    for missing in core.missing {
      mut problems.push(
        Problem {
          module: ModulePath { package: "core", path: [] },
          position: 0,
          message: f"core has no `{missing}`, which the compiler needs",
        },
      )
    }
  }
  mut varied_world := second_world
  with_variance := with_variances(world: mut varied_world, core, works: second)
  mut finished: List[Work] = []
  for work in with_variance {
    mut finished.push(finish_module(work, seen: varied_world, core))
  }
  for work in finished {
    for found in work.opened_problems {
      mut problems.push(found)
    }
    for found in work.state.problems {
      mut problems.push(found)
    }
  }
  for found in package_problems(world: varied_world, core, works: finished) {
    mut problems.push(found)
  }
  for found in folder_cycles(written, known, works: finished) {
    mut problems.push(found)
  }
  if problems.len() == 0 {
    for found in unread_second {
      mut problems.push(found)
    }
  }
  if problems.len() > 0 {
    return problems
  }
  mut modules: List[PackageModule] = []
  for source in written.modules {
    for work in finished {
      if work.path == source.path {
        mut modules.push(PackageModule { path: work.path, module: work.module })
      }
    }
  }
  Package { name: written.name, modules }
}

fn problem(path: ModulePath, position: Int, message: String) -> Problem {
  Problem { module: path, position, message }
}

/// The rules of a package's files and folders (SPEC.md 5.1): no file beside a
/// folder of the same name, and no definition of a folder's own module
/// (`module.st`) named as a module of that folder.
fn layout_problems(
  written: WrittenPackage,
  known: List[ModulePath],
) -> List[Problem] {
  mut problems: List[Problem] = []
  for module in written.modules {
    if module.path.path != module.folder {
      for other in written.modules {
        if other.folder.len() >= module.path.path.len()
          && other.folder.take(module.path.path.len()) == module.path.path {
          mut problems.push(
            problem(
              path: module.path,
              position: 0,
              message: f"`{module_text(module.path)}` is a file beside a folder of the same name: a folder's own module is its `module.st`",
            ),
          )
          break
        }
      }
    } else {
      for definition in module.module.definitions {
        below := ModulePath {
          package: module.path.package,
          path: module.path.path + [definition.name],
        }
        if module_or_prefix(known, path: below) {
          mut problems.push(
            problem(
              path: module.path,
              position: definition.position,
              message: f"`{definition.name}` is also a module of this folder: a definition of a folder's own module takes another name",
            ),
          )
        }
      }
    }
  }
  problems
}

/// A dependency of one folder on another: the module whose import or
/// reference makes it, and where that is written.
type FolderEdge = {
  from: List[String],
  to: List[String],
  module: ModulePath,
  position: Int,
}

/// The folder of a module or prefix of the package: a module's file's folder,
/// or the prefix itself.
fn folder_of(written: WrittenPackage, path: ModulePath) -> List[String] {
  for module in written.modules {
    if module.path == path {
      return module.folder
    }
  }
  path.path
}

/// The folders on a cycle (SPEC.md 5.1): folders form no cycles. Each cycle
/// is refused once, at an import or reference that closes it, naming the
/// folders on it.
fn folder_cycles(
  written: WrittenPackage,
  known: List[ModulePath],
  works: List[Work],
) -> List[Problem] {
  mut edges: List[FolderEdge] = []
  for work in works {
    from := folder_of(written, path: work.path)
    mut targets: List[(ModulePath, Int)] = []
    for written_ in work.written.imports {
      match import_module(known, package: written.name, written: written_) {
        Some(target) => {
          mut targets.push((target, written_.position))
          for item in written_.names or [] {
            below := ModulePath {
              package: target.package,
              path: target.path + [item.name],
            }
            if module_or_prefix(known, path: below) {
              mut targets.push((below, item.position))
            }
          }
        },
        None => (),
      }
    }
    for reached in work.state.module_scope.reached {
      mut targets.push(reached)
    }
    for referenced in referenced_modules(work.module) {
      mut targets.push((referenced, 0))
    }
    for (target, position) in targets {
      if target.package == written.name
        && written.modules.any(module -> module.path == target) {
        to := folder_of(written, path: target)
        if to != from {
          mut edges.push(FolderEdge { from, to, module: work.path, position })
        }
      }
    }
  }
  mut problems: List[Problem] = []
  mut reported: List[List[String]] = []
  for edge in edges {
    match folder_path(edges, start: edge.to, goal: edge.from) {
      Some(back) => {
        cycle := [edge.from] + back
        mut members: List[String] = []
        for folder in cycle {
          if !members.contains(folder_name(folder)) {
            mut members.push(folder_name(folder))
          }
        }
        sorted_members := members.sorted()
        if !reported.contains(sorted_members) {
          mut reported.push(sorted_members)
          mut shown: List[String] = []
          for folder in cycle {
            mut shown.push(
              f"`{folder_name(folder)}` ({module_in(written, folder)})",
            )
          }
          mut problems.push(
            problem(
              path: edge.module,
              position: edge.position,
              message: f"this closes a cycle of folders: {join(parts: shown, separator: " -> ")}; folders form no cycles",
            ),
          )
        }
      },
      None => (),
    }
  }
  problems
}

/// A module whose file is in a folder, as a message names it.
fn module_in(written: WrittenPackage, folder: List[String]) -> String {
  for module in written.modules {
    if module.folder == folder {
      return f"module `{module_text(module.path)}`"
    }
  }
  "no module"
}

/// A folder as a message names it: its path with `/`, the package's top
/// folder as `.`.
fn folder_name(_folder: List[String]) -> String {
  if _folder.len() == 0 {
    "."
  } else {
    join(parts: _folder, separator: "/")
  }
}

/// The folders from `start` to `goal` along the edges, both included, by a
/// shortest way: None when `goal` can't be reached.
fn folder_path(
  edges: List[FolderEdge],
  start, goal: List[String],
) -> Option[List[List[String]]] {
  mut ways := [[start]]
  mut seen := [start]
  mut next_way := 0
  while next_way < ways.len() {
    way := ways.get(next_way) or []
    next_way += 1
    last := way.get(way.len() - 1) or start
    if last == goal {
      return way
    }
    for edge in edges {
      if edge.from == last && !seen.contains(edge.to) {
        mut seen.push(edge.to)
        mut ways.push(way + [edge.to])
      }
    }
  }
  None
}

/// The package's modules in an order where each comes after those it imports,
/// as far as their imports allow: the modules of one package may import each
/// other.
fn import_order(
  known: List[ModulePath],
  package: WrittenPackage,
  mut problems: List[Problem],
) -> List[WrittenPackageModule] {
  mut ordered: List[WrittenPackageModule] = []
  mut done: List[ModulePath] = []
  for module in package.modules {
    visit(known, package, module, path: [], mut done, mut ordered, mut problems)
  }
  ordered
}

fn visit(
  known: List[ModulePath],
  package: WrittenPackage,
  module: WrittenPackageModule,
  path: List[ModulePath],
  mut done: List[ModulePath],
  mut ordered: List[WrittenPackageModule],
  mut problems: List[Problem],
) {
  if done.contains(module.path) {
    return
  }
  if path.contains(module.path) {
    return
  }
  for written in module.module.imports {
    match import_module(known, package: package.name, written) {
      Some(target) => if target.package == package.name {
        if target == module.path || path.contains(target) {} else {
          for candidate in package.modules {
            if candidate.path == target {
              visit(
                known,
                package,
                module: candidate,
                path: path + [module.path],
                mut done,
                mut ordered,
                mut problems,
              )
            }
          }
        }
      },
      None => (),
    }
  }
  if !done.contains(module.path) {
    mut done.push(module.path)
    mut ordered.push(module)
  }
}

/// The module an import reads from: its whole path, or its path without the
/// last part when that part is a name of the module.
fn import_module(
  known: List[ModulePath],
  package: String,
  written: WrittenImport,
) -> Option[ModulePath] {
  match module_for(known, package, parts: written.path) {
    Some(found) => found,
    None => {
      if written.names is Some(_) || written.path.len() < 2 {
        return None
      }
      module_for(
        known,
        package,
        parts: written.path.take(written.path.len() - 1),
      )
    },
  }
}

/// The module an import's path names: one of the package's own, by its path
/// alone or after the package's name, or a dependency's; or a folder without
/// its own module, which is only a prefix of the modules under it (SPEC.md
/// 5.1).
fn module_for(
  known: List[ModulePath],
  package: String,
  parts: List[String],
) -> Option[ModulePath] {
  own := ModulePath { package, path: parts }
  if parts.len() > 0 && module_or_prefix(known, path: own) {
    return own
  }
  match parts.get(0) {
    Some(first) => {
      other := ModulePath { package: first, path: parts.drop(1) }
      if known.contains(other)
        || parts.len() > 1 && module_or_prefix(known, path: other) {
        other
      } else {
        None
      }
    },
    None => None,
  }
}

/// Opens a module (SPEC.md 5.2, 5.3): draws the id of each definition and of
/// each type or atom its sums declare, reads its imports, and checks that no
/// two of these have one name.
fn open_module(
  mut world: World,
  package: String,
  known: List[ModulePath],
  source: WrittenPackageModule,
) -> Work {
  path := source.path
  mut problems: List[Problem] = []
  for part in path.path {
    if part == "module" {
      mut problems.push(
        problem(
          path,
          position: 0,
          message: "no module is named `module`: `module.st` is its folder's own module",
        ),
      )
    } else if !is_snake_case(part) {
      mut problems.push(
        problem(
          path,
          position: 0,
          message: f"a module is named in snake_case: `{to_snake_case(part)}`",
        ),
      )
    }
  }
  mut own: Dict[String, Entry] = Dict {}
  mut names: Dict[Id, String] = Dict {}
  mut next_id := 1
  mut definition_ids: List[Id] = []
  for definition in source.module.definitions {
    id := if next_id > 0 && next_id < 2147483648 {
      next_id
    } else {
      1
    }
    next_id += 1
    mut definition_ids.push(id)
    match entry_kind(definition.form) {
      Some(kind) => if own.contains(definition.name) {
        mut problems.push(
          problem(
            path,
            position: definition.position,
            message: f"`{definition.name}` is defined twice in this module",
          ),
        )
      } else {
        mut own.insert(
          key: definition.name,
          value: Entry {
            key: Key { module: path, id },
            public: definition.public,
            kind,
          },
        )
        mut names.insert(key: id, value: definition.name)
      },
      None => (),
    }
  }
  mut imported: Dict[String, ImportedEntry] = Dict {}
  mut aliases: Dict[String, ModuleAlias] = Dict {}
  mut imports: List[Import] = []
  mut place := 0
  for written in source.module.imports {
    match import_module(known, package, written) {
      None => mut problems.push(
        problem(
          path,
          position: written.position,
          message: f"no module `{join(parts: written.path, separator: ".")}`: an import names a module of this package or of a dependency",
        ),
      ),
      Some(module) => {
        if module == runtime_module() && package != "core" && package != "std" {
          mut problems.push(
            problem(
              path,
              position: written.position,
              message: "only core and std import `core.runtime`",
            ),
          )
        }
        whole_path := module_for(known, package, parts: written.path) is Some(_)
        mut wanted: List[(String, Option[String], Int)] = []
        match written.names {
          Some(listed) => {
            for item in listed {
              mut wanted.push((item.name, item.alias, item.position))
            }
          },
          None => if !whole_path {
            match written.path.get(written.path.len() - 1) {
              Some(last) => mut wanted.push(
                (last, written.alias, written.position),
              ),
              None => (),
            }
          },
        }
        if whole_path && written.names is None {
          name := written.alias or {
            module.path.get(module.path.len() - 1) or module.package
          }
          if aliases.contains(name) {
            mut problems.push(
              problem(
                path,
                position: written.position,
                message: f"two imports bring in a module named `{name}`",
              ),
            )
          }
          mut aliases.insert(
            key: name,
            value: ModuleAlias { module, source: place },
          )
          mut imports.push(WholeModule { module, alias: written.alias })
        } else {
          mut stored: List[ImportedName] = []
          for (name, alias, position) in wanted {
            below := ModulePath {
              package: module.package,
              path: module.path + [name],
            }
            found_name: Option[Entry] = (world.module_names.get(module) or {
              Dict {}
            }).get(name)
            if found_name is None
              && written.names is Some(_)
              && module_or_prefix(known, path: below) {
              given := alias or name
              if own.contains(given) {
                mut problems.push(
                  problem(
                    path,
                    position,
                    message: f"`{given}` is defined in this module and brought in by this import: one of them takes another name",
                  ),
                )
              } else if aliases.contains(given) || imported.contains(given) {
                mut problems.push(
                  problem(
                    path,
                    position,
                    message: f"two imports bring in `{given}`",
                  ),
                )
              } else {
                mut aliases.insert(
                  key: given,
                  value: ModuleAlias { module: below, source: place },
                )
                mut stored.push(ImportedModule { name, alias })
              }
              continue
            }
            match found_name {
              Some(entry) => {
                given := alias or name
                if !entry.public {
                  mut problems.push(
                    problem(
                      path,
                      position,
                      message: f"`{name}` is private to module `{module_text(module)}`",
                    ),
                  )
                } else if own.contains(given) {
                  mut problems.push(
                    problem(
                      path,
                      position,
                      message: f"`{given}` is defined in this module and brought in by this import: one of them takes another name",
                    ),
                  )
                } else if imported.contains(given) {
                  mut problems.push(
                    problem(
                      path,
                      position,
                      message: f"two imports bring in `{given}`",
                    ),
                  )
                } else {
                  mut imported.insert(
                    key: given,
                    value: ImportedEntry { entry, source: place },
                  )
                  mut stored.push(ImportedDefinition { key: entry.key, alias })
                }
              },
              None => mut problems.push(
                problem(
                  path,
                  position,
                  message: f"module `{module_text(module)}` has no `{name}`",
                ),
              ),
            }
          }
          mut imports.push(Names { module, names: stored })
        }
      },
    }
    place += 1
  }
  mut member_owner: Dict[Id, Id] = Dict {}
  mut ordinal := 0
  for definition in source.module.definitions {
    match definition.form {
      WrittenTypeDefinition { value, .. } => match value.form {
        WrittenSumType { members, .. } => {
          for member in members {
            match member.form {
              WrittenDeclared { name, payload, .. } => if own.contains(name)
                || imported.contains(name) {
                if payload is Some(_) {
                  mut problems.push(
                    problem(
                      path,
                      position: member.position,
                      message: f"`{name}` is declared here and is already a name of this module",
                    ),
                  )
                }
              } else {
                id := if next_id > 0 && next_id < 2147483648 {
                  next_id
                } else {
                  1
                }
                next_id += 1
                if !is_upper_camel(name)
                  && !(package == "core" && is_snake_case(name)) {
                  mut problems.push(
                    problem(
                      path,
                      position: member.position,
                      message: f"a type declared in a sum is named in UpperCamel: `{to_upper_camel(name)}`",
                    ),
                  )
                }
                mut own.insert(
                  key: name,
                  value: Entry {
                    key: Key { module: path, id },
                    public: definition.public,
                    kind: MemberEntry,
                  },
                )
                mut names.insert(key: id, value: name)
                mut member_owner.insert(
                  key: id,
                  value: definition_ids.get(ordinal) or 1,
                )
              },
              _ => (),
            }
          }
        },
        _ => (),
      },
      _ => (),
    }
    ordinal += 1
  }
  if !world.modules.contains(path) {
    mut world.modules.push(path)
  }
  mut world.module_names.insert(key: path, value: own)
  for (id, name) in names.items() {
    mut world.names.insert(key: Key { module: path, id }, value: name)
  }
  module_scope := ModuleScope {
    path,
    own,
    imported,
    aliases,
    prelude: Dict {},
    law_: [],
    used_names: [],
  }
  mut state := new_state(
    world_: empty_world(),
    core: find_builtin_keys(empty_world()),
    module_scope,
  )
  mut state.member_owner = member_owner
  Work {
    path,
    written: source.module,
    state,
    definition_ids,
    first_free_id: next_id,
    opened_names: names,
    opened_problems: problems,
    imports,
    type_: [],
    module: Module {
      doc: source.module.doc,
      imports,
      definitions: [],
      names,
      local_names: Dict {},
      docs: Dict {},
      comments: Dict {},
    },
  }
}

fn entry_kind(_form: WrittenDefinitionForm) -> Option[EntryKind] {
  match _form {
    WrittenFunction { .. } => FunctionEntry,
    WrittenExtern { .. } => FunctionEntry,
    WrittenTypeDefinition { .. } => TypeEntry,
    WrittenTrait { .. } => TraitEntry,
    WrittenImpl { .. } => None,
    WrittenTest { .. } => TestEntry,
    WrittenConstant { .. } => ConstantEntry,
    WrittenLaw { .. } => LawEntry,
  }
}

fn runtime_module() -> ModulePath {
  ModulePath { package: "core", path: ["runtime"] }
}

/// Elaborates every interface of a module against the world. With
/// `expressions` false, only the types are read and the problems found are
/// dropped: the second reading finds them again.
fn declare_module(
  work: Work,
  seen: World,
  core: CoreKeys,
  expressions: Bool,
) -> Work {
  mut state := work.state
  mut state.world = seen
  mut state.core = core
  (prelude, core_modules) := prelude_of(world: seen, path: work.path)
  mut aliases := core_modules
  for (name, alias) in work.state.module_scope.aliases.items() {
    if alias.source >= 0 {
      mut aliases.insert(key: name, value: alias)
    }
  }
  mut state.module_scope = ModuleScope {
    ...state.module_scope,
    aliases,
    prelude,
    law_: [],
    used_names: [],
    reached: [],
  }
  mut state.expressions = expressions
  mut state.next_id = work.first_free_id
  mut state.names = work.opened_names
  mut state.local_names = Dict {}
  mut state.docs = Dict {}
  mut state.comments = Dict {}
  mut state.problems = []
  mut declared: List[Option[Declared]] = []
  mut definitions: List[Definition] = []
  mut ordinal := 0
  for definition in work.written.definitions {
    found := interface(
      mut state,
      written: definition,
      id: work.definition_ids.get(ordinal) or 1,
    )
    match found {
      Some(known) => mut definitions.push(known.definition),
      None => (),
    }
    mut declared.push(found)
    ordinal += 1
  }
  if !expressions {
    mut state.problems = []
  }
  Work {
    ...work,
    state,
    type_: declared,
    module: Module {
      ...work.module,
      definitions,
      names: state.names,
      local_names: state.local_names,
      docs: state.docs,
      comments: state.comments,
    },
  }
}

/// Core's names as a module sees them bare: every `pub` name of core's
/// modules but `runtime` and the module itself (SPEC.md 5.3), and each of
/// those modules under its own name.
fn prelude_of(
  world: World,
  path: ModulePath,
) -> (Dict[String, Entry], Dict[String, ModuleAlias]) {
  mut names: Dict[String, Entry] = Dict {}
  mut aliases: Dict[String, ModuleAlias] = Dict {}
  for module in world.modules {
    if module.package == "core"
      && module != path
      && module.path != ["runtime"] {
      for (name, entry) in (world.module_names.get(module) or {
        Dict {}
      }).items() {
        if entry.public {
          mut names.insert(key: name, value: entry)
        }
      }
      match module.path.get(module.path.len() - 1) {
        Some(last) => mut aliases.insert(
          key: last,
          value: ModuleAlias { module, source: -1 },
        ),
        None => (),
      }
    }
  }
  (names, aliases)
}

/// Reads every module of the works into a world that holds the dependencies.
fn read_works(
  base: World,
  works: List[Work],
  mut problems: List[Problem],
) -> World {
  mut world := base
  for work in works {
    read_names(mut world, path: work.path, module: work.module)
  }
  for work in works {
    for message in read_module(
      mut world,
      path: work.path,
      module: work.module,
    ) {
      mut problems.push(
        problem(path: work.path, position: 0, message: f"internal: {message}"),
      )
    }
  }
  for work in works {
    for found in work.type_ {
      match found {
        Some(declared) => {
          for job in declared.jobs {
            id := if job.method < 0 {
              declared.definition.id
            } else {
              method_id(definition: declared.definition, place: job.method)
            }
            key := Key { module: work.path, id }
            match world.functions.get(key) {
              Some(info) => mut world.functions.insert(
                key,
                value: FunctionInfo { ...info, has_body: true },
              ),
              None => (),
            }
          }
        },
        None => (),
      }
    }
  }
  index_methods(mut world)
  world
}

/// The id of the method at a place among a trait's or an impl's.
fn method_id(definition: Definition, place: Int) -> Id {
  methods := match definition.form {
    Trait { methods: found, .. } => found,
    Impl { methods: found, .. } => found,
    _ => [],
  }
  match methods.get(place) {
    Some(method) => method.id,
    None => definition.id,
  }
}

/// Gives each type parameter of the package's type definitions its variance
/// (SPEC.md 6.3), in the world and in the stored definitions: covariant when
/// it is used in covariant positions only, contravariant in contravariant
/// ones only, invariant in both or in none. Core's `List`, `Dict` and `Set`,
/// which have no fields to read, are stated covariant.
fn with_variances(
  mut world: World,
  core: CoreKeys,
  works: List[Work],
) -> List[Work] {
  mut uses: Dict[Key, List[Int]] = Dict {}
  mut own: List[Key] = []
  for work in works {
    for definition in work.module.definitions {
      key := Key { module: work.path, id: definition.id }
      match world.types.get(key) {
        Some(info) => {
          mut marks: List[Int] = []
          stated := key == core.list || key == core.dict || key == core.set
          for _ in info.variances {
            mut marks.push(if stated {
              1
            } else {
              0
            })
          }
          mut uses.insert(key, value: marks)
          mut own.push(key)
        },
        None => (),
      }
    }
  }
  mut changed := true
  while changed {
    changed = false
    for key in own {
      match world.types.get(key) {
        Some(info) => {
          before := uses.get(key) or []
          mut marks := before
          for held in held_types(world, info) {
            mark_uses(world, uses, declared: held, position: 1, mut marks)
          }
          if marks != before {
            changed = true
            mut uses.insert(key, value: marks)
          }
        },
        None => (),
      }
    }
  }
  for key in own {
    match world.types.get(key) {
      Some(info) => {
        mut variances: List[tree.Variance] = []
        for mark in uses.get(key) or [] {
          mut variances.push(if mark == 1 {
            tree.Covariant
          } else if mark == 2 {
            tree.Contravariant
          } else {
            tree.Invariant
          })
        }
        mut world.types.insert(key, value: TypeInfo { ...info, variances })
      },
      None => (),
    }
  }
  mut next: List[Work] = []
  for work in works {
    mut declared: List[Option[Declared]] = []
    for found in work.type_ {
      match found {
        Some(known) => mut declared.push(
          Some(
            Declared {
              ...known,
              definition: varied(
                world,
                path: work.path,
                definition: known.definition,
              ),
            },
          ),
        ),
        None => mut declared.push(None),
      }
    }
    mut definitions: List[Definition] = []
    for definition in work.module.definitions {
      mut definitions.push(varied(world, path: work.path, definition))
    }
    mut next.push(
      Work {
        ...work,
        type_: declared,
        module: Module { ...work.module, definitions },
      },
    )
  }
  next
}

/// The types a type definition holds: its fields', its members' and their
/// contents'.
fn held_types(world: World, info: TypeInfo) -> List[Type] {
  mut held: List[Type] = []
  match info.shape {
    RecordShape { fields } => {
      for field in fields {
        mut held.push(field.type_)
      }
    },
    TupleShape { elements } => {
      for element in elements {
        mut held.push(element)
      }
    },
    SumShape { members } => {
      for member in members {
        match member {
          TypeNamed { key, .. } => match world.members.get(key) {
            Some(member_info) => if member_info.sum == info.key {
              match member_info.payload {
                RecordPayload { fields } => {
                  for field in fields {
                    mut held.push(field.type_)
                  }
                },
                TuplePayload { elements } => {
                  for element in elements {
                    mut held.push(element)
                  }
                },
                WrapperPayload { inner } => mut held.push(inner),
                AtomPayload => (),
              }
            } else {
              mut held.push(member)
            },
            None => mut held.push(member),
          },
          _ => mut held.push(member),
        }
      }
    },
    RefinementShape { base } => mut held.push(base),
    DistinctShape { underlying } => mut held.push(underlying),
    PrimitiveShape => (),
  }
  held
}

/// Marks how a type's parameters are used inside `declared`, met at a
/// position: 1 for covariant, 2 for contravariant, 3 for both (SPEC.md 6.3).
/// `uses` holds what is known so far of each type of the package.
fn mark_uses(
  world: World,
  uses: Dict[Key, List[Int]],
  declared: Type,
  position: Int,
  mut marks: List[Int],
) {
  match declared {
    TypeGeneric { index } => if index >= 0 && index < marks.len() {
      before := marks.get(index) or 0
      mut marks[index] = if before == position || before == 0 {
        position
      } else {
        3
      }
      ()
    },
    TypeNamed { key, arguments } => {
      sum_key := match world.members.get(key) {
        Some(member) => member.sum,
        None => key,
      }
      mut place := 0
      for argument in arguments {
        inner := match uses.get(sum_key) {
          Some(known) => known.get(place) or 0,
          None => match world.types.get(sum_key) {
            Some(info) => match info.variances.get(place) or tree.Invariant {
              tree.Covariant => 1,
              tree.Contravariant => 2,
              tree.Invariant => 3,
            },
            None => 3,
          },
        }
        if inner == 1 {
          mark_uses(world, uses, declared: argument, position, mut marks)
        }
        if inner == 2 {
          mark_uses(
            world,
            uses,
            declared: argument,
            position: flipped(position),
            mut marks,
          )
        }
        if inner == 3 {
          mark_uses(world, uses, declared: argument, position: 3, mut marks)
        }
        place += 1
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        mark_uses(world, uses, declared: field.type_, position, mut marks)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        mark_uses(world, uses, declared: element, position, mut marks)
      }
    },
    TypeSum { members } => {
      for member in members {
        mark_uses(world, uses, declared: member, position, mut marks)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        mark_uses(
          world,
          uses,
          declared: parameter.type_,
          position: if parameter.mode == tree.Mutable {
            3
          } else {
            flipped(position)
          },
          mut marks,
        )
      }
      mark_uses(world, uses, declared: result, position, mut marks)
    },
    TypeRefined { base, .. } => mark_uses(
      world,
      uses,
      declared: base,
      position,
      mut marks,
    ),
    TypeVariable { .. } => (),
  }
}

fn flipped(_position: Int) -> Int {
  if _position == 1 {
    2
  } else if _position == 2 {
    1
  } else {
    _position
  }
}

/// A type definition with the variance found for each of its type parameters.
fn varied(
  world: World,
  path: ModulePath,
  definition: Definition,
) -> Definition {
  match definition.form {
    TypeDefinition { distinct_: is_distinct, type_parameters, value } => match world.types.get(
      Key { module: path, id: definition.id },
    ) {
      Some(info) => {
        mut changed: List[tree.TypeParameter] = []
        mut place := 0
        for parameter in type_parameters {
          mut changed.push(
            tree.TypeParameter {
              ...parameter,
              variance: info.variances.get(place) or tree.Invariant,
            },
          )
          place += 1
        }
        Definition {
          id: definition.id,
          public: definition.public,
          form: TypeDefinition {
            distinct_: is_distinct,
            type_parameters: changed,
            value,
          },
        }
      },
      None => definition,
    },
    _ => definition,
  }
}

/// Elaborates every body, test and law of a module, and checks each
/// definition's node count against the nodes `number` finds in it.
fn finish_module(work: Work, seen: World, core: CoreKeys) -> Work {
  mut state := work.state
  mut state.world = seen
  mut state.core = core
  mut definitions: List[Definition] = []
  mut ordinal := 0
  for written in work.written.definitions {
    id := work.definition_ids.get(ordinal) or 1
    finished := match work.type_.get(ordinal) {
      Some(Some(declared)) => Some(bodies(mut state, declared)),
      _ => whole(mut state, written, id),
    }
    match finished {
      Some(definition) => {
        if node_count(definition) != state.next_node
          && state.problems.len() == 0 {
          value := problem(
            path: work.path,
            position: written.position,
            message: f"internal: `{written.name}` was given {state.next_node} node indices and has {node_count(definition)} nodes",
          )
          mut state.problems.push(value)
        }
        mut definitions.push(definition)
      },
      None => (),
    }
    ordinal += 1
  }
  mut place := 0
  for written in work.written.imports {
    if !state.module_scope.law_.contains(place) {
      mut state.problems.push(
        problem(
          path: work.path,
          position: written.position,
          message: f"the import of `{join(parts: written.path, separator: ".")}` is used nowhere",
        ),
      )
    } else {
      for item in written.names or [] {
        given := item.alias or item.name
        brought := state.module_scope.imported.contains(given)
          || match state.module_scope.aliases.get(given) {
            Some(alias) => alias.source == place,
            None => false,
          }
        if brought && !state.module_scope.used_names.contains(given) {
          mut state.problems.push(
            problem(
              path: work.path,
              position: item.position,
              message: f"the import of `{given}` is used nowhere",
            ),
          )
        }
      }
    }
    place += 1
  }
  Work {
    ...work,
    state,
    module: Module {
      ...work.module,
      definitions,
      names: state.names,
      local_names: state.local_names,
      docs: state.docs,
      comments: state.comments,
    },
  }
}

/// The checks that read the whole package: no cycle of modules by their
/// references (SPEC.md 5.7), one impl for a trait with its arguments and a
/// type (6.6), and no two sums with the same members (6.1, R1b).
fn package_problems(
  world: World,
  core: CoreKeys,
  works: List[Work],
) -> List[Problem] {
  mut problems: List[Problem] = []
  mut first := 0
  for left in world.impls {
    mut second := 0
    for right in world.impls {
      if second > first
        && left.trait_ is Some(_)
        && left.trait_ == right.trait_
        && works_hold(works, path: right.module) {
        mut solver := types.empty_solver()
        mut left_arguments: List[Type] = []
        mut count := 0
        while count < left.generics {
          mut left_arguments.push(types.fresh(mut solver, integer: false))
          count += 1
        }
        mut right_arguments: List[Type] = []
        count = 0
        while count < right.generics {
          mut right_arguments.push(types.fresh(mut solver, integer: false))
          count += 1
        }
        mut same := types.unify(
          mut solver,
          world,
          core,
          left: substitute(declared: left.target, arguments: left_arguments),
          right: substitute(declared: right.target, arguments: right_arguments),
        )
        if same && left.arguments.len() == right.arguments.len() {
          mut place := 0
          for argument in left.arguments {
            other := right.arguments.get(place) or argument
            if same {
              same = types.unify(
                mut solver,
                world,
                core,
                left: substitute(declared: argument, arguments: left_arguments),
                right: substitute(declared: other, arguments: right_arguments),
              )
            }
            place += 1
          }
        } else if same {
          same = false
        }
        if same {
          trait_name := implemented_name(world, implementation: right)
          mut problems.push(
            problem(
              path: right.module,
              position: position_of(
                works,
                path: right.module,
                id: right.key.id,
              ),
              message: f"two impls of `{trait_name}` apply to one type: this one, and one in `{module_text(left.module)}`",
            ),
          )
        }
      }
      second += 1
    }
    first += 1
  }
  for work in works {
    for name in (world.module_names.get(work.path) or { Dict {} }).keys() {
      entry := (world.module_names.get(work.path) or { Dict {} }).get(
        name,
      ) or Entry { key: no_key(), public: false, kind: TestEntry }
      if entry.public {
        mut shown: List[Type] = []
        match world.functions.get(entry.key) {
          Some(info) => {
            shown = signature_types(info)
          },
          None => (),
        }
        match world.constants.get(entry.key) {
          Some(info) => mut shown.push(info.type_),
          None => (),
        }
        match world.traits.get(entry.key) {
          Some(info) => {
            for method in info.methods {
              match world.functions.get(method.key) {
                Some(method_info) => {
                  for declared in signature_types(method_info) {
                    mut shown.push(declared)
                  }
                },
                None => (),
              }
            }
          },
          None => (),
        }
        match world.types.get(entry.key) {
          Some(info) => match info.shape {
            RecordShape { fields } => {
              for field in fields {
                if field.public {
                  mut shown.push(field.type_)
                }
              }
            },
            TupleShape { elements } => {
              for element in elements {
                mut shown.push(element)
              }
            },
            SumShape { members } => {
              for member in members {
                mut shown.push(member)
              }
            },
            RefinementShape { base } => mut shown.push(base),
            DistinctShape { underlying } => mut shown.push(underlying),
            PrimitiveShape => (),
          },
          None => (),
        }
        match world.members.get(entry.key) {
          Some(info) => match info.payload {
            RecordPayload { fields } => {
              for field in fields {
                mut shown.push(field.type_)
              }
            },
            TuplePayload { elements } => {
              for element in elements {
                mut shown.push(element)
              }
            },
            WrapperPayload { inner } => mut shown.push(inner),
            AtomPayload => (),
          },
          None => (),
        }
        for hidden in private_types(world, path: work.path, shown) {
          mut problems.push(
            problem(
              path: work.path,
              position: position_of(works, path: work.path, id: entry.key.id),
              message: f"`{hidden}` is used by pub `{name}`; make `{hidden}` pub",
            ),
          )
        }
      }
    }
  }
  for implementation in world.impls {
    if implementation.trait_ is None
      && works_hold(works, path: implementation.module) {
      for method in implementation.methods {
        match world.functions.get(method.key) {
          Some(info) => if info.public {
            for hidden in private_types(
              world,
              path: implementation.module,
              shown: signature_types(info),
            ) {
              mut problems.push(
                problem(
                  path: implementation.module,
                  position: position_of(
                    works,
                    path: implementation.module,
                    id: implementation.key.id,
                  ),
                  message: f"`{hidden}` is used by pub `{method.name}`; make `{hidden}` pub",
                ),
              )
            }
          },
          None => (),
        }
      }
    }
  }
  mut sums: List[(Key, List[Key])] = []
  for work in works {
    for definition in work.module.definitions {
      key := Key { module: work.path, id: definition.id }
      match world.types.get(key) {
        Some(info) => match info.shape {
          SumShape { .. } => {
            mut member_keys: List[Key] = []
            for member in flattened_members(
              world,
              declared: TypeNamed { key, arguments: [] },
            ) or [] {
              match member {
                TypeNamed { key: member_key, .. } => if !member_keys.contains(
                  member_key,
                ) {
                  mut member_keys.push(member_key)
                },
                _ => (),
              }
            }
            for (other, other_keys) in sums {
              if other_keys.len() == member_keys.len()
                && member_keys.all(
                  member_key -> other_keys.contains(member_key),
                ) {
                mut problems.push(
                  problem(
                    path: work.path,
                    position: position_of(
                      works,
                      path: work.path,
                      id: definition.id,
                    ),
                    message: f"`{info.name}` has the same members as `{world.names.get(other) or "?"}`: two sums of one package are never the same set",
                  ),
                )
              }
            }
            mut sums.push((key, member_keys))
          },
          _ => (),
        },
        None => (),
      }
    }
  }
  problems
}

/// The modules a stored module refers to by key, outside the types of its
/// nodes.
pub fn referenced_modules(_module: Module) -> List[ModulePath] {
  mut found: List[ModulePath] = []
  for definition in _module.definitions {
    for node in nodes(definition) {
      mut keys: List[Key] = []
      match node {
        ExpressionNode(expression) => match expression.form {
          Global { key } => mut keys.push(key),
          Call { target, arguments } => {
            match target {
              Static { definition: called, .. } => mut keys.push(called),
              Bound { method, .. } => mut keys.push(method),
              Dynamic { method } => mut keys.push(method),
              _ => (),
            }
            for argument in arguments {
              mut keys.push(argument.parameter)
            }
          },
          Construct { named, .. } => mut keys.push(named),
          FieldAccess { field, .. } => mut keys.push(field),
          RecordLiteral { fields, .. } => {
            for field in fields {
              mut keys.push(field.field)
            }
          },
          _ => (),
        },
        PatternNode(pattern) => match pattern.form {
          NamedPattern { named, .. } => mut keys.push(named),
          RecordPattern { fields, .. } => {
            for field in fields {
              mut keys.push(field.field)
            }
          },
          _ => (),
        },
        _ => (),
      }
      for key in keys {
        if key.module.path.len() > 0 && !found.contains(key.module) {
          mut found.push(key.module)
        }
      }
    }
  }
  found
}

/// Whether `from` reaches `to` through the references between a package's
/// modules.
fn reaches(
  references: Dict[ModulePath, List[ModulePath]],
  from, to: ModulePath,
  seen: List[ModulePath],
) -> Bool {
  for next in references.get(from) or [] {
    if next == to {
      return true
    }
    if !seen.contains(next)
      && reaches(references, from: next, to, seen: seen + [next]) {
      return true
    }
  }
  false
}

fn works_hold(works: List[Work], path: ModulePath) -> Bool {
  works.any(work -> work.path == path)
}

fn implemented_name(world: World, implementation: ImplInfo) -> String {
  match implementation.trait_ {
    Some(key) => world.names.get(key) or "?",
    None => "?",
  }
}

/// The byte offset of the definition with this id in its module's text.
fn position_of(works: List[Work], path: ModulePath, id: Id) -> Int {
  for work in works {
    if work.path == path {
      mut ordinal := 0
      for definition in work.written.definitions {
        if work.definition_ids.get(ordinal) == Some(id) {
          return definition.position
        }
        ordinal += 1
      }
    }
  }
  0
}

fn signature_types(_info: FunctionInfo) -> List[Type] {
  mut shown := [_info.result]
  for parameter in _info.parameters {
    mut shown.push(parameter.type_)
  }
  shown
}

/// The names of the module's private types among those some types name
/// (SPEC.md 5.5: a `pub` definition's interface names only `pub` types).
fn private_types(
  world: World,
  path: ModulePath,
  shown: List[Type],
) -> List[String] {
  mut found: List[Key] = []
  for declared in shown {
    named_in(declared, mut found)
  }
  mut hidden: List[String] = []
  for key in found {
    if key.module == path {
      name := world.names.get(key) or "?"
      match (world.module_names.get(path) or { Dict {} }).get(name) {
        Some(entry) => if !entry.public && !hidden.contains(name) {
          mut hidden.push(name)
        },
        None => (),
      }
    }
  }
  hidden
}

/// The keys of the named types in a type.
fn named_in(declared: Type, mut found: List[Key]) {
  match declared {
    TypeNamed { key, arguments } => {
      if !found.contains(key) {
        mut found.push(key)
      }
      for argument in arguments {
        named_in(declared: argument, mut found)
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        named_in(declared: field.type_, mut found)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        named_in(declared: element, mut found)
      }
    },
    TypeSum { members } => {
      for member in members {
        named_in(declared: member, mut found)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        named_in(declared: parameter.type_, mut found)
      }
      named_in(declared: result, mut found)
    },
    TypeRefined { base, .. } => named_in(declared: base, mut found),
    TypeGeneric { .. } => (),
    TypeVariable { .. } => (),
  }
}

/// R4 (SPEC.md 6.1): the types and atoms a private sum declares that nothing
/// in the package uses. A warning for `check` and a build, an error for a
/// release build: the caller decides which.
pub fn unused_members(
  written: WrittenPackage,
  stored: Package,
) -> List[Problem] {
  mut used: List[Key] = []
  for module in stored.modules {
    for definition in module.module.definitions {
      for node in nodes(definition) {
        match node {
          ExpressionNode(expression) => match expression.form {
            Global { key } => if !used.contains(key) {
              mut used.push(key)
            },
            Construct { named, .. } => if !used.contains(named) {
              mut used.push(named)
            },
            _ => (),
          },
          PatternNode(pattern) => match pattern.form {
            NamedPattern { named, .. } => if !used.contains(named) {
              mut used.push(named)
            },
            _ => (),
          },
          _ => (),
        }
      }
    }
  }
  mut problems: List[Problem] = []
  for source in written.modules {
    for module in stored.modules {
      if module.path == source.path {
        for definition in source.module.definitions {
          match definition.form {
            WrittenTypeDefinition { value, .. } => match value.form {
              WrittenSumType { members, .. } => {
                for member in members {
                  match member.form {
                    WrittenDeclared { name, .. } => {
                      for id in module.module.names.keys() {
                        if module.module.names.get(id) == Some(name)
                          && !definition.public
                          && is_member(module: module.module, id)
                          && !used.contains(Key { module: module.path, id }) {
                          mut problems.push(
                            problem(
                              path: module.path,
                              position: member.position,
                              message: f"`{name}` is a member of `{definition.name}` that nothing uses",
                            ),
                          )
                        }
                      }
                    },
                    _ => (),
                  }
                }
              },
              _ => (),
            },
            _ => (),
          }
        }
      }
    }
  }
  problems
}

/// Whether an id is a type's or an atom's declared in a sum of the module.
fn is_member(module: Module, id: Id) -> Bool {
  for definition in module.definitions {
    match definition.form {
      TypeDefinition { value, .. } => match value.form {
        tree.SumType { members } => {
          for member in members {
            match member.form {
              tree.Named { id: member_id, .. } => if member_id == id {
                return true
              },
              tree.Atom { id: member_id } => if member_id == id {
                return true
              },
              _ => (),
            }
          }
        },
        _ => (),
      },
      _ => (),
    }
  }
  false
}
