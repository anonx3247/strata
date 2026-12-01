//! What elaboration carries while it works on a module: the world, the module's names (SPEC.md 5.3), the tables it fills, and for the definition at hand its locals, its type variables and its node count. Every node of the stored tree is made here, so each gets its index as it is made.

use types
use builtin_keys
use tree
use world
use tree.{
  Key,
  ModulePath,
  Id,
  NodeKey,
  Expression,
  ExpressionForm,
  Atom,
  Pattern,
  PatternForm,
  Global,
}
use program.Problem
use world.{World, Type, Entry}
use builtin_keys.CoreKeys
use types.{Solver, empty_solver, fresh}

pub type State = {
  pub world: World,
  pub core: CoreKeys,
  pub module_scope: ModuleScope,
  pub problems: List[Problem],
  pub expressions: Bool, // false while the interfaces are read a first time, for their types alone
  pub scratch: Bool, // true while a type is elaborated only for its meaning: no name or comment is recorded
  pub next_id: Int,
  pub names: Dict[Id, String],
  pub local_names: Dict[NodeKey, String],
  pub docs: Dict[NodeKey, List[String]],
  pub comments: Dict[NodeKey, List[String]],
  pub definition: Id,
  pub next_node: Int,
  pub slots: List[Type],
  pub slot_positions: List[Int],
  pub solver: Solver,
  pub generics: List[GenericBinder],
  pub self_generic: Bool,
  pub self_type: Option[Type],
  pub in_trait: Option[Key],
  pub locals: List[LocalBinding],
  pub lambda_depth: Int,
  pub loops: Int,
  pub result: Option[Type],
  pub it_type: Option[Type],
  pub result_names: List[String],
  pub literals: List[PendingLiteral],
  pub deferred: List[DeferredOperator],
  pub exit_facts: List[Fact],
  pub capability_type: Bool, // true while a `cap` parameter's type is read: a trait may be named there
  pub targets: List[Option[SettledTarget]],
  pub slots_checked: Int,
  pub member_owner: Dict[Id, Id],
  pub uncovered: List[
    Int,
  ], // the byte offsets of the matches found not to cover their subject
  pub obligations: List[
    Obligation,
  ], // the bounds a call's type arguments must meet, checked once they are found
  pub used_capabilities: List[
    Int,
  ], // the binders of the capabilities used so far
  pub in_test: Bool,
  pub in_contract: Bool, // true in a contract or a law, where ghost state is read
  pub self_as_it: Bool, // true where `self` is the value a trait's rule or an impl's ghost value is about: an `It` node
  pub used_fields: List[String],
  pub scopes: Int, // the `scope` blocks, task bodies and arenas open around the code at hand
  pub task_depth: Int,
  pub loops_around_task: Int, // the loops open around the innermost task's body, where it was spawned
  pub arenas: Int,
  pub frozen_names: List[
    FrozenName,
  ], // the names `frozen … as name` binds, each with the scopes open where it was bound
  pub linear: List[
    Linear,
  ], // the values that are closed or moved once: what each path does with them is followed
  pub lambda_scopes: Int, // the scopes open where the innermost lambda starts, whether a task was spawned in its body into a scope around it, and whether the lambda at hand is an argument of a call
  pub lambda_spawns: Bool,
  pub argument_lambda: Bool,
  pub task_serial: Int, // the task bodies numbered as they are met, the one at hand (0: no task), and the capabilities lent to tasks
  pub current_task: Int,
  pub lent: List[Lent],
}

/// A name a `frozen` block binds: it can't leave the block.
pub type FrozenName = { pub binder: Int, pub scopes: Int }

/// A capability lent to a task: its binder, the task, and the scopes open where the task took it.
pub type Lent = { pub binder: Int, pub task: Int, pub scopes: Int }

/// A variable whose value is given up once (SPEC.md 9.3, 10.7): one with the duty to close it, or an `Owned` one. `gone` is the byte offset where it was closed, moved or given to a task.
pub type Linear = {
  pub binder: Int,
  pub name: String,
  pub duty: Bool,
  pub gone: Option[Int],
  pub loops: Int,
  pub local: Int,
}

/// The names a module sees (SPEC.md 5.3): its own, its imports', and core's.
pub type ModuleScope = {
  pub path: ModulePath,
  pub own: Dict[String, Entry],
  pub imported: Dict[String, ImportedEntry],
  pub aliases: Dict[String, ModuleAlias],
  pub prelude: Dict[String, Entry],
  pub law_: List[Int],
  pub used_names: List[
    String,
  ] = [], // the names brought in by imports that were used
  pub reached: List[
    (ModulePath, Int),
  ] = [], // the modules a name before a `.` reached, each with where it was written
}

/// A name an import brings in, and the import it came from.
pub type ImportedEntry = { pub entry: Entry, pub source: Int }

/// A module an import names, and the import it came from; `source` is -1 for
/// a module of core, which needs no import.
pub type ModuleAlias = { pub module: ModulePath, pub source: Int }

/// A type parameter in scope, at its index among the definition's.
pub type GenericBinder = {
  pub name: String,
  pub binder: Int,
  pub bounds: List[world.Bound],
}

/// A local variable in scope. `declared` is its type here, narrowed or not;
/// `original` the type it was bound with. A `narrowing` entry repeats an
/// earlier binder with a narrower type.
pub type LocalBinding = {
  pub name: String,
  pub binder: Int,
  pub type_: Type,
  pub original: Type,
  pub mutable: Bool,
  pub capability: Bool,
  pub depth: Int,
  pub narrowing: Bool,
  pub task: Int, // how many task bodies and how many `scope` blocks enclosed the binder
  pub scopes: Int,
}

/// An integer literal whose type was not known where it stood: checked once
/// it is.
pub type PendingLiteral = {
  pub position: Int,
  pub type_: Type,
  pub value: tree.LiteralNumber,
  pub negative: Bool,
}

/// An operator whose operands were all integer literals of a type not known
/// yet: its impl is found once it is.
pub type DeferredOperator = {
  pub position: Int,
  pub method: builtin_keys.OperatorMethod,
  pub operand: Type,
  pub operands: Int,
}

/// What a test tells of a variable: its narrower type.
pub type Fact = { pub binder: Int, pub narrowed: Type }

/// What an operator left for later turned out to call.
pub type SettledTarget = { pub definition: Key, pub parameters: List[Key] }

/// A type argument of a call and a bound of its type parameter.
pub type Obligation = {
  pub position: Int,
  pub type_: Type,
  pub bound: world.Bound,
  pub callee: String,
}

/// A pattern node and its index.
pub type MadePattern = { pub pattern: Pattern, pub index: Int }

pub fn new_state(
  world_: World,
  core: CoreKeys,
  module_scope: ModuleScope,
) -> State {
  State {
    world: world_,
    core,
    module_scope,
    problems: [],
    expressions: true,
    scratch: false,
    next_id: 1,
    names: Dict {},
    local_names: Dict {},
    docs: Dict {},
    comments: Dict {},
    definition: 1,
    next_node: 0,
    slots: [],
    slot_positions: [],
    solver: empty_solver(),
    generics: [],
    self_generic: false,
    self_type: None,
    in_trait: None,
    locals: [],
    lambda_depth: 0,
    loops: 0,
    result: None,
    it_type: None,
    result_names: [],
    literals: [],
    deferred: [],
    exit_facts: [],
    capability_type: false,
    targets: [],
    slots_checked: 0,
    member_owner: Dict {},
    uncovered: [],
    obligations: [],
    used_capabilities: [],
    in_test: false,
    in_contract: false,
    self_as_it: false,
    used_fields: [],
    scopes: 0,
    task_depth: 0,
    loops_around_task: 0,
    arenas: 0,
    frozen_names: [],
    linear: [],
    lambda_scopes: 0,
    lambda_spawns: false,
    argument_lambda: false,
    task_serial: 0,
    current_task: 0,
    lent: [],
  }
}

/// Starts a definition: no node, no local, no type variable yet.
pub fn begin_definition(mut state: State, id: Id) {
  mut state.definition = id
  mut state.next_node = 0
  mut state.slots = []
  mut state.slot_positions = []
  mut state.solver = empty_solver()
  mut state.generics = []
  mut state.self_generic = false
  mut state.self_type = None
  mut state.in_trait = None
  mut state.locals = []
  mut state.lambda_depth = 0
  mut state.loops = 0
  mut state.result = None
  mut state.it_type = None
  mut state.result_names = []
  mut state.literals = []
  mut state.deferred = []
  mut state.exit_facts = []
  mut state.capability_type = false
  mut state.targets = []
  mut state.slots_checked = 0
  mut state.obligations = []
  mut state.used_capabilities = []
  mut state.in_test = false
  mut state.in_contract = false
  mut state.self_as_it = false
  mut state.used_fields = []
  mut state.scopes = 0
  mut state.task_depth = 0
  mut state.loops_around_task = 0
  mut state.arenas = 0
  mut state.frozen_names = []
  mut state.linear = []
  mut state.lambda_scopes = 0
  mut state.lambda_spawns = false
  mut state.argument_lambda = false
  mut state.task_serial = 0
  mut state.current_task = 0
  mut state.lent = []
}

/// Reports something the language has and this compiler does not build yet.
pub fn not_built(mut state: State, position: Int, what: String) {
  report(mut state, position, message: f"{what}: not built yet")
}

/// Reports a problem at a byte offset of the module's text.
pub fn report(mut state: State, position: Int, message: String) {
  value := Problem { module: state.module_scope.path, position, message }
  mut state.problems.push(value)
}

/// Draws the next id of the module and gives it its name.
pub fn draw_id(mut state: State, name: String) -> Id {
  drawn := state.next_id
  mut state.next_id = drawn + 1
  id := if drawn > 0 && drawn < 2147483648 {
    drawn
  } else {
    1
  }
  if name != "" {
    mut state.names.insert(key: id, value: name)
  }
  id
}

/// Makes a pattern node of a type.
pub fn make_pattern(
  mut state: State,
  position: Int,
  declared: Type,
  form: PatternForm,
) -> MadePattern {
  index := count_node(mut state)
  MadePattern {
    pattern: Pattern { type_: slot(mut state, position, declared), form },
    index,
  }
}

/// The index of a node that holds no type, as it is made.
pub fn count_node(mut _state: State) -> Int {
  index := _state.next_node
  mut _state.next_node = index + 1
  index
}

/// The place of a node's type until the definition is settled: an atom whose
/// id is the slot's number plus one. No stored type is an atom alone, so
/// `settle` tells it from a type.
fn slot(mut state: State, position: Int, declared: Type) -> Option[Expression] {
  number := state.slots.len() + 1
  mut state.slots.push(declared)
  mut state.slot_positions.push(position)
  id := if number > 0 && number < 4294967296 {
    number
  } else {
    1
  }
  Expression { type_: None, form: Atom { id } }
}

/// Records the name of the node at `index`: a binder with no id, or a hole.
pub fn name_node(mut state: State, index: Int, name: String) {
  if !state.scratch && index >= 0 && index < 4294967296 {
    value := NodeKey { definition: state.definition, node: index }
    mut state.local_names.insert(key: value, value: name)
  }
}

/// Records the `///` lines of the node at `index`.
pub fn document(mut state: State, index: Int, doc: List[String]) {
  if !state.scratch && doc.len() > 0 && index >= 0 && index < 4294967296 {
    value := NodeKey { definition: state.definition, node: index }
    mut state.docs.insert(key: value, value: doc)
  }
}

/// Records the `//` lines of the node at `index`.
pub fn comment(mut state: State, index: Int, lines: List[String]) {
  if !state.scratch && lines.len() > 0 && index >= 0 && index < 4294967296 {
    value := NodeKey { definition: state.definition, node: index }
    mut state.comments.insert(key: value, value: lines)
  }
}

/// A new type variable.
pub fn variable(mut _state: State) -> Type {
  fresh(solver: mut _state.solver, integer: false)
}

/// Brings a local variable into scope. Refused when the name is already a
/// local or an import (SPEC.md 5.3, no shadowing), or isn't in `snake_case`.
pub fn bind_local(
  mut state: State,
  position: Int,
  name: String,
  binder: Int,
  declared: Type,
  mutable, capability: Bool,
) {
  if is_written_name(name) {
    if find_local(state, name) is Some(_) {
      report(
        mut state,
        position,
        message: f"`{name}` is already a variable here; a new variable can't take its name",
      )
    } else if state.module_scope.imported.contains(name)
      || is_import_alias(state, name) {
      report(
        mut state,
        position,
        message: f"`{name}` is already an import of this module; a variable can't take its name",
      )
    }
    if !is_snake_case(name) {
      report(
        mut state,
        position,
        message: f"a variable is named in snake_case: `{to_snake_case(name)}`",
      )
    }
  }
  value := LocalBinding {
    name,
    binder,
    type_: declared,
    original: declared,
    mutable,
    capability,
    depth: state.lambda_depth,
    narrowing: false,
    task: state.task_depth,
    scopes: state.scopes,
  }
  mut state.locals.push(value)
}

/// Whether a name was written in the text: a binder a sugar introduces starts
/// with a digit, which no written name does.
pub fn is_written_name(_name: String) -> Bool {
  if _name.byte_len() == 0 {
    return false
  }
  first := Int(_name.byte_at(0))
  !(first >= 48 && first <= 57)
}

/// The local variable a name refers to: the innermost binding of that name.
pub fn find_local(state: State, name: String) -> Option[LocalBinding] {
  mut index := state.locals.len() - 1
  while index >= 0 {
    match state.locals.get(index) {
      Some(binding) => if binding.name == name {
        return binding
      },
      None => (),
    }
    index -= 1
  }
  None
}

fn is_import_alias(state: State, name: String) -> Bool {
  match state.module_scope.aliases.get(name) {
    Some(alias) => alias.source >= 0,
    None => false,
  }
}

/// SPEC.md 5.6: `[a-z_][a-z0-9_]*`.
pub fn is_snake_case(_name: String) -> Bool {
  if _name.byte_len() == 0 {
    return false
  }
  mut index := 0
  while index < _name.byte_len() {
    byte := Int(_name.byte_at(index))
    if !(is_lower(byte) || byte == 95 || index > 0 && is_digit_byte(byte)) {
      return false
    }
    index += 1
  }
  true
}

fn is_lower(_byte: Int) -> Bool {
  _byte >= 97 && _byte <= 122
}

fn is_digit_byte(_byte: Int) -> Bool {
  _byte >= 48 && _byte <= 57
}

/// The `snake_case` name closest to a name.
pub fn to_snake_case(_name: String) -> String {
  mut text := ""
  mut index := 0
  while index < _name.byte_len() {
    byte := Int(_name.byte_at(index))
    if is_upper(byte) {
      if index > 0 {
        text += "_"
      }
      text += String.from_code_point(byte + 32) or ""
    } else if is_lower(byte) || is_digit_byte(byte) || byte == 95 {
      text += String.from_code_point(byte) or ""
    }
    index += 1
  }
  if text == "" {
    "name"
  } else {
    text
  }
}

fn is_upper(_byte: Int) -> Bool {
  _byte >= 65 && _byte <= 90
}

/// Gives a variable a narrower type from here to where the scope is cut back.
pub fn narrow(mut state: State, fact: Fact) {
  mut index := state.locals.len() - 1
  while index >= 0 {
    match state.locals.get(index) {
      Some(binding) => if binding.binder == fact.binder {
        mut state.locals.push(
          LocalBinding { ...binding, type_: fact.narrowed, narrowing: true },
        )
        return
      },
      None => (),
    }
    index -= 1
  }
}

/// Ends every narrowing of a variable: an assignment to it was met (SPEC.md
/// 6.5).
pub fn end_narrowing(mut state: State, binder: Int) {
  mut changed: List[LocalBinding] = []
  for binding in state.locals {
    if binding.binder == binder {
      mut changed.push(LocalBinding { ...binding, type_: binding.original })
    } else {
      mut changed.push(binding)
    }
  }
  mut state.locals = changed
}

/// Cuts the scope back to its first `count` locals.
pub fn leave_scope(mut state: State, count: Int) {
  mut state.locals = state.locals.take(count)
}

/// Reports a type, trait, member or type parameter whose name isn't in
/// `UpperCamel`. Core alone may declare a lowercase type: its machine types.
pub fn require_upper_camel(
  mut state: State,
  position: Int,
  what, name: String,
) {
  if !is_upper_camel(name)
    && !(state.module_scope.path.package == "core" && is_snake_case(name)) {
    report(
      mut state,
      position,
      message: f"{what} is named in UpperCamel: `{to_upper_camel(name)}`",
    )
  }
}

/// SPEC.md 5.6: `[A-Z][A-Za-z0-9]*`.
pub fn is_upper_camel(_name: String) -> Bool {
  if _name.byte_len() == 0 {
    return false
  }
  mut index := 0
  while index < _name.byte_len() {
    byte := Int(_name.byte_at(index))
    if index == 0 && !is_upper(byte) {
      return false
    }
    if !(is_lower(byte) || is_upper(byte) || is_digit_byte(byte)) {
      return false
    }
    index += 1
  }
  true
}

/// The `UpperCamel` name closest to a name.
pub fn to_upper_camel(_name: String) -> String {
  mut text := ""
  mut raise := true
  mut index := 0
  while index < _name.byte_len() {
    byte := Int(_name.byte_at(index))
    if byte == 95 {
      raise = true
    } else if is_lower(byte) && raise {
      text += String.from_code_point(byte - 32) or ""
      raise = false
    } else if is_lower(byte)
      || is_upper(byte)
      || is_digit_byte(byte) && text != "" {
      text += String.from_code_point(byte) or ""
      raise = false
    }
    index += 1
  }
  if text == "" {
    "Name"
  } else {
    text
  }
}

/// Reports a function, method, parameter, field or test whose name isn't in
/// `snake_case`.
pub fn require_snake_case(mut state: State, position: Int, what, name: String) {
  if !is_snake_case(name) {
    report(
      mut state,
      position,
      message: f"{what} is named in snake_case: `{to_snake_case(name)}`",
    )
  }
}

/// What a bare name refers to among the module's definitions, its imports and
/// core's names, in that order; the import that brought it is counted as
/// used.
pub fn find_global(mut state: State, name: String) -> Option[Entry] {
  match state.module_scope.own.get(name) {
    Some(entry) => return entry,
    None => (),
  }
  match state.module_scope.imported.get(name) {
    Some(imported) => {
      mut state.module_scope.law_.push(imported.source)
      if !state.module_scope.used_names.contains(name) {
        mut state.module_scope.used_names.push(name)
      }
      return imported.entry
    },
    None => (),
  }
  state.module_scope.prelude.get(name)
}

/// The module a name before a `.` refers to; its import is counted as used.
pub fn find_module(mut state: State, name: String) -> Option[ModulePath] {
  match state.module_scope.aliases.get(name) {
    Some(alias) => {
      if alias.source >= 0 {
        mut state.module_scope.law_.push(alias.source)
        if !state.module_scope.used_names.contains(name) {
          mut state.module_scope.used_names.push(name)
        }
      }
      alias.module
    },
    None => None,
  }
}

/// The `pub` definition `name` of another module, or any definition of this
/// one.
pub fn find_in_module(
  mut state: State,
  position: Int,
  module: ModulePath,
  name: String,
) -> Option[Entry] {
  if module == state.module_scope.path {
    return state.module_scope.own.get(name)
  }
  match state.world.module_names.get(module) {
    Some(names) => match names.get(name) {
      Some(entry) => if entry.public {
        entry
      } else {
        report(
          mut state,
          position,
          message: f"`{name}` is private to module `{world.module_text(module)}`",
        )
        None
      },
      None => None,
    },
    None => None,
  }
}

/// A type as a message writes it.
pub fn show(state: State, declared: Type) -> String {
  types.type_text(
    world: state.world,
    generics: generic_names(state),
    declared: types.settled(solver: state.solver, declared),
  )
}

/// The names of the type parameters in scope, for messages.
pub fn generic_names(_state: State) -> List[String] {
  mut names: List[String] = []
  for generic in _state.generics {
    mut names.push(generic.name)
  }
  names
}

/// The one node of a type that is an integer literal's, not found yet: a
/// `Global` whose key is in the deferred module and names the slot that holds
/// the type. A machine integer type is always one `Global`, so the node count
/// is right, and `settle` puts the type's key in.
pub fn deferred_type(
  mut state: State,
  position: Int,
  kind, declared: Type,
) -> Expression {
  mut state.slots.push(declared)
  mut state.slot_positions.push(position)
  number := state.slots.len()
  id := if number > 0 && number < 4294967296 {
    number
  } else {
    1
  }
  make(
    mut state,
    position,
    declared: kind,
    form: Global { key: Key { module: deferred_module(), id } },
  )
}

/// Makes an expression node of a type.
pub fn make(
  mut state: State,
  position: Int,
  declared: Type,
  form: ExpressionForm,
) -> Expression {
  mut state.next_node += 1
  Expression { type_: slot(mut state, position, declared), form }
}

/// The module that stands for a call whose target is found when the
/// definition is settled.
pub fn deferred_module() -> ModulePath {
  ModulePath { package: "", path: ["deferred"] }
}

/// Whether the rule on underscores is enforced: a leading `_` marks a positional parameter and nothing else, so a field or a local that has one is refused. Off until the tree's own fields are renamed (`_type` to `type_`): it would refuse today's sources.
pub fn underscore_rule_is_on() -> Bool {
  false
}

/// Reports a field or a local variable named with a leading `_`, when the rule is on. A trailing `_` escapes a keyword and means nothing else.
pub fn require_no_leading_underscore(
  mut state: State,
  position: Int,
  what, name: String,
) {
  if underscore_rule_is_on()
    && name.byte_len() > 1
    && Int(name.byte_at(0)) == 95 {
    report(
      mut state,
      position,
      message: f"{what} is named with a leading `_`, which marks a positional parameter and nothing else: `{name.slice(from: 1, to: name.byte_len())}`, or `{name.slice(from: 1, to: name.byte_len())}_` when that is a keyword",
    )
  }
}
