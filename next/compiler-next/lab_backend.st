//! A throwaway backend: a program of stored packages printed as one lab source text, which the lab's `strata` compiles. It exists until the mid-level IR and LLVM are written in the new language.

use tree.{
  Module,
  ModulePath,
  Key,
  NodeKey,
  Definition,
  Expression,
  Target,
  Argument,
  Parameter,
  ParameterMode,
  Statement,
  Pattern,
  FieldPattern,
  Arm,
  Field,
  TypeParameter,
  Contract,
  LiteralNumber,
  Alternatives,
  And,
  Arena,
  Assert,
  Assign,
  Assume,
  Atom,
  Await,
  Bind,
  Binding,
  Block,
  Bound,
  Break,
  Calc,
  Call,
  Capability,
  Comptime,
  Conflict,
  Constant,
  Construct,
  Continue,
  Debug,
  Decide,
  Decimal,
  Decreases,
  Dynamic,
  Ensures,
  Evaluate,
  Extern,
  Fact,
  FieldAccess,
  For,
  Frozen,
  Function,
  FunctionType,
  Global,
  Hole,
  If,
  Iff,
  Impl,
  Implies,
  Integer,
  Is,
  It,
  Move,
  SelfValue,
  Lambda,
  Large,
  Law,
  Lemma,
  ListLiteral,
  ListPattern,
  LiteralPattern,
  Local,
  Match,
  Mock,
  Mutable,
  Named,
  NamedPattern,
  Not,
  Old,
  Or,
  Race,
  RecordLiteral,
  RecordPattern,
  RecordType,
  Refinement,
  Requires,
  Return,
  Scope,
  Select,
  SelfType,
  Simplify,
  Small,
  Spawn,
  Static,
  SumType,
  Test,
  Text,
  Trait,
  Tuple,
  TupleElement,
  TuplePattern,
  TupleType,
  TypeApplication,
  TypeDefinition,
  TypeTest,
  Unfold,
  Value,
  While,
  Wildcard,
  Witness,
}

use program.{Package, Problem}

use lab_primitives.{
  Primitive,
  primitives,
  native_names,
  is_integer_name,
  lab_prelude,
  start_lines,
  EndsPlain,
  EndsWithCode,
  EndsWithResult,
}

use walk.{Node, DefinitionNode}

use nodes.{node_count, interface_children, declared_ids}

/// A parameter in lab text, and its default's.
type ParameterText = { text: String, given: Option[String] }

/// The parameters of a lambda in lab text, and their names.
type LambdaParameters = { _type: String, names: List[String] }

/// A match arm in lab text.
type ArmText = {
  pattern: String,
  pending: List[Pending],
  condition: Option[String],
  body: String,
  irrefutable: Bool,
}

/// What a pattern asks of the code its bindings are used in: a statement to
/// run first, or a variable to narrow to a type.
type Pending =
  | PendingStatement { text: String }
  | PendingNarrow { variable: String, narrowed: String, binding: String }

/// A function's signature in lab text.
type Header = {
  key: String,
  lab: String,
  type_parameters: List[String],
  parameters: List[String],
  defaults: List[Option[String]],
  result: String,
  contracts: List[String],
}

/// The state of printing one top-level definition. `next` is the postorder
/// index of the next node (SPEC.md section 3.1).
type Printer = {
  context: Context,
  source: Module,
  module: ModulePath,
  prefix: String,
  definition: Int,
  next: Int,
  binders: Dict[Int, String],
  self_type: String,
  current: String,
  world: Bool,
  matched: String,
  references: List[Reference],
  pending: List[Pending],
  problems: List[Problem],
  loops: Int,
  leaving: Int,
  leaves: Bool,
  erasing: Bool,
  alternative: Bool,
  aliases: Dict[String, String],
  outer: List[String],
}

/// The whole program as the printer reads it: every key's entry, every module
/// by its path, the functions that reach the outside world, and whether that
/// set is complete.
type Context = {
  entries: Dict[String, Entry],
  modules: Dict[String, Module],
  prefixes: Dict[String, String],
  world: Dict[String, Bool],
  final: Bool,
  refined: Dict[String, Expression],
  testing: Bool,
  own: String,
  owners: Dict[String, String],
  implementers: Dict[String, List[String]],
}

/// What a key names, and its lab name. `native` marks a core definition the
/// lab already has, which is not printed.
type Entry = { lab: String, native: Bool, kind: EntryKind }

type EntryKind =
  | FunctionEntry { parameters: List[ParameterEntry], primitive: Option[Primitive], missing: Bool, home: Home }
  | TypeEntry { shape: Shape }
  | MemberEntry { shape: Shape }
  | AtomEntry
  | ConstantEntry
  | TraitEntry { home: Home, methods: List[String] }
  | TraitMethodEntry { owner: String, name: String, parameters: List[ParameterEntry], has_default: Bool }
  | OtherEntry

/// A parameter of a function as its callers need it.
type ParameterEntry = { id: Int, mode: ParameterMode, has_default: Bool }

/// Where a function is defined: its module, the top-level definition holding
/// it, and its position among an impl's methods (0 for a function).
type Home = { module: ModulePath, top: Definition, method: Int }

/// How a value of a named type is written in lab code: `Name { … }`, `Name(a,
/// b)` or `Name(value)`.
type Shape =
  | RecordShape
  | TupleShape { arity: Int }
  | WrapperShape
  | NoShape

/// A call or a use of `callee` in the code of `caller`.
type Reference = { caller: String, callee: String }

/// What printing one top-level definition gives: its lab definitions, its
/// problems, and every key its text names.
type Piece = {
  key: String,
  own: Bool,
  texts: List[String],
  problems: List[Problem],
  uses: List[String],
}

/// One condition of a chain of `&&`: an expression, or an `is` whose
/// pattern binds for the conditions after it and for what the chain guards.
type Conjunct =
  | PlainConjunct { text: String }
  | IsConjunct { subject: String, name: String, pattern: String, pending: List[Pending] }

/// A default's lab text, and the lab names of its function's parameters
/// when it reads one of them.
type DefaultText = { text: String, reads: Bool, names: List[String] }

/// A program that runs one test, the one whose position in `tests` is its
/// first argument.
pub type TestProgram = { pub text: String, pub tests: List[TestCase] }

/// A test of the program's own package: its name, the lines of its `///`
/// description, and the lab function it is printed as.
pub type TestCase = { pub name: String, pub description: List[String], pub lab: String }

/// What printing every definition gives.
type Printed = {
  texts: List[String],
  references: List[Reference],
  problems: List[Problem],
}

type Builder = {
  entries: Dict[String, Entry],
  world: Dict[String, Bool],
  modules: Dict[String, Module],
  table: Dict[String, Primitive],
  natives: Dict[String, String],
  refined: Dict[String, Expression],
}

/// The lab source text of a program: `packages` in dependency order, the
/// program's own package last, with `main` in its module `main`.
pub fn emit(_packages: List[Package]) -> Result[String, List[Problem]] {
  context := build_context(_packages)
  first := print_program(context, _packages)
  closed := Context {
    ...context,
    world: close_world(context.world, first.references),
    final: true,
  }
  second := print_program(closed, _packages)
  mut problems := second.problems
  mut start := ""
  match find_main(closed, _packages) {
    Ok(text) => {
      start = text
    },
    Err(found) => mut problems.push(found),
  }
  if len(problems) > 0 {
    return problems
  }
  start + "\n" + join(second.texts, "\n")
}

fn build_context(_packages: List[Package]) -> Context {
  mut modules: Dict[String, Module] = Dict {}
  mut prefixes: Dict[String, String] = Dict {}
  mut position := 0
  for package in _packages {
    position += 1
    for item in package.modules {
      mut modules.insert(module_text(item.path), item.module)
      mut prefixes.insert(
        module_text(item.path),
        module_prefix(position == len(_packages), item.path),
      )
    }
  }
  mut table: Dict[String, Primitive] = Dict {}
  for primitive in primitives() {
    mut table.insert(primitive.key, primitive)
  }
  mut natives: Dict[String, String] = Dict {}
  for native in native_names() {
    mut natives.insert(native.key, native.lab)
  }
  mut b := Builder {
    entries: Dict {},
    world: Dict {},
    modules,
    table,
    natives,
    refined: Dict {},
  }
  for package in _packages {
    for item in package.modules {
      prefix := get(prefixes, module_text(item.path)) or ""
      for definition in item.module.definitions {
        add_definition(
          mut b,
          prefix,
          item.path,
          item.module,
          definition,
        )
      }
    }
  }
  Context {
    entries: b.entries,
    modules,
    prefixes,
    world: b.world,
    final: false,
    refined: b.refined,
    testing: false,
    own: own_package(_packages),
    owners: owners_of(_packages),
    implementers: implementers_of(_packages),
  }
}

fn module_text(_path: ModulePath) -> String {
  _path.package + ":" + join(_path.path, ".")
}

/// The prefix of a module's lab names: its path joined by `_`, after its
/// package's name unless the package is the program's own.
fn module_prefix(_root: Bool, _path: ModulePath) -> String {
  parts := if _root && len(_path.path) > 0 {
    _path.path
  } else {
    [_path.package] + _path.path
  }
  join(parts, "_")
}

fn add_definition(
  mut _b: Builder,
  _prefix: String,
  _path: ModulePath,
  _source: Module,
  _definition: Definition,
) {
  name := get(_source.names, _definition.id) or ""
  key := key_text(Key { module: _path, id: _definition.id })
  core := _path.package == "core"
  dotted := join([_path.package] + _path.path, ".")
  match _definition.form {
    Function { parameters, body, .. } => add_function(
      mut _b,
      key,
      _prefix + "__" + name,
      [dotted + "." + name, name],
      core,
      name,
      parameters,
      body,
      Home { module: _path, top: _definition, method: 0 },
    ),
    Impl { _trait: implemented, target, methods, .. } => {
      target_name := head_name(_b.modules, target)
      trait_name := match implemented {
        Some(expression) => head_name(_b.modules, expression) + ".",
        None => "",
      }
      argument_name := match implemented {
        Some(expression) => first_argument_name(_b.modules, expression),
        None => "",
      }
      mut position := 0
      for method in methods {
        match method.form {
          Function { parameters, result, body, .. } => {
            method_name := get(_source.names, method.id) or ""
            exact := trait_name + target_name + "." + method_name
            loose := trait_name + method_name
            keyed := if trait_name == "Conversion." {
              "Conversion." + head_name(_b.modules, result)
            } else {
              slice(
                  trait_name,
                  0,
                  max(0, byte_len(trait_name) - 1),
                )
                + "["
                + argument_name
                + "]."
                + target_name
                + "."
                + method_name
            }
            add_function(
              mut _b,
              key_text(Key { module: _path, id: method.id }),
              _prefix
                + "__"
                + method_name
                + "_"
                + Display.text(_definition.id),
              [
                keyed,
                dotted + "." + exact,
                exact,
                dotted + "." + loose,
                loose,
              ],
              core,
              method_name,
              parameters,
              body,
              Home {
                module: _path,
                top: _definition,
                method: position,
              },
            )
            position += 1
          },
          _ => (),
        }
      }
    },
    TypeDefinition { is_distinct, type_parameters, value } => {
      match value.form {
        Refinement { base, .. } => if len(type_parameters) == 0
          && !is_distinct
          && !(base.form is (RecordType { .. })) {
          mut _b.refined.insert(key, base)
        },
        _ => (),
      }
      native := if _path.package == "std" {
        std_native(name)
      } else {
        native_lab(_b, core, name)
      }
      lab := native or {
        if value.form is (Hole { .. }) {
          ""
        } else {
          capitalized(_prefix) + "__" + name
        }
      }
      mut _b.entries.insert(
        key,
        Entry {
          lab,
          native: native is Some(_) || value.form is (Hole { .. }),
          kind: TypeEntry { shape: shape_of(is_distinct, value) },
        },
      )
      match value.form {
        SumType { members } => {
          for member in members {
            add_member(mut _b, _prefix, _path, _source, member)
          }
        },
        _ => (),
      }
    },
    Trait { methods, .. } => if !core {
      lab := capitalized(_prefix) + "__" + name
      mut keys: List[String] = []
      for method in methods {
        method_name := get(_source.names, method.id) or ""
        method_key := key_text(Key { module: _path, id: method.id })
        mut keys.push(method_key)
        match method.form {
          Function { parameters, body, .. } => mut _b.entries.insert(
            method_key,
            Entry {
              lab: _prefix
                + "__"
                + method_name
                + "_"
                + Display.text(_definition.id),
              native: false,
              kind: TraitMethodEntry {
                owner: lab,
                name: method_name,
                parameters: parameter_entries(parameters),
                has_default: body is Some(_),
              },
            },
          ),
          _ => (),
        }
      }
      mut _b.entries.insert(
        key,
        Entry { lab, native: false, kind: TraitEntry {
          home: Home { module: _path, top: _definition, method: 0 },
          methods: keys,
        } },
      )
    } else {
      mut _b.entries.insert(
        key,
        Entry { lab: name, native: true, kind: OtherEntry },
      )
      mut position := 0
      for method in methods {
        method_name := get(_source.names, method.id) or ""
        method_key := key_text(Key { module: _path, id: method.id })
        mut _b.entries.insert(
          method_key,
          Entry { lab: method_name, native: true, kind: OtherEntry },
        )
        match method.form {
          Function { parameters, .. } => if find_primitive(_b, [name + "." + method_name]) is Some(_) {
            add_function(
              mut _b,
              method_key,
              method_name,
              [name + "." + method_name],
              core,
              method_name,
              parameters,
              None,
              Home {
                module: _path,
                top: _definition,
                method: position,
              },
            )
          },
          _ => (),
        }
        position += 1
      }
    },
    Constant { .. } => mut _b.entries.insert(
      key,
      Entry {
        lab: _prefix + "__" + name,
        native: false,
        kind: ConstantEntry,
      },
    ),
    _ => (),
  }
}

fn key_text(_key: Key) -> String {
  module_text(_key.module) + "#" + Display.text(_key.id)
}

fn add_function(
  mut _b: Builder,
  _key: String,
  _lab: String,
  _candidates: List[String],
  _core: Bool,
  _name: String,
  _parameters: List[Parameter],
  _body: Option[Expression],
  _home: Home,
) {
  mut primitive: Option[Primitive] = None
  mut missing := false
  if primitive_body(_body) || _body is None {
    primitive = find_primitive(_b, _candidates)
    if primitive is None && _core && is_integer_name(_name) {
      primitive = Primitive { key: _name, template: "$0", world: false }
    }
    missing = primitive is None
  }
  match primitive {
    Some(found) => if found.world {
      mut _b.world.insert(_key, true)
    },
    None => (),
  }
  mut _b.entries.insert(
    _key,
    Entry { lab: _lab, native: false, kind: FunctionEntry {
      parameters: parameter_entries(_parameters),
      primitive,
      missing,
      home: _home,
    } },
  )
}

/// Whether a body is a hole alone: `{ ?primitive }`.
fn primitive_body(_body: Option[Expression]) -> Bool {
  match _body {
    Some(expression) => match expression.form {
      Hole { .. } => true,
      Block { statements, result } => len(statements) == 0 && result.form is (Hole { .. }),
      _ => false,
    },
    None => false,
  }
}

fn find_primitive(_b: Builder, _candidates: List[String]) -> Option[Primitive] {
  for candidate in _candidates {
    match get(_b.table, candidate) {
      Some(found) => return found,
      None => (),
    }
  }
  None
}

fn parameter_entries(_parameters: List[Parameter]) -> List[ParameterEntry] {
  mut entries: List[ParameterEntry] = []
  for parameter in _parameters {
    mut entries.push(
      ParameterEntry {
        id: parameter.id or 0,
        mode: parameter.mode,
        has_default: parameter.default is Some(_),
      },
    )
  }
  entries
}

/// The name of the type or trait an expression starts with: `List` for
/// `List[T]`.
fn head_name(_modules: Dict[String, Module], _expression: Expression) -> String {
  match _expression.form {
    Global { key } => name_of(_modules, key),
    TypeApplication { generic, .. } => head_name(_modules, generic),
    _ => "",
  }
}

fn name_of(_modules: Dict[String, Module], _key: Key) -> String {
  match get(_modules, module_text(_key.module)) {
    Some(found) => get(found.names, _key.id) or "",
    None => "",
  }
}

/// The name of the first type argument of a trait as an impl names it:
/// `Range` for `Index[Range[s64], List[T]]`.
fn first_argument_name(
  _modules: Dict[String, Module],
  _expression: Expression,
) -> String {
  match _expression.form {
    TypeApplication { arguments, .. } => {
      for argument in arguments {
        return head_name(_modules, argument)
      }
      ""
    },
    _ => "",
  }
}

/// The lab type of one of std's types that the runtime gives `main`: each
/// is the interim world, which holds the lab's capabilities.
fn std_native(_name: String) -> Option[String] {
  if _name == "SystemConsole"
    || _name == "Disk"
    || _name == "SystemProcess" {
    "Interim__World"
  } else {
    None
  }
}

fn native_lab(_b: Builder, _core: Bool, _name: String) -> Option[String] {
  if !_core {
    return None
  }
  if is_integer_name(_name) {
    return "Int"
  }
  get(_b.natives, _name)
}

fn capitalized(_name: String) -> String {
  if byte_len(_name) > 0
    && Int(byte_at(_name, 0)) >= 97
    && Int(byte_at(_name, 0)) <= 122 {
    (String.from_code_point(Int(byte_at(_name, 0)) - 32) or "") + slice(_name, 1, byte_len(_name))
  } else {
    _name
  }
}

fn shape_of(_is_distinct: Bool, _value: Expression) -> Shape {
  if _is_distinct {
    return WrapperShape
  }
  match _value.form {
    RecordType { .. } => RecordShape,
    Refinement { base, .. } => shape_of(false, base),
    TupleType { elements } => if len(elements) >= 2 {
      TupleShape { arity: len(elements) }
    } else {
      WrapperShape
    },
    _ => NoShape,
  }
}

fn add_member(
  mut _b: Builder,
  _prefix: String,
  _path: ModulePath,
  _source: Module,
  _member: Expression,
) {
  core := _path.package == "core"
  match _member.form {
    Named { id, inner } => {
      name := get(_source.names, id) or ""
      native := native_lab(_b, core, name)
      mut _b.entries.insert(
        key_text(Key { module: _path, id }),
        Entry {
          lab: native or { capitalized(_prefix) + "__" + name },
          native: native is Some(_),
          kind: MemberEntry { shape: member_shape(inner) },
        },
      )
    },
    Atom { id } => {
      name := get(_source.names, id) or ""
      native := native_lab(_b, core, name)
      mut _b.entries.insert(
        key_text(Key { module: _path, id }),
        Entry {
          lab: native or { capitalized(_prefix) + "__" + name },
          native: native is Some(_),
          kind: AtomEntry,
        },
      )
    },
    _ => (),
  }
}

/// How a member of a sum is written: any member that is not a record or a
/// tuple wraps one type.
fn member_shape(_inner: Expression) -> Shape {
  match shape_of(false, _inner) {
    NoShape => WrapperShape,
    found => found,
  }
}

/// The name of the program's own package: the last.
fn own_package(_packages: List[Package]) -> String {
  mut name := ""
  for package in _packages {
    name = package.name
  }
  name
}

/// For every id a top-level definition declares in its interface (itself,
/// its methods, members, atoms, fields, parameters): that definition's key.
fn owners_of(_packages: List[Package]) -> Dict[String, String] {
  mut owners: Dict[String, String] = Dict {}
  for package in _packages {
    for item in package.modules {
      for definition in item.module.definitions {
        add_owned(
          mut owners,
          item.path,
          key_text(Key { module: item.path, id: definition.id }),
          DefinitionNode(definition),
        )
      }
    }
  }
  owners
}

fn add_owned(
  mut _owners: Dict[String, String],
  _path: ModulePath,
  _top: String,
  _node: Node,
) {
  for id in declared_ids(_node) {
    mut _owners.insert(key_text(Key { module: _path, id }), _top)
  }
  for child in interface_children(_node) {
    add_owned(mut _owners, _path, _top, child)
  }
}

/// For every trait's key: the keys of its impls.
fn implementers_of(_packages: List[Package]) -> Dict[String, List[String]] {
  mut found: Dict[String, List[String]] = Dict {}
  for package in _packages {
    for item in package.modules {
      for definition in item.module.definitions {
        match definition.form {
          Impl { _trait: implemented, .. } => match implemented {
            Some(named) => {
              head := match named.form {
                TypeApplication { generic, .. } => generic,
                _ => named,
              }
              match head.form {
                Global { key } => {
                  mut known := get(found, key_text(key)) or []
                  mut known.push(
                    key_text(
                      Key { module: item.path, id: definition.id },
                    ),
                  )
                  mut found.insert(key_text(key), known)
                },
                _ => (),
              }
            },
            None => (),
          },
          _ => (),
        }
      }
    }
  }
  found
}

/// Every definition printed, and of them the lab text and the problems of
/// those the program reaches: the definitions of its own package, what their
/// text names, and the impls of the traits reached.
fn print_program(_context: Context, _packages: List[Package]) -> Printed {
  mut pieces: List[Piece] = []
  mut references: List[Reference] = []
  for package in _packages {
    for item in package.modules {
      for definition in item.module.definitions {
        mut p := new_printer(_context, item.module, item.path, definition.id)
        texts := print_definition(mut p, definition)
        references += p.references
        mut uses: List[String] = []
        for reference in p.references {
          mut uses.push(reference.callee)
        }
        mut pieces.push(
          Piece {
            key: key_text(Key { module: item.path, id: definition.id }),
            own: package.name == _context.own,
            texts,
            problems: p.problems,
            uses,
          },
        )
      }
    }
  }
  reached := reached_keys(_context, pieces)
  mut texts: List[String] = []
  mut problems: List[Problem] = []
  for piece in pieces {
    if contains(reached, piece.key) {
      texts += piece.texts
      problems += piece.problems
    }
  }
  Printed { texts, references, problems }
}

fn new_printer(
  _context: Context,
  _source: Module,
  _path: ModulePath,
  _definition: Int,
) -> Printer {
  Printer {
    context: _context,
    source: _source,
    module: _path,
    prefix: get(_context.prefixes, module_text(_path)) or "",
    definition: _definition,
    next: 0,
    binders: Dict {},
    self_type: "Self",
    current: "",
    world: false,
    matched: "",
    references: [],
    pending: [],
    problems: [],
    loops: 0,
    leaving: 0,
    leaves: false,
    erasing: false,
    alternative: false,
    aliases: Dict {},
    outer: [],
  }
}

/// A top-level definition as lab definitions.
fn print_definition(mut _p: Printer, _definition: Definition) -> List[String] {
  key := key_text(Key { module: _p.module, id: _definition.id })
  name := get(_p.source.names, _definition.id) or {
    "definition_" + Display.text(_definition.id)
  }
  match _definition.form {
    Function { body, .. } => {
      headers := print_headers(mut _p, _definition)
      finish_functions(mut _p, headers, [body])
    },
    Impl { _trait: implemented, laws, methods, .. } => {
      headers := print_headers(mut _p, _definition)
      for proven in laws {
        match proven.proof {
          Some(steps) => skip_expression(mut _p, steps),
          None => (),
        }
      }
      mut bodies: List[Option[Expression]] = []
      for method in methods {
        match method.form {
          Function { body, .. } => mut bodies.push(body),
          _ => (),
        }
      }
      printed := finish_functions(mut _p, headers, bodies)
      match implemented {
        Some(named) => printed + trait_impl(mut _p, named, headers, methods),
        None => printed,
      }
    },
    TypeDefinition { is_distinct, type_parameters, value } => print_type_definition(
      mut _p,
      _definition,
      is_distinct,
      type_parameters,
      value,
    ),
    Test { parameters, body } => {
      if len(parameters) > 0 {
        report(
          mut _p,
          "a test that takes parameters is not mapped to lab code",
        )
      }
      for parameter in parameters {
        _ := print_parameter(mut _p, parameter)
      }
      _ := take_index(mut _p)
      mut _p.current = key
      mut _p.leaves = false
      if _p.context.testing {
        if _p.module.package != _p.context.own {
          skip_expression(mut _p, body)
          return []
        }
        mut _p.world = needs_world(_p, key)
        inner := print_inner(mut _p, body)
        return ["fn "
          + test_lab(_p.prefix, _definition.id)
          + "("
          + if _p.world {
            "world: Interim__World"
          } else {
            ""
          }
          + ") {\n"
          + leaving_declaration(_p)
          + inner
          + "\n}\n"]
      }
      if needs_world(_p, key) {
        skip_expression(mut _p, body)
        return []
      }
      inner := print_inner(mut _p, body)
      ["test "
        + quoted(module_text(_p.module) + " " + name)
        + " {\n"
        + leaving_declaration(_p)
        + inner
        + "\n}\n"]
    },
    Constant { _type: declared, value } => {
      declared_text := print_expression(mut _p, declared)
      mut _p.current = key
      mut _p.world = needs_world(_p, key)
      parameters := if _p.world {
        "world: Interim__World"
      } else {
        ""
      }
      ["fn "
        + _p.prefix
        + "__"
        + name
        + "("
        + parameters
        + ") -> "
        + declared_text
        + " {\n"
        + print_inner(mut _p, value)
        + "\n}\n"]
    },
    Law { type_parameters, parameters, _requires: required, _holds: held, proof } => {
      kept_problems := _p.problems
      mut _p.problems = []
      generics := generics_text(print_type_parameters(mut _p, type_parameters))
      mut texts: List[String] = []
      for parameter in parameters {
        mut texts.push(print_parameter(mut _p, parameter).text)
      }
      mut clauses := ""
      match required {
        Some(condition) => {
          clauses = "\n  requires " + print_expression(mut _p, condition)
        },
        None => (),
      }
      clauses = clauses + "\n  ensures " + print_expression(mut _p, held)
      match proof {
        Some(steps) => skip_expression(mut _p, steps),
        None => (),
      }
      found := _p.problems
      mut _p.problems = kept_problems
      mut outside := false
      for problem in found {
        if contains(problem.message, "reaches the outside world") {
          outside = true
        } else {
          mut _p.problems.push(problem)
        }
      }
      if outside {
        return []
      }
      ["lemma "
        + _p.prefix
        + "__"
        + name
        + generics
        + "("
        + join(texts, ", ")
        + ")"
        + clauses
        + "\n"]
    },
    Trait { laws, methods, .. } => {
      if _p.module.package == "core" {
        return []
      }
      headers := print_headers(mut _p, _definition)
      for stated in laws {
        match stated.form {
          Law { proof, .. } => match proof {
            Some(steps) => skip_expression(mut _p, steps),
            None => (),
          },
          _ => (),
        }
      }
      key_2 := Key { module: _p.module, id: _definition.id }
      lab := lab_of(mut _p, key_2)
      own := _p.self_type
      mut signatures: List[String] = []
      for (header, method) in zip(headers, methods) {
        mut signatures.push(
          "  "
            + trait_signature(
              header,
              get(_p.source.names, method.id) or "",
              own,
            ),
        )
      }
      mut out: List[String] = ["trait " + lab + " {\n" + join(signatures, "\n") + "\n}\n"]
      for (header, method) in zip(headers, methods) {
        match method.form {
          Function { body, .. } => match body {
            Some(expression) => {
              mut _p.current = header.key
              mut _p.world = needs_world(_p, header.key)
              if _p.world && _p.context.final {
                report(
                  mut _p,
                  "a trait's method that reaches the outside world is not mapped to lab code",
                )
              }
              mut _p.leaves = false
              text := print_inner(mut _p, expression)
              mut out.push(
                function_text(
                  _p,
                  header,
                  leaving_declaration(_p) + text,
                ),
              )
            },
            None => (),
          },
          _ => (),
        }
      }
      out
    },
    Extern { .. } => {
      report(
        mut _p,
        "an `extern` declaration is not mapped to lab code",
      )
      []
    },
    Conflict { .. } => {
      report(mut _p, "a merge conflict is not mapped to lab code")
      []
    },
  }
}

/// The interfaces of a function (one) or of an impl's methods, numbered as
/// the definition's nodes before any body. A body (SPEC.md section 4.4) is a
/// function's or a test's, a law's proof, and an impl's proof of a law;
/// bodies are numbered after the definition, in order.
fn print_headers(mut _p: Printer, _definition: Definition) -> List[Header] {
  match _definition.form {
    Function { type_parameters, parameters, result, contracts, .. } => [print_header(
      mut _p,
      _definition.id,
      [],
      type_parameters,
      parameters,
      result,
      contracts,
    )],
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      outer := print_type_parameters(mut _p, type_parameters)
      if len(outer) > 1 {
        report(
          mut _p,
          "a trait with type parameters is not mapped to lab code",
        )
      }
      mut _p.self_type = parameter_name(get(outer, 0) or "Self_0")
      for above in supertraits {
        skip_expression(mut _p, above)
      }
      for model in models {
        skip_expression(mut _p, model._type)
      }
      for contract in contracts {
        kept := _p.problems
        _ := print_contract(mut _p, contract)
        mut _p.problems = kept
      }
      for stated in laws {
        skip_law(mut _p, stated)
      }
      lab := match get(
        _p.context.entries,
        key_text(Key { module: _p.module, id: _definition.id }),
      ) {
        Some(entry) => entry.lab,
        None => "",
      }
      mut headers: List[Header] = []
      for method in methods {
        match method.form {
          Function { type_parameters: own, parameters, result, contracts: stated, .. } => {
            outer_2 := [_p.self_type + ": " + lab]
            mut headers.push(
            print_header(
              mut _p,
              method.id,
              outer_2,
              own,
              parameters,
              result,
              stated,
            ),
          )
          },
          _ => (),
        }
      }
      _ := take_index(mut _p)
      headers
    },
    Impl { type_parameters, _trait: implemented, target, models, methods, .. } => {
      outer := print_type_parameters(mut _p, type_parameters)
      mut _p.outer = outer
      match implemented {
        Some(expression) => skip_expression(mut _p, expression),
        None => (),
      }
      mut _p.self_type = print_expression(mut _p, target)
      for model_value in models {
        skip_expression(mut _p, model_value.value)
      }
      mut headers: List[Header] = []
      for method in methods {
        match method.form {
          Function { type_parameters: own, parameters, result, contracts, .. } => mut headers.push(
            print_header(
              mut _p,
              method.id,
              outer,
              own,
              parameters,
              result,
              contracts,
            ),
          ),
          _ => (),
        }
      }
      _ := take_index(mut _p)
      headers
    },
    _ => [],
  }
}

/// A function's interface, which ends with the function's own node. `outer`
/// are the type parameters of the impl around it.
fn print_header(
  mut _p: Printer,
  _id: Int,
  _outer: List[String],
  _type_parameters: List[TypeParameter],
  _parameters: List[Parameter],
  _result: Expression,
  _contracts: List[Contract],
) -> Header {
  key := key_text(Key { module: _p.module, id: _id })
  lab := match get(_p.context.entries, key) {
    Some(entry) => entry.lab,
    None => _p.prefix
      + "__"
      + get(_p.source.names, _id) or { "function_" + Display.text(_id) },
  }
  names := _outer + print_type_parameters(mut _p, _type_parameters)
  mut texts: List[String] = []
  mut defaults: List[Option[String]] = []
  for parameter in _parameters {
    printed := print_parameter(mut _p, parameter)
    mut texts.push(printed.text)
    mut defaults.push(printed.given)
  }
  result_text := print_expression(mut _p, _result)
  mut clauses: List[String] = []
  for contract in _contracts {
    mut clauses.push(print_contract(mut _p, contract))
  }
  _ := take_index(mut _p)
  Header {
    key,
    lab,
    type_parameters: names,
    parameters: texts,
    defaults,
    result: if unit_type(_result) {
      ""
    } else {
      result_text
    },
    contracts: clauses,
  }
}

fn print_type_parameters(
  mut _p: Printer,
  _type_parameters: List[TypeParameter],
) -> List[String] {
  mut names: List[String] = []
  for type_parameter in _type_parameters {
    skip_expression(mut _p, type_parameter._type)
    mut bounds: List[String] = []
    for bound in type_parameter.bounds {
      text := bound_lab(_p, bound)
      if text != "" {
        mut bounds.push(text)
      }
      skip_expression(mut _p, bound)
    }
    match type_parameter.default {
      Some(value) => skip_expression(mut _p, value),
      None => (),
    }
    index := take_index(mut _p)
    name := capitalized(local_name(_p, index))
    mut _p.binders.insert(index, name)
    if len(bounds) > 0 {
      mut names.push(name + ": " + join(bounds, " + "))
    } else {
      mut names.push(name)
    }
  }
  names
}

/// Prints `expression` only to number its nodes: the text and its problems
/// are dropped.
fn skip_expression(mut _p: Printer, _expression: Expression) {
  kept := _p.problems
  _ := print_expression(mut _p, _expression)
  mut _p.problems = kept
}

/// An expression as lab text that can stand as an operand.
fn print_expression(mut _p: Printer, _expression: Expression) -> String {
  match _expression.form {
    If { .. } => "(" + print_compound(mut _p, _expression) + ")",
    Match { .. } => "(" + print_compound(mut _p, _expression) + ")",
    _ => print_compound(mut _p, _expression),
  }
}

/// An expression as lab text, an `if` or a `match` without parentheses around
/// it.
fn print_compound(mut _p: Printer, _expression: Expression) -> String {
  text := print_form(mut _p, _expression)
  _ := take_index(mut _p)
  text
}

fn print_form(mut _p: Printer, _expression: Expression) -> String {
  match _expression.form {
    Integer { value } => if lab_type_is(_p, _expression._type, "Float") {
      number_text(value) + ".0"
    } else {
      number_text(value)
    },
    Decimal { digits, exponent } => decimal_text(number_text(digits), exponent),
    Text { value } => quoted(value),
    Local { binder } => binder_name(_p, binder),
    Global { key } => print_global(mut _p, _expression, key),
    SelfType => _p.self_type,
    Call { target, arguments } => {
      text := print_call(mut _p, target, arguments)
      if lab_type_is(_p, _expression._type, "()")
        && !starts_with(text, "panic(") {
        "{\n"
          + text
          + ";\npanic(\"a call that never returns returned\")\n}"
      } else {
        text
      }
    },
    Lambda { parameters, body } => {
      mut texts: List[String] = []
      for parameter in parameters {
        mut texts.push(print_parameter(mut _p, parameter).text)
      }
      kept_loops := _p.loops
      mut _p.loops = 0
      text := print_expression(mut _p, body)
      mut _p.loops = kept_loops
      "((" + join(texts, ", ") + ") -> " + text + ")"
    },
    Construct { named, value } => print_construct(mut _p, named, value),
    RecordLiteral { base, fields } => {
      mut parts: List[String] = []
      match base {
        Some(given) => mut parts.push(".." + print_expression(mut _p, given)),
        None => (),
      }
      for field in fields {
        mut parts.push(
          field_name(_p, field.field)
            + ": "
            + print_expression(mut _p, field.value),
        )
      }
      "{ " + join(parts, ", ") + " }"
    },
    Tuple { elements } => "(" + join(print_all(mut _p, elements), ", ") + ")",
    ListLiteral { elements } => "[" + join(print_all(mut _p, elements), ", ") + "]",
    FieldAccess { record, field } => print_expression(mut _p, record) + "." + field_name(_p, field),
    TupleElement { tuple, index } => print_expression(mut _p, tuple) + "." + Display.text(index),
    Block { statements, result } => "{\n" + print_block(mut _p, statements, result) + "\n}",
    If { condition, then, otherwise } => print_if(mut _p, condition, then, otherwise),
    Match { subject, name, arms } => print_match(mut _p, subject, name, arms),
    Return { value } => if unit_value(value) {
      _ := print_compound(mut _p, value)
      "return"
    } else {
      "return " + print_expression(mut _p, value)
    },
    Break { loops } => if loops <= 1 {
      "break"
    } else {
      mut _p.leaving = max(_p.leaving, loops - 1)
      mut _p.leaves = true
      "{\nleaving_0 = " + Display.text(loops - 1) + ";\nbreak\n}"
    },
    Continue => "continue",
    And { left, right } => if binds_in_chain(_expression) {
      mut items: List[Conjunct] = []
      collect_conjuncts(mut _p, left, mut items)
      collect_conjuncts(mut _p, right, mut items)
      "(" + chain_text(items, 0, "true", "false") + ")"
    } else {
      a := print_expression(mut _p, left)
      "(" + a + " && " + print_expression(mut _p, right) + ")"
    },
    Or { left, right } => {
      a := print_expression(mut _p, left)
      "(" + a + " || " + print_expression(mut _p, right) + ")"
    },
    Implies { left, right } => {
      a := print_expression(mut _p, left)
      "(" + a + " ==> " + print_expression(mut _p, right) + ")"
    },
    Iff { left, right } => {
      a := print_expression(mut _p, left)
      "(" + a + " == " + print_expression(mut _p, right) + ")"
    },
    Not { value } => "(!" + print_expression(mut _p, value) + ")",
    Is { subject, pattern } => print_is(mut _p, subject, pattern),
    It => "it",
    Old { value } => "(old " + print_expression(mut _p, value) + ")",
    Comptime { value } => print_expression(mut _p, value),
    RecordType { fields, open } => print_record_fields(mut _p, fields, open),
    TupleType { elements } => "(" + join(print_all(mut _p, elements), ", ") + ")",
    Named { id, inner } => {
      skip_expression(mut _p, inner)
      key_2 := Key { module: _p.module, id }
      lab_of(mut _p, key_2)
    },
    Atom { id } => {
      key_3 := Key { module: _p.module, id }
      lab_of(mut _p, key_3)
    },
    SumType { members } => if len(members) == 0 {
      "()"
    } else {
      join(print_all(mut _p, members), " | ")
    },
    FunctionType { parameters, result } => {
      mut texts: List[String] = []
      for parameter in parameters {
        mut texts.push(print_expression(mut _p, parameter._type))
        match parameter.default {
          Some(value) => skip_expression(mut _p, value),
          None => (),
        }
        _ := take_index(mut _p)
      }
      "("
        + join(texts, ", ")
        + ") -> "
        + print_expression(mut _p, result)
    },
    Refinement { base, predicate } => {
      a := print_expression(mut _p, base)
      b := print_expression(mut _p, predicate)
      if _p.erasing {
        a
      } else {
        "(" + a + " where " + b + ")"
      }
    },
    TypeApplication { generic, arguments } => {
      a := print_expression(mut _p, generic)
      kept := _p.erasing
      if a == "Dict" {
        mut _p.erasing = true
      }
      texts := print_all(mut _p, arguments)
      mut _p.erasing = kept
      a + "[" + join(texts, ", ") + "]"
    },
    Hole { choices } => {
      for choice in choices {
        skip_expression(mut _p, choice)
      }
      match get(
        _p.source.local_names,
        NodeKey { definition: _p.definition, node: _p.next },
      ) {
        Some(name) => "?" + name,
        None => "?hole_" + Display.text(_p.next),
      }
    },
    Scope { .. } => unmapped(mut _p, "`scope`"),
    Spawn { .. } => unmapped(mut _p, "`spawn`"),
    Await { .. } => unmapped(mut _p, "`await`"),
    Select { .. } => unmapped(mut _p, "`select`"),
    Race { .. } => unmapped(mut _p, "`race`"),
    Arena { .. } => unmapped(mut _p, "`arena`"),
    Frozen { .. } => unmapped(mut _p, "`frozen`"),
    Move { .. } => unmapped(mut _p, "`move`"),
    SelfValue => unmapped(mut _p, "`self` in a trait's own rule or an impl's ghost value"),
    Mock { .. } => unmapped(mut _p, "`mock`"),
  }
}

fn lab_type_is(_p: Printer, _typed: Option[Expression], _lab: String) -> Bool {
  match _typed {
    Some(expression) => match expression.form {
      Global { key } => match get(_p.context.entries, key_text(key)) {
        Some(entry) => entry.lab == _lab,
        None => false,
      },
      SumType { members } => _lab == "()" && len(members) == 0,
      _ => false,
    },
    None => false,
  }
}

fn number_text(_number: LiteralNumber) -> String {
  match _number {
    Small(value) => Display.text(value),
    Large(bytes) => large_text(bytes),
  }
}

fn large_text(_bytes: List[Int]) -> String {
  mut digits: List[Int] = [0]
  for byte in reversed(_bytes) {
    mut carry := byte
    mut grown: List[Int] = []
    for digit in digits {
      value := digit * 256 + carry
      mut grown.push(value % 10)
      carry = value / 10
    }
    while carry > 0 {
      mut grown.push(carry % 10)
      carry /= 10
    }
    digits = grown
  }
  mut text := ""
  for digit in reversed(digits) {
    text += Display.text(digit)
  }
  text
}

/// `digits × 10^exponent` as a lab decimal literal.
fn decimal_text(_digits: String, _exponent: Int) -> String {
  if _exponent >= 0 {
    return _digits + repeat("0", _exponent) + ".0"
  }
  places := 0 - _exponent
  count := byte_len(_digits)
  if count > places {
    slice(_digits, 0, count - places)
      + "."
      + slice(_digits, count - places, count)
  } else {
    "0." + repeat("0", places - count) + _digits
  }
}

/// `value` as a lab string literal.
fn quoted(_value: String) -> String {
  mut out := "\""
  mut start := 0
  mut i := 0
  count := byte_len(_value)
  while i < count {
    byte := Int(byte_at(_value, i))
    escape := if byte == 34 {
      "\\\""
    } else if byte == 92 {
      "\\\\"
    } else if byte == 10 {
      "\\n"
    } else if byte == 13 {
      "\\r"
    } else if byte == 9 {
      "\\t"
    } else if byte == 0 {
      "\\0"
    } else {
      ""
    }
    if escape != "" {
      out = out + slice(_value, start, i) + escape
      start = i + 1
    }
    i += 1
  }
  out + slice(_value, start, count) + "\""
}

fn binder_name(_p: Printer, _index: Int) -> String {
  get(_p.binders, _index) or local_name(_p, _index)
}

/// The lab name of the variable a node without an id binds.
fn local_name(_p: Printer, _index: Int) -> String {
  match get(
    _p.source.local_names,
    NodeKey { definition: _p.definition, node: _index },
  ) {
    Some(name) => name + "_" + Display.text(_index),
    None => "local_" + Display.text(_index),
  }
}

/// A use of a definition as a value.
fn print_global(mut _p: Printer, _expression: Expression, _key: Key) -> String {
  text := key_text(_key)
  if _p.erasing {
    match get(_p.context.refined, text) {
      Some(base) => return type_text(mut _p, base) or "()",
      None => (),
    }
  }
  match get(_p.context.entries, text) {
    Some(entry) => match entry.kind {
      FunctionEntry { primitive, .. } => {
        value := Reference { caller: _p.current, callee: text }
        mut _p.references.push(
          value,
        )
        if primitive is None && !needs_world(_p, text) {
          entry.lab
        } else {
          function_value(mut _p, _expression, text, entry)
        }
      },
      ConstantEntry => {
        value_2 := Reference { caller: _p.current, callee: text }
        mut _p.references.push(
          value_2,
        )
        if needs_world(_p, text) {
          require_world(mut _p)
          entry.lab + "(world)"
        } else {
          entry.lab + "()"
        }
      },
      MemberEntry { shape } => match _expression._type {
        Some(typed) => match typed.form {
          FunctionType { parameters, .. } => constructor_value(mut _p, entry.lab, shape, parameters),
          _ => lab_of(mut _p, _key),
        },
        None => lab_of(mut _p, _key),
      },
      OtherEntry => unmapped(mut _p, "a trait or a trait's method used as a value"),
      _ => lab_of(mut _p, _key),
    },
    None => unmapped(mut _p, "the name " + text + ", which nothing defines,"),
  }
}

/// A type that is not a node of the definition (a `typed` field), printed
/// without numbering it.
fn type_text(mut _p: Printer, _typed: Option[Expression]) -> Option[String] {
  match _typed {
    Some(expression) => {
      mut scratch := _p
      text := print_expression(mut scratch, expression)
      mut _p.problems = scratch.problems
      text
    },
    None => None,
  }
}

fn needs_world(_p: Printer, _key: String) -> Bool {
  contains(_p.context.world, _key)
}

/// A primitive, or a function that takes `world`, as a value: a lambda that
/// calls it.
fn function_value(
  mut _p: Printer,
  _expression: Expression,
  _key: String,
  _entry: Entry,
) -> String {
  match _expression._type {
    Some(typed) => match typed.form {
      FunctionType { parameters, .. } => {
        lambda := lambda_parameters(mut _p, parameters)
        "(("
          + lambda._type
          + ") -> "
          + call_text(mut _p, _key, _entry, lambda.names)
          + ")"
      },
      _ => unmapped(
        mut _p,
        "a function value whose type is not a function type",
      ),
    },
    None => unmapped(mut _p, "a function value with no type"),
  }
}

/// The parameters of a lambda standing for a function value: `a0: T0, a1:
/// T1`, and the names.
fn lambda_parameters(
  mut _p: Printer,
  _parameters: List[Parameter],
) -> LambdaParameters {
  mut declared: List[String] = []
  mut names: List[String] = []
  mut position := 0
  for parameter in _parameters {
    name := "a" + Display.text(position)
    position += 1
    mut names.push(name)
    mut declared.push(
      name + ": " + type_text(mut _p, parameter._type) or "()",
    )
  }
  LambdaParameters { _type: join(declared, ", "), names }
}

/// A call of a function in lab text; `values` are the arguments in parameter
/// order, every one given.
fn call_text(
  mut _p: Printer,
  _key: String,
  _entry: Entry,
  _values: List[String],
) -> String {
  match _entry.kind {
    FunctionEntry { parameters, primitive, missing, .. } => match primitive {
      Some(found) => {
        if found.world {
          require_world(mut _p)
        }
        expand(found.template, _values)
      },
      None => {
        if missing {
          report(mut _p, "core's primitive `"
            + _entry.lab
            + "` has no lab code in `lab_primitives`")
        }
        mut arguments: List[String] = []
        if needs_world(_p, _key) {
          require_world(mut _p)
          mut arguments.push("world")
        }
        for (parameter, value) in zip(parameters, _values) {
          if parameter.mode is Mutable || parameter.mode is Capability {
            mut arguments.push("mut " + value)
          } else {
            mut arguments.push(value)
          }
        }
        _entry.lab + "(" + join(arguments, ", ") + ")"
      },
    },
    _ => unmapped(mut _p, "a call of something that is not a function"),
  }
}

/// Notes that the code being printed reads `world`; a problem when it is
/// printed where there is none.
fn require_world(mut _p: Printer) {
  if _p.context.final && !_p.world {
    report(
      mut _p,
      "a call that reaches the outside world, outside a function,",
    )
  }
}

fn report(mut _p: Printer, _message: String) {
  value := Problem {
      module: _p.module,
      position: 0,
      message: "lab backend: " + _message,
    }
  mut _p.problems.push(
    value,
  )
}

/// `template` with each `$0` … `$9` replaced by that argument.
fn expand(_template: String, _arguments: List[String]) -> String {
  mut out := ""
  mut start := 0
  mut i := 0
  count := byte_len(_template)
  while i < count {
    if Int(byte_at(_template, i)) == 36
      && i + 1 < count
      && Int(byte_at(_template, i + 1)) >= 48
      && Int(byte_at(_template, i + 1)) <= 57 {
      out = out
        + slice(_template, start, i)
        + get(_arguments, Int(byte_at(_template, i + 1)) - 48) or "()"
      i += 2
      start = i
    } else {
      i += 1
    }
  }
  out + slice(_template, start, count)
}

/// Reports a form the backend doesn't print, and gives lab code that stands
/// for it.
fn unmapped(mut _p: Printer, _what: String) -> String {
  report(mut _p, _what + " is not mapped to lab code")
  "panic(\"unmapped\")"
}

/// A member used as its constructor function.
fn constructor_value(
  mut _p: Printer,
  _lab: String,
  _shape: Shape,
  _parameters: List[Parameter],
) -> String {
  match _shape {
    RecordShape => unmapped(mut _p, "a record member used as a function"),
    _ => {
      lambda := lambda_parameters(mut _p, _parameters)
      "(("
        + lambda._type
        + ") -> "
        + _lab
        + "("
        + join(lambda.names, ", ")
        + "))"
    },
  }
}

/// The lab name of a type, member or atom.
fn lab_of(mut _p: Printer, _key: Key) -> String {
  value := Reference { caller: _p.current, callee: key_text(_key) }
  mut _p.references.push(
    value,
  )
  match get(_p.context.entries, key_text(_key)) {
    Some(entry) => if entry.lab == "" {
      what := "the primitive type `"
          + name_of(_p.context.modules, _key)
          + "`"
      unmapped(
        mut _p,
        what,
      )
    } else {
      entry.lab
    },
    None => unmapped(
      mut _p,
      "the name " + key_text(_key) + ", which nothing defines,",
    ),
  }
}

fn print_call(
  mut _p: Printer,
  _target: Target,
  _arguments: List[Argument],
) -> String {
  match _target {
    Static { definition, .. } => {
      mut values: List[String] = []
      for argument in _arguments {
        mut values.push(print_expression(mut _p, argument.value))
      }
      text := key_text(definition)
      value_2 := Reference { caller: _p.current, callee: text }
      mut _p.references.push(
        value_2,
      )
      match get(_p.context.entries, text) {
        Some(entry) => match entry.kind {
          FunctionEntry { parameters, home, .. } => {
            mut ordered: List[String] = []
            mut given: List[Bool] = []
            mut reading := false
            mut names: List[String] = []
            mut matched := 0
            mut position := 0
            for parameter in parameters {
              mut found: Option[String] = None
              for (argument, value) in zip(_arguments, values) {
                if argument.parameter.id == parameter.id {
                  found = value
                  matched += 1
                }
              }
              match found {
                Some(value) => {
                  mut ordered.push(value)
                  mut given.push(true)
                },
                None => {
                  if parameter.has_default {
                    left_out := default_text(mut _p, home, position)
                    if left_out.reads {
                      reading = true
                      names = left_out.names
                    }
                    mut ordered.push(left_out.text)
                  } else {
                    mut ordered.push("")
                  }
                  mut given.push(false)
                },
              }
              position += 1
            }
            if matched < len(values) {
              if len(values) == len(parameters) {
                ordered = values
              } else {
                report(
                  mut _p,
                  "a call whose arguments don't name the function's parameters is not mapped to lab code",
                )
              }
            }
            if reading && matched == len(values) {
              reading_call(
                mut _p,
                text,
                entry,
                parameters,
                ordered,
                given,
                names,
              )
            } else {
              call_text(mut _p, text, entry, ordered)
            }
          },
          TraitMethodEntry { owner, name, parameters, .. } => trait_call(owner, name, parameters, values),
          OtherEntry => unmapped(mut _p, "a call of a trait's own method"),
          _ => unmapped(
            mut _p,
            "a call of something that is not a function",
          ),
        },
        None => unmapped(
          mut _p,
          "a call of " + text + ", which nothing defines,",
        ),
      }
    },
    Value { function } => {
      called := print_expression(mut _p, function)
      mut values: List[String] = []
      for argument in _arguments {
        mut values.push(print_expression(mut _p, argument.value))
      }
      called + "(" + join(values, ", ") + ")"
    },
    Bound { method, .. } => {
      mut values: List[String] = []
      for argument in _arguments {
        mut values.push(print_expression(mut _p, argument.value))
      }
      text := key_text(method)
      value_3 := Reference { caller: _p.current, callee: text }
      mut _p.references.push(
        value_3,
      )
      match get(_p.context.entries, text) {
        Some(entry) => match entry.kind {
          TraitMethodEntry { owner, name, parameters, .. } => trait_call(owner, name, parameters, values),
          FunctionEntry { .. } => call_text(mut _p, text, entry, values),
          _ => unmapped(
            mut _p,
            "a call of a method of a bound that is one of core's traits",
          ),
        },
        None => unmapped(
          mut _p,
          "a call of " + text + ", which nothing defines,",
        ),
      }
    },
    Dynamic { method } => {
      mut values: List[String] = []
      for argument in _arguments {
        mut values.push(print_expression(mut _p, argument.value))
      }
      text := key_text(method)
      value_4 := Reference { caller: _p.current, callee: text }
      mut _p.references.push(
        value_4,
      )
      match get(_p.context.entries, text) {
        Some(entry) => match entry.kind {
          TraitMethodEntry { owner, name, parameters, .. } => trait_call(owner, name, parameters, values),
          FunctionEntry { .. } => call_text(mut _p, text, entry, values),
          _ => unmapped(
            mut _p,
            "a call through a value of one of core's traits",
          ),
        },
        None => unmapped(
          mut _p,
          "a call of " + text + ", which nothing defines,",
        ),
      }
    },
  }
}

/// The default of the parameter at `position` of the function at `home`,
/// printed for a call that leaves it out.
fn default_text(mut _p: Printer, _home: Home, _position: Int) -> DefaultText {
  mut q := new_printer(
    _p.context,
    get(_p.context.modules, module_text(_home.module)) or _p.source,
    _home.module,
    _home.top.id,
  )
  mut q.current = _p.current
  mut q.world = _p.world
  headers := print_headers(mut q, _home.top)
  mut _p.references += q.references
  mut _p.problems += q.problems
  match get(headers, _home.method) {
    Some(header) => match get(header.defaults, _position) or None {
      Some(text) => {
        if contains(text, "(world") {
          require_world(mut _p)
        }
        mut names: List[String] = []
        mut reads := false
        for parameter in header.parameters {
          name := parameter_name(parameter)
          mut names.push(name)
          if mentions(text, name) {
            reads = true
          }
        }
        DefaultText { text, reads, names }
      },
      None => DefaultText { text: unmapped(
        mut _p,
        "a call that leaves out a parameter with no default",
      ), reads: false, names: [] },
    },
    None => DefaultText { text: unmapped(
      mut _p,
      "a call of a function whose definition was not found",
    ), reads: false, names: [] },
  }
}

/// The name of a parameter printed as `name: T` or `mut name: T`.
fn parameter_name(_text: String) -> String {
  start := if starts_with(_text, "mut ") {
    4
  } else {
    0
  }
  mut end := start
  while end < byte_len(_text) && Int(byte_at(_text, end)) != 58 {
    end += 1
  }
  slice(_text, start, end)
}

/// Whether `text` holds the word `name`: with no letter, digit or `_` on
/// either side.
fn mentions(_text: String, _name: String) -> Bool {
  count := byte_len(_name)
  if count == 0 {
    return false
  }
  mut at := 0
  while at + count <= byte_len(_text) {
    if slice(_text, at, at + count) == _name
      && (at == 0 || !is_word_byte(Int(byte_at(_text, at - 1))))
      && (at + count == byte_len(_text)
        || !is_word_byte(Int(byte_at(_text, at + count)))) {
      return true
    }
    at += 1
  }
  false
}

fn is_word_byte(_byte: Int) -> Bool {
  _byte == 95
    || _byte >= 48 && _byte <= 57
    || _byte >= 65 && _byte <= 90
    || _byte >= 97 && _byte <= 122
}

/// A call whose defaults read other parameters: the arguments given are
/// bound to the parameters' names first, each default after them, in
/// parameter order.
fn reading_call(
  mut _p: Printer,
  _key: String,
  _entry: Entry,
  _parameters: List[ParameterEntry],
  _ordered: List[String],
  _given: List[Bool],
  _names: List[String],
) -> String {
  mut bound: List[String] = []
  mut values: List[String] = []
  mut defaults := ""
  mut position := 0
  for parameter in _parameters {
    name := get(_names, position) or "parameter"
    value := get(_ordered, position) or ""
    if get(_given, position) or false {
      if parameter.mode is Mutable {
        report(
          mut _p,
          "a default that reads another parameter, in a call with a `mut` argument, is not mapped to lab code",
        )
      }
      mut bound.push(name)
      mut values.push(value)
    } else {
      defaults = defaults + name + " := " + value + ";\n"
    }
    position += 1
  }
  inner := "{\n" + defaults + call_text(mut _p, _key, _entry, _names) + "\n}"
  if len(bound) == 0 {
    inner
  } else if len(bound) == 1 {
    "(match "
      + join(values, ", ")
      + " { "
      + join(bound, ", ")
      + " => "
      + inner
      + " })"
  } else {
    "(match ("
      + join(values, ", ")
      + ") { ("
      + join(bound, ", ")
      + ") => "
      + inner
      + " })"
  }
}

/// A call of a trait's method through the lab's trait: `Trait.method(…)`,
/// or `mut receiver.method(…)` when the method changes its receiver (the
/// lab miscompiles `Trait.method(mut receiver, …)`).
fn trait_call(
  _owner: String,
  _name: String,
  _parameters: List[ParameterEntry],
  _values: List[String],
) -> String {
  mut arguments: List[String] = []
  mut position := 0
  for value in _values {
    mutable := match get(_parameters, position) {
      Some(parameter) => parameter.mode is Mutable || parameter.mode is Capability,
      None => false,
    }
    if mutable {
      mut arguments.push("mut " + value)
    } else {
      mut arguments.push(value)
    }
    position += 1
  }
  receiver := get(arguments, 0) or ""
  if starts_with(receiver, "mut ") {
    receiver
      + "."
      + method_lab(_name)
      + "("
      + join(drop(arguments, 1), ", ")
      + ")"
  } else {
    _owner
      + "."
      + method_lab(_name)
      + "("
      + join(arguments, ", ")
      + ")"
  }
}

/// A trait's method in its lab trait: no lab method has the name.
fn method_lab(_name: String) -> String {
  _name + "_method"
}

/// A parameter as lab text, `name: T` with `mut` before a mutable one, and
/// its default's text. The parameter's name is kept for its uses. The
/// default's problems are left to the calls that use it.
fn print_parameter(mut _p: Printer, _parameter: Parameter) -> ParameterText {
  declared := print_expression(mut _p, _parameter._type)
  mut given: Option[String] = None
  match _parameter.default {
    Some(value) => {
      kept := _p.problems
      given = print_expression(mut _p, value)
      mut _p.problems = kept
    },
    None => (),
  }
  index := take_index(mut _p)
  name := match _parameter.id {
    Some(id) => (get(_p.source.names, id) or "parameter") + "_" + Display.text(index),
    None => local_name(_p, index),
  }
  mut _p.binders.insert(index, name)
  mark := if _parameter.mode is Mutable || _parameter.mode is Capability {
    "mut "
  } else {
    ""
  }
  ParameterText { text: mark + name + ": " + declared, given }
}

fn take_index(mut _p: Printer) -> Int {
  index := _p.next
  mut _p.next = index + 1
  index
}

fn print_construct(mut _p: Printer, _named: Key, _value: Expression) -> String {
  lab := lab_of(mut _p, _named)
  match shape_at(_p, _named) {
    RecordShape => match _value.form {
      RecordLiteral { .. } => lab + " " + print_expression(mut _p, _value),
      _ => unmapped(
        mut _p,
        "a record built from a value that is not a record literal",
      ),
    },
    TupleShape { arity } => match _value.form {
      Tuple { elements } => {
        texts := print_all(mut _p, elements)
        _ := take_index(mut _p)
        lab + "(" + join(texts, ", ") + ")"
      },
      _ => {
        text := print_expression(mut _p, _value)
        mut names: List[String] = []
        for position in 0..arity {
          mut names.push("part_" + Display.text(position))
        }
        "(match "
          + text
          + " { ("
          + join(names, ", ")
          + ") => "
          + lab
          + "("
          + join(names, ", ")
          + ") })"
      },
    },
    WrapperShape => lab + "(" + print_expression(mut _p, _value) + ")",
    NoShape => unmapped(
      mut _p,
      "a constructor of a type that is not a record, a tuple, a wrapper or `distinct`",
    ),
  }
}

fn shape_at(_p: Printer, _key: Key) -> Shape {
  match get(_p.context.entries, key_text(_key)) {
    Some(entry) => match entry.kind {
      TypeEntry { shape } => shape,
      MemberEntry { shape } => shape,
      _ => NoShape,
    },
    None => NoShape,
  }
}

fn print_all(mut _p: Printer, _expressions: List[Expression]) -> List[String] {
  mut texts: List[String] = []
  for expression in _expressions {
    mut texts.push(print_expression(mut _p, expression))
  }
  texts
}

fn field_name(_p: Printer, _key: Key) -> String {
  match get(_p.context.modules, module_text(_key.module)) {
    Some(found) => match get(found.names, _key.id) {
      Some(name) => return safe(name),
      None => (),
    },
    None => (),
  }
  match get(_p.source.names, _key.id) {
    Some(name) => safe(name),
    None => "field_" + Display.text(_key.id),
  }
}

/// `name` as a lab field name: itself, or with a `_` after it when the lab
/// keeps the word.
fn safe(_name: String) -> String {
  if contains(lab_keywords(), _name) {
    _name + "_"
  } else {
    _name
  }
}

fn lab_keywords() -> List[String] {
  [
    "type",
    "model",
    "trait",
    "effect",
    "from",
    "use",
    "let",
    "shared",
    "pure",
    "mut",
    "fn",
    "if",
    "else",
    "match",
    "while",
    "for",
    "in",
    "return",
    "break",
    "continue",
    "loop",
    "impl",
    "pub",
    "test",
    "lemma",
    "law",
    "assert",
    "requires",
    "ensures",
    "where",
    "is",
    "as",
    "or",
    "except",
    "old",
    "it",
    "true",
    "false",
    "self",
    "Self",
    "spawn",
    "scope",
    "await",
    "select",
    "race",
    "mock",
    "capability",
    "distinct",
    "comptime",
    "extern",
    "invariant",
    "decreases",
    "assumed",
    "derive",
    "dbg",
    "move",
    "world",
  ]
}

fn print_block(
  mut _p: Printer,
  _statements: List[Statement],
  _result: Expression,
) -> String {
  mut lines: List[String] = []
  for statement in _statements {
    text := print_statement(mut _p, statement)
    if text != "" {
      mut lines.push(text)
    }
  }
  last := print_compound(mut _p, _result)
  if !unit_value(_result) {
    mut lines.push(last)
  }
  join(lines, "\n")
}

/// A statement as lab text ending in `;`, or nothing for one the backend
/// leaves out (`dbg` and proof steps).
fn print_statement(mut _p: Printer, _statement: Statement) -> String {
  text := match _statement {
    Bind { pattern, value } => print_bind(mut _p, pattern, value),
    Assign { place, value } => {
      target := print_expression(mut _p, place)
      target + " = " + print_expression(mut _p, value) + ";"
    },
    While { condition, invariants, _decreases: decreasing, body } => {
      chained := binds_in_chain(condition)
      mut items: List[Conjunct] = []
      mut tested_text := "true"
      if chained {
        collect_conjuncts(mut _p, condition, mut items)
      } else {
        tested_text = print_expression(mut _p, condition)
      }
      clauses := print_loop_clauses(mut _p, invariants, decreasing, !chained)
      kept_leaving := _p.leaving
      mut _p.leaving = 0
      mut _p.loops += 1
      inner := print_inner(mut _p, body)
      mut _p.loops -= 1
      after := leave_after(mut _p, kept_leaving)
      "while "
        + tested_text
        + clauses
        + " {\n"
        + chain_text(items, 0, inner, "break")
        + "\n};"
        + after
    },
    For { pattern, iterable, invariants, _decreases: decreasing, body, .. } => {
      kept := _p.pending
      mut _p.pending = []
      pattern_text := print_pattern(mut _p, pattern, true)
      pending := _p.pending
      mut _p.pending = kept
      printed := print_expression(mut _p, iterable)
      range_name := match iterable._type {
        Some(typed) => head_name(_p.context.modules, typed),
        None => "",
      }
      source := if range_name == "Range" {
        "(match "
          + printed
          + " { ranged => range(ranged.start, ranged.end) })"
      } else if range_name == "RangeInclusive" {
        "(match "
          + printed
          + " { ranged => range(ranged.start, (ranged.last + 1)) })"
      } else {
        printed
      }
      clauses := print_loop_clauses(mut _p, invariants, decreasing, false)
      kept_leaving := _p.leaving
      mut _p.leaving = 0
      mut _p.loops += 1
      inner := print_inner(mut _p, body)
      mut _p.loops -= 1
      after := leave_after(mut _p, kept_leaving)
      "for "
        + pattern_text
        + " in "
        + source
        + clauses
        + " {\n"
        + wrap(pending, inner, "panic(\"no match arm\")")
        + "\n};"
        + after
    },
    Assert { condition, proof } => {
      tested_text := print_expression(mut _p, condition)
      match proof {
        Some(steps) => skip_expression(mut _p, steps),
        None => (),
      }
      "assert " + tested_text + ";"
    },
    Debug { value } => {
      skip_expression(mut _p, value)
      ""
    },
    Evaluate { value } => print_evaluate(mut _p, value),
    Simplify { laws, .. } => {
      for used in laws {
        skip_expression(mut _p, used)
      }
      ""
    },
    Fact { _law: used } => {
      skip_expression(mut _p, used)
      ""
    },
    Unfold { .. } => "",
    Witness { value } => {
      skip_expression(mut _p, value)
      ""
    },
    Assume { condition } => {
      match condition {
        Some(given) => skip_expression(mut _p, given),
        None => (),
      }
      ""
    },
    Lemma { condition, proof } => {
      skip_expression(mut _p, condition)
      skip_expression(mut _p, proof)
      ""
    },
    Calc { first, steps } => {
      skip_expression(mut _p, first)
      for step in steps {
        skip_expression(mut _p, step.value)
        match step.proof {
          Some(given) => skip_expression(mut _p, given),
          None => (),
        }
      }
      ""
    },
    Decide { .. } => "",
  }
  _ := take_index(mut _p)
  text
}

fn print_bind(mut _p: Printer, _pattern: Pattern, _value: Expression) -> String {
  match _pattern.form {
    Binding { mutable } => {
      index := take_index(mut _p)
      name := local_name(_p, index)
      annotation := type_text(mut _p, _pattern._type)
      nameless := !contains(
        _p.source.local_names,
        NodeKey { definition: _p.definition, node: index },
      )
      binding_statement(
        mutable || nameless,
        name,
        annotation,
        print_expression(mut _p, _value),
      )
    },
    Wildcard => {
      _ := take_index(mut _p)
      "_ := " + print_expression(mut _p, _value) + ";"
    },
    _ => {
      kept := _p.pending
      mut _p.pending = []
      text := print_pattern(mut _p, _pattern, true)
      pending := _p.pending
      mut _p.pending = kept
      mut out := text + " := " + print_expression(mut _p, _value) + ";"
      for item in pending {
        match item {
          PendingStatement { text: statement } => {
            out = out + "\n" + statement
          },
          PendingNarrow { .. } => report(
            mut _p,
            "a binding whose pattern tests a type is not mapped to lab code",
          ),
        }
      }
      out
    },
  }
}

/// `let name: T = value;`, `mut name: T = value;`, or without the type when
/// there is none.
fn binding_statement(
  _mutable: Bool,
  _name: String,
  _annotation: Option[String],
  _value: String,
) -> String {
  match _annotation {
    Some(text) => if _mutable {
      "mut " + _name + ": " + text + " = " + _value + ";"
    } else {
      "let " + _name + ": " + text + " = " + _value + ";"
    },
    None => if _mutable {
      "mut " + _name + " := " + _value + ";"
    } else {
      _name + " := " + _value + ";"
    },
  }
}

/// A pattern as lab text. `top` says it is an arm's whole pattern, matched
/// against `p.matched`. What the lab's patterns can't say is added to
/// `p.pending`.
fn print_pattern(mut _p: Printer, _pattern: Pattern, _top: Bool) -> String {
  match _pattern.form {
    Wildcard => {
      _ := take_index(mut _p)
      "_"
    },
    Binding { mutable } => {
      index := take_index(mut _p)
      mut name := local_name(_p, index)
      if _p.alternative {
        written := get(
          _p.source.local_names,
          NodeKey { definition: _p.definition, node: index },
        ) or ""
        match get(_p.aliases, written) {
          Some(first) => {
            name = first
            mut _p.binders.insert(index, first)
          },
          None => mut _p.aliases.insert(written, name),
        }
      }
      if mutable {
        annotation := type_text(mut _p, _pattern._type)
        mut _p.pending.push(
          PendingStatement {
            text: binding_statement(true, name, annotation, name + "_in"),
          },
        )
        name + "_in"
      } else {
        name
      }
    },
    LiteralPattern { value } => {
      text := print_expression(mut _p, value)
      _ := take_index(mut _p)
      text
    },
    NamedPattern { named, inner } => {
      text := print_named_pattern(mut _p, named, inner)
      _ := take_index(mut _p)
      text
    },
    RecordPattern { fields, rest } => {
      mut nominal: Option[String] = None
      match _pattern._type {
        Some(typed) => match typed.form {
          Global { key } => {
            nominal = lab_of(mut _p, key)
          },
          TypeApplication { generic, .. } => match generic.form {
            Global { key } => {
              nominal = lab_of(mut _p, key)
            },
            _ => (),
          },
          _ => (),
        },
        None => (),
      }
      match nominal {
        Some(name) => {
          text := name + " " + print_field_patterns(mut _p, fields, rest)
          _ := take_index(mut _p)
          text
        },
        None => {
          kept := _p.pending
          mut _p.pending = []
          mut names: List[String] = []
          mut texts: List[String] = []
          for field in fields {
            mut names.push(field_name(_p, field.field))
            mut texts.push(print_pattern(mut _p, field.pattern, false))
          }
          inner := _p.pending
          index := take_index(mut _p)
          variable := "record_" + Display.text(index)
          mut reads: List[Pending] = []
          for (name, text) in zip(names, texts) {
            if text != "_" {
              mut reads.push(
                PendingStatement {
                  text: text + " := " + variable + "." + name + ";",
                },
              )
            }
          }
          mut _p.pending = kept + reads + inner
          variable
        },
      }
    },
    ListPattern { elements, rest } => {
      mut texts: List[String] = []
      for element in elements {
        mut texts.push(print_pattern(mut _p, element, false))
      }
      match rest {
        Some(inner) => if inner.form is Wildcard {
          _ := print_pattern(mut _p, inner, false)
          mut texts.push("..")
        } else {
          mut texts.push(".." + print_pattern(mut _p, inner, false))
        },
        None => (),
      }
      _ := take_index(mut _p)
      "[" + join(texts, ", ") + "]"
    },
    TuplePattern { elements } => {
      mut texts: List[String] = []
      for element in elements {
        mut texts.push(print_pattern(mut _p, element, false))
      }
      _ := take_index(mut _p)
      "(" + join(texts, ", ") + ")"
    },
    TypeTest { tested, binding } => {
      tested_text := print_expression(mut _p, tested)
      bound := match binding {
        Some(inner) => print_pattern(mut _p, inner, false),
        None => "",
      }
      index := take_index(mut _p)
      if _top {
        if bound != "" {
          value_2 := PendingStatement {
              text: binding_statement(
                false,
                bound,
                tested_text,
                _p.matched,
              ),
            }
          mut _p.pending.push(
            value_2,
          )
        }
        tested_text
      } else {
        variable := "tested_" + Display.text(index)
        mut _p.pending.push(
          PendingNarrow {
            variable,
            narrowed: tested_text,
            binding: bound,
          },
        )
        variable
      }
    },
    Alternatives { patterns } => {
      kept_alternative := _p.alternative
      kept_aliases := _p.aliases
      mut _p.alternative = true
      mut _p.aliases = Dict {}
      mut texts: List[String] = []
      for alternative in patterns {
        mut texts.push(print_pattern(mut _p, alternative, _top))
      }
      mut _p.alternative = kept_alternative
      mut _p.aliases = kept_aliases
      _ := take_index(mut _p)
      join(texts, " | ")
    },
  }
}

fn print_named_pattern(mut _p: Printer, _named: Key, _inner: Pattern) -> String {
  lab := lab_of(mut _p, _named)
  match shape_at(_p, _named) {
    RecordShape => match _inner.form {
      RecordPattern { fields, rest } => {
        text := lab + " " + print_field_patterns(mut _p, fields, rest)
        _ := take_index(mut _p)
        text
      },
      _ => {
        _ := print_pattern(mut _p, _inner, false)
        lab
      },
    },
    TupleShape { .. } => match _inner.form {
      TuplePattern { elements } => {
        mut texts: List[String] = []
        for element in elements {
          mut texts.push(print_pattern(mut _p, element, false))
        }
        _ := take_index(mut _p)
        lab + "(" + join(texts, ", ") + ")"
      },
      _ => {
        _ := print_pattern(mut _p, _inner, false)
        lab
      },
    },
    _ => lab + "(" + print_pattern(mut _p, _inner, false) + ")",
  }
}

fn print_field_patterns(
  mut _p: Printer,
  _fields: List[FieldPattern],
  _rest: Bool,
) -> String {
  mut parts: List[String] = []
  for field in _fields {
    mut parts.push(
      field_name(_p, field.field)
        + ": "
        + print_pattern(mut _p, field.pattern, false),
    )
  }
  if _rest {
    mut parts.push("..")
  }
  "{ " + join(parts, ", ") + " }"
}

/// Whether a chain of `&&` (or one condition) holds an `is` whose pattern
/// binds.
fn binds_in_chain(_expression: Expression) -> Bool {
  match _expression.form {
    And { left, right } => binds_in_chain(left) || binds_in_chain(right),
    Is { pattern, .. } => pattern_binds(pattern),
    _ => false,
  }
}

fn pattern_binds(_pattern: Pattern) -> Bool {
  match _pattern.form {
    Wildcard => false,
    Binding { .. } => true,
    LiteralPattern { .. } => false,
    NamedPattern { inner, .. } => pattern_binds(inner),
    RecordPattern { fields, .. } => {
      mut found := false
      for field in fields {
        if pattern_binds(field.pattern) {
          found = true
        }
      }
      found
    },
    ListPattern { elements, rest } => {
      mut found := match rest {
        Some(inner) => pattern_binds(inner),
        None => false,
      }
      for element in elements {
        if pattern_binds(element) {
          found = true
        }
      }
      found
    },
    TuplePattern { elements } => {
      mut found := false
      for element in elements {
        if pattern_binds(element) {
          found = true
        }
      }
      found
    },
    TypeTest { binding, .. } => binding is Some(_),
    Alternatives { patterns } => {
      mut found := false
      for alternative in patterns {
        if pattern_binds(alternative) {
          found = true
        }
      }
      found
    },
  }
}

/// The conditions of a chain of `&&`, in order, each printed as its nodes
/// are numbered.
fn collect_conjuncts(
  mut _p: Printer,
  _expression: Expression,
  mut _items: List[Conjunct],
) {
  match _expression.form {
    And { left, right } => {
      collect_conjuncts(mut _p, left, mut _items)
      collect_conjuncts(mut _p, right, mut _items)
      _ := take_index(mut _p)
    },
    Is { subject, pattern } => if pattern_binds(pattern) {
      subject_text := print_expression(mut _p, subject)
      name := "matched_" + Display.text(_p.next)
      kept := _p.pending
      kept_matched := _p.matched
      mut _p.pending = []
      mut _p.matched = name
      pattern_text := print_pattern(mut _p, pattern, true)
      pending := _p.pending
      mut _p.pending = kept
      mut _p.matched = kept_matched
      _ := take_index(mut _p)
      mut _items.push(
        IsConjunct {
          subject: subject_text,
          name,
          pattern: pattern_text,
          pending,
        },
      )
    } else {
      mut _items.push(
        PlainConjunct { text: print_expression(mut _p, _expression) },
      )
    },
    _ => mut _items.push(
      PlainConjunct { text: print_expression(mut _p, _expression) },
    ),
  }
}

fn print_loop_clauses(
  mut _p: Printer,
  _invariants: List[Expression],
  _decreasing: List[Expression],
  _measured: Bool,
) -> String {
  mut text := ""
  for invariant_clause in _invariants {
    text = text
      + "\n  invariant "
      + print_expression(mut _p, invariant_clause)
  }
  measures := print_all(mut _p, _decreasing)
  if _measured && len(measures) == 1 {
    text = text + "\n  decreases " + join(measures, ", ")
  }
  if _measured && len(measures) > 1 {
    text = text + "\n  decreases (" + join(measures, ", ") + ")"
  }
  text
}

/// An expression as the inside of a lab block: a block's statements and
/// result, or the expression itself; nothing for `()`.
fn print_inner(mut _p: Printer, _expression: Expression) -> String {
  match _expression.form {
    Block { statements, result } => {
      text := print_block(mut _p, statements, result)
      _ := take_index(mut _p)
      text
    },
    _ => {
      text := print_compound(mut _p, _expression)
      if unit_value(_expression) {
        ""
      } else {
        text
      }
    },
  }
}

fn unit_value(_expression: Expression) -> Bool {
  match _expression.form {
    Tuple { elements } => len(elements) == 0,
    _ => false,
  }
}

/// After a loop: what leaves the loop around it too, when a `break` inside
/// asked to leave several. `kept` is what the loops around already carry.
fn leave_after(mut _p: Printer, _kept: Int) -> String {
  escaping := _p.leaving
  mut _p.leaving = max(_kept, escaping - 1)
  if escaping <= 0 {
    ""
  } else if _p.loops > 0 {
    "\nif leaving_0 > 0 {\nleaving_0 = leaving_0 - 1;\nbreak\n};"
  } else {
    report(
      mut _p,
      "a `break` out of more loops than are around it is not mapped to lab code",
    )
    ""
  }
}

/// `then` when every condition from `from` on holds, else `otherwise`: an
/// `if` for an expression, a lab `match` of two arms for an `is` that binds,
/// each around the conditions after it.
fn chain_text(
  _items: List[Conjunct],
  _from: Int,
  _then: String,
  _otherwise: String,
) -> String {
  match get(_items, _from) {
    None => _then,
    Some(item) => match item {
      PlainConjunct { text } => "if "
        + text
        + " {\n"
        + chain_text(_items, _from + 1, _then, _otherwise)
        + "\n} else {\n"
        + _otherwise
        + "\n}",
      IsConjunct { subject, name, pattern, pending } => assemble_match(subject, name, [ArmText {
        pattern,
        pending,
        condition: None,
        body: chain_text(_items, _from + 1, _then, _otherwise),
        irrefutable: false,
      }, ArmText {
        pattern: "_",
        pending: [],
        condition: None,
        body: _otherwise,
        irrefutable: true,
      }]),
    },
  }
}

/// A lab `match` of `subject`, named `name` where an arm needs to match it
/// again: an arm with a condition, or with a type test below its top, is a
/// lab `where` arm that tests the pattern and the condition, then matches
/// again to bind.
fn assemble_match(
  _subject: String,
  _name: String,
  _arms: List[ArmText],
) -> String {
  mut lines: List[String] = []
  mut named := false
  for arm in _arms {
    if len(arm.pending) > 0 || arm.condition is Some(_) {
      named = true
    }
    if arm.condition is Some(_) || narrows(arm.pending) {
      tested_text := wrap(
        arm.pending,
        "(" + (arm.condition or "true") + ")",
        "false",
      )
      body := wrap(arm.pending, arm.body, "panic(\"no match arm\")")
      if arm.irrefutable {
        mut lines.push(
          "where (match it { "
            + arm.pattern
            + " => {\n"
            + tested_text
            + "\n} }) => {\nmatch "
            + _name
            + " { "
            + arm.pattern
            + " => {\n"
            + body
            + "\n} }\n}",
        )
      } else {
        mut lines.push(
          "where (match it { "
            + arm.pattern
            + " => {\n"
            + tested_text
            + "\n}, _ => false }) => {\nmatch "
            + _name
            + " { "
            + arm.pattern
            + " => {\n"
            + body
            + "\n}, _ => panic(\"no match arm\") }\n}",
        )
      }
    } else {
      mut lines.push(
        arm.pattern
          + " => {\n"
          + wrap(arm.pending, arm.body, "panic(\"no match arm\")")
          + "\n}",
      )
    }
  }
  header := if named {
    "match " + _subject + " as " + _name
  } else {
    "match " + _subject
  }
  header + " {\n" + join(lines, ",\n") + ",\n}"
}

fn narrows(_pending: List[Pending]) -> Bool {
  mut found := false
  for item in _pending {
    if item is (PendingNarrow { .. }) {
      found = true
    }
  }
  found
}

/// `inner` after what the patterns' `pending` items ask: each statement
/// before it, each narrowing around it. `fallback` is the value when a
/// narrowing fails.
fn wrap(_pending: List[Pending], _inner: String, _fallback: String) -> String {
  mut text := _inner
  for item in reversed(_pending) {
    match item {
      PendingStatement { text: statement } => {
        text = statement + "\n" + text
      },
      PendingNarrow { variable, narrowed, binding } => {
        bound := if binding == "" {
          ""
        } else {
          "let "
            + binding
            + ": "
            + narrowed
            + " = "
            + variable
            + ";\n"
        }
        text = "match "
          + variable
          + " { "
          + narrowed
          + " => {\n"
          + bound
          + text
          + "\n}, _ => "
          + _fallback
          + " }"
      },
    }
  }
  text
}

fn print_evaluate(mut _p: Printer, _value: Expression) -> String {
  text := print_compound(mut _p, _value)
  plain := match _value.form {
    Return { .. } => true,
    Break { .. } => true,
    Continue => true,
    _ => _value._type is None
      || unit_type(_value._type)
      || lab_type_is(_p, _value._type, "()"),
  }
  if plain {
    text + ";"
  } else {
    "_ := " + text + ";"
  }
}

fn unit_type(_typed: Option[Expression]) -> Bool {
  match _typed {
    Some(expression) => match expression.form {
      TupleType { elements } => len(elements) == 0,
      _ => false,
    },
    None => false,
  }
}

fn print_if(
  mut _p: Printer,
  _condition: Expression,
  _then: Expression,
  _otherwise: Expression,
) -> String {
  if binds_in_chain(_condition) {
    mut items: List[Conjunct] = []
    collect_conjuncts(mut _p, _condition, mut items)
    first := print_inner(mut _p, _then)
    second := print_inner(mut _p, _otherwise)
    return chain_text(items, 0, first, second)
  }
  tested_text := print_expression(mut _p, _condition)
  first := print_inner(mut _p, _then)
  second := print_inner(mut _p, _otherwise)
  if unit_value(_otherwise) {
    "if " + tested_text + " {\n" + first + "\n}"
  } else {
    "if "
      + tested_text
      + " {\n"
      + first
      + "\n} else {\n"
      + second
      + "\n}"
  }
}

fn print_match(
  mut _p: Printer,
  _subject: Expression,
  _name: Option[Pattern],
  _arms: List[Arm],
) -> String {
  subject_text := print_expression(mut _p, _subject)
  given := match _name {
    Some(pattern) => print_pattern(mut _p, pattern, false),
    None => "matched_" + Display.text(_p.next),
  }
  kept := _p.matched
  mut _p.matched = given
  mut texts: List[ArmText] = []
  mut total := false
  for arm in _arms {
    mut texts.push(print_arm(mut _p, arm))
    total = arm.condition is None && takes_all(arm.pattern)
  }
  if !total && narrowed_tuple(_p, _subject._type) {
    mut texts.push(
      ArmText {
        pattern: "_",
        pending: [],
        condition: None,
        body: "panic(\"no match arm\")",
        irrefutable: true,
      },
    )
  }
  mut _p.matched = kept
  text := assemble_match(subject_text, given, texts)
  if _name is Some(_) && !contains(text, " as " + given) {
    "match "
      + subject_text
      + " as "
      + given
      + slice(
        text,
        byte_len("match " + subject_text),
        byte_len(text),
      )
  } else {
    text
  }
}

fn print_arm(mut _p: Printer, _arm: Arm) -> ArmText {
  kept := _p.pending
  mut _p.pending = []
  pattern := print_pattern(mut _p, _arm.pattern, true)
  pending := _p.pending
  mut _p.pending = kept
  mut condition: Option[String] = None
  match _arm.condition {
    Some(expression) => {
      condition = print_expression(mut _p, expression)
    },
    None => (),
  }
  body := print_inner(mut _p, _arm.body)
  _ := take_index(mut _p)
  ArmText {
    pattern,
    pending,
    condition,
    body,
    irrefutable: _arm.pattern.form is Wildcard || _arm.pattern.form is (Binding { .. }),
  }
}

/// Whether a pattern takes every value: `_`, a name, or a tuple of them.
fn takes_all(_pattern: Pattern) -> Bool {
  match _pattern.form {
    Wildcard => true,
    Binding { .. } => true,
    TuplePattern { elements } => {
      mut every := true
      for element in elements {
        if !takes_all(element) {
          every = false
        }
      }
      every
    },
    _ => false,
  }
}

/// Whether a match's subject is a tuple with a value known by its member:
/// the lab reads the member's whole sum there.
fn narrowed_tuple(_p: Printer, _typed: Option[Expression]) -> Bool {
  match _typed {
    Some(expression) => match expression.form {
      TupleType { elements } => {
        mut found := false
        for element in elements {
          head := match element.form {
            TypeApplication { generic, .. } => generic,
            _ => element,
          }
          match head.form {
            Global { key } => match get(_p.context.entries, key_text(key)) {
              Some(entry) => if entry.kind is (MemberEntry { .. }) || entry.kind is AtomEntry {
                found = true
              },
              None => (),
            },
            _ => (),
          }
        }
        found
      },
      _ => false,
    },
    None => false,
  }
}

fn print_is(mut _p: Printer, _subject: Expression, _pattern: Pattern) -> String {
  subject_text := print_expression(mut _p, _subject)
  kept := _p.pending
  mut _p.pending = []
  text := print_pattern(mut _p, _pattern, true)
  pending := _p.pending
  mut _p.pending = kept
  mut simple: Option[String] = None
  match _pattern.form {
    TypeTest { binding, .. } => if binding is None {
      simple = text
    },
    LiteralPattern { value } => if value.form is (Global { .. }) && text != "true" && text != "false" {
      simple = text
    },
    NamedPattern { named, inner } => if inner.form is Wildcard {
      simple = lab_of(mut _p, named)
    },
    _ => (),
  }
  match simple {
    Some(name) => "(" + subject_text + " is " + name + ")",
    None => if len(pending) > 0 {
      unmapped(
        mut _p,
        "an `is` whose pattern binds, outside an `if`'s condition,",
      )
    } else {
      "(match "
        + subject_text
        + " { "
        + text
        + " => true, _ => false })"
    },
  }
}

fn print_record_fields(
  mut _p: Printer,
  _fields: List[Field],
  _open: Bool,
) -> String {
  mut parts: List[String] = []
  for field in _fields {
    declared := print_expression(mut _p, field._type)
    mut text := safe(get(_p.source.names, field.id) or {
        "field_" + Display.text(field.id)
      })
      + ": "
      + declared
    match field.default {
      Some(value) => {
        text = text + " = " + print_expression(mut _p, value)
      },
      None => (),
    }
    _ := take_index(mut _p)
    mut parts.push(text)
  }
  if _open {
    mut parts.push("..")
  }
  "{ " + join(parts, ", ") + " }"
}

/// The lab trait a bound names: a trait of the program, or one of core's
/// that the lab has under the same name. Empty for any other.
fn bound_lab(_p: Printer, _bound: Expression) -> String {
  head := match _bound.form {
    TypeApplication { generic, .. } => generic,
    _ => _bound,
  }
  match head.form {
    Global { key } => match get(_p.context.entries, key_text(key)) {
      Some(entry) => if entry.kind is (TraitEntry { .. }) {
        entry.lab
      } else if key.module.package == "core"
        && contains(
          ["Add", "Sub", "Mul", "Div", "Rem", "Neg", "Eq", "Ord"],
          entry.lab,
        ) {
        entry.lab
      } else {
        ""
      },
      None => "",
    },
    _ => "",
  }
}

fn print_contract(mut _p: Printer, _contract: Contract) -> String {
  prefix := if _contract._assumed {
    "assumed "
  } else {
    ""
  }
  text := match _contract.form {
    Requires { condition } => prefix + "requires " + print_expression(mut _p, condition),
    Ensures { condition } => prefix + "ensures " + print_expression(mut _p, condition),
    Decreases { measures } => {
      texts := print_all(mut _p, measures)
      if len(texts) == 1 {
        "decreases " + join(texts, ", ")
      } else {
        "decreases (" + join(texts, ", ") + ")"
      }
    },
  }
  _ := take_index(mut _p)
  text
}

/// Numbers the nodes of a law's interface, as a trait's law has them.
fn skip_law(mut _p: Printer, _stated: Definition) {
  match _stated.form {
    Law { type_parameters, parameters, _requires: required, _holds: held, .. } => {
      kept := _p.problems
      _ := print_type_parameters(mut _p, type_parameters)
      for parameter in parameters {
        _ := print_parameter(mut _p, parameter)
      }
      match required {
        Some(condition) => skip_expression(mut _p, condition),
        None => (),
      }
      skip_expression(mut _p, held)
      _ := take_index(mut _p)
      mut _p.problems = kept
    },
    _ => (),
  }
}

/// The lab functions of the bodies that follow their interfaces; a
/// primitive's and a function's with no body print nothing.
fn finish_functions(
  mut _p: Printer,
  _headers: List[Header],
  _bodies: List[Option[Expression]],
) -> List[String] {
  mut out: List[String] = []
  for (header, body) in zip(_headers, _bodies) {
    match body {
      Some(expression) => if is_primitive(_p, header.key) {
        skip_expression(mut _p, expression)
      } else {
        mut _p.current = header.key
        mut _p.world = needs_world(_p, header.key)
        mut _p.leaves = false
        text := print_inner(mut _p, expression)
        mut out.push(
          function_text(_p, header, leaving_declaration(_p) + text),
        )
      },
      None => (),
    }
  }
  out
}

fn is_primitive(_p: Printer, _key: String) -> Bool {
  match get(_p.context.entries, _key) {
    Some(entry) => match entry.kind {
      FunctionEntry { primitive, missing, .. } => primitive is Some(_) || missing,
      _ => false,
    },
    None => false,
  }
}

fn function_text(_p: Printer, _header: Header, _body: String) -> String {
  parameters := if _p.world {
    ["world: Interim__World"] + _header.parameters
  } else {
    _header.parameters
  }
  result := if _header.result == "" {
    ""
  } else {
    " -> " + _header.result
  }
  mut clauses := ""
  for clause in _header.contracts {
    clauses = clauses + "\n  " + clause
  }
  if clauses != "" {
    clauses += "\n"
  } else {
    clauses = " "
  }
  "fn "
    + _header.lab
    + generics_text(_header.type_parameters)
    + "("
    + join(parameters, ", ")
    + ")"
    + result
    + clauses
    + "{\n"
    + _body
    + "\n}\n"
}

fn generics_text(_names: List[String]) -> String {
  if len(_names) == 0 {
    ""
  } else {
    "[" + join(_names, ", ") + "]"
  }
}

/// The variable a `break` out of several loops counts in, declared where
/// the body printed has one.
fn leaving_declaration(_p: Printer) -> String {
  if _p.leaves {
    "mut leaving_0: Int = 0;\n"
  } else {
    ""
  }
}

/// The lab `impl` of a trait of the program for the impl being printed:
/// each method calls the function its body was printed as, or the trait's
/// default. Nothing for an impl of one of core's traits, whose methods are
/// called as functions.
fn trait_impl(
  mut _p: Printer,
  _named: Expression,
  _headers: List[Header],
  _methods: List[Definition],
) -> List[String] {
  head := match _named.form {
    TypeApplication { generic, .. } => generic,
    _ => _named,
  }
  match head.form {
    Global { key } => match get(_p.context.entries, key_text(key)) {
      Some(entry) => match entry.kind {
        TraitEntry { home, methods: keys } => {
          if _named.form is (TypeApplication { .. }) {
            report(
              mut _p,
              "an impl of a trait with type arguments is not mapped to lab code",
            )
          }
          mut q := new_printer(
            _p.context,
            get(_p.context.modules, module_text(home.module)) or {
              _p.source
            },
            home.module,
            home.top.id,
          )
          declared := print_headers(mut q, home.top)
          mut _p.references += q.references
          mut lines: List[String] = []
          mut position := 0
          for method_key in keys {
            match get(_p.context.entries, method_key) {
              Some(method_entry) => match method_entry.kind {
                TraitMethodEntry { name, has_default, .. } => {
                  mut found: Option[Header] = None
                  for (header, method) in zip(_headers, _methods) {
                    if (get(_p.source.names, method.id) or "") == name {
                      found = header
                    }
                  }
                  match found {
                    Some(header) => {
                      if needs_world(_p, header.key) && _p.context.final {
                        report(
                          mut _p,
                          "a trait's method that reaches the outside world is not mapped to lab code",
                        )
                      }
                      names := names_inside(header.parameters)
                      body := match get(_p.context.entries, header.key) {
                        Some(found_entry) => match found_entry.kind {
                          FunctionEntry { primitive, .. } => match primitive {
                            Some(given) => expand(given.template, names),
                            None => header.lab
                              + "("
                              + passed_on(header.parameters)
                              + ")",
                          },
                          _ => header.lab
                            + "("
                            + passed_on(header.parameters)
                            + ")",
                        },
                        None => header.lab
                          + "("
                          + passed_on(header.parameters)
                          + ")",
                      }
                      mut lines.push(
                        "  "
                          + trait_signature(header, name, "Self")
                          + " = "
                          + body,
                      )
                    },
                    None => match get(declared, position) {
                      Some(header) => if has_default {
                        mut lines.push(
                          "  "
                            + trait_signature(
                              header,
                              name,
                              q.self_type,
                            )
                            + " = "
                            + method_entry.lab
                            + "("
                            + passed_on(header.parameters)
                            + ")",
                        )
                      } else {
                        report(
                          mut _p,
                          "an impl that leaves out a method with no default is not mapped to lab code",
                        )
                      },
                      None => (),
                    },
                  }
                },
                _ => (),
              },
              None => (),
            }
            position += 1
          }
          ["impl"
            + generics_text(_p.outer)
            + " "
            + entry.lab
            + " for "
            + _p.self_type
            + " {\n"
            + join(lines, "\n")
            + "\n}\n"]
        },
        _ => [],
      },
      None => [],
    },
    _ => [],
  }
}

/// The names a lab trait's or impl's method knows its parameters by: `self`
/// for the receiver.
fn names_inside(_parameters: List[String]) -> List[String] {
  mut names: List[String] = []
  for parameter in _parameters {
    if is_receiver(parameter) {
      mut names.push("self")
    } else {
      mut names.push(parameter_name(parameter))
    }
  }
  names
}

/// Whether a printed parameter is a method's `self`.
fn is_receiver(_parameter: String) -> Bool {
  name := parameter_name(_parameter)
  name == "self" || starts_with(name, "self_")
}

/// The arguments that pass a method's parameters on, by their names.
fn passed_on(_parameters: List[String]) -> String {
  mut names: List[String] = []
  for (parameter, name) in zip(_parameters, names_inside(_parameters)) {
    if starts_with(parameter, "mut ") {
      mut names.push("mut " + name)
    } else {
      mut names.push(name)
    }
  }
  join(names, ", ")
}

/// A method's signature as a lab trait or impl states it: `self` first when
/// the method has it, the trait's own type written `Self`.
fn trait_signature(_header: Header, _name: String, _own: String) -> String {
  mut parameters: List[String] = []
  for parameter in _header.parameters {
    if is_receiver(parameter) {
      if starts_with(parameter, "mut ") {
        mut parameters.push("mut self")
      } else {
        mut parameters.push("self")
      }
    } else {
      mut parameters.push(with_word(parameter, _own, "Self"))
    }
  }
  result := if _header.result == "" {
    ""
  } else {
    " -> " + with_word(_header.result, _own, "Self")
  }
  "fn "
    + method_lab(_name)
    + "("
    + join(parameters, ", ")
    + ")"
    + result
}

/// `text` with each whole word `word` replaced.
fn with_word(_text: String, _word: String, _replacement: String) -> String {
  count := byte_len(_word)
  if count == 0 {
    return _text
  }
  mut out := ""
  mut start := 0
  mut at := 0
  while at + count <= byte_len(_text) {
    if slice(_text, at, at + count) == _word
      && (at == 0 || !is_word_byte(Int(byte_at(_text, at - 1))))
      && (at + count == byte_len(_text)
        || !is_word_byte(Int(byte_at(_text, at + count)))) {
      out = out + slice(_text, start, at) + _replacement
      at += count
      start = at
    } else {
      at += 1
    }
  }
  out + slice(_text, start, byte_len(_text))
}

fn print_type_definition(
  mut _p: Printer,
  _definition: Definition,
  _is_distinct: Bool,
  _type_parameters: List[TypeParameter],
  _value: Expression,
) -> List[String] {
  key := Key { module: _p.module, id: _definition.id }
  match get(_p.context.entries, key_text(key)) {
    Some(entry) => if entry.native {
      return []
    },
    None => (),
  }
  lab := lab_of(mut _p, key)
  generics := generics_text(print_type_parameters(mut _p, _type_parameters))
  keyword := if _is_distinct {
    "distinct type "
  } else {
    "type "
  }
  body := match _value.form {
    RecordType { fields, .. } => {
      text := print_record_fields(mut _p, fields, false)
      _ := take_index(mut _p)
      " = " + text
    },
    SumType { members } => {
      mut text := " ="
      for member in members {
        text = text + "\n  | " + print_member(mut _p, member)
      }
      _ := take_index(mut _p)
      text
    },
    TupleType { elements } => {
      texts := print_all(mut _p, elements)
      _ := take_index(mut _p)
      if _is_distinct {
        " = (" + join(texts, ", ") + ")"
      } else {
        "(" + join(texts, ", ") + ")"
      }
    },
    Refinement { base, predicate } => {
      base_text := print_expression(mut _p, base)
      text := " = "
        + base_text
        + " where "
        + print_expression(mut _p, predicate)
      _ := take_index(mut _p)
      text
    },
    _ => if _is_distinct {
      " = " + print_expression(mut _p, _value)
    } else {
      " = "
        + unmapped(mut _p, "a type definition that is another type")
    },
  }
  [keyword + lab + generics + body + "\n"]
}

fn print_member(mut _p: Printer, _member: Expression) -> String {
  match _member.form {
    Named { id, inner } => {
      key := Key { module: _p.module, id }
      lab := lab_of(mut _p, key)
      text := match inner.form {
        RecordType { fields, .. } => {
          fields_text := print_record_fields(mut _p, fields, false)
          _ := take_index(mut _p)
          lab + " " + fields_text
        },
        TupleType { elements } => if len(elements) >= 2 {
          texts := print_all(mut _p, elements)
          _ := take_index(mut _p)
          lab + "(" + join(texts, ", ") + ")"
        } else {
          lab + "(" + print_expression(mut _p, inner) + ")"
        },
        _ => lab + "(" + print_expression(mut _p, inner) + ")",
      }
      _ := take_index(mut _p)
      text
    },
    _ => print_expression(mut _p, _member),
  }
}

/// The lab function a test is printed as in a program that runs tests.
fn test_lab(_prefix: String, _id: Int) -> String {
  _prefix + "__test_" + Display.text(_id)
}

/// The keys of the top-level definitions the program reaches.
fn reached_keys(_context: Context, _pieces: List[Piece]) -> Dict[String, Bool] {
  mut uses: Dict[String, List[String]] = Dict {}
  mut reached: Dict[String, Bool] = Dict {}
  mut waiting: List[String] = []
  for piece in _pieces {
    mut uses.insert(piece.key, piece.uses)
    if piece.own {
      mut reached.insert(piece.key, true)
      mut waiting.push(piece.key)
    }
  }
  mut at := 0
  while at < len(waiting)
    invariant at <= len(waiting) {
    key := waiting[at]
    at += 1
    mut next: List[String] = get(_context.implementers, key) or []
    for used in get(uses, key) or [] {
      match get(_context.owners, used) {
        Some(top) => mut next.push(top),
        None => (),
      }
    }
    for top in next {
      if !contains(reached, top) {
        mut reached.insert(top, true)
        mut waiting.push(top)
      }
    }
  }
  reached
}

/// `world` with every function that calls one in it, through `edges` (caller,
/// callee), until nothing is added.
fn close_world(
  _world: Dict[String, Bool],
  _edges: List[Reference],
) -> Dict[String, Bool] {
  mut closed := _world
  mut changed := true
  mut rounds := 0
  while changed && rounds <= len(_edges) {
    changed = false
    rounds += 1
    for edge in _edges {
      if contains(closed, edge.callee)
        && !contains(closed, edge.caller) {
        mut closed.insert(edge.caller, true)
        changed = true
      }
    }
  }
  closed
}

/// The lab definitions the program starts with: the prelude, calling the
/// `main` of the last package's module `main`.
fn find_main(
  _context: Context,
  _packages: List[Package],
) -> Result[String, Problem] {
  mut last: Option[Package] = None
  for package in _packages {
    last = package
  }
  match last {
    Some(package) => {
      for item in package.modules {
        if item.path.path == ["main"] {
          for definition in item.module.definitions {
            match definition.form {
              Function { parameters, result, .. } => if (get(item.module.names, definition.id) or "") == "main" {
                mut given: List[String] = []
                mut copies := ""
                for parameter in parameters {
                  kind := head_name(_context.modules, parameter._type)
                  if !(parameter.mode is Capability)
                    || !contains([
                      "Console",
                      "SystemConsole",
                      "Files",
                      "Disk",
                      "Process",
                      "SystemProcess",
                    ], kind) {
                    return Problem {
                      module: item.path,
                      position: 0,
                      message: "lab backend: `main` takes a parameter that is not one of std's capabilities `Console`, `Files` and `Process`",
                    }
                  }
                  name := "given_" + Display.text(len(given))
                  copies = copies
                    + "  mut "
                    + name
                    + ": Interim__World = world;\n"
                  mut given.push("mut " + name)
                }
                key := key_text(
                  Key { module: item.path, id: definition.id },
                )
                lab := match get(_context.entries, key) {
                  Some(entry) => entry.lab,
                  None => "main__main",
                }
                call := if contains(_context.world, key) {
                  lab + "(" + join(["world"] + given, ", ") + ")"
                } else {
                  lab + "(" + join(given, ", ") + ")"
                }
                ending := if unit_type(result) {
                  EndsPlain
                } else if head_name(_context.modules, result) == "Result" {
                  EndsWithResult { code: !holds_unit(result) }
                } else {
                  EndsWithCode
                }
                return lab_prelude(copies + start_lines(call, ending))
              },
              _ => (),
            }
          }
        }
      }
      Problem {
        module: ModulePath { package: package.name, path: ["main"] },
        position: 0,
        message: "lab backend: no function `main` in module `main`",
      }
    },
    None => Problem {
      module: ModulePath { package: "", path: [] },
      position: 0,
      message: "lab backend: no package",
    },
  }
}

/// Whether a type applied to arguments has `()` as its first.
fn holds_unit(_applied: Expression) -> Bool {
  match _applied.form {
    TypeApplication { arguments, .. } => {
      for argument in arguments {
        return unit_type(argument)
      }
      false
    },
    _ => false,
  }
}

/// The lab source text of a program that runs the tests of the program's
/// own package, those whose name holds `filter`: given a test's position as
/// its first argument, it runs that test and exits with 0; a failed `assert`
/// ends it as the lab ends a program that faults.
pub fn emit_tests(
  _packages: List[Package],
  _filter: String,
) -> Result[TestProgram, List[Problem]] {
  context := Context { ...build_context(_packages), testing: true }
  first := print_program(context, _packages)
  closed := Context {
    ...context,
    world: close_world(context.world, first.references),
    final: true,
  }
  second := print_program(closed, _packages)
  if len(second.problems) > 0 {
    return second.problems
  }
  mut tests: List[TestCase] = []
  mut lines := "  let chosen: String = get(process.args(), 0) or \"\";\n"
  for package in _packages {
    if package.name == closed.own {
      for item in package.modules {
        prefix := get(closed.prefixes, module_text(item.path)) or ""
        for definition in item.module.definitions {
          name := get(item.module.names, definition.id) or ""
          if definition.form is (Test { .. }) && contains(join(item.path.path, ".") + "." + name, _filter) {
            key := key_text(Key { module: item.path, id: definition.id })
            lab := test_lab(prefix, definition.id)
            call := if contains(closed.world, key) {
              lab + "(world)"
            } else {
              lab + "()"
            }
            lines = lines
              + "  if chosen == \""
              + Display.text(len(tests))
              + "\" {\n    "
              + call
              + "\n  };\n"
            mut tests.push(
              TestCase {
                name: join(item.path.path, ".") + "." + name,
                description: get(item.module.docs, NodeKey {
                  definition: definition.id,
                  node: node_count(DefinitionNode(definition)) - 1,
                }) or [],
                lab,
              },
            )
          }
        }
      }
    }
  }
  TestProgram {
    text: lab_prelude(lines + "  0\n") + "\n" + join(second.texts, "\n"),
    tests,
  }
}
