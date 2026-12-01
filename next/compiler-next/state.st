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

use program.{Problem}

use world.{World, Type, Entry}

use builtin_keys.{CoreKeys}

use types.{Solver, empty_solver, fresh}

pub type State = {
  pub world: World,
  pub core: CoreKeys,
  pub module_scope: ModuleScope,
  pub problems: List[Problem],
  // false while the interfaces are read a first time, for their types alone
  pub expressions: Bool,
  // true while a type is elaborated only for its meaning: no name or comment is recorded
  pub scratch: Bool,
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
  // true while a `cap` parameter's type is read: a trait may be named there
  pub capability_type: Bool,
  pub targets: List[Option[SettledTarget]],
  pub slots_checked: Int,
  pub member_owner: Dict[Id, Id],
  // the byte offsets of the matches found not to cover their subject
  pub uncovered: List[Int],
  // the bounds a call's type arguments must meet, checked once they are found
  pub obligations: List[Obligation],
  // the binders of the capabilities used so far
  pub used_capabilities: List[Int],
  pub in_test: Bool,
  // true in a contract or a law, where ghost state is read
  pub in_contract: Bool,
  // true where `self` is the value a trait's rule or an impl's ghost value is about: an `It` node
  pub self_as_it: Bool,
  pub used_fields: List[String],
  // the `scope` blocks, task bodies and arenas open around the code at hand
  pub scopes: Int,
  pub task_depth: Int,
  // the loops open around the innermost task's body, where it was spawned
  pub loops_around_task: Int,
  pub arenas: Int,
  // the names `frozen … as name` binds, each with the scopes open where it was bound
  pub frozen_names: List[FrozenName],
  // the values that are closed or moved once: what each path does with them is followed
  pub linear: List[Linear],
  // the scopes open where the innermost lambda starts, whether a task was spawned in its body into a scope around it, and whether the lambda at hand is an argument of a call
  pub lambda_scopes: Int,
  pub lambda_spawns: Bool,
  pub argument_lambda: Bool,
  // the task bodies numbered as they are met, the one at hand (0: no task), and the capabilities lent to tasks
  pub task_serial: Int,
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
  pub _law: List[Int],
  // the names brought in by imports that were used
  pub used_names: List[String] = [],
  // the modules a name before a `.` reached, each with where it was written
  pub reached: List[(ModulePath, Int)] = [],
}

/// A name an import brings in, and the import it came from.
pub type ImportedEntry = { pub entry: Entry, pub source: Int }

/// A module an import names, and the import it came from; `source` is -1 for
/// a module of core, which needs no import.
pub type ModuleAlias = { pub module: ModulePath, pub source: Int }

/// A type parameter in scope, at its index among the definition's.
pub type GenericBinder = { pub name: String, pub binder: Int, pub bounds: List[world.Bound] }

/// A local variable in scope. `declared` is its type here, narrowed or not;
/// `original` the type it was bound with. A `narrowing` entry repeats an
/// earlier binder with a narrower type.
pub type LocalBinding = {
  pub name: String,
  pub binder: Int,
  pub _type: Type,
  pub original: Type,
  pub mutable: Bool,
  pub capability: Bool,
  pub depth: Int,
  pub narrowing: Bool,
  // how many task bodies and how many `scope` blocks enclosed the binder
  pub task: Int,
  pub scopes: Int,
}

/// An integer literal whose type was not known where it stood: checked once
/// it is.
pub type PendingLiteral = {
  pub position: Int,
  pub _type: Type,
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
  pub _type: Type,
  pub bound: world.Bound,
  pub callee: String,
}

/// A pattern node and its index.
pub type MadePattern = { pub pattern: Pattern, pub index: Int }

pub fn new_state(_world: World, _core: CoreKeys, _module_scope: ModuleScope) -> State {
  State {
    world: _world,
    core: _core,
    module_scope: _module_scope,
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
pub fn begin_definition(mut _state: State, _id: Id) {
  mut _state.definition = _id
  mut _state.next_node = 0
  mut _state.slots = []
  mut _state.slot_positions = []
  mut _state.solver = empty_solver()
  mut _state.generics = []
  mut _state.self_generic = false
  mut _state.self_type = None
  mut _state.in_trait = None
  mut _state.locals = []
  mut _state.lambda_depth = 0
  mut _state.loops = 0
  mut _state.result = None
  mut _state.it_type = None
  mut _state.result_names = []
  mut _state.literals = []
  mut _state.deferred = []
  mut _state.exit_facts = []
  mut _state.capability_type = false
  mut _state.targets = []
  mut _state.slots_checked = 0
  mut _state.obligations = []
  mut _state.used_capabilities = []
  mut _state.in_test = false
  mut _state.in_contract = false
  mut _state.self_as_it = false
  mut _state.used_fields = []
  mut _state.scopes = 0
  mut _state.task_depth = 0
  mut _state.loops_around_task = 0
  mut _state.arenas = 0
  mut _state.frozen_names = []
  mut _state.linear = []
  mut _state.lambda_scopes = 0
  mut _state.lambda_spawns = false
  mut _state.argument_lambda = false
  mut _state.task_serial = 0
  mut _state.current_task = 0
  mut _state.lent = []
}

/// Reports something the language has and this compiler does not build yet.
pub fn not_built(mut _state: State, _position: Int, _what: String) {
  report(mut _state, _position, f"{_what}: not built yet")
}

/// Reports a problem at a byte offset of the module's text.
pub fn report(mut _state: State, _position: Int, _message: String) {
  value := Problem { module: _state.module_scope.path, position: _position, message: _message }
  mut _state.problems.push(
    value,
  )
}

/// Draws the next id of the module and gives it its name.
pub fn draw_id(mut _state: State, _name: String) -> Id {
  drawn := _state.next_id
  mut _state.next_id = drawn + 1
  id := if drawn > 0 && drawn < 2147483648 {
    drawn
  } else {
    1
  }
  if _name != "" {
    mut _state.names.insert(id, _name)
  }
  id
}

/// Makes a pattern node of a type.
pub fn make_pattern(
  mut _state: State,
  _position: Int,
  _declared: Type,
  _form: PatternForm,
) -> MadePattern {
  index := count_node(mut _state)
  MadePattern {
    pattern: Pattern { _type: slot(mut _state, _position, _declared), form: _form },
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
fn slot(mut _state: State, _position: Int, _declared: Type) -> Option[Expression] {
  number := len(_state.slots) + 1
  mut _state.slots.push(_declared)
  mut _state.slot_positions.push(_position)
  id := if number > 0 && number < 4294967296 {
    number
  } else {
    1
  }
  Expression { _type: None, form: Atom { id } }
}

/// Records the name of the node at `index`: a binder with no id, or a hole.
pub fn name_node(mut _state: State, _index: Int, _name: String) {
  if !_state.scratch && _index >= 0 && _index < 4294967296 {
    value := NodeKey { definition: _state.definition, node: _index }
    mut _state.local_names.insert(
      value,
      _name,
    )
  }
}

/// Records the `///` lines of the node at `index`.
pub fn document(mut _state: State, _index: Int, _doc: List[String]) {
  if !_state.scratch && len(_doc) > 0 && _index >= 0 && _index < 4294967296 {
    value := NodeKey { definition: _state.definition, node: _index }
    mut _state.docs.insert(
      value,
      _doc,
    )
  }
}

/// Records the `//` lines of the node at `index`.
pub fn comment(mut _state: State, _index: Int, _lines: List[String]) {
  if !_state.scratch
    && len(_lines) > 0
    && _index >= 0
    && _index < 4294967296 {
    value := NodeKey { definition: _state.definition, node: _index }
    mut _state.comments.insert(
      value,
      _lines,
    )
  }
}

/// A new type variable.
pub fn variable(mut _state: State) -> Type {
  fresh(mut _state.solver, false)
}

/// Brings a local variable into scope. Refused when the name is already a
/// local or an import (SPEC.md 5.3, no shadowing), or isn't in `snake_case`.
pub fn bind_local(
  mut _state: State,
  _position: Int,
  _name: String,
  _binder: Int,
  _declared: Type,
  _mutable: Bool,
  _capability: Bool,
) {
  if is_written_name(_name) {
    if find_local(_state, _name) is Some(_) {
      report(
        mut _state,
        _position,
        f"`{_name}` is already a variable here; a new variable can't take its name",
      )
    } else if _state.module_scope.imported.contains(_name)
      || is_import_alias(_state, _name) {
      report(
        mut _state,
        _position,
        f"`{_name}` is already an import of this module; a variable can't take its name",
      )
    }
    if !is_snake_case(_name) {
      report(
        mut _state,
        _position,
        f"a variable is named in snake_case: `{to_snake_case(_name)}`",
      )
    }
  }
  value := LocalBinding {
      name: _name,
      binder: _binder,
      _type: _declared,
      original: _declared,
      mutable: _mutable,
      capability: _capability,
      depth: _state.lambda_depth,
      narrowing: false,
      task: _state.task_depth,
      scopes: _state.scopes,
    }
  mut _state.locals.push(
    value,
  )
}

/// Whether a name was written in the text: a binder a sugar introduces starts
/// with a digit, which no written name does.
pub fn is_written_name(_name: String) -> Bool {
  if byte_len(_name) == 0 {
    return false
  }
  first := Int(byte_at(_name, 0))
  !(first >= 48 && first <= 57)
}

/// The local variable a name refers to: the innermost binding of that name.
pub fn find_local(_state: State, _name: String) -> Option[LocalBinding] {
  mut index := len(_state.locals) - 1
  while index >= 0 {
    match get(_state.locals, index) {
      Some(binding) => if binding.name == _name {
        return binding
      },
      None => (),
    }
    index -= 1
  }
  None
}

fn is_import_alias(_state: State, _name: String) -> Bool {
  match _state.module_scope.aliases.get(_name) {
    Some(alias) => alias.source >= 0,
    None => false,
  }
}

/// SPEC.md 5.6: `[a-z_][a-z0-9_]*`.
pub fn is_snake_case(_name: String) -> Bool {
  if byte_len(_name) == 0 {
    return false
  }
  mut index := 0
  while index < byte_len(_name) {
    byte := Int(byte_at(_name, index))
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
  while index < byte_len(_name) {
    byte := Int(byte_at(_name, index))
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
pub fn narrow(mut _state: State, _fact: Fact) {
  mut index := len(_state.locals) - 1
  while index >= 0 {
    match get(_state.locals, index) {
      Some(binding) => if binding.binder == _fact.binder {
        mut _state.locals.push(
          LocalBinding {
            ...binding,
            _type: _fact.narrowed,
            narrowing: true,
          },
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
pub fn end_narrowing(mut _state: State, _binder: Int) {
  mut changed: List[LocalBinding] = []
  for binding in _state.locals {
    if binding.binder == _binder {
      mut changed.push(
        LocalBinding { ...binding, _type: binding.original },
      )
    } else {
      mut changed.push(binding)
    }
  }
  mut _state.locals = changed
}

/// Cuts the scope back to its first `count` locals.
pub fn leave_scope(mut _state: State, _count: Int) {
  mut _state.locals = take(_state.locals, _count)
}

/// Reports a type, trait, member or type parameter whose name isn't in
/// `UpperCamel`. Core alone may declare a lowercase type: its machine types.
pub fn require_upper_camel(
  mut _state: State,
  _position: Int,
  _what: String,
  _name: String,
) {
  if !is_upper_camel(_name)
    && !(_state.module_scope.path.package == "core" && is_snake_case(_name)) {
    report(
      mut _state,
      _position,
      f"{_what} is named in UpperCamel: `{to_upper_camel(_name)}`",
    )
  }
}

/// SPEC.md 5.6: `[A-Z][A-Za-z0-9]*`.
pub fn is_upper_camel(_name: String) -> Bool {
  if byte_len(_name) == 0 {
    return false
  }
  mut index := 0
  while index < byte_len(_name) {
    byte := Int(byte_at(_name, index))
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
  while index < byte_len(_name) {
    byte := Int(byte_at(_name, index))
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
pub fn require_snake_case(
  mut _state: State,
  _position: Int,
  _what: String,
  _name: String,
) {
  if !is_snake_case(_name) {
    report(
      mut _state,
      _position,
      f"{_what} is named in snake_case: `{to_snake_case(_name)}`",
    )
  }
}

/// What a bare name refers to among the module's definitions, its imports and
/// core's names, in that order; the import that brought it is counted as
/// used.
pub fn find_global(mut _state: State, _name: String) -> Option[Entry] {
  match _state.module_scope.own.get(_name) {
    Some(entry) => return entry,
    None => (),
  }
  match _state.module_scope.imported.get(_name) {
    Some(imported) => {
      mut _state.module_scope._law.push(imported.source)
      if !contains(_state.module_scope.used_names, _name) {
        mut _state.module_scope.used_names.push(_name)
      }
      return imported.entry
    },
    None => (),
  }
  _state.module_scope.prelude.get(_name)
}

/// The module a name before a `.` refers to; its import is counted as used.
pub fn find_module(mut _state: State, _name: String) -> Option[ModulePath] {
  match _state.module_scope.aliases.get(_name) {
    Some(alias) => {
      if alias.source >= 0 {
        mut _state.module_scope._law.push(alias.source)
        if !contains(_state.module_scope.used_names, _name) {
          mut _state.module_scope.used_names.push(_name)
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
  mut _state: State,
  _position: Int,
  _module: ModulePath,
  _name: String,
) -> Option[Entry] {
  if _module == _state.module_scope.path {
    return _state.module_scope.own.get(_name)
  }
  match _state.world.module_names.get(_module) {
    Some(names) => match names.get(_name) {
      Some(entry) => if entry.public {
        entry
      } else {
        report(
          mut _state,
          _position,
          f"`{_name}` is private to module `{world.module_text(_module)}`",
        )
        None
      },
      None => None,
    },
    None => None,
  }
}

/// A type as a message writes it.
pub fn show(_state: State, _declared: Type) -> String {
  types.type_text(
    _state.world,
    generic_names(_state),
    types.settled(_state.solver, _declared),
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
  mut _state: State,
  _position: Int,
  _kind: Type,
  _declared: Type,
) -> Expression {
  mut _state.slots.push(_declared)
  mut _state.slot_positions.push(_position)
  number := len(_state.slots)
  id := if number > 0 && number < 4294967296 {
    number
  } else {
    1
  }
  make(
    mut _state,
    _position,
    _kind,
    Global { key: Key { module: deferred_module(), id } },
  )
}

/// Makes an expression node of a type.
pub fn make(
  mut _state: State,
  _position: Int,
  _declared: Type,
  _form: ExpressionForm,
) -> Expression {
  mut _state.next_node += 1
  Expression { _type: slot(mut _state, _position, _declared), form: _form }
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
pub fn require_no_leading_underscore(mut _state: State, _position: Int, _what: String, _name: String) {
  if underscore_rule_is_on() && byte_len(_name) > 1 && Int(byte_at(_name, 0)) == 95 {
    report(mut _state, _position, f"{_what} is named with a leading `_`, which marks a positional parameter and nothing else: `{slice(_name, 1, byte_len(_name))}`, or `{slice(_name, 1, byte_len(_name))}_` when that is a keyword")
  }
}
