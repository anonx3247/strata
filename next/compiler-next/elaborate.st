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
  _type: List[Option[Declared]],
  module: Module,
}

/// Elaborates core, then a package against it: core's stored modules and the
/// package's.
pub fn elaborate_with_core(
  _core: WrittenPackage,
  _package: WrittenPackage,
) -> Result[List[Package], List[Problem]] {
  stored_core := elaborate_package(_core, [])!
  stored := elaborate_package(_package, [stored_core])!
  Ok([stored_core, stored])
}

/// Elaborates a package against its dependencies, core among them: each
/// written module becomes its stored module. Every problem found is given,
/// each at its module and byte offset; a package with a problem gives no
/// stored module.
pub fn elaborate_package(
  _written: WrittenPackage,
  _dependencies: List[Package],
) -> Result[Package, List[Problem]] {
  mut problems: List[Problem] = []
  mut base := empty_world()
  for dependency in _dependencies {
    for module in dependency.modules {
      read_names(mut base, module.path, module.module)
    }
  }
  for dependency in _dependencies {
    for module in dependency.modules {
      for message in read_module(mut base, module.path, module.module) {
        mut problems.push(
          problem(module.path, 0, f"internal: {message}"),
        )
      }
    }
  }
  index_methods(mut base)
  if _written.name != "core" && !is_snake_case(_written.name) {
    mut problems.push(
      Problem {
        module: ModulePath { package: _written.name, path: [] },
        position: 0,
        message: f"a package is named in snake_case: `{to_snake_case(_written.name)}`",
      },
    )
  }
  mut known := base.modules
  for module in _written.modules {
    if contains(known, module.path) {
      mut problems.push(
        problem(
          module.path,
          0,
          f"two modules are `{module_text(module.path)}`",
        ),
      )
    } else {
      mut known.push(module.path)
    }
  }
  for found in layout_problems(_written, known) {
    mut problems.push(found)
  }
  ordered := import_order(known, _written, mut problems)
  mut opening := base
  for source in ordered {
    _ := open_module(mut opening, _written.name, known, source)
  }
  mut works: List[Work] = []
  for source in ordered {
    mut works.push(
      open_module(mut opening, _written.name, known, source),
    )
  }
  is_core := _written.name == "core"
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
    mut first.push(declare_module(work, opening, core, false))
  }
  mut unread: List[Problem] = []
  first_world := read_works(base, first, mut unread)
  if is_core {
    core = find_builtin_keys(first_world)
  }
  mut second: List[Work] = []
  for work in first {
    mut second.push(declare_module(work, first_world, core, true))
  }
  mut unread_second: List[Problem] = []
  second_world := read_works(base, second, mut unread_second)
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
  with_variance := with_variances(mut varied_world, core, second)
  mut finished: List[Work] = []
  for work in with_variance {
    mut finished.push(finish_module(work, varied_world, core))
  }
  for work in finished {
    for found in work.opened_problems {
      mut problems.push(found)
    }
    for found in work.state.problems {
      mut problems.push(found)
    }
  }
  for found in package_problems(varied_world, core, finished) {
    mut problems.push(found)
  }
  for found in folder_cycles(_written, known, finished) {
    mut problems.push(found)
  }
  if len(problems) == 0 {
    for found in unread_second {
      mut problems.push(found)
    }
  }
  if len(problems) > 0 {
    return problems
  }
  mut modules: List[PackageModule] = []
  for source in _written.modules {
    for work in finished {
      if work.path == source.path {
        mut modules.push(
          PackageModule { path: work.path, module: work.module },
        )
      }
    }
  }
  Package { name: _written.name, modules }
}

fn problem(_path: ModulePath, _position: Int, _message: String) -> Problem {
  Problem { module: _path, position: _position, message: _message }
}

/// The rules of a package's files and folders (SPEC.md 5.1): no file beside a
/// folder of the same name, and no definition of a folder's own module
/// (`module.st`) named as a module of that folder.
fn layout_problems(
  _written: WrittenPackage,
  _known: List[ModulePath],
) -> List[Problem] {
  mut problems: List[Problem] = []
  for module in _written.modules {
    if module.path.path != module.folder {
      for other in _written.modules {
        if len(other.folder) >= len(module.path.path)
          && take(other.folder, len(module.path.path)) == module.path.path {
          mut problems.push(
            problem(
              module.path,
              0,
              f"`{module_text(module.path)}` is a file beside a folder of the same name: a folder's own module is its `module.st`",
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
        if module_or_prefix(_known, below) {
          mut problems.push(
            problem(
              module.path,
              definition.position,
              f"`{definition.name}` is also a module of this folder: a definition of a folder's own module takes another name",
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
fn folder_of(_written: WrittenPackage, _path: ModulePath) -> List[String] {
  for module in _written.modules {
    if module.path == _path {
      return module.folder
    }
  }
  _path.path
}

/// The folders on a cycle (SPEC.md 5.1): folders form no cycles. Each cycle
/// is refused once, at an import or reference that closes it, naming the
/// folders on it.
fn folder_cycles(
  _written: WrittenPackage,
  _known: List[ModulePath],
  _works: List[Work],
) -> List[Problem] {
  mut edges: List[FolderEdge] = []
  for work in _works {
    from := folder_of(_written, work.path)
    mut targets: List[(ModulePath, Int)] = []
    for written in work.written.imports {
      match import_module(_known, _written.name, written) {
        Some(target) => {
          mut targets.push((target, written.position))
          for item in written.names or [] {
            below := ModulePath {
              package: target.package,
              path: target.path + [item.name],
            }
            if module_or_prefix(_known, below) {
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
      if target.package == _written.name && any(_written.modules, module -> module.path == target) {
        to := folder_of(_written, target)
        if to != from {
          mut edges.push(
            FolderEdge { from, to, module: work.path, position },
          )
        }
      }
    }
  }
  mut problems: List[Problem] = []
  mut reported: List[List[String]] = []
  for edge in edges {
    match folder_path(edges, edge.to, edge.from) {
      Some(back) => {
        cycle := [edge.from] + back
        mut members: List[String] = []
        for folder in cycle {
          if !contains(members, folder_name(folder)) {
            mut members.push(folder_name(folder))
          }
        }
        sorted_members := members.sorted()
        if !contains(reported, sorted_members) {
          mut reported.push(sorted_members)
          mut shown: List[String] = []
          for folder in cycle {
            mut shown.push(f"`{folder_name(folder)}` ({module_in(_written, folder)})")
          }
          mut problems.push(
            problem(
              edge.module,
              edge.position,
              f"this closes a cycle of folders: {join(shown, " -> ")}; folders form no cycles",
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
fn module_in(_written: WrittenPackage, _folder: List[String]) -> String {
  for module in _written.modules {
    if module.folder == _folder {
      return f"module `{module_text(module.path)}`"
    }
  }
  "no module"
}

/// A folder as a message names it: its path with `/`, the package's top
/// folder as `.`.
fn folder_name(_folder: List[String]) -> String {
  if len(_folder) == 0 {
    "."
  } else {
    join(_folder, "/")
  }
}

/// The folders from `start` to `goal` along the edges, both included, by a
/// shortest way: None when `goal` can't be reached.
fn folder_path(
  _edges: List[FolderEdge],
  _start: List[String],
  _goal: List[String],
) -> Option[List[List[String]]] {
  mut ways: List[List[List[String]]] = [[_start]]
  mut seen: List[List[String]] = [_start]
  mut next_way := 0
  while next_way < len(ways) {
    way := get(ways, next_way) or []
    next_way += 1
    last := get(way, len(way) - 1) or _start
    if last == _goal {
      return way
    }
    for edge in _edges {
      if edge.from == last && !contains(seen, edge.to) {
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
  _known: List[ModulePath],
  _package: WrittenPackage,
  mut _problems: List[Problem],
) -> List[WrittenPackageModule] {
  mut ordered: List[WrittenPackageModule] = []
  mut done: List[ModulePath] = []
  for module in _package.modules {
    visit(
      _known,
      _package,
      module,
      [],
      mut done,
      mut ordered,
      mut _problems,
    )
  }
  ordered
}

fn visit(
  _known: List[ModulePath],
  _package: WrittenPackage,
  _module: WrittenPackageModule,
  _path: List[ModulePath],
  mut _done: List[ModulePath],
  mut _ordered: List[WrittenPackageModule],
  mut _problems: List[Problem],
) {
  if contains(_done, _module.path) {
    return
  }
  if contains(_path, _module.path) {
    return
  }
  for written in _module.module.imports {
    match import_module(_known, _package.name, written) {
      Some(target) => if target.package == _package.name {
        if target == _module.path || contains(_path, target) {
          ()
        } else {
          for candidate in _package.modules {
            if candidate.path == target {
              visit(
                _known,
                _package,
                candidate,
                _path + [_module.path],
                mut _done,
                mut _ordered,
                mut _problems,
              )
            }
          }
        }
      },
      None => (),
    }
  }
  if !contains(_done, _module.path) {
    mut _done.push(_module.path)
    mut _ordered.push(_module)
  }
}

/// The module an import reads from: its whole path, or its path without the
/// last part when that part is a name of the module.
fn import_module(
  _known: List[ModulePath],
  _package: String,
  _written: WrittenImport,
) -> Option[ModulePath] {
  match module_for(_known, _package, _written.path) {
    Some(found) => Some(found),
    None => {
      if _written.names is Some(_) || len(_written.path) < 2 {
        return None
      }
      module_for(
        _known,
        _package,
        take(_written.path, len(_written.path) - 1),
      )
    },
  }
}

/// The module an import's path names: one of the package's own, by its path
/// alone or after the package's name, or a dependency's; or a folder without
/// its own module, which is only a prefix of the modules under it (SPEC.md
/// 5.1).
fn module_for(
  _known: List[ModulePath],
  _package: String,
  _parts: List[String],
) -> Option[ModulePath] {
  own := ModulePath { package: _package, path: _parts }
  if len(_parts) > 0 && module_or_prefix(_known, own) {
    return own
  }
  match get(_parts, 0) {
    Some(first) => {
      other := ModulePath { package: first, path: drop(_parts, 1) }
      if contains(_known, other)
        || len(_parts) > 1 && module_or_prefix(_known, other) {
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
  mut _world: World,
  _package: String,
  _known: List[ModulePath],
  _source: WrittenPackageModule,
) -> Work {
  path := _source.path
  mut problems: List[Problem] = []
  for part in path.path {
    if part == "module" {
      mut problems.push(
        problem(
          path,
          0,
          "no module is named `module`: `module.st` is its folder's own module",
        ),
      )
    } else if !is_snake_case(part) {
      mut problems.push(
        problem(
          path,
          0,
          f"a module is named in snake_case: `{to_snake_case(part)}`",
        ),
      )
    }
  }
  mut own: Dict[String, Entry] = Dict {}
  mut names: Dict[Id, String] = Dict {}
  mut next_id := 1
  mut definition_ids: List[Id] = []
  for definition in _source.module.definitions {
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
            definition.position,
            f"`{definition.name}` is defined twice in this module",
          ),
        )
      } else {
        mut own.insert(
          definition.name,
          Entry {
            key: Key { module: path, id },
            public: definition.public,
            kind,
          },
        )
        mut names.insert(id, definition.name)
      },
      None => (),
    }
  }
  mut imported: Dict[String, ImportedEntry] = Dict {}
  mut aliases: Dict[String, ModuleAlias] = Dict {}
  mut imports: List[Import] = []
  mut place := 0
  for written in _source.module.imports {
    match import_module(_known, _package, written) {
      None => mut problems.push(
        problem(
          path,
          written.position,
          f"no module `{join(written.path, ".")}`: an import names a module of this package or of a dependency",
        ),
      ),
      Some(module) => {
        if module == runtime_module()
          && _package != "core"
          && _package != "std" {
          mut problems.push(
            problem(
              path,
              written.position,
              "only core and std import `core.runtime`",
            ),
          )
        }
        whole_path := module_for(_known, _package, written.path) is Some(_)
        mut wanted: List[(String, Option[String], Int)] = []
        match written.names {
          Some(listed) => {
            for item in listed {
              mut wanted.push((item.name, item.alias, item.position))
            }
          },
          None => if !whole_path {
            match get(written.path, len(written.path) - 1) {
              Some(last) => mut wanted.push((last, written.alias, written.position)),
              None => (),
            }
          },
        }
        if whole_path && written.names is None {
          name := written.alias or {
            get(module.path, len(module.path) - 1) or module.package
          }
          if aliases.contains(name) {
            mut problems.push(
              problem(
                path,
                written.position,
                f"two imports bring in a module named `{name}`",
              ),
            )
          }
          mut aliases.insert(
            name,
            ModuleAlias { module, source: place },
          )
          mut imports.push(WholeModule { module, alias: written.alias })
        } else {
          mut stored: List[ImportedName] = []
          for (name, alias, position) in wanted {
            below := ModulePath {
              package: module.package,
              path: module.path + [name],
            }
            found_name := (_world.module_names.get(module) or {
              Dict {}
            }).get(
              name,
            )
            if found_name is None
              && written.names is Some(_)
              && module_or_prefix(_known, below) {
              given := alias or name
              if own.contains(given) {
                mut problems.push(
                  problem(
                    path,
                    position,
                    f"`{given}` is defined in this module and brought in by this import: one of them takes another name",
                  ),
                )
              } else if aliases.contains(given) || imported.contains(given) {
                mut problems.push(
                  problem(
                    path,
                    position,
                    f"two imports bring in `{given}`",
                  ),
                )
              } else {
                mut aliases.insert(
                  given,
                  ModuleAlias { module: below, source: place },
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
                      f"`{name}` is private to module `{module_text(module)}`",
                    ),
                  )
                } else if own.contains(given) {
                  mut problems.push(
                    problem(
                      path,
                      position,
                      f"`{given}` is defined in this module and brought in by this import: one of them takes another name",
                    ),
                  )
                } else if imported.contains(given) {
                  mut problems.push(
                    problem(
                      path,
                      position,
                      f"two imports bring in `{given}`",
                    ),
                  )
                } else {
                  mut imported.insert(
                    given,
                    ImportedEntry { entry, source: place },
                  )
                  mut stored.push(
                    ImportedDefinition { key: entry.key, alias },
                  )
                }
              },
              None => mut problems.push(
                problem(
                  path,
                  position,
                  f"module `{module_text(module)}` has no `{name}`",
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
  for definition in _source.module.definitions {
    match definition.form {
      WrittenTypeDefinition { value, .. } => match value.form {
        WrittenSumType { members, .. } => {
          for member in members {
            match member.form {
              WrittenDeclared { name, payload, .. } => if own.contains(name) || imported.contains(name) {
                if payload is Some(_) {
                  mut problems.push(
                    problem(
                      path,
                      member.position,
                      f"`{name}` is declared here and is already a name of this module",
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
                  && !(_package == "core" && is_snake_case(name)) {
                  mut problems.push(
                    problem(
                      path,
                      member.position,
                      f"a type declared in a sum is named in UpperCamel: `{to_upper_camel(name)}`",
                    ),
                  )
                }
                mut own.insert(
                  name,
                  Entry {
                    key: Key { module: path, id },
                    public: definition.public,
                    kind: MemberEntry,
                  },
                )
                mut names.insert(id, name)
                mut member_owner.insert(
                  id,
                  get(definition_ids, ordinal) or 1,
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
  if !contains(_world.modules, path) {
    mut _world.modules.push(path)
  }
  mut _world.module_names.insert(path, own)
  for (id, name) in items(names) {
    mut _world.names.insert(Key { module: path, id }, name)
  }
  module_scope := ModuleScope {
    path,
    own,
    imported,
    aliases,
    prelude: Dict {},
    _law: [],
    used_names: [],
  }
  mut state := new_state(
    empty_world(),
    find_builtin_keys(empty_world()),
    module_scope,
  )
  mut state.member_owner = member_owner
  Work {
    path,
    written: _source.module,
    state,
    definition_ids,
    first_free_id: next_id,
    opened_names: names,
    opened_problems: problems,
    imports,
    _type: [],
    module: Module {
      doc: _source.module.doc,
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
  _work: Work,
  _seen: World,
  _core: CoreKeys,
  _expressions: Bool,
) -> Work {
  mut state := _work.state
  mut state.world = _seen
  mut state.core = _core
  (prelude, core_modules) := prelude_of(_seen, _work.path)
  mut aliases := core_modules
  for (name, alias) in items(_work.state.module_scope.aliases) {
    if alias.source >= 0 {
      mut aliases.insert(name, alias)
    }
  }
  mut state.module_scope = ModuleScope {
    ...state.module_scope,
    aliases,
    prelude,
    _law: [],
    used_names: [],
    reached: [],
  }
  mut state.expressions = _expressions
  mut state.next_id = _work.first_free_id
  mut state.names = _work.opened_names
  mut state.local_names = Dict {}
  mut state.docs = Dict {}
  mut state.comments = Dict {}
  mut state.problems = []
  mut declared: List[Option[Declared]] = []
  mut definitions: List[Definition] = []
  mut ordinal := 0
  for definition in _work.written.definitions {
    found := interface(
      mut state,
      definition,
      get(_work.definition_ids, ordinal) or 1,
    )
    match found {
      Some(known) => mut definitions.push(known.definition),
      None => (),
    }
    mut declared.push(found)
    ordinal += 1
  }
  if !_expressions {
    mut state.problems = []
  }
  Work { ..._work, state, _type: declared, module: Module {
    ..._work.module,
    definitions,
    names: state.names,
    local_names: state.local_names,
    docs: state.docs,
    comments: state.comments,
  } }
}

/// Core's names as a module sees them bare: every `pub` name of core's
/// modules but `runtime` and the module itself (SPEC.md 5.3), and each of
/// those modules under its own name.
fn prelude_of(
  _world: World,
  _path: ModulePath,
) -> (Dict[String, Entry], Dict[String, ModuleAlias]) {
  mut names: Dict[String, Entry] = Dict {}
  mut aliases: Dict[String, ModuleAlias] = Dict {}
  for module in _world.modules {
    if module.package == "core"
      && module != _path
      && module.path != ["runtime"] {
      for (name, entry) in items(_world.module_names.get(module) or {
        Dict {}
      }) {
        if entry.public {
          mut names.insert(name, entry)
        }
      }
      match get(module.path, len(module.path) - 1) {
        Some(last) => mut aliases.insert(last, ModuleAlias { module, source: -1 }),
        None => (),
      }
    }
  }
  (names, aliases)
}

/// Reads every module of the works into a world that holds the dependencies.
fn read_works(
  _base: World,
  _works: List[Work],
  mut _problems: List[Problem],
) -> World {
  mut world := _base
  for work in _works {
    read_names(mut world, work.path, work.module)
  }
  for work in _works {
    for message in read_module(mut world, work.path, work.module) {
      mut _problems.push(problem(work.path, 0, f"internal: {message}"))
    }
  }
  for work in _works {
    for found in work._type {
      match found {
        Some(declared) => {
          for job in declared.jobs {
            id := if job.method < 0 {
              declared.definition.id
            } else {
              method_id(declared.definition, job.method)
            }
            key := Key { module: work.path, id }
            match world.functions.get(key) {
              Some(info) => mut world.functions.insert(
                key,
                FunctionInfo { ...info, has_body: true },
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
fn method_id(_definition: Definition, _place: Int) -> Id {
  methods := match _definition.form {
    Trait { methods: found, .. } => found,
    Impl { methods: found, .. } => found,
    _ => [],
  }
  match get(methods, _place) {
    Some(method) => method.id,
    None => _definition.id,
  }
}

/// Gives each type parameter of the package's type definitions its variance
/// (SPEC.md 6.3), in the world and in the stored definitions: covariant when
/// it is used in covariant positions only, contravariant in contravariant
/// ones only, invariant in both or in none. Core's `List`, `Dict` and `Set`,
/// which have no fields to read, are stated covariant.
fn with_variances(
  mut _world: World,
  _core: CoreKeys,
  _works: List[Work],
) -> List[Work] {
  mut uses: Dict[Key, List[Int]] = Dict {}
  mut own: List[Key] = []
  for work in _works {
    for definition in work.module.definitions {
      key := Key { module: work.path, id: definition.id }
      match _world.types.get(key) {
        Some(info) => {
          mut marks: List[Int] = []
          stated := key == _core.list || key == _core.dict || key == _core.set
          for _ in info.variances {
            mut marks.push(
              if stated {
                1
              } else {
                0
              },
            )
          }
          mut uses.insert(key, marks)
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
      match _world.types.get(key) {
        Some(info) => {
          before := uses.get(key) or []
          mut marks := before
          for held in held_types(_world, info) {
            mark_uses(_world, uses, held, 1, mut marks)
          }
          if marks != before {
            changed = true
            mut uses.insert(key, marks)
          }
        },
        None => (),
      }
    }
  }
  for key in own {
    match _world.types.get(key) {
      Some(info) => {
        mut variances: List[tree.Variance] = []
        for mark in uses.get(key) or [] {
          mut variances.push(
            if mark == 1 {
              tree.Covariant
            } else if mark == 2 {
              tree.Contravariant
            } else {
              tree.Invariant
            },
          )
        }
        mut _world.types.insert(key, TypeInfo { ...info, variances })
      },
      None => (),
    }
  }
  mut next: List[Work] = []
  for work in _works {
    mut declared: List[Option[Declared]] = []
    for found in work._type {
      match found {
        Some(known) => mut declared.push(
          Declared {
            ...known,
            definition: varied(_world, work.path, known.definition),
          },
        ),
        None => mut declared.push(None),
      }
    }
    mut definitions: List[Definition] = []
    for definition in work.module.definitions {
      mut definitions.push(varied(_world, work.path, definition))
    }
    mut next.push(
      Work {
        ...work,
        _type: declared,
        module: Module { ...work.module, definitions },
      },
    )
  }
  next
}

/// The types a type definition holds: its fields', its members' and their
/// contents'.
fn held_types(_world: World, _info: TypeInfo) -> List[Type] {
  mut held: List[Type] = []
  match _info.shape {
    RecordShape { fields } => {
      for field in fields {
        mut held.push(field._type)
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
          TypeNamed { key, .. } => match _world.members.get(key) {
            Some(member_info) => if member_info.sum == _info.key {
              match member_info.payload {
                RecordPayload { fields } => {
                  for field in fields {
                    mut held.push(field._type)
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
  _world: World,
  _uses: Dict[Key, List[Int]],
  _declared: Type,
  _position: Int,
  mut _marks: List[Int],
) {
  match _declared {
    TypeGeneric { index } => if index >= 0 && index < len(_marks) {
      before := get(_marks, index) or 0
      mut _marks[index] = if before == _position || before == 0 {
        _position
      } else {
        3
      }
    },
    TypeNamed { key, arguments } => {
      sum_key := match _world.members.get(key) {
        Some(member) => member.sum,
        None => key,
      }
      mut place := 0
      for argument in arguments {
        inner := match _uses.get(sum_key) {
          Some(known) => get(known, place) or 0,
          None => match _world.types.get(sum_key) {
            Some(info) => match get(info.variances, place) or tree.Invariant {
              tree.Covariant => 1,
              tree.Contravariant => 2,
              tree.Invariant => 3,
            },
            None => 3,
          },
        }
        if inner == 1 {
          mark_uses(_world, _uses, argument, _position, mut _marks)
        }
        if inner == 2 {
          mark_uses(
            _world,
            _uses,
            argument,
            flipped(_position),
            mut _marks,
          )
        }
        if inner == 3 {
          mark_uses(_world, _uses, argument, 3, mut _marks)
        }
        place += 1
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        mark_uses(_world, _uses, field._type, _position, mut _marks)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        mark_uses(_world, _uses, element, _position, mut _marks)
      }
    },
    TypeSum { members } => {
      for member in members {
        mark_uses(_world, _uses, member, _position, mut _marks)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        mark_uses(
          _world,
          _uses,
          parameter._type,
          if parameter.mode == tree.Mutable {
            3
          } else {
            flipped(_position)
          },
          mut _marks,
        )
      }
      mark_uses(_world, _uses, result, _position, mut _marks)
    },
    TypeRefined { base, .. } => mark_uses(_world, _uses, base, _position, mut _marks),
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
  _world: World,
  _path: ModulePath,
  _definition: Definition,
) -> Definition {
  match _definition.form {
    TypeDefinition { is_distinct, type_parameters, value } => match _world.types.get(Key { module: _path, id: _definition.id }) {
      Some(info) => {
        mut changed: List[tree.TypeParameter] = []
        mut place := 0
        for parameter in type_parameters {
          mut changed.push(
            tree.TypeParameter {
              ...parameter,
              variance: get(info.variances, place) or tree.Invariant,
            },
          )
          place += 1
        }
        Definition {
          id: _definition.id,
          public: _definition.public,
          form: TypeDefinition {
            is_distinct,
            type_parameters: changed,
            value,
          },
        }
      },
      None => _definition,
    },
    _ => _definition,
  }
}

/// Elaborates every body, test and law of a module, and checks each
/// definition's node count against the nodes `number` finds in it.
fn finish_module(_work: Work, _seen: World, _core: CoreKeys) -> Work {
  mut state := _work.state
  mut state.world = _seen
  mut state.core = _core
  mut definitions: List[Definition] = []
  mut ordinal := 0
  for written in _work.written.definitions {
    id := get(_work.definition_ids, ordinal) or 1
    finished := match get(_work._type, ordinal) {
      Some(Some(declared)) => Some(bodies(mut state, declared)),
      _ => whole(mut state, written, id),
    }
    match finished {
      Some(definition) => {
        if node_count(definition) != state.next_node
          && len(state.problems) == 0 {
          value := problem(
              _work.path,
              written.position,
              f"internal: `{written.name}` was given {state.next_node} node indices and has {node_count(definition)} nodes",
            )
          mut state.problems.push(
            value,
          )
        }
        mut definitions.push(definition)
      },
      None => (),
    }
    ordinal += 1
  }
  mut place := 0
  for written in _work.written.imports {
    if !contains(state.module_scope._law, place) {
      mut state.problems.push(
        problem(
          _work.path,
          written.position,
          f"the import of `{join(written.path, ".")}` is used nowhere",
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
        if brought && !contains(state.module_scope.used_names, given) {
          mut state.problems.push(
            problem(
              _work.path,
              item.position,
              f"the import of `{given}` is used nowhere",
            ),
          )
        }
      }
    }
    place += 1
  }
  Work { ..._work, state, module: Module {
    ..._work.module,
    definitions,
    names: state.names,
    local_names: state.local_names,
    docs: state.docs,
    comments: state.comments,
  } }
}

/// The checks that read the whole package: no cycle of modules by their
/// references (SPEC.md 5.7), one impl for a trait with its arguments and a
/// type (6.6), and no two sums with the same members (6.1, R1b).
fn package_problems(
  _world: World,
  _core: CoreKeys,
  _works: List[Work],
) -> List[Problem] {
  mut problems: List[Problem] = []
  mut first := 0
  for left in _world.impls {
    mut second := 0
    for right in _world.impls {
      if second > first
        && left._trait is Some(_)
        && left._trait == right._trait
        && works_hold(_works, right.module) {
        mut solver := types.empty_solver()
        mut left_arguments: List[Type] = []
        mut count := 0
        while count < left.generics {
          mut left_arguments.push(types.fresh(mut solver, false))
          count += 1
        }
        mut right_arguments: List[Type] = []
        count = 0
        while count < right.generics {
          mut right_arguments.push(types.fresh(mut solver, false))
          count += 1
        }
        mut same := types.unify(
          mut solver,
          _world,
          _core,
          substitute(left.target, left_arguments),
          substitute(right.target, right_arguments),
        )
        if same && len(left.arguments) == len(right.arguments) {
          mut place := 0
          for argument in left.arguments {
            other := get(right.arguments, place) or argument
            if same {
              same = types.unify(
                mut solver,
                _world,
                _core,
                substitute(argument, left_arguments),
                substitute(other, right_arguments),
              )
            }
            place += 1
          }
        } else if same {
          same = false
        }
        if same {
          trait_name := implemented_name(_world, right)
          mut problems.push(
            problem(
              right.module,
              position_of(_works, right.module, right.key.id),
              f"two impls of `{trait_name}` apply to one type: this one, and one in `{module_text(left.module)}`",
            ),
          )
        }
      }
      second += 1
    }
    first += 1
  }
  for work in _works {
    for name in keys(_world.module_names.get(work.path) or {
      Dict {}
    }) {
      entry := (_world.module_names.get(work.path) or {
        Dict {}
      }).get(
        name,
      ) or Entry { key: no_key(), public: false, kind: TestEntry }
      if entry.public {
        mut shown: List[Type] = []
        match _world.functions.get(entry.key) {
          Some(info) => {
            shown = signature_types(info)
          },
          None => (),
        }
        match _world.constants.get(entry.key) {
          Some(info) => mut shown.push(info._type),
          None => (),
        }
        match _world.traits.get(entry.key) {
          Some(info) => {
            for method in info.methods {
              match _world.functions.get(method.key) {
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
        match _world.types.get(entry.key) {
          Some(info) => match info.shape {
            RecordShape { fields } => {
              for field in fields {
                if field.public {
                  mut shown.push(field._type)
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
        match _world.members.get(entry.key) {
          Some(info) => match info.payload {
            RecordPayload { fields } => {
              for field in fields {
                mut shown.push(field._type)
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
        for hidden in private_types(_world, work.path, shown) {
          mut problems.push(
            problem(
              work.path,
              position_of(_works, work.path, entry.key.id),
              f"`{hidden}` is used by pub `{name}`; make `{hidden}` pub",
            ),
          )
        }
      }
    }
  }
  for implementation in _world.impls {
    if implementation._trait is None
      && works_hold(_works, implementation.module) {
      for method in implementation.methods {
        match _world.functions.get(method.key) {
          Some(info) => if info.public {
            for hidden in private_types(
              _world,
              implementation.module,
              signature_types(info),
            ) {
              mut problems.push(
                problem(
                  implementation.module,
                  position_of(
                    _works,
                    implementation.module,
                    implementation.key.id,
                  ),
                  f"`{hidden}` is used by pub `{method.name}`; make `{hidden}` pub",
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
  for work in _works {
    for definition in work.module.definitions {
      key := Key { module: work.path, id: definition.id }
      match _world.types.get(key) {
        Some(info) => match info.shape {
          SumShape { .. } => {
            mut member_keys: List[Key] = []
            for member in flattened_members(
              _world,
              TypeNamed { key, arguments: [] },
            ) or [] {
              match member {
                TypeNamed { key: member_key, .. } => if !contains(member_keys, member_key) {
                  mut member_keys.push(member_key)
                },
                _ => (),
              }
            }
            for (other, other_keys) in sums {
              if len(other_keys) == len(member_keys)
                && all(
                  member_keys,
                  member_key -> contains(other_keys, member_key),
                ) {
                mut problems.push(
                  problem(
                    work.path,
                    position_of(_works, work.path, definition.id),
                    f"`{info.name}` has the same members as `{_world.names.get(other) or "?"}`: two sums of one package are never the same set",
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
        if len(key.module.path) > 0 && !contains(found, key.module) {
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
  _references: Dict[ModulePath, List[ModulePath]],
  _from: ModulePath,
  _to: ModulePath,
  _seen: List[ModulePath],
) -> Bool {
  for next in _references.get(_from) or [] {
    if next == _to {
      return true
    }
    if !contains(_seen, next)
      && reaches(_references, next, _to, _seen + [next]) {
      return true
    }
  }
  false
}

fn works_hold(_works: List[Work], _path: ModulePath) -> Bool {
  any(_works, work -> work.path == _path)
}

fn implemented_name(_world: World, _implementation: ImplInfo) -> String {
  match _implementation._trait {
    Some(key) => _world.names.get(key) or "?",
    None => "?",
  }
}

/// The byte offset of the definition with this id in its module's text.
fn position_of(_works: List[Work], _path: ModulePath, _id: Id) -> Int {
  for work in _works {
    if work.path == _path {
      mut ordinal := 0
      for definition in work.written.definitions {
        if get(work.definition_ids, ordinal) == Some(_id) {
          return definition.position
        }
        ordinal += 1
      }
    }
  }
  0
}

fn signature_types(_info: FunctionInfo) -> List[Type] {
  mut shown: List[Type] = [_info.result]
  for parameter in _info.parameters {
    mut shown.push(parameter._type)
  }
  shown
}

/// The names of the module's private types among those some types name
/// (SPEC.md 5.5: a `pub` definition's interface names only `pub` types).
fn private_types(
  _world: World,
  _path: ModulePath,
  _shown: List[Type],
) -> List[String] {
  mut found: List[Key] = []
  for declared in _shown {
    named_in(declared, mut found)
  }
  mut hidden: List[String] = []
  for key in found {
    if key.module == _path {
      name := _world.names.get(key) or "?"
      match ((_world.module_names.get(_path) or {
        Dict {}
      }).get(
        name,
      )) {
        Some(entry) => if !entry.public && !contains(hidden, name) {
          mut hidden.push(name)
        },
        None => (),
      }
    }
  }
  hidden
}

/// The keys of the named types in a type.
fn named_in(_declared: Type, mut _found: List[Key]) {
  match _declared {
    TypeNamed { key, arguments } => {
      if !contains(_found, key) {
        mut _found.push(key)
      }
      for argument in arguments {
        named_in(argument, mut _found)
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        named_in(field._type, mut _found)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        named_in(element, mut _found)
      }
    },
    TypeSum { members } => {
      for member in members {
        named_in(member, mut _found)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        named_in(parameter._type, mut _found)
      }
      named_in(result, mut _found)
    },
    TypeRefined { base, .. } => named_in(base, mut _found),
    TypeGeneric { .. } => (),
    TypeVariable { .. } => (),
  }
}

/// R4 (SPEC.md 6.1): the types and atoms a private sum declares that nothing
/// in the package uses. A warning for `check` and a build, an error for a
/// release build: the caller decides which.
pub fn unused_members(_written: WrittenPackage, _stored: Package) -> List[Problem] {
  mut used: List[Key] = []
  for module in _stored.modules {
    for definition in module.module.definitions {
      for node in nodes(definition) {
        match node {
          ExpressionNode(expression) => match expression.form {
            Global { key } => if !contains(used, key) {
              mut used.push(key)
            },
            Construct { named, .. } => if !contains(used, named) {
              mut used.push(named)
            },
            _ => (),
          },
          PatternNode(pattern) => match pattern.form {
            NamedPattern { named, .. } => if !contains(used, named) {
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
  for source in _written.modules {
    for module in _stored.modules {
      if module.path == source.path {
        for definition in source.module.definitions {
          match definition.form {
            WrittenTypeDefinition { value, .. } => match value.form {
              WrittenSumType { members, .. } => {
                for member in members {
                  match member.form {
                    WrittenDeclared { name, .. } => {
                      for id in keys(module.module.names) {
                        if module.module.names.get(id) == Some(name)
                          && !definition.public
                          && is_member(module.module, id)
                          && !contains(
                            used,
                            Key { module: module.path, id },
                          ) {
                          mut problems.push(
                            problem(
                              module.path,
                              member.position,
                              f"`{name}` is a member of `{definition.name}` that nothing uses",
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
fn is_member(_module: Module, _id: Id) -> Bool {
  for definition in _module.definitions {
    match definition.form {
      TypeDefinition { value, .. } => match value.form {
        tree.SumType { members } => {
          for member in members {
            match member.form {
              tree.Named { id: member_id, .. } => if member_id == _id {
                return true
              },
              tree.Atom { id: member_id } => if member_id == _id {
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
