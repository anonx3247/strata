//! What the printer knows where it prints: the reader's settings, the module and the packages it reads, the names of ids and binders, the index of each node, and a callee's parameters.

use tree.{
  Module,
  ModulePath,
  Key,
  Id,
  NodeKey,
  WholeModule,
  Names,
  ImportedDefinition,
  ImportedModule,
  Definition,
  Function,
  Extern,
  TypeDefinition,
  Trait,
  Impl,
  Test,
  Conflict,
  Law,
  Expression,
  Parameter,
  ParameterMode,
  Global,
  SumType,
  Named,
  Atom,
  TypeApplication,
  Refinement,
  TupleType,
  Local,
  NodeIndex,
}
use program.{Package, PackageModule}
use walk.{
  Node,
  DefinitionNode,
  ExpressionNode,
  ParameterNode,
  TypeParameterNode,
  children,
  size,
}
use world.{
  World,
  empty_world,
  index_methods,
  Type,
  TypeNamed,
  TypeRecord,
  TypeTuple,
  TypeSum,
  TypeFunction,
  TypeRefined,
  TypeGeneric,
  TypeVariable,
}
use read.{read_names, read_module}
use builtin_keys.{CoreKeys, find_builtin_keys}

/// Where a definition is printed.
pub type Site = {
  pub module: PackageModule,
  pub program: List[Package],
  pub settings: Settings,
  pub definition: Id, // the top-level definition whose nodes are printed
  pub parameters: Dict[
    Int,
    String,
  ], // the name of each parameter that has an id, by its node's index
  pub results: List[
    String,
  ], // the names of the results, while a contract of their function is printed
  pub world: World, // what elaboration knows of the modules read, and core's keys in it
  pub core: CoreKeys,
  pub returns: Option[
    Type,
  ], // the type a `return` gives, inside a function whose result type is closed
  // imported names the text must use: no type, constructor or receiver
  // form that leaves one of them unwritten is chosen
  pub kept: List[Key],
  // `it` is the receiver, written `self`: in a trait's own contracts and an
  // impl's ghost values
  pub it_is_self: Bool,
  // binders written as a place: the nameless copy of an element passed to a
  // `mut` parameter
  pub written_as: Dict[Int, String],
}

/// How a reader wants code written (SPEC.md section 2.10).
pub type Settings = {
  pub short_option: Bool, // `T?` for `Option[T]`
  pub short_list: Bool, // `[]T` for `List[T]`
  pub short_result: Bool, // `A ! E` for `Result[A, E]`
  pub types: Bool, // every expression's type written, as `(e: T)`
  pub raw_strings: Bool, // a string written raw where it can be and holds a backslash
  pub core: Bool, // every sugar written as its core form
  pub conflict_blocks: Bool, // a conflict written as `?conflict { … }` rather than between markers
  pub indentation: Int where it >= 0,
  pub width: Int where it >= 1,
}

/// What a call's printed form needs of its callee.
pub type Signature = {
  pub name: String,
  pub owner: Option[
    String,
  ], // the trait or the impl's trait the callee is a method of
  pub parameters: List[SignatureParameter],
  pub generic: Bool,
  pub settled_by_context: Bool, // a type parameter its result names and no parameter's type does: only the expected type settles it
  pub method: Bool, // a method of a trait or an impl
  pub target: Option[String], // the type an impl's method is for
}

/// A parameter of a callee.
pub type SignatureParameter = {
  pub key: Key,
  pub name: String,
  pub mode: ParameterMode,
  pub has_default: Bool,
}

/// The settings of a reader who chose none.
pub fn default_settings() -> Settings where !it.core
  && !it.types
  && it.indentation == 2
  && it.width == 80 {
  Settings {
    short_option: false,
    short_list: false,
    short_result: false,
    types: false,
    raw_strings: false,
    core: false,
    conflict_blocks: false,
    indentation: 2,
    width: 80,
  }
}

/// The site of a module before any definition is entered.
pub fn module_scope(
  module: PackageModule,
  program: List[Package],
  settings: Settings,
) -> Site {
  mut modules: List[PackageModule] = []
  mut listed := false
  for package in program {
    for candidate in package.modules {
      mut modules.push(candidate)
      if candidate.path == module.path {
        listed = true
      }
    }
  }
  if !listed {
    mut modules.push(module)
  }
  mut world := empty_world()
  for candidate in modules {
    read_names(mut world, path: candidate.path, module: candidate.module)
  }
  for candidate in modules {
    _ := read_module(mut world, path: candidate.path, module: candidate.module)
  }
  index_methods(mut world)
  Site {
    module,
    program,
    settings,
    definition: 1,
    parameters: Dict {},
    results: [],
    world,
    core: find_builtin_keys(world),
    returns: None,
    kept: [],
    it_is_self: false,
    written_as: Dict {},
  }
}

/// The site of another module of the packages a site was made for: what
/// was read of them is kept, so a whole package prints without reading its
/// modules once for each.
pub fn module_site(site: Site, module: PackageModule) -> Site {
  Site { ...site, module }
}

/// The site of one top-level definition of the module.
pub fn definition_scope(site: Site, definition: Definition) -> Site {
  mut parameters: Dict[Int, String] = Dict {}
  mut index := 0
  for node in nodes_in_order(definition) {
    match node {
      ParameterNode(parameter) => match parameter.id {
        Some(id) => mut parameters.insert(
          key: index,
          value: name_of_id(site, id),
        ),
        None => (),
      },
      _ => (),
    }
    index += 1
  }
  Site { ...site, definition: definition.id, parameters, results: [] }
}

/// Every node of a top-level definition, each at its index: the interface in
/// postorder, then each body in postorder (SPEC.md section 3.1).
pub fn nodes_in_order(_definition: Definition) -> List[Node] {
  mut nodes: List[Node] = []
  add_interface(node: DefinitionNode(_definition), mut nodes)
  for body in bodies_of(_definition) {
    add_postorder(node: ExpressionNode(body), mut nodes)
  }
  nodes
}

/// A node's interface nodes added in postorder.
fn add_interface(node: Node, mut nodes: List[Node]) {
  match node {
    DefinitionNode(definition) => {
      for child in interface_children(definition) {
        add_interface(node: child, mut nodes)
      }
    },
    _ => {
      for child in children(node) {
        add_interface(node: child, mut nodes)
      }
    },
  }
  mut nodes.push(node)
}

/// A definition's children without its bodies (SPEC.md section 4.4): a
/// function's or a test's `body`, a law's proof, an impl's proofs of laws.
pub fn interface_children(_definition: Definition) -> List[Node] {
  all := children(DefinitionNode(_definition))
  match _definition.form {
    Function { body, .. } => match body {
      Some(_) => without_last(all),
      None => all,
    },
    Test { .. } => without_last(all),
    Law { proof, .. } => match proof {
      Some(_) => without_last(all),
      None => all,
    },
    Impl { type_parameters, trait_: implemented, target, models, methods, .. } => {
      mut nodes: List[Node] = []
      for type_parameter in type_parameters {
        mut nodes.push(TypeParameterNode(type_parameter))
      }
      match implemented {
        Some(implemented_trait) => mut nodes.push(
          ExpressionNode(implemented_trait),
        ),
        None => (),
      }
      mut nodes.push(ExpressionNode(target))
      for model_value in models {
        mut nodes.push(ExpressionNode(model_value.value))
      }
      for method in methods {
        mut nodes.push(DefinitionNode(method))
      }
      nodes
    },
    _ => all,
  }
}

/// A list without its last item.
fn without_last(_nodes: List[Node]) -> List[Node] {
  mut kept: List[Node] = []
  mut index := 0
  for node in _nodes {
    if index + 1 < _nodes.len() {
      mut kept.push(node)
    }
    index += 1
  }
  kept
}

/// A definition's bodies, in the order they are numbered: its own, then
/// those of the definitions inside it.
pub fn bodies_of(_definition: Definition) -> List[Expression] {
  match _definition.form {
    Function { body, .. } => match body {
      Some(written) => [written],
      None => [],
    },
    Test { body, .. } => [body],
    Law { proof, .. } => match proof {
      Some(written) => [written],
      None => [],
    },
    Trait { laws, methods, .. } => {
      mut bodies: List[Expression] = []
      for stated in laws {
        bodies += bodies_of(stated)
      }
      for method in methods {
        bodies += bodies_of(method)
      }
      bodies
    },
    Impl { laws, methods, .. } => {
      mut bodies: List[Expression] = []
      for law_proof in laws {
        match law_proof.proof {
          Some(written) => mut bodies.push(written),
          None => (),
        }
      }
      for method in methods {
        bodies += bodies_of(method)
      }
      bodies
    },
    Conflict { ours, theirs } => bodies_of(ours) + bodies_of(theirs),
    _ => [],
  }
}

/// A node's nodes added in postorder.
fn add_postorder(node: Node, mut nodes: List[Node]) {
  for child in children(node) {
    add_postorder(node: child, mut nodes)
  }
  mut nodes.push(node)
}

/// The name of an id of the module printed.
pub fn name_of_id(site: Site, id: Id) -> String {
  site.module.module.names.get(id) or f"unnamed_{id}"
}

/// The site with a function's results named.
pub fn with_results(site: Site, results: List[String]) -> Site {
  Site { ...site, results }
}

/// Whether an expression is a use of core's definition of that name.
pub fn is_core_global(site: Site, written: Expression, name: String) -> Bool {
  match written.form {
    Global { key } => is_core(site, key, name),
    _ => false,
  }
}

/// Whether a key names core's definition of that name.
pub fn is_core(site: Site, key: Key, name: String) -> Bool {
  key.module.package == "core" && name_of_key(site, key) == name
}

/// The name of what a key names, as its own module writes it. A structural
/// field's or parameter's name is in the module that uses it.
pub fn name_of_key(site: Site, key: Key) -> String {
  match find_module(site, path: key.module) {
    Some(module) => match module.names.get(key.id) {
      Some(name) => return name,
      None => (),
    },
    None => (),
  }
  name_of_id(site, id: key.id)
}

/// The module at a path, in the packages read.
pub fn find_module(site: Site, path: ModulePath) -> Option[Module] {
  if path == site.module.path {
    return site.module.module
  }
  for package in site.program {
    if package.name == path.package {
      for candidate in package.modules {
        if candidate.path == path {
          return candidate.module
        }
      }
    }
  }
  None
}

/// The name a binder is written by; one a sugar made gets a name from its
/// index.
pub fn binder_name(site: Site, index: Int) -> String {
  site.written_as.get(index) or { local_name(site, index) or f"binder_{index}" }
}

/// The name of the binder at a node index: a parameter's, or a local's. None
/// for a binder a sugar's core form made.
pub fn local_name(site: Site, index: Int) -> Option[String] {
  match site.parameters.get(index) {
    Some(name) => name,
    None => match site.module.module.local_names.get(node_key(site, index)) {
      Some(name) => if is_written_name(name) {
        name
      } else {
        None
      },
      None => None,
    },
  }
}

/// The key of a node of the definition printed.
pub fn node_key(site: Site, index: Int) -> NodeKey {
  NodeKey { definition: site.definition, node: clamped_index(index) }
}

/// An index within the range of node indices.
fn clamped_index(_index: Int) -> Int where it >= 0 && it < 4294967296 {
  if _index < 0 {
    0
  } else if _index >= 4294967296 {
    4294967295
  } else {
    _index
  }
}

/// Whether a program can write this name: it starts with no digit.
fn is_written_name(_name: String) -> Bool {
  if _name.byte_len() == 0 {
    return false
  }
  first := Int(_name.byte_at(0))
  first < 48 || first > 57
}

/// The `///` lines of a node.
pub fn docs_of(site: Site, index: Int) -> List[String] {
  site.module.module.docs.get(node_key(site, index)) or []
}

/// The `//` lines of a node.
pub fn comments_of(site: Site, index: Int) -> List[String] {
  site.module.module.comments.get(node_key(site, index)) or []
}

/// The index of the first node of each body of a definition, in order.
pub fn body_starts(_definition: Definition) -> List[Int] {
  mut starts: List[Int] = []
  mut next := span(DefinitionNode(_definition))
  for body in bodies_of(_definition) {
    mut starts.push(next)
    next += expression_size(body)
  }
  starts
}

/// The number of nodes below and at `node` in its definition's interface: a
/// definition's bodies are left out.
pub fn span(_node: Node) -> Int {
  match _node {
    DefinitionNode(definition) => {
      mut total := 1
      for child in interface_children(definition) {
        total += span(child)
      }
      total
    },
    _ => size(_node),
  }
}

/// The nodes of an expression.
pub fn expression_size(_written: Expression) -> Int {
  size(ExpressionNode(_written))
}

/// Whether a callee takes `self`.
pub fn takes_self(_signature: Signature) -> Bool {
  match _signature.parameters.get(0) {
    Some(first) => first.name == "self",
    None => false,
  }
}

/// The trait a key's method belongs to and the method's name, for a method
/// declared in a trait; a top-level definition has no owner.
pub fn owner_and_name(site: Site, key: Key) -> Option[Signature] {
  signature_of(site, key)
}

/// The callee a key names, in any module read: a function, an extern, or a
/// method of a trait or an impl.
pub fn signature_of(site: Site, key: Key) -> Option[Signature] {
  module := find_module(site, path: key.module)?
  for definition in module.definitions {
    if definition.id == key.id {
      return signature_from(
        site,
        key,
        definition,
        owner: None,
        method: false,
        target: None,
      )
    }
    match definition.form {
      Trait { methods, .. } => {
        for method in methods {
          if method.id == key.id {
            return signature_from(
              site,
              key,
              definition: method,
              owner: name_of_key(
                site,
                key: Key { module: key.module, id: definition.id },
              ),
              method: true,
              target: None,
            )
          }
        }
      },
      Impl { methods, trait_: implemented, target, .. } => {
        for method in methods {
          if method.id == key.id {
            owner := match implemented {
              Some(implemented_trait) => global_name(
                site,
                written: implemented_trait,
              ),
              None => None,
            }
            return signature_from(
              site,
              key,
              definition: method,
              owner,
              method: true,
              target: written_global(site, written: target),
            )
          }
        }
      },
      _ => (),
    }
  }
  None
}

/// The signature of a function or an extern.
fn signature_from(
  site: Site,
  key: Key,
  definition: Definition,
  owner: Option[String],
  method: Bool,
  target: Option[String],
) -> Option[Signature] {
  match definition.form {
    Function { type_parameters, parameters, result, .. } => Signature {
      name: name_of_key(site, key),
      owner,
      parameters: signature_parameters(site, module: key.module, parameters),
      generic: type_parameters.len() > 0,
      settled_by_context: type_parameters.len() > 0
        && result_names_its_own_binder(parameters, result),
      method,
      target,
    },
    Extern { parameters, .. } => Signature {
      name: name_of_key(site, key),
      owner,
      parameters: signature_parameters(site, module: key.module, parameters),
      generic: false,
      settled_by_context: false,
      method,
      target,
    },
    _ => None,
  }
}

/// Whether the result type refers to a binder no parameter's type refers to.
fn result_names_its_own_binder(
  parameters: List[Parameter],
  result: Expression,
) -> Bool {
  mut given: List[NodeIndex] = []
  for parameter in parameters {
    referred_binders(node: ParameterNode(parameter), found: mut given)
  }
  mut wanted: List[NodeIndex] = []
  referred_binders(node: ExpressionNode(result), found: mut wanted)
  for binder in wanted {
    if !given.contains(binder) {
      return true
    }
  }
  false
}

/// Adds the binders a node and the nodes under it refer to.
fn referred_binders(node: Node, mut found: List[NodeIndex]) {
  match node {
    ExpressionNode(expression) => match expression.form {
      Local { binder } => mut found.push(binder),
      _ => (),
    },
    _ => (),
  }
  for child in children(node) {
    referred_binders(node: child, mut found)
  }
}

/// The parameters of a callee declared in `module`.
pub fn signature_parameters(
  site: Site,
  module: ModulePath,
  parameters: List[Parameter],
) -> List[SignatureParameter] {
  mut listed: List[SignatureParameter] = []
  for parameter in parameters {
    match parameter.id {
      Some(id) => {
        key := Key { module, id }
        mut listed.push(
          SignatureParameter {
            key,
            name: name_of_key(site, key),
            mode: parameter.mode,
            has_default: parameter.default != None,
          },
        )
      },
      None => (),
    }
  }
  listed
}

/// The name of the definition an expression names, through a type
/// application.
fn global_name(site: Site, written: Expression) -> Option[String] {
  match written.form {
    Global { key } => name_of_key(site, key),
    TypeApplication { generic, .. } => global_name(site, written: generic),
    _ => None,
  }
}

/// The name of the definition an expression names as the module printed
/// writes it, through a type application.
fn written_global(site: Site, written: Expression) -> Option[String] {
  match written.form {
    Global { key } => written_name(site, key),
    TypeApplication { generic, .. } => written_global(site, written: generic),
    _ => None,
  }
}

/// The name of what a key names, as the module printed writes it: bare for
/// its own names, core's and those it imports by name, after the module's
/// name otherwise.
pub fn written_name(site: Site, key: Key) -> String {
  name := name_of_key(site, key)
  if key.module == site.module.path || key.module.package == "core" {
    return name
  }
  for imported in site.module.module.imports {
    match imported {
      Names { names, .. } => {
        for entry in names {
          match entry {
            ImportedDefinition { key: key_, alias } => if key_ == key {
              return alias or name
            },
            ImportedModule { .. } => (),
          }
        }
      },
      WholeModule { .. } => (),
    }
  }
  for imported in site.module.module.imports {
    match imported {
      WholeModule { module, alias } => match path_below(
        outer: module,
        inner: key.module,
      ) {
        Some(rest) => return (alias or last_part(module)) + rest + "." + name,
        None => (),
      },
      Names { module, names } => {
        for entry in names {
          match entry {
            ImportedModule { name: below, alias } => match path_below(
              outer: ModulePath {
                package: module.package,
                path: module.path + [below],
              },
              inner: key.module,
            ) {
              Some(rest) => return (alias or below) + rest + "." + name,
              None => (),
            },
            ImportedDefinition { .. } => (),
          }
        }
      },
    }
  }
  path_text(site, path: key.module) + "." + name
}

/// When `inner` is `outer` or a module below it, the parts below it, each
/// after a `.`: `outer` may be a folder that is only a prefix (SPEC.md 5.1).
fn path_below(outer, inner: ModulePath) -> Option[String] {
  if outer.package != inner.package
    || inner.path.len() < outer.path.len()
    || inner.path.take(outer.path.len()) != outer.path {
    return None
  }
  mut rest := ""
  for part in inner.path.drop(outer.path.len()) {
    rest += "." + part
  }
  rest
}

/// The name a module is used by: the last part of its path.
fn last_part(_path: ModulePath) -> String {
  if _path.path.len() == 0 {
    _path.package
  } else {
    _path.path.get(_path.path.len() - 1) or _path.package
  }
}

/// A module's path as an import writes it: without the package's name for a
/// module of the package printed.
pub fn path_text(site: Site, path: ModulePath) -> String {
  mut parts: List[String] = []
  if path.package != site.module.path.package || path.path.len() == 0 {
    mut parts.push(path.package)
  }
  for part in path.path {
    mut parts.push(part)
  }
  join(parts, separator: ".")
}

/// Whether a named type or an atom with this id is declared in a sum with no
/// type parameter, in the module printed or any module read.
pub fn declared_without_parameters(site: Site, key: Key) -> Bool {
  module := find_module(site, path: key.module) or { return false }
  for definition in module.definitions {
    match definition.form {
      TypeDefinition { type_parameters, value, .. } => if definition.id
        == key.id
        || declares(value, id: key.id) {
        return type_parameters.len() == 0
      },
      _ => (),
    }
  }
  false
}

/// Whether a type's value declares a named type or an atom with this id.
fn declares(value: Expression, id: Id) -> Bool {
  match value.form {
    Named { id: declared, .. } => declared == id,
    Atom { id: declared } => declared == id,
    SumType { members } => {
      for member in members {
        if declares(value: member, id) {
          return true
        }
      }
      false
    },
    _ => false,
  }
}

/// Whether a key has a name, in its module or in the module printed.
pub fn has_name(site: Site, key: Key) -> Bool {
  match find_module(site, path: key.module) {
    Some(module) => if module.names.get(key.id) != None {
      return true
    },
    None => (),
  }
  site.module.module.names.get(key.id) != None
}

/// The type a stored type expression writes, when it names no type
/// parameter: a name, a name with arguments, a tuple, a sum, a refinement
/// of one.
pub fn closed_type(_written: Expression) -> Option[Type] {
  match _written.form {
    Global { key } => TypeNamed { key, arguments: [] },
    TypeApplication { generic, arguments } => match generic.form {
      Global { key } => {
        mut converted: List[Type] = []
        for argument in arguments {
          mut converted.push(closed_type(argument)?)
        }
        TypeNamed { key, arguments: converted }
      },
      _ => None,
    },
    TupleType { elements } => {
      mut converted: List[Type] = []
      for element in elements {
        mut converted.push(closed_type(element)?)
      }
      TypeTuple { elements: converted }
    },
    SumType { members } => {
      mut converted: List[Type] = []
      for member in members {
        mut converted.push(closed_type(member)?)
      }
      TypeSum { members: converted }
    },
    Refinement { base, .. } => {
      inner := closed_type(base)?
      TypeRefined { base: inner, source: _written }
    },
    _ => None,
  }
}

/// Whether a type names no type parameter and no type still to find.
pub fn is_closed(_declared: Type) -> Bool {
  match _declared {
    TypeNamed { arguments, .. } => {
      for argument in arguments {
        if !is_closed(argument) {
          return false
        }
      }
      true
    },
    TypeTuple { elements } => {
      for element in elements {
        if !is_closed(element) {
          return false
        }
      }
      true
    },
    TypeSum { members } => {
      for member in members {
        if !is_closed(member) {
          return false
        }
      }
      true
    },
    TypeRefined { base, .. } => is_closed(base),
    TypeRecord { fields, .. } => {
      for field in fields {
        if !is_closed(field.type_) {
          return false
        }
      }
      true
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        if !is_closed(parameter.type_) {
          return false
        }
      }
      is_closed(result)
    },
    TypeGeneric { .. } => false,
    TypeVariable { .. } => false,
  }
}

/// The site inside a function that returns `returns`.
pub fn with_returns(site: Site, returns: Option[Type]) -> Site {
  Site { ...site, returns }
}

/// The site with imported names its text must use.
pub fn keeping(site: Site, kept: List[Key]) -> Site {
  Site { ...site, kept }
}

/// Whether an expression names one of the keys the text must use.
pub fn mentions_kept(site: Site, written: Expression) -> Bool {
  if site.kept.len() == 0 {
    return false
  }
  match written.form {
    Global { key } => site.kept.contains(key),
    _ => {
      for child in children(ExpressionNode(written)) {
        match child {
          ExpressionNode(inner) => if mentions_kept(site, written: inner) {
            return true
          },
          _ => (),
        }
      }
      false
    },
  }
}

/// Whether an expression names a definition the module has no name for: one
/// of another module that is neither core's, nor imported by name, nor of
/// a module imported whole. No text of the module can have written it.
pub fn mentions_unnamed(site: Site, written: Expression) -> Bool {
  match written.form {
    Global { key } => !has_written_name(site, key),
    _ => {
      for child in children(ExpressionNode(written)) {
        match child {
          ExpressionNode(inner) => if mentions_unnamed(site, written: inner) {
            return true
          },
          _ => (),
        }
      }
      false
    },
  }
}

/// Whether the module can write a key's name.
fn has_written_name(site: Site, key: Key) -> Bool {
  if key.module == site.module.path || key.module.package == "core" {
    return true
  }
  for imported in site.module.module.imports {
    match imported {
      Names { names, .. } => {
        for entry in names {
          match entry {
            ImportedDefinition { key: key_, .. } => if key_ == key {
              return true
            },
            ImportedModule { .. } => (),
          }
        }
      },
      WholeModule { module, .. } => if module == key.module {
        return true
      },
    }
  }
  false
}

/// The site where `it` is written `self`.
pub fn with_self(_site: Site) -> Site {
  Site { ..._site, it_is_self: true }
}

/// The site where a binder is written as a place's text.
pub fn writing_as(site: Site, binder: Int, text: String) -> Site {
  mut written_as := site.written_as
  mut written_as.insert(key: binder, value: text)
  Site { ...site, written_as }
}
