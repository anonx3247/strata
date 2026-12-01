//! Lowering: a program of stored packages to the mid-level IR. Each function is compiled for the types it is used with; every value is a word; a record, a tuple and a member with contents are blocks whose first word is a tag; an atom is its tag.

use tree.{
  Module, ModulePath, Key, Id, Definition, Expression, Parameter, Argument, FieldValue,
  Statement, Pattern, FieldPattern, Arm, Target,   TypeDefinition, Constant,
  Integer, Text, Local, Global, Call, Lambda, Construct, RecordLiteral, Tuple, ListLiteral,
  FieldAccess, TupleElement, Block, If, Match, Return, Break, Continue, And, Or, Implies, Iff, Not, Is, It, SelfValue, Move, Comptime,
  Scope, Spawn, Await, Select, Race, Arena, Frozen, SelectArm, RaceArm,
  RecordType, TupleType, SumType, Named, Atom, FunctionType, Hole, Refinement, TypeApplication,
  Static, Value, Bound, Dynamic, Small, Large, Mutable, SelfType, Impl, Trait,
  Bind, Assign, While, For, Assert, Evaluate,
  Wildcard, Binding, LiteralPattern, NamedPattern, RecordPattern, TuplePattern, TypeTest, Alternatives, ListPattern,
  Requires, Ensures, Test, NodeKey, Old, Mock, DoesNothing,
}
use program.{Package, Problem}
use walk.{Node, size, children, ExpressionNode, PatternNode, StatementNode, ParameterNode}
use mir.{
  Program, Routine, ForeignFunction, ValueType, Kind, Plain, Counted, Word, Bit, well_formed,
  TextAddress, FunctionAddress, WordArithmetic, Compare, BitWord, Load, Store, Replace, PartAddress, ReadSlot, WriteSlot, SwapSlot, SlotAddress,
  Same, Take, Unique, CallNamed, CallAddress, Retain, Release,
  WrappingAdd, AndBits, Equal, LessSigned, LessOrEqualSigned, LessUnsigned,
  Jump, Branch, ReturnValue, Unreachable,
}
use mir_builder.{Builder, new_builder, emit, word, effect, constant, truth, new_block, new_slot, end_block, finish, set_kind}
use count.{counted_program}
use lower_index.{
  Index, Home, FunctionEntry, PrimitiveEntry, ForeignEntry, TraitMethodEntry, TypeEntry, MemberEntry, AtomEntry, ConstantEntry,
  build_index, module_text, key_text, tag_limit, head_key, core_key, entry_of, name_of,
}
use lower_layout.{FunctionLayout, Interface, PlacedType, interfaces, function_layouts, constant_value_start, impl_type_parameters, type_definition_parameters, type_value_start, field_types}
use lower_numbers.{RuntimeCall, SameWord, CheckedConversion, CheckedFromInt, integer_primitive, integer_kind, decimal_of_bytes}
use lower_types.{RecordField, unknown_type, unrefined, substituted, without_names, type_key, type_arguments, record_fields, field_offset, payload_type, tags_of, bind_type_parameters}

/// Where a variable's word is: in a slot of its own, or at the address a slot holds (a `mut` parameter).
type Variable =
  | SlotVariable { slot: Int }
  | AddressVariable { slot: Int }

/// The blocks a `continue` and a `break` of a loop go to.
type Loop = { continue_to: Int, break_to: Int, regions: Int }

/// A block of a routine that the code leaves by its end, a `return`, a `break` or a `continue`: a scope waits for its tasks, an arena copies out what leaves it and the outer variables it may have changed, a frozen region is freed. `slot` holds the runtime's handle.
type Region =
  | ScopeRegion { slot: Int }
  | ArenaRegion { slot: Int, changed: List[Int] }
  | FrozenRegion { slot: Int }

/// A routine being lowered: its builder, its variables by the node that binds each and the kind of each one's value, the loops around the code, the slot `it` reads (-1 with none) and the kind of its value, and where a `return` leaves its value and goes.
type Frame = {
  builder: Builder,
  variables: Dict[Int, Variable],
  kinds: Dict[Int, Kind],
  /// The nodes of the patterns that bound a variable, in the order they were lowered.
  bound: List[Int],
  loops: List[Loop],
  /// The scopes, arenas and frozen regions open around the code, the outermost first.
  regions: List[Region],
  /// The variables that can be given another value, by the nodes that bind them.
  changeable: List[Int],
  it_slot: Int,
  it_kind: Kind,
  result_slot: Int,
  exit_block: Int,
  /// The slot of each `old e` of the function's `ensures`, by the first node of `e`: its value when the function was entered.
  olds: Dict[Int, Int],
}

type InstanceKind =
  | FunctionInstance
  | ConstantInstance
  /// The structural `==` of the type `subject`.
  | EqualInstance { subject: Expression }
  /// Whether a value is in a named refinement.
  | RefinementInstance
  /// The structural hash of the type `subject`.
  | HashInstance { subject: Expression }
  /// The structural text of the type `subject`.
  | TextInstance { subject: Expression, debug: Bool }
  /// `<` of the type `subject` as a function value's routine.
  | LessInstance { subject: Expression }
  /// `Debug.debug` of the type `subject` as a function value's routine.
  | ShowInstance { subject: Expression }
  /// A trait's method called on a trait value: the impl of the value's own type, found by its tag.
  | DynamicInstance { implemented: Key, method: String }
  /// The routine that takes one holder from a value of the type `subject`, and when none is left lets go of what its block holds and frees it.
  | ReleaseInstance { subject: Expression }
  /// The routine that gives a block held once with what a value of the type `subject` holds: the value itself, or a copy.
  | UniqueInstance { subject: Expression }
  /// The routine that copies a value of the type `subject` for another task: each block copied by the runtime, each counted word of it by its own type's routine.
  | CopyInstance { subject: Expression }

/// A routine to make: a function for type arguments, a constant, or a generated function.
type Instance = { name: String, home: Home, arguments: List[Expression], kind: InstanceKind }

/// A place whose new value a call left in a slot.
type WriteBack = { place: Expression, slot: Int }

/// The state of lowering a program, and of the definition being walked: its module, its id, the next node's index, and what its type parameters are.
type Lowering = {
  index: Index,
  routines: List[Routine],
  foreign: Dict[String, ForeignFunction],
  texts: List[String],
  requested: Set[String],
  pending: List[Instance],
  problems: List[Problem],
  module: ModulePath,
  source: Module,
  definition: Int,
  next: Int,
  bindings: Dict[Int, Expression],
  /// What `Self` is in the definition being walked.
  self_type: Expression,
  instance: String,
  lambdas: Int,
  /// The kind of the values of each type asked so far, by the type's key.
  kinds: Dict[String, Kind],
  /// Core's functions that are count operations, by key: `retain`, `release`, `held_once`, `owned_of`.
  count_operations: Dict[String, String],
  /// The type each generated release routine is of, by the routine's name.
  released: Dict[String, Expression],
}

fn report(mut _l: Lowering, _message: String) {
  mut _l.problems.push(Problem { module: _l.module, position: 0, message: "backend: " + _message + ", in " + _l.instance })
}

fn take(mut _l: Lowering) -> Int {
  index := _l.next
  mut _l.next = index + 1
  index
}

fn skip(mut _l: Lowering, _node: Node) {
  mut _l.next = _l.next + size(_node)
}

/// A type read in the definition being walked, with its type parameters put in and the names of refinements at its top replaced by what they refine.
fn concrete(_l: Lowering, _type: Expression?) -> Expression {
  match _type {
    Some(found) => if found.form is SelfType {
      _l.self_type
    } else {
      without_names(_l.index, substituted(_l.bindings, found))
    },
    None => unknown_type(),
  }
}

fn new_frame(_name: String, _parameters: Int) -> Frame {
  mut builder := new_builder(_name, _parameters)
  result_slot := new_slot(mut builder)
  exit_block := new_block(mut builder)
  Frame { builder, variables: Dict {}, kinds: Dict {}, bound: [], loops: [], regions: [], changeable: [], it_slot: -1, it_kind: Plain, result_slot, exit_block, olds: Dict {} }
}

/// Ends a routine whose value is `value`: every `return` and this end meet at the exit block.
fn finish_frame(mut _l: Lowering, mut _f: Frame, _value: Int) {
  slot := _f.result_slot
  exit := _f.exit_block
  effect(mut _f.builder, WriteSlot { slot, value: _value })
  end_block(mut _f.builder, Jump { block: exit }, exit)
}

fn return_frame(mut _l: Lowering, mut _f: Frame) {
  slot := _f.result_slot
  result := word(mut _f.builder, ReadSlot { slot })
  dead := new_block(mut _f.builder)
  end_block(mut _f.builder, ReturnValue { value: result }, dead)
  mut _l.routines.push(finish(_f.builder))
}

/// A call of a C function of the runtime, which takes and gives words.
fn foreign_call(mut _l: Lowering, mut _f: Frame, _symbol: String, _arguments: List[Int]) -> Int {
  if !_l.foreign.contains(_symbol) {
    mut parameters: List[ValueType] = []
    for _ in _arguments {
      mut parameters.push(Word)
    }
    mut _l.foreign.insert(_symbol, ForeignFunction { name: _symbol, parameters, result: Word })
  }
  word(mut _f.builder, CallNamed { function: _symbol, arguments: _arguments })
}

/// Says the program uses a C function of the runtime that takes `parameters` words.
fn declare_foreign(mut _l: Lowering, _symbol: String, _parameters: Int) {
  if !_l.foreign.contains(_symbol) {
    mut parameters: List[ValueType] = []
    for _ in 0.._parameters {
      mut parameters.push(Word)
    }
    mut _l.foreign.insert(_symbol, ForeignFunction { name: _symbol, parameters, result: Word })
  }
}

/// The kind of a value whose block holds no other value: a text, a large `Int`, a buffer of plain words.
fn leaf_kind(mut _l: Lowering) -> Kind {
  declare_foreign(mut _l, "strata_drop", 1)
  Counted { release: "strata_drop" }
}

/// The kind of a function value: its block names the routine that lets go of what it captured.
fn closure_kind(mut _l: Lowering) -> Kind {
  declare_foreign(mut _l, "strata_drop_closure", 1)
  Counted { release: "strata_drop_closure" }
}

/// The kind of the values of a type whose blocks the backend writes a release routine for.
fn released_kind(mut _l: Lowering, _type: Expression) -> Kind {
  release := request_generated(mut _l, "strata$release", _type, ReleaseInstance { subject: _type })
  if !_l.released.contains(release) {
    mut _l.released.insert(release, _type)
  }
  Counted { release }
}

/// The type `Buffer[T]` of core: the block a list keeps its items in.
fn buffer_type(_l: Lowering, _element: List[Expression]) -> Expression {
  match core_key(_l.index, "collections", "Buffer") {
    Some(key) => Expression { _type: None, form: TypeApplication { generic: Expression { _type: None, form: Global { key } }, arguments: _element } },
    None => unknown_type(),
  }
}

/// The kind of a sum's values: plain when every member is an atom.
fn sum_kind(mut _l: Lowering, _type: Expression) -> Kind {
  mut shapes: List[MemberShape] = []
  member_shapes(_l, _type, mut shapes)
  for shape in shapes {
    if shape.payload is Some {
      return released_kind(mut _l, _type)
    }
  }
  Plain
}

fn find_kind(mut _l: Lowering, _type: Expression) -> Kind {
  match _type.form {
    TupleType { elements } => {
      return if elements.len() == 0 {
        Plain
      } else {
        released_kind(mut _l, _type)
      }
    },
    FunctionType { .. } => {
      return closure_kind(mut _l)
    },
    RecordType { .. } => {
      return released_kind(mut _l, _type)
    },
    SumType { .. } => {
      return sum_kind(mut _l, _type)
    },
    _ => {},
  }
  key := match head_key(_type) {
    Some(found) => found,
    None => {
      return Plain
    },
  }
  match entry_of(_l.index, key) {
    Some(entry) => match entry {
      MemberEntry { .. } => released_kind(mut _l, _type),
      TypeEntry { definition, .. } => match definition.form {
        TypeDefinition { is_distinct, value, .. } => {
          if is_distinct {
            return released_kind(mut _l, _type)
          }
          match unrefined(value).form {
            Hole { .. } => {
              name := name_of(_l.index, key)
              if key.module.package == "core" && (name == "Int" || name == "String") {
                leaf_kind(mut _l)
              } else if key.module.package == "core" && (name == "Sender" || name == "Receiver" || name == "Reply") {
                declare_foreign(mut _l, "strata_resource_drop", 1)
                Counted { release: "strata_resource_drop" }
              } else {
                Plain
              }
            },
            RecordType { .. } => {
              if is_core(_l, _type, "collections", "Buffer") && !(kind_of(mut _l, type_arguments(_type).get(0) or unknown_type()) is Counted) {
                leaf_kind(mut _l)
              } else {
                released_kind(mut _l, _type)
              }
            },
            TupleType { .. } => released_kind(mut _l, _type),
            SumType { .. } => sum_kind(mut _l, _type),
            _ => {
              inner := payload_type(_l.index, _type, key) or unknown_type()
              kind_of(mut _l, inner)
            },
          }
        },
        _ => Plain,
      },
      _ => Plain,
    },
    None => if _l.index.impls.contains(key_text(key)) {
      released_kind(mut _l, _type)
    } else {
      Plain
    },
  }
}

/// The kind of the values of a type: plain for a machine integer, a sum of atoms and the empty tuple; counted for everything held in a block, with the routine that releases it. A type lowering could not find is plain: its values are only passed on.
fn kind_of(mut _l: Lowering, _given: Expression) -> Kind {
  _type := without_names(_l.index, _given)
  match _type.form {
    Hole { .. } => {
      return Plain
    },
    Local { .. } => {
      return Plain
    },
    _ => {},
  }
  key := type_key(_type)
  match _l.kinds.get(key) {
    Some(found) => {
      return found
    },
    None => {},
  }
  kind := find_kind(mut _l, _type)
  mut _l.kinds.insert(key, kind)
  kind
}

/// `kind_of` for a type as the definition being walked writes it.
fn kind_read(mut _l: Lowering, _type: Expression?) -> Kind {
  subject := concrete(_l, _type)
  kind_of(mut _l, subject)
}

/// `typed` for a type as the definition being walked writes it.
fn typed_read(mut _l: Lowering, mut _f: Frame, _value: Int, _type: Expression?) -> Int {
  subject := concrete(_l, _type)
  typed(mut _l, mut _f, _value, subject)
}

/// Says a value is of a type, for counting; the value.
fn typed(mut _l: Lowering, mut _f: Frame, _value: Int, _type: Expression) -> Int {
  kind := kind_of(mut _l, _type)
  set_kind(mut _f.builder, _value, kind)
  _value
}

fn text_address(mut _l: Lowering, mut _f: Frame, _text: String) -> Int {
  mut _l.texts.push(_text)
  word(mut _f.builder, TextAddress { text: _l.texts.len() - 1 })
}

/// Stops the program with a message. The open block goes on, unreachable.
fn panic(mut _l: Lowering, mut _f: Frame, _message: String) {
  message := text_address(mut _l, mut _f, _message)
  _ := foreign_call(mut _l, mut _f, "strata_panic", [message])
}

/// A new block of `words` words, zeroed.
fn allocate(mut _l: Lowering, mut _f: Frame, _words: Int) -> Int {
  count := constant(mut _f.builder, _words)
  foreign_call(mut _l, mut _f, "strata_allocate", [count])
}

/// A new block holding `tag`, then `values`: a value the routine holds.
fn make_block(mut _l: Lowering, mut _f: Frame, _tag: Int, _values: List[Int]) -> Int {
  block := allocate(mut _l, mut _f, _values.len() + 1)
  tag := constant(mut _f.builder, _tag)
  effect(mut _f.builder, Store { address: block, offset: 0, value: tag })
  mut offset := 1
  for value in _values {
    effect(mut _f.builder, Store { address: block, offset, value })
    offset += 1
  }
  word(mut _f.builder, Take { value: block })
}

/// The tag of a value of a sum: an atom's word, or the first word of a block.
fn tag_of(mut _f: Frame, _value: Int) -> Int {
  word(mut _f.builder, CallNamed { function: "strata$tag", arguments: [_value] })
}

/// The routine `strata$tag`.
fn tag_routine() -> Routine {
  mut b := new_builder("strata$tag", 1)
  limit := constant(mut b, tag_limit())
  small := emit(mut b, Bit, Compare { comparison: LessUnsigned, left: 0, right: limit })
  atom := new_block(mut b)
  block := new_block(mut b)
  end_block(mut b, Branch { condition: small, then: atom, otherwise: block }, atom)
  end_block(mut b, ReturnValue { value: 0 }, block)
  tag := word(mut b, Load { address: 0, offset: 0 })
  dead := new_block(mut b)
  end_block(mut b, ReturnValue { value: tag }, dead)
  finish(b)
}

fn read_variable(mut _f: Frame, _variable: Variable) -> Int {
  match _variable {
    SlotVariable { slot } => word(mut _f.builder, ReadSlot { slot }),
    AddressVariable { slot } => {
      address := word(mut _f.builder, ReadSlot { slot })
      word(mut _f.builder, Load { address, offset: 0 })
    },
  }
}

fn write_variable(mut _f: Frame, _variable: Variable, _value: Int) {
  match _variable {
    SlotVariable { slot } => effect(mut _f.builder, WriteSlot { slot, value: _value }),
    AddressVariable { slot } => {
      address := word(mut _f.builder, ReadSlot { slot })
      _ := word(mut _f.builder, Replace { address, offset: 0, value: _value })
    },
  }
}

fn variable_address(mut _f: Frame, _variable: Variable) -> Int {
  match _variable {
    SlotVariable { slot } => word(mut _f.builder, SlotAddress { slot }),
    AddressVariable { slot } => word(mut _f.builder, ReadSlot { slot }),
  }
}

/// The word of a small `Int`: the integer in the bits above the lowest, which is set.
fn int_constant(mut _f: Frame, _value: Int) -> Int {
  constant(mut _f.builder, _value * 2 + 1)
}

/// A value kept in a new slot, for use after the open block has changed.
fn kept(mut _f: Frame, _value: Int) -> Int {
  slot := new_slot(mut _f.builder)
  effect(mut _f.builder, WriteSlot { slot, value: _value })
  slot
}

fn read_slot(mut _f: Frame, _slot: Int) -> Int {
  word(mut _f.builder, ReadSlot { slot: _slot })
}

/// Goes on in a new block when `bit` holds, and to `fail` otherwise.
fn branch_or_fail(mut _f: Frame, _bit: Int, _fail: Int) {
  ok := new_block(mut _f.builder)
  end_block(mut _f.builder, Branch { condition: _bit, then: ok, otherwise: _fail }, ok)
}

/// Stops the program with `message` unless the word `value` is true.
fn check(mut _l: Lowering, mut _f: Frame, _value: Int, _message: String) {
  bit := truth(mut _f.builder, _value)
  ok := new_block(mut _f.builder)
  fail := new_block(mut _f.builder)
  end_block(mut _f.builder, Branch { condition: bit, then: ok, otherwise: fail }, fail)
  panic(mut _l, mut _f, _message)
  end_block(mut _f.builder, Unreachable, ok)
}

fn routine_name(_l: Lowering, _key: Key, _arguments: List[Expression]) -> String {
  base := f"{module_text(_key.module)}.{name_of(_l.index, _key)}#{_key.id}"
  if _arguments.len() == 0 {
    return base
  }
  mut parts: List[String] = []
  for argument in _arguments {
    mut parts.push(type_key(argument))
  }
  base + "<" + join(parts, ",") + ">"
}

/// Asks for a routine; its name.
fn request(mut _l: Lowering, _instance: Instance) -> String {
  if !_l.requested.contains(_instance.name) {
    mut _l.requested.insert(_instance.name)
    mut _l.pending.push(_instance)
  }
  _instance.name
}

fn request_function(mut _l: Lowering, _key: Key, _home: Home, _arguments: List[Expression]) -> String {
  name := routine_name(_l, _key, _arguments)
  request(mut _l, Instance { name, home: _home, arguments: _arguments, kind: FunctionInstance })
}

fn interface_at(_home: Home) -> Interface? {
  interfaces(_home.top).get(_home.method)
}

fn layout_at(_home: Home) -> FunctionLayout? {
  function_layouts(_home.top).get(_home.method)
}

/// The type arguments in the order of the callee's type parameters: what `found` holds for each, or the unknown type.
fn arguments_in_order(_nodes: List[Int], _found: Dict[Int, Expression]) -> List[Expression] {
  mut ordered: List[Expression] = []
  for node in _nodes {
    mut ordered.push(_found.get(node) or unknown_type())
  }
  ordered
}

/// The routine of a core function for type arguments, by the name core declares it with.
fn core_routine(mut _l: Lowering, _module: String, _name: String, _arguments: List[Expression]) -> String {
  match core_key(_l.index, _module, _name) {
    Some(key) => match entry_of(_l.index, key) {
      Some(entry) => match entry {
        FunctionEntry { home } => {
          return request_function(mut _l, key, home, _arguments)
        },
        _ => {},
      },
      None => {},
    },
    None => {},
  }
  report(mut _l, f"core declares no function `{_module}.{_name}`")
  "strata$tag"
}

/// Asks for a routine the backend generates for a type; its name.
fn request_generated(mut _l: Lowering, _stem: String, _subject: Expression, _kind: InstanceKind) -> String {
  module := _l.module
  request(mut _l, Instance {
    name: _stem + "<" + type_key(_subject) + ">",
    home: Home { module, top: Definition { id: 1, public: false, form: Constant { _type: _subject, value: _subject } }, method: 0 },
    arguments: [],
    kind: _kind,
  })
}

/// Whether a type is the one core declares with a name: `is_core(l, type, "text", "String")`.
fn is_core(_l: Lowering, _type: Expression, _module: String, _name: String) -> Bool {
  same_key(head_key(_type), core_key(_l.index, _module, _name))
}

/// The hash of a value of a type, a word that is never negative.
fn hash_value(mut _l: Lowering, mut _f: Frame, _given: Expression, _value: Int) -> Int {
  _type := without_names(_l.index, _given)
  if is_core(_l, _type, "text", "String") {
    return foreign_call(mut _l, mut _f, "strata_text_hash", [_value])
  }
  integer := match head_key(_type) {
    Some(key) => key.module.package == "core" && integer_kind(name_of(_l.index, key)) is Some,
    None => false,
  }
  if integer {
    seed := constant(mut _f.builder, 17)
    return foreign_call(mut _l, mut _f, "strata_hash_mix", [seed, _value])
  }
  if is_core(_l, _type, "numbers", "Int") {
    return foreign_call(mut _l, mut _f, "strata_int_hash", [_value])
  }
  routine := request_generated(mut _l, "strata$hash", _type, HashInstance { subject: _type })
  word(mut _f.builder, CallNamed { function: routine, arguments: [_value] })
}

/// Mixes the word at `offset` of the block the routine's parameter holds, a value of `type`, into the hash in `total`.
fn hash_part(mut _l: Lowering, mut _f: Frame, _total: Int, _type: Expression, _offset: Int) {
  loaded := word(mut _f.builder, Load { address: 0, offset: _offset })
  held := typed(mut _l, mut _f, loaded, _type)
  part := hash_value(mut _l, mut _f, _type, held)
  before := read_slot(mut _f, _total)
  mixed := foreign_call(mut _l, mut _f, "strata_hash_mix", [before, part])
  effect(mut _f.builder, WriteSlot { slot: _total, value: mixed })
}

fn hash_payload(mut _l: Lowering, mut _f: Frame, _total: Int, _payload: Expression) {
  match _payload.form {
    RecordType { fields, .. } => {
      mut offset := 1
      for field in fields {
        hash_part(mut _l, mut _f, _total, field._type, offset)
        offset += 1
      }
    },
    TupleType { elements } => {
      mut offset := 1
      for element in elements {
        hash_part(mut _l, mut _f, _total, element, offset)
        offset += 1
      }
    },
    _ => hash_part(mut _l, mut _f, _total, _payload, 1),
  }
}

/// The structural hash of a type: its values' tag and parts mixed, so that equal values have one hash. A list's is its items'.
fn lower_hash_instance(mut _l: Lowering, _instance: Instance, _subject: Expression) {
  enter(mut _l, _instance)
  mut f := new_frame(_instance.name, 1)
  seed := constant(mut f.builder, 7)
  total := kept(mut f, seed)
  if is_core(_l, _subject, "collections", "List") {
    element := type_arguments(_subject)
    length := core_routine(mut _l, "collections", "List.len", element)
    item := core_routine(mut _l, "collections", "List.item", element)
    count := word(mut f.builder, CallNamed { function: length, arguments: [0] })
    limit := kept(mut f, count)
    zero := int_constant(mut f, 0)
    counter := kept(mut f, zero)
    head := new_block(mut f.builder)
    inside := new_block(mut f.builder)
    after := new_block(mut f.builder)
    end_block(mut f.builder, Jump { block: head }, head)
    now := read_slot(mut f, counter)
    bound := read_slot(mut f, limit)
    more := emit(mut f.builder, Bit, Compare { comparison: LessSigned, left: now, right: bound })
    end_block(mut f.builder, Branch { condition: more, then: inside, otherwise: after }, inside)
    position := read_slot(mut f, counter)
    held := word(mut f.builder, CallNamed { function: item, arguments: [0, position] })
    part := hash_value(mut _l, mut f, element.get(0) or unknown_type(), held)
    before := read_slot(mut f, total)
    mixed := foreign_call(mut _l, mut f, "strata_hash_mix", [before, part])
    effect(mut f.builder, WriteSlot { slot: total, value: mixed })
    again := read_slot(mut f, counter)
    one := constant(mut f.builder, 2)
    next := word(mut f.builder, WordArithmetic { operator: WrappingAdd, left: again, right: one })
    effect(mut f.builder, WriteSlot { slot: counter, value: next })
    end_block(mut f.builder, Jump { block: head }, after)
  } else {
    match _subject.form {
      TupleType { elements } => {
        if elements.len() > 0 {
          hash_payload(mut _l, mut f, total, _subject)
        }
      },
      RecordType { .. } => {
        mut offset := 1
        for field in record_fields(_l.index, _l.source, _subject) or [] {
          hash_part(mut _l, mut f, total, field.declared, offset)
          offset += 1
        }
      },
      _ => {
        mut shapes: List[MemberShape] = []
        member_shapes(_l, _subject, mut shapes)
        if shapes.len() == 0 {
          report(mut _l, f"a hash of the type {type_key(_subject)}, whose values the backend cannot hash")
        }
        own := tag_of(mut f, 0)
        before := read_slot(mut f, total)
        mixed := foreign_call(mut _l, mut f, "strata_hash_mix", [before, own])
        effect(mut f.builder, WriteSlot { slot: total, value: mixed })
        for shape in shapes {
          match shape.payload {
            Some(payload) => {
              held := tag_of(mut f, 0)
              wanted := constant(mut f.builder, shape.tag)
              bit := emit(mut f.builder, Bit, Compare { comparison: Equal, left: held, right: wanted })
              here := new_block(mut f.builder)
              other := new_block(mut f.builder)
              end_block(mut f.builder, Branch { condition: bit, then: here, otherwise: other }, here)
              hash_payload(mut _l, mut f, total, payload)
              end_block(mut f.builder, Jump { block: other }, other)
            },
            None => {},
          }
        }
      },
    }
  }
  result := read_slot(mut f, total)
  finish_frame(mut _l, mut f, result)
  return_frame(mut _l, mut f)
}

/// A trait's method on a trait value: the value's tag says which type it is of, and that type's impl runs. A value that holds no tag (an integer, a text) can't be a trait value yet.
fn lower_dynamic_instance(mut _l: Lowering, _instance: Instance, _implemented: Key, _method: String) {
  enter(mut _l, _instance)
  count := match interface_at(_instance.home) {
    Some(interface) => interface.parameters.len()
    None => 1,
  }
  mut f := new_frame(_instance.name, count)
  match interface_at(_instance.home) {
    Some(interface) => {
      mut f.builder.result_kind = kind_read(mut _l, Some(interface.result))
    },
    None => {},
  }
  mut arguments: List[Int] = []
  for position in 0..count {
    mut arguments.push(position)
  }
  mocked := tag_of(mut f, 0)
  mock_value := constant(mut f.builder, mock_tag())
  is_mock := emit(mut f.builder, Bit, Compare { comparison: Equal, left: mocked, right: mock_value })
  nothing := new_block(mut f.builder)
  real := new_block(mut f.builder)
  end_block(mut f.builder, Branch { condition: is_mock, then: nothing, otherwise: real }, nothing)
  given := match interface_at(_instance.home) {
    Some(interface) => {
      wanted_type := without_names(_l.index, interface.result)
      zero_value(mut _l, mut f, wanted_type)
    },
    None => None,
  }
  nothing_value := match given {
    Some(zero) => zero,
    None => {
      report(mut _l, f"a mock's `{_method}`: its result type has no zero for a do-nothing method to give")
      constant(mut f.builder, 0)
    },
  }
  result_slot := f.result_slot
  exit_block := f.exit_block
  effect(mut f.builder, WriteSlot { slot: result_slot, value: nothing_value })
  end_block(mut f.builder, Jump { block: exit_block }, real)
  for candidate in _l.index.impls.get(key_text(_implemented)) or [] {
    subject := substituted(Dict {}, candidate.target)
    for tag in tags_of(_l.index, subject) {
      own := tag_of(mut f, 0)
      wanted := constant(mut f.builder, tag)
      bit := emit(mut f.builder, Bit, Compare { comparison: Equal, left: own, right: wanted })
      here := new_block(mut f.builder)
      other := new_block(mut f.builder)
      end_block(mut f.builder, Branch { condition: bit, then: here, otherwise: other }, here)
      result := call_method(mut _l, mut f, _implemented, _method, subject, arguments)
      slot := f.result_slot
      exit := f.exit_block
      effect(mut f.builder, WriteSlot { slot, value: result })
      end_block(mut f.builder, Jump { block: exit }, other)
    }
  }
  panic(mut _l, mut f, "a trait value of a type with no impl of the trait")
  zero := constant(mut f.builder, 0)
  finish_frame(mut _l, mut f, zero)
  return_frame(mut _l, mut f)
}

/// The tag of a do-nothing mock: a value of any trait, whose methods give zeros (SPEC.md 6.10).
fn mock_tag() -> Int {
  tag_limit() - 1
}

/// What a do-nothing method gives for a result type (SPEC.md 6.10): `()`, `None`, `Ok(())`, the `Err` of a record of zeros, `false`, 0, `""`, a record of zeros. `None` for a type with no zero the backend makes.
fn zero_value(mut _l: Lowering, mut _f: Frame, _type: Expression) -> Int? {
  match _type.form {
    TupleType { elements } => {
      if elements.len() == 0 {
        return Some(constant(mut _f.builder, 0))
      }
      return None
    },
    _ => {},
  }
  if is_core(_l, _type, "types", "Option") {
    tag := core_tag(mut _l, "types", "None")
    return Some(constant(mut _f.builder, tag))
  }
  if is_core(_l, _type, "types", "Bool") {
    return Some(constant(mut _f.builder, 0))
  }
  if is_core(_l, _type, "types", "Result") {
    parts := type_arguments(_type)
    held := parts.get(0) or unknown_type()
    unit := match held.form {
      TupleType { elements } => elements.len() == 0,
      _ => false,
    }
    if unit {
      tag := core_tag(mut _l, "types", "Ok")
      nothing := constant(mut _f.builder, 0)
      return Some(make_block(mut _l, mut _f, tag, [nothing]))
    }
    failure := without_names(_l.index, parts.get(1) or unknown_type())
    problem := zero_value(mut _l, mut _f, failure)?
    tag := core_tag(mut _l, "types", "Err")
    return Some(make_block(mut _l, mut _f, tag, [problem]))
  }
  if is_core(_l, _type, "text", "String") {
    return Some(text_address(mut _l, mut _f, ""))
  }
  if is_core(_l, _type, "numbers", "Int") {
    zero := constant(mut _f.builder, 0)
    one := constant(mut _f.builder, 1)
    return Some(foreign_call(mut _l, mut _f, "strata_int_from_word", [zero, one]))
  }
  for name in ["s8", "u8", "s16", "u16", "s32", "u32", "s64", "u64"] {
    if is_core(_l, _type, "numbers", name) {
      return Some(constant(mut _f.builder, 0))
    }
  }
  fields := record_fields(_l.index, _l.source, _type)?
  mut values: List[Int] = []
  for field in fields {
    declared := without_names(_l.index, field.declared)
    mut values.push(zero_value(mut _l, mut _f, declared)?)
  }
  tag := tags_of(_l.index, _type).get(0) or 0
  Some(make_block(mut _l, mut _f, tag, values))
}

/// The value the runtime gives for a capability parameter of `main` or of a test: the one value of std's type that implements the trait.
fn capability_value(mut _l: Lowering, mut _f: Frame, _type: Expression) -> Int {
  match head_key(_type) {
    Some(key) => {
      for candidate in _l.index.impls.get(key_text(key)) or [] {
        match head_key(candidate.target) {
          Some(target) => {
            if target.module.package == "std" {
              for tag in tags_of(_l.index, candidate.target) {
                return constant(mut _f.builder, tag)
              }
            }
          },
          None => {},
        }
      }
    },
    None => {},
  }
  report(mut _l, f"nothing gives the program a value of the capability {type_key(_type)}")
  constant(mut _f.builder, 0)
}

/// `<` of a type as the routine of a function value: it takes the closure's block and the two values.
fn lower_less_instance(mut _l: Lowering, _instance: Instance, _subject: Expression) {
  enter(mut _l, _instance)
  mut f := new_frame(_instance.name, 3)
  result := match core_key(_l.index, "ops", "Ord") {
    Some(key) => call_method(mut _l, mut f, key, "lt", _subject, [1, 2]),
    None => {
      report(mut _l, "core declares no trait `ops.Ord`")
      constant(mut f.builder, 0)
    },
  }
  finish_frame(mut _l, mut f, result)
  return_frame(mut _l, mut f)
}

/// Adds the text `piece` to the text in `total`.
fn add_text(mut _l: Lowering, mut _f: Frame, _total: Int, _piece: Int) {
  join := core_routine(mut _l, "text", "joined_pair", [])
  before := read_slot(mut _f, _total)
  whole := word(mut _f.builder, CallNamed { function: join, arguments: [before, _piece] })
  effect(mut _f.builder, WriteSlot { slot: _total, value: whole })
}

fn add_literal(mut _l: Lowering, mut _f: Frame, _total: Int, _text: String) {
  piece := text_address(mut _l, mut _f, _text)
  add_text(mut _l, mut _f, _total, piece)
}

/// Adds the text of the word at `offset` of the routine's parameter, a value of `type`.
fn add_part_text(mut _l: Lowering, mut _f: Frame, _total: Int, _type: Expression, _offset: Int, _debug: Bool) {
  loaded := word(mut _f.builder, Load { address: 0, offset: _offset })
  held := typed(mut _l, mut _f, loaded, _type)
  shown := if _debug {
    core_key(_l.index, "text", "Debug")
  } else {
    core_key(_l.index, "text", "Display")
  }
  method := if _debug {
    "debug"
  } else {
    "text"
  }
  piece := match shown {
    Some(key) => call_method(mut _l, mut _f, key, method, _type, [held]),
    None => held,
  }
  add_text(mut _l, mut _f, _total, piece)
}

/// Adds what a value holds after its tag: ` { name: value, … }` for a record, `(a, b)` for a tuple or a wrapper.
fn add_payload_text(mut _l: Lowering, mut _f: Frame, _total: Int, _payload: Expression, _fields: List[RecordField], _debug: Bool) {
  match _payload.form {
    RecordType { .. } => {
      add_literal(mut _l, mut _f, _total, " { ")
      mut offset := 1
      for field in _fields {
        if offset > 1 {
          add_literal(mut _l, mut _f, _total, ", ")
        }
        add_literal(mut _l, mut _f, _total, field.name + ": ")
        add_part_text(mut _l, mut _f, _total, field.declared, offset, _debug)
        offset += 1
      }
      add_literal(mut _l, mut _f, _total, " }")
    },
    TupleType { elements } => {
      add_literal(mut _l, mut _f, _total, "(")
      mut offset := 1
      for element in elements {
        if offset > 1 {
          add_literal(mut _l, mut _f, _total, ", ")
        }
        add_part_text(mut _l, mut _f, _total, element, offset, _debug)
        offset += 1
      }
      add_literal(mut _l, mut _f, _total, ")")
    },
    _ => {
      add_literal(mut _l, mut _f, _total, "(")
      add_part_text(mut _l, mut _f, _total, _payload, 1, _debug)
      add_literal(mut _l, mut _f, _total, ")")
    },
  }
}

/// `Debug.debug` of a type as the routine of a function value: it takes the closure's block and the value.
fn lower_show_instance(mut _l: Lowering, _instance: Instance, _subject: Expression) {
  enter(mut _l, _instance)
  mut f := new_frame(_instance.name, 2)
  mut f.builder.result_kind = leaf_kind(mut _l)
  set_kind(mut f.builder, 1, kind_of(mut _l, _subject))
  result := match core_key(_l.index, "text", "Debug") {
    Some(key) => call_method(mut _l, mut f, key, "debug", _subject, [1]),
    None => {
      report(mut _l, "core declares no trait `text.Debug`")
      constant(mut f.builder, 0)
    },
  }
  finish_frame(mut _l, mut f, result)
  return_frame(mut _l, mut f)
}

/// A function value that shows a value of a type by its `Debug`.
fn show_value(mut _l: Lowering, mut _f: Frame, _subject: Expression) -> Int {
  show := request_generated(mut _l, "strata$show", _subject, ShowInstance { subject: _subject })
  address := word(mut _f.builder, FunctionAddress { function: show })
  none := constant(mut _f.builder, 0)
  make_block(mut _l, mut _f, 0, [address, none, none])
}

/// The `Debug` text of one of core's collections, as its literal: core's function for it, given how to show its elements. `None` for any other type.
fn collection_text(mut _l: Lowering, mut _f: Frame, _subject: Expression) -> Int? {
  parts := type_arguments(_subject)
  function := if is_core(_l, _subject, "collections", "List") {
    "shown_list"
  } else if is_core(_l, _subject, "collections", "Dict") {
    "shown_dict"
  } else if is_core(_l, _subject, "collections", "Set") {
    "shown_set"
  } else {
    return None
  }
  mut arguments: List[Int] = [0]
  for part in parts {
    mut arguments.push(show_value(mut _l, mut _f, part))
  }
  routine := core_routine(mut _l, "text", function, parts)
  Some(word(mut _f.builder, CallNamed { function: routine, arguments }))
}

/// A member's name as a value of it is written: core's `True` and `False` are `true` and `false`.
fn shown_member(mut _l: Lowering, _shape: MemberShape) -> String {
  if _shape.name == "True" && _shape.tag == core_tag(mut _l, "types", "True") {
    return "true"
  }
  if _shape.name == "False" && _shape.tag == core_tag(mut _l, "types", "False") {
    return "false"
  }
  _shape.name
}

/// The structural text of a type: a value as it is written, `Name { field: value }`, `Name(value)`, `Name`, `(a, b)`.
fn lower_text_instance(mut _l: Lowering, _instance: Instance, _subject: Expression, _debug: Bool) {
  enter(mut _l, _instance)
  mut f := new_frame(_instance.name, 1)
  mut f.builder.result_kind = leaf_kind(mut _l)
  set_kind(mut f.builder, 0, kind_of(mut _l, _subject))
  if _debug {
    match collection_text(mut _l, mut f, _subject) {
      Some(shown) => {
        finish_frame(mut _l, mut f, shown)
        return return_frame(mut _l, mut f)
      },
      None => {},
    }
  }
  empty := text_address(mut _l, mut f, "")
  total := kept(mut f, empty)
  match _subject.form {
    TupleType { elements } => {
      if elements.len() == 0 {
        add_literal(mut _l, mut f, total, "()")
      } else {
        add_payload_text(mut _l, mut f, total, _subject, [], _debug)
      }
    },
    RecordType { .. } => {
      fields := record_fields(_l.index, _l.source, _subject) or []
      add_payload_text(mut _l, mut f, total, _subject, fields, _debug)
    },
    _ => {
      mut shapes: List[MemberShape] = []
      member_shapes(_l, _subject, mut shapes)
      if shapes.len() == 0 {
        report(mut _l, f"the text of the type {type_key(_subject)}, whose values the backend cannot show")
      }
      after := new_block(mut f.builder)
      for shape in shapes {
        held := tag_of(mut f, 0)
        wanted := constant(mut f.builder, shape.tag)
        bit := emit(mut f.builder, Bit, Compare { comparison: Equal, left: held, right: wanted })
        here := new_block(mut f.builder)
        other := new_block(mut f.builder)
        end_block(mut f.builder, Branch { condition: bit, then: here, otherwise: other }, here)
        shown := shown_member(mut _l, shape)
        add_literal(mut _l, mut f, total, shown)
        match shape.payload {
          Some(payload) => add_payload_text(mut _l, mut f, total, payload, shape.fields, _debug),
          None => {},
        }
        end_block(mut f.builder, Jump { block: after }, other)
      }
      end_block(mut f.builder, Jump { block: after }, after)
    },
  }
  result := read_slot(mut f, total)
  finish_frame(mut _l, mut f, result)
  return_frame(mut _l, mut f)
}

/// The routine of a trait's method with a body of its own, for the type `subject` as `Self`.
fn default_method(mut _l: Lowering, _implemented: Key, _name: String, _subject: Expression) -> String? {
  source := _l.index.modules.get(module_text(_implemented.module))?
  for candidate in source.definitions {
    if candidate.id == _implemented.id {
      match candidate.form {
        Trait { methods, .. } => {
          for method in methods {
            method_key := Key { module: _implemented.module, id: method.id }
            if name_of(_l.index, method_key) == _name {
              match entry_of(_l.index, method_key) {
                Some(entry) => match entry {
                  TraitMethodEntry { home, has_body, .. } => {
                    if has_body {
                      mut arguments: List[Expression] = [_subject]
                      match layout_at(home) {
                        Some(layout) => {
                          while arguments.len() < layout.type_parameters.len() {
                            mut arguments.push(unknown_type())
                          }
                        },
                        None => {},
                      }
                      return Some(request_function(mut _l, method_key, home, arguments))
                    }
                  },
                  _ => {},
                },
                None => {},
              }
            }
          }
        },
        _ => {},
      }
    }
  }
  None
}

/// What a call of a trait's method runs: a routine, or a primitive of core by its name.
type MethodTarget =
  | RoutineTarget { name: String }
  | PrimitiveTarget { name: String }

/// A call of a trait's method for the type `subject`, with the arguments' values.
fn call_method(mut _l: Lowering, mut _f: Frame, _implemented: Key, _name: String, _subject: Expression, _values: List[Int]) -> Int {
  match method_target(mut _l, _implemented, _name, _subject) {
    RoutineTarget { name } => word(mut _f.builder, CallNamed { function: name, arguments: _values }),
    PrimitiveTarget { name } => lower_primitive(mut _l, mut _f, name, _values),
  }
}

/// Whether an impl of the trait is for the type `subject`.
fn has_impl(_l: Lowering, _implemented: Key, _subject: Expression) -> Bool {
  for candidate in _l.index.impls.get(key_text(_implemented)) or [] {
    nodes := impl_type_parameters(candidate.home.top)
    mut found: Dict[Int, Expression] = Dict {}
    bind_type_parameters(nodes, candidate.target, _subject, mut found)
    if type_key(substituted(found, candidate.target)) == type_key(_subject) {
      return true
    }
  }
  false
}

/// What a trait's method is for the type `subject`: an impl's method, or the generated structural `==`.
fn method_target(mut _l: Lowering, _implemented: Key, _name: String, _given: Expression) -> MethodTarget {
  _subject := without_names(_l.index, _given)
  for candidate in _l.index.impls.get(key_text(_implemented)) or [] {
    nodes := impl_type_parameters(candidate.home.top)
    mut found: Dict[Int, Expression] = Dict {}
    bind_type_parameters(nodes, candidate.target, _subject, mut found)
    if type_key(substituted(found, candidate.target)) == type_key(_subject) {
      match candidate.methods.get(_name) {
        Some(method) => match entry_of(_l.index, method) {
          Some(entry) => match entry {
            FunctionEntry { home } => {
              mut arguments := arguments_in_order(nodes, found)
              match layout_at(home) {
                Some(layout) => {
                  while arguments.len() < layout.type_parameters.len() {
                    mut arguments.push(unknown_type())
                  }
                },
                None => {},
              }
              return RoutineTarget { name: request_function(mut _l, method, home, arguments) }
            },
            PrimitiveEntry { name } => {
              return PrimitiveTarget { name }
            },
            _ => {},
          },
          None => {},
        },
        None => {},
      }
    }
  }
  match default_method(mut _l, _implemented, _name, _subject) {
    Some(routine) => {
      return RoutineTarget { name: routine }
    },
    None => {},
  }
  if _name == "eq" && !(_subject.form is Hole) {
    return RoutineTarget { name: request_generated(mut _l, "strata$equal", _subject, EqualInstance { subject: _subject }) }
  }
  if _name == "debug" && !(_subject.form is Hole) {
    // a type with no `Debug` of its own is shown by its `Display` when it has one (numbers, `Bool`), else by its structure, its parts by their `Debug`
    match core_key(_l.index, "text", "Display") {
      Some(display) => {
        if key_text(display) != key_text(_implemented) && has_impl(_l, display, _subject) {
          return method_target(mut _l, display, "text", _subject)
        }
      },
      None => {},
    }
    return RoutineTarget { name: request_generated(mut _l, "strata$debug", _subject, TextInstance { subject: _subject, debug: true }) }
  }
  if _name == "text" && !(_subject.form is Hole) {
    return RoutineTarget { name: request_generated(mut _l, "strata$text", _subject, TextInstance { subject: _subject, debug: false }) }
  }
  trait_name := name_of(_l.index, _implemented)
  report(mut _l, f"no impl of `{trait_name}` gives `{_name}` for the type {type_key(_subject)}")
  RoutineTarget { name: "strata$tag" }
}

/// Whether two values of a type are equal, as a truth word.
fn equal_values(mut _l: Lowering, mut _f: Frame, _type: Expression, _left: Int, _right: Int) -> Int {
  match core_key(_l.index, "ops", "Eq") {
    Some(key) => {
      call_method(mut _l, mut _f, key, "eq", _type, [_left, _right])
    },
    None => {
      report(mut _l, "core declares no trait `ops.Eq`")
      constant(mut _f.builder, 0)
    },
  }
}

/// The definition a named refinement is, when a type names one: `Natural`, a record declared with a `where`.
fn refinement_home(_l: Lowering, _declared: Expression) -> Home? {
  key := head_key(_declared)?
  match entry_of(_l.index, key)? {
    TypeEntry { module, definition, .. } => match definition.form {
      TypeDefinition { value, .. } => if value.form is Refinement {
        Some(Home { module, top: definition, method: 0 })
      } else {
        None
      },
      _ => None,
    },
    _ => None,
  }
}

/// Whether the value in `slot` is in the refinements of a type, as a truth word; nothing for a type that refines nothing. The type is written at node `start` of the definition being walked, or is no node of it (-1).
fn refinement_holds(mut _l: Lowering, mut _f: Frame, _declared: Expression, _start: Int, _slot: Int) -> Int? {
  match _declared.form {
    Refinement { base, predicate } => {
      outer := refinement_holds(mut _l, mut _f, base, _start, _slot)
      kept_so_far := match outer {
        Some(value) => value,
        None => constant(mut _f.builder, 1),
      }
      result := kept(mut _f, kept_so_far)
      next := _l.next
      it_before := _f.it_slot
      if _start < 0 {
        mut _l.next = 1000000000
      } else {
        mut _l.next = _start + size(ExpressionNode(base))
      }
      kind_before := _f.it_kind
      mut _f.it_slot = _slot
      mut _f.it_kind = kind_read(mut _l, Some(base))
      value := lower_expression(mut _l, mut _f, predicate)
      mut _l.next = next
      mut _f.it_slot = it_before
      mut _f.it_kind = kind_before
      before := read_slot(mut _f, result)
      Some(word(mut _f.builder, WordArithmetic { operator: AndBits, left: before, right: value }))
    },
    _ => {
      home := refinement_home(_l, _declared)?
      subject := substituted(_l.bindings, _declared)
      routine := request(mut _l, Instance { name: "strata$refined<" + type_key(subject) + ">", home, arguments: type_arguments(subject), kind: RefinementInstance })
      value := read_slot(mut _f, _slot)
      Some(word(mut _f.builder, CallNamed { function: routine, arguments: [value] }))
    },
  }
}

/// Stops the program unless the value in `slot` is in the refinements of the type it is given.
fn check_refinement(mut _l: Lowering, mut _f: Frame, _declared: Expression, _start: Int, _slot: Int, _what: String) {
  match refinement_holds(mut _l, mut _f, _declared, _start, _slot) {
    Some(truth_word) => check(mut _l, mut _f, truth_word, "a value is outside its refined type: " + _what),
    None => {},
  }
}

/// Whether a type refines anything at its top.
fn refines(_l: Lowering, _declared: Expression) -> Bool {
  _declared.form is Refinement || refinement_home(_l, _declared) is Some
}

/// `check_refinement` for a type written in another definition: a field's.
fn check_in_definition(mut _l: Lowering, mut _f: Frame, _module: ModulePath, _top: Definition, _placed: PlacedType, _slot: Int, _what: String) {
  if !refines(_l, _placed.declared) {
    return
  }
  module := _l.module
  source := _l.source
  definition := _l.definition
  next := _l.next
  bindings := _l.bindings
  variables := _f.variables
  mut _l.module = _module
  mut _l.source = _l.index.modules.get(module_text(_module)) or source
  mut _l.definition = _top.id
  mut _l.bindings = Dict {}
  mut _f.variables = Dict {}
  check_refinement(mut _l, mut _f, _placed.declared, _placed.start, _slot, _what)
  mut _l.module = module
  mut _l.source = source
  mut _l.definition = definition
  mut _l.next = next
  mut _l.bindings = bindings
  mut _f.variables = variables
}

/// The routine of a named refinement: whether its one parameter is in it.
fn lower_refinement_instance(mut _l: Lowering, _instance: Instance) {
  enter(mut _l, _instance)
  mut position := 0
  for node in type_definition_parameters(_instance.home.top) {
    mut _l.bindings.insert(node, _instance.arguments.get(position) or unknown_type())
    position += 1
  }
  mut f := new_frame(_instance.name, 1)
  match _instance.home.top.form {
    TypeDefinition { value, .. } => {
      set_kind(mut f.builder, 0, kind_read(mut _l, Some(value)))
    },
    _ => {},
  }
  slot := kept(mut f, 0)
  mut result := -1
  match _instance.home.top.form {
    TypeDefinition { value, .. } => {
      match refinement_holds(mut _l, mut f, value, type_value_start(_instance.home.top), slot) {
        Some(truth_word) => {
          result = truth_word
        },
        None => {},
      }
    },
    _ => {},
  }
  if result < 0 {
    result = constant(mut f.builder, 1)
  }
  finish_frame(mut _l, mut f, result)
  return_frame(mut _l, mut f)
}

/// Whether evaluating an expression changes no variable and runs no code of its own: a variable, a field or an element of one, a literal, a definition's name.
fn writes_nothing(_expression: Expression) -> Bool {
  match _expression.form {
    Local { .. } => true,
    Integer { .. } => true,
    Text { .. } => true,
    Global { .. } => true,
    FieldAccess { record, .. } => writes_nothing(record),
    TupleElement { tuple, .. } => writes_nothing(tuple),
    _ => false,
  }
}

/// Which of `expressions` are read where their values are used, not where they stand: a place (`is_place`) when no expression after it can change a variable. Such a value is lent by its place, with no slot and no holder of its own.
fn read_late(_expressions: List[Expression]) -> List[Bool] {
  mut quiet_after: List[Bool] = []
  mut quiet := true
  for expression in _expressions.reversed() {
    mut quiet_after.push(quiet)
    quiet = quiet && writes_nothing(expression)
  }
  mut late: List[Bool] = []
  mut position := _expressions.len()
  for expression in _expressions {
    position -= 1
    mut late.push(is_place(expression) && (quiet_after.get(position) or false))
  }
  late
}

/// The value of a place, read without walking its nodes: a variable, or a field or an element of a place.
fn read_place(mut _l: Lowering, mut _f: Frame, _place: Expression) -> Int {
  read := match _place.form {
    Local { binder } => match _f.variables.get(binder) {
      Some(variable) => read_variable(mut _f, variable),
      None => {
        report(mut _l, "a place names a variable with no slot")
        constant(mut _f.builder, 0)
      },
    },
    FieldAccess { record, field } => {
      base := read_place(mut _l, mut _f, record)
      word(mut _f.builder, Load { address: base, offset: field_place(mut _l, record, field) })
    },
    TupleElement { tuple, index } => {
      base := read_place(mut _l, mut _f, tuple)
      word(mut _f.builder, Load { address: base, offset: index + 1 })
    },
    _ => {
      report(mut _l, "a place that is not a variable, a field or an element")
      constant(mut _f.builder, 0)
    },
  }
  typed_read(mut _l, mut _f, read, _place._type)
}

/// Expressions lowered in order; their values, each usable in the block open afterwards. A place nothing after it can change is read last, lent (`read_late`).
fn lower_operands(mut _l: Lowering, mut _f: Frame, _expressions: List[Expression]) -> List[Int] {
  late := read_late(_expressions)
  mut slots: List[Int] = []
  mut position := 0
  for expression in _expressions {
    if late.get(position) or false {
      skip(mut _l, ExpressionNode(expression))
      mut slots.push(-1)
    } else {
      value := lower_expression(mut _l, mut _f, expression)
      mut slots.push(kept(mut _f, value))
    }
    position += 1
  }
  mut values: List[Int] = []
  position = 0
  for slot in slots {
    if slot >= 0 {
      mut values.push(read_slot(mut _f, slot))
    } else {
      match _expressions.get(position) {
        Some(place) => {
          mut values.push(read_place(mut _l, mut _f, place))
        },
        None => {},
      }
    }
    position += 1
  }
  values
}

/// The word of a record's block that holds a field.
fn field_place(mut _l: Lowering, _record: Expression, _field: Key) -> Int {
  subject := concrete(_l, _record._type)
  match field_offset(_l.index, _l.source, subject, _field) {
    Some(offset) => offset,
    None => {
      if is_wrapper(_l, subject) {
        return 1
      }
      report(mut _l, f"no field {key_text(_field)} in the type {type_key(subject)}")
      1
    },
  }
}

/// Whether a type's values are a tag and one word: a `distinct` type.
fn is_wrapper(_l: Lowering, _type: Expression) -> Bool {
  match head_key(_type) {
    Some(key) => match entry_of(_l.index, key) {
      Some(entry) => match entry {
        TypeEntry { definition, .. } => match definition.form {
          TypeDefinition { is_distinct, .. } => is_distinct,
          _ => false,
        },
        _ => false,
      },
      None => false,
    },
    None => false,
  }
}

/// The word that holds a place's value: a slot, or the word at `offset` of what `address` is the address of.
type PlaceWord =
  | InSlot { slot: Int }
  | AtAddress { address: Int, offset: Int }
  | NoPlace

/// Where a place's value is held, so that it can be changed where it is. A field's or an element's place is a word of the block its record's place holds, which is first made held once (`unique_block`). Everything is in the open block: the values it gives are used before the block changes.
fn place_word(mut _l: Lowering, mut _f: Frame, _place: Expression) -> PlaceWord {
  match _place.form {
    Local { binder } => match _f.variables.get(binder) {
      Some(variable) => match variable {
        SlotVariable { slot } => InSlot { slot },
        AddressVariable { slot } => AtAddress { address: word(mut _f.builder, ReadSlot { slot }), offset: 0 },
      },
      None => {
        report(mut _l, "a place names a variable with no slot")
        NoPlace
      },
    },
    FieldAccess { record, field } => {
      offset := field_place(mut _l, record, field)
      match unique_block(mut _l, mut _f, record) {
        Some(block) => AtAddress { address: block, offset },
        None => NoPlace,
      }
    },
    TupleElement { tuple, index } => match unique_block(mut _l, mut _f, tuple) {
      Some(block) => AtAddress { address: block, offset: index + 1 },
      None => NoPlace,
    },
    _ => {
      report(mut _l, "a place that is not a variable, a field or an element")
      NoPlace
    },
  }
}

/// The block a place holds, made held once: the value is taken out of the place, copied when another place holds it too, and put back. Its words can then be changed where they are.
fn unique_block(mut _l: Lowering, mut _f: Frame, _place: Expression) -> Int? {
  subject := concrete(_l, _place._type)
  kind := kind_of(mut _l, subject)
  copy := request_generated(mut _l, "strata$unique", subject, UniqueInstance { subject })
  zero := constant(mut _f.builder, 0)
  match place_word(mut _l, mut _f, _place) {
    InSlot { slot } => {
      former := word(mut _f.builder, SwapSlot { slot, value: zero })
      set_kind(mut _f.builder, former, kind)
      made := word(mut _f.builder, Unique { value: former, copy })
      set_kind(mut _f.builder, made, kind)
      effect(mut _f.builder, WriteSlot { slot, value: made })
      Some(made)
    },
    AtAddress { address, offset } => {
      former := word(mut _f.builder, Replace { address, offset, value: zero })
      set_kind(mut _f.builder, former, kind)
      made := word(mut _f.builder, Unique { value: former, copy })
      set_kind(mut _f.builder, made, kind)
      effect(mut _f.builder, Store { address, offset, value: made })
      Some(made)
    },
    NoPlace => None,
  }
}

/// Gives a place the value in `slot`: a variable is written; a field or an element is written in its record's block, made held once first.
fn store_place(mut _l: Lowering, mut _f: Frame, _place: Expression, _slot: Int) {
  match place_word(mut _l, mut _f, _place) {
    InSlot { slot } => {
      value := read_slot(mut _f, _slot)
      effect(mut _f.builder, WriteSlot { slot, value })
    },
    AtAddress { address, offset } => {
      value := read_slot(mut _f, _slot)
      former := word(mut _f.builder, Replace { address, offset, value })
      _ := typed_read(mut _l, mut _f, former, _place._type)
    },
    NoPlace => {},
  }
}

/// The address of a place's word, for a callee that changes the place.
fn place_address(mut _l: Lowering, mut _f: Frame, _place: Expression) -> Int {
  match place_word(mut _l, mut _f, _place) {
    InSlot { slot } => word(mut _f.builder, SlotAddress { slot }),
    AtAddress { address, offset } => if offset == 0 {
      address
    } else {
      word(mut _f.builder, PartAddress { block: address, offset })
    },
    NoPlace => constant(mut _f.builder, 0),
  }
}

/// An expression's value, a word in the open block. The expression's nodes are walked: `next` ends after its own.
fn lower_expression(mut _l: Lowering, mut _f: Frame, _expression: Expression) -> Int {
  value := lower_form(mut _l, mut _f, _expression)
  _ := take(mut _l)
  match _expression._type {
    Some(_) => typed_read(mut _l, mut _f, value, _expression._type),
    None => value,
  }
}

fn lower_form(mut _l: Lowering, mut _f: Frame, _expression: Expression) -> Int {
  match _expression.form {
    Integer { value } => {
      if is_core(_l, concrete(_l, _expression._type), "numbers", "Int") {
        match value {
          Small(number) => if number < 2305843009213693952 {
            int_constant(mut _f, number)
          } else {
            digits := text_address(mut _l, mut _f, f"{number}")
            parsed := foreign_call(mut _l, mut _f, "strata_int_parse", [digits])
            word(mut _f.builder, Take { value: parsed })
          },
          Large(bytes) => {
            digits := text_address(mut _l, mut _f, decimal_of_bytes(bytes))
            parsed := foreign_call(mut _l, mut _f, "strata_int_parse", [digits])
            word(mut _f.builder, Take { value: parsed })
          },
        }
      } else {
        match value {
          Small(number) => constant(mut _f.builder, number),
          Large(_) => {
            report(mut _l, "a machine integer literal of more than 64 bits")
            constant(mut _f.builder, 0)
          },
        }
      }
    },
    Text { value } => text_address(mut _l, mut _f, value),
    Local { binder } => match _f.variables.get(binder) {
      Some(variable) => read_variable(mut _f, variable),
      None => {
        report(mut _l, f"the variable bound at node {binder} has no slot")
        constant(mut _f.builder, 0)
      },
    },
    Global { key } => lower_global(mut _l, mut _f, _expression, key),
    Call { target, arguments } => lower_call(mut _l, mut _f, _expression, target, arguments),
    Lambda { parameters, body } => lower_lambda(mut _l, mut _f, parameters, body),
    Construct { named, value } => lower_construct(mut _l, mut _f, _expression, named, value),
    RecordLiteral { base, fields } => {
      mut declared: List[Id] = []
      mut types: List[Expression] = []
      match record_fields(_l.index, _l.source, concrete(_l, _expression._type)) {
        Some(found) => {
          for field in found {
            mut declared.push(field.id)
            mut types.push(field.declared)
          }
        },
        None => report(mut _l, "a record literal whose type is not a record"),
      }
      lower_record(mut _l, mut _f, 0, declared, types, base, fields, None)
    },
    Tuple { elements } => {
      if elements.len() == 0 {
        constant(mut _f.builder, 0)
      } else {
        values := lower_operands(mut _l, mut _f, elements)
        make_block(mut _l, mut _f, 0, values)
      }
    },
    ListLiteral { elements } => {
      element := type_arguments(concrete(_l, _expression._type))
      values := lower_operands(mut _l, mut _f, elements)
      if values.len() == 0 {
        empty := core_routine(mut _l, "collections", "empty_list", element)
        word(mut _f.builder, CallNamed { function: empty, arguments: [] })
      } else {
        made := core_routine(mut _l, "collections", "list_of_block", element)
        block := allocate(mut _l, mut _f, values.len() + 2)
        count := constant(mut _f.builder, values.len())
        effect(mut _f.builder, Store { address: block, offset: 0, value: count })
        effect(mut _f.builder, Store { address: block, offset: 1, value: count })
        mut offset := 2
        for value in values {
          effect(mut _f.builder, Store { address: block, offset, value })
          offset += 1
        }
        taken := word(mut _f.builder, Take { value: block })
        buffers := buffer_type(_l, element)
        buffer := typed(mut _l, mut _f, taken, buffers)
        word(mut _f.builder, CallNamed { function: made, arguments: [buffer, count] })
      }
    },
    FieldAccess { record, field } => {
      base := lower_expression(mut _l, mut _f, record)
      word(mut _f.builder, Load { address: base, offset: field_place(mut _l, record, field) })
    },
    TupleElement { tuple, index } => {
      base := lower_expression(mut _l, mut _f, tuple)
      word(mut _f.builder, Load { address: base, offset: index + 1 })
    },
    Block { statements, result } => {
      for statement in statements {
        lower_statement(mut _l, mut _f, statement)
      }
      lower_expression(mut _l, mut _f, result)
    },
    If { condition, then, otherwise } => {
      tested := lower_expression(mut _l, mut _f, condition)
      bit := truth(mut _f.builder, tested)
      result := new_slot(mut _f.builder)
      first := new_block(mut _f.builder)
      second := new_block(mut _f.builder)
      after := new_block(mut _f.builder)
      end_block(mut _f.builder, Branch { condition: bit, then: first, otherwise: second }, first)
      taken := lower_expression(mut _l, mut _f, then)
      effect(mut _f.builder, WriteSlot { slot: result, value: taken })
      end_block(mut _f.builder, Jump { block: after }, second)
      other := lower_expression(mut _l, mut _f, otherwise)
      effect(mut _f.builder, WriteSlot { slot: result, value: other })
      end_block(mut _f.builder, Jump { block: after }, after)
      read_slot(mut _f, result)
    },
    Match { subject, name, arms } => lower_match(mut _l, mut _f, subject, name, arms),
    Return { value } => {
      given := lower_expression(mut _l, mut _f, value)
      leaving := _f.builder.result_kind
      result := leave_regions(mut _l, mut _f, 0, given, leaving)
      slot := _f.result_slot
      exit := _f.exit_block
      effect(mut _f.builder, WriteSlot { slot, value: result })
      dead := new_block(mut _f.builder)
      end_block(mut _f.builder, Jump { block: exit }, dead)
      constant(mut _f.builder, 0)
    },
    Break { loops } => {
      match _f.loops.get(_f.loops.len() - loops) {
        Some(around) => {
          nothing := constant(mut _f.builder, 0)
          _ := leave_regions(mut _l, mut _f, around.regions, nothing, Plain)
          dead := new_block(mut _f.builder)
          end_block(mut _f.builder, Jump { block: around.break_to }, dead)
        },
        None => report(mut _l, "a `break` with too few loops around it"),
      }
      constant(mut _f.builder, 0)
    },
    Continue => {
      match _f.loops.get(_f.loops.len() - 1) {
        Some(around) => {
          nothing := constant(mut _f.builder, 0)
          _ := leave_regions(mut _l, mut _f, around.regions, nothing, Plain)
          dead := new_block(mut _f.builder)
          end_block(mut _f.builder, Jump { block: around.continue_to }, dead)
        },
        None => report(mut _l, "a `continue` with no loop around it"),
      }
      constant(mut _f.builder, 0)
    },
    And { left, right } => lower_choice(mut _l, mut _f, left, right, true),
    Or { left, right } => lower_choice(mut _l, mut _f, left, right, false),
    Implies { left, right } => {
      result := new_slot(mut _f.builder)
      one := constant(mut _f.builder, 1)
      effect(mut _f.builder, WriteSlot { slot: result, value: one })
      first := lower_expression(mut _l, mut _f, left)
      bit := truth(mut _f.builder, first)
      more := new_block(mut _f.builder)
      after := new_block(mut _f.builder)
      end_block(mut _f.builder, Branch { condition: bit, then: more, otherwise: after }, more)
      second := lower_expression(mut _l, mut _f, right)
      effect(mut _f.builder, WriteSlot { slot: result, value: second })
      end_block(mut _f.builder, Jump { block: after }, after)
      read_slot(mut _f, result)
    },
    Iff { left, right } => {
      values := lower_operands(mut _l, mut _f, [left, right])
      same := emit(mut _f.builder, Bit, Compare { comparison: Equal, left: values.get(0) or 0, right: values.get(1) or 0 })
      word(mut _f.builder, BitWord { bit: same })
    },
    Not { value } => {
      inner := lower_expression(mut _l, mut _f, value)
      zero := constant(mut _f.builder, 0)
      same := emit(mut _f.builder, Bit, Compare { comparison: Equal, left: inner, right: zero })
      word(mut _f.builder, BitWord { bit: same })
    },
    Is { subject, pattern } => {
      value := lower_expression(mut _l, mut _f, subject)
      slot := kept(mut _f, value)
      result := new_slot(mut _f.builder)
      zero := constant(mut _f.builder, 0)
      effect(mut _f.builder, WriteSlot { slot: result, value: zero })
      after := new_block(mut _f.builder)
      lower_pattern(mut _l, mut _f, slot, pattern, after)
      one := constant(mut _f.builder, 1)
      effect(mut _f.builder, WriteSlot { slot: result, value: one })
      end_block(mut _f.builder, Jump { block: after }, after)
      read_slot(mut _f, result)
    },
    It => {
      if _f.it_slot < 0 {
        report(mut _l, "`it` where nothing gives it a value")
        constant(mut _f.builder, 0)
      } else {
        slot := _f.it_slot
        read_slot(mut _f, slot)
      }
    },
    Comptime { value } => lower_expression(mut _l, mut _f, value),
    Move { value } => lower_expression(mut _l, mut _f, value),
    Scope { body } => {
      made := foreign_call(mut _l, mut _f, "strata_scope_begin", [])
      slot := kept(mut _f, made)
      mut _f.regions.push(ScopeRegion { slot })
      value := lower_expression(mut _l, mut _f, body)
      _ := mut _f.regions.pop()
      leave_region(mut _l, mut _f, ScopeRegion { slot }, value, Plain)
    },
    Spawn { _supervised: is_supervised, stack, on, task: spawned } => lower_spawn(mut _l, mut _f, _expression, is_supervised, stack, on, spawned),
    Await { tasks } => {
      handles := lower_expression(mut _l, mut _f, tasks)
      awaited_type := concrete(_l, tasks._type)
      await_value(mut _l, mut _f, awaited_type, handles)
    },
    Select { arms } => lower_select(mut _l, mut _f, arms),
    Race { arms } => lower_race(mut _l, mut _f, arms),
    Arena { body } => {
      made := foreign_call(mut _l, mut _f, "strata_arena_begin", [])
      slot := kept(mut _f, made)
      mut used: List[Int] = []
      collect_locals(ExpressionNode(body), mut used)
      mut changed: List[Int] = []
      for binder in used {
        if _f.variables.contains(binder) && _f.changeable.contains(binder) {
          mut changed.push(binder)
        }
      }
      mut _f.regions.push(ArenaRegion { slot, changed })
      value := lower_expression(mut _l, mut _f, body)
      _ := mut _f.regions.pop()
      kind := kind_read(mut _l, _expression._type)
      leave_region(mut _l, mut _f, ArenaRegion { slot, changed }, value, kind)
    },
    Frozen { value, binding, body } => {
      given := lower_expression(mut _l, mut _f, value)
      kind := kind_read(mut _l, value._type)
      routine := copy_address(mut _l, mut _f, kind)
      made := foreign_call(mut _l, mut _f, "strata_freeze", [given, routine])
      slot := kept(mut _f, made)
      shared := foreign_call(mut _l, mut _f, "strata_frozen_value", [made])
      set_kind(mut _f.builder, shared, kind)
      bound := kept(mut _f, shared)
      start := _l.next
      skip(mut _l, PatternNode(binding))
      bind_pattern(mut _l, mut _f, bound, binding, start)
      mut _f.regions.push(FrozenRegion { slot })
      result := lower_expression(mut _l, mut _f, body)
      _ := mut _f.regions.pop()
      whole := kind_read(mut _l, _expression._type)
      leave_region(mut _l, mut _f, FrozenRegion { slot }, result, whole)
    },
    SelfValue => {
      report(mut _l, "`self` of a trait's own rule or of a ghost value is never run")
      constant(mut _f.builder, 0)
    },
    Mock { mocked, behaviour } => {
      skip(mut _l, ExpressionNode(mocked))
      if !(behaviour is DoesNothing) {
        report(mut _l, "a mock `with Ghost` or `with Generated`, which is not built")
      }
      constant(mut _f.builder, mock_tag())
    },
    Old { value } => {
      start := _l.next
      match _f.olds.get(start) {
        Some(slot) => {
          skip(mut _l, ExpressionNode(value))
          read_slot(mut _f, slot)
        },
        None => lower_expression(mut _l, mut _f, value),
      }
    },
    RecordType { .. } => skip_type(mut _l, mut _f, _expression),
    TupleType { .. } => skip_type(mut _l, mut _f, _expression),
    SumType { .. } => skip_type(mut _l, mut _f, _expression),
    FunctionType { .. } => skip_type(mut _l, mut _f, _expression),
    Hole { .. } => {
      report(mut _l, "the code reaches a hole")
      skip_type(mut _l, mut _f, _expression)
    },
    _ => {
      report(mut _l, "a form the backend does not lower yet")
      skip_type(mut _l, mut _f, _expression)
    },
  }
}

/// Walks past the nodes below an expression that is not lowered; the word 0.
fn skip_type(mut _l: Lowering, mut _f: Frame, _expression: Expression) -> Int {
  mut _l.next = _l.next + size(ExpressionNode(_expression)) - 1
  constant(mut _f.builder, 0)
}

/// `left && right` when `both`, else `left || right`: the right side runs only when the left doesn't decide.
fn lower_choice(mut _l: Lowering, mut _f: Frame, _left: Expression, _right: Expression, _both: Bool) -> Int {
  result := new_slot(mut _f.builder)
  first := lower_expression(mut _l, mut _f, _left)
  effect(mut _f.builder, WriteSlot { slot: result, value: first })
  bit := truth(mut _f.builder, first)
  more := new_block(mut _f.builder)
  after := new_block(mut _f.builder)
  if _both {
    end_block(mut _f.builder, Branch { condition: bit, then: more, otherwise: after }, more)
  } else {
    end_block(mut _f.builder, Branch { condition: bit, then: after, otherwise: more }, more)
  }
  second := lower_expression(mut _l, mut _f, _right)
  effect(mut _f.builder, WriteSlot { slot: result, value: second })
  end_block(mut _f.builder, Jump { block: after }, after)
  read_slot(mut _f, result)
}

/// A use of a definition as a value: an atom's tag, a constant's value, a function as a closure.
fn lower_global(mut _l: Lowering, mut _f: Frame, _expression: Expression, _key: Key) -> Int {
  match entry_of(_l.index, _key) {
    Some(entry) => match entry {
      AtomEntry { tag } => constant(mut _f.builder, tag),
      ConstantEntry { home } => {
        name := routine_name(_l, _key, [])
        routine := request(mut _l, Instance { name, home, arguments: [], kind: ConstantInstance })
        word(mut _f.builder, CallNamed { function: routine, arguments: [] })
      },
      FunctionEntry { home } => function_value(mut _l, mut _f, _expression, _key, home),
      TypeEntry { .. } => constant(mut _f.builder, 0),
      _ => {
        name := name_of(_l.index, _key)
        report(mut _l, f"`{name}` used as a value")
        constant(mut _f.builder, 0)
      },
    },
    None => {
      report(mut _l, f"nothing defines {key_text(_key)}")
      constant(mut _f.builder, 0)
    },
  }
}

/// A named function as a closure: a block holding a routine that takes the block and the arguments, and calls the function.
fn function_value(mut _l: Lowering, mut _f: Frame, _expression: Expression, _key: Key, _home: Home) -> Int {
  mut found: Dict[Int, Expression] = Dict {}
  mut nodes: List[Int] = []
  mut count := 0
  match interface_at(_home) {
    Some(interface) => {
      count = interface.parameters.len()
      match layout_at(_home) {
        Some(layout) => {
          nodes = layout.type_parameters
          match concrete(_l, _expression._type).form {
            FunctionType { parameters, result } => {
              mut position := 0
              for parameter in interface.parameters {
                match parameters.get(position) {
                  Some(given) => bind_type_parameters(nodes, parameter._type, given._type, mut found),
                  None => {},
                }
                position += 1
              }
              bind_type_parameters(nodes, interface.result, result, mut found)
            },
            _ => {},
          }
        },
        None => {},
      }
    },
    None => {},
  }
  target := request_function(mut _l, _key, _home, arguments_in_order(nodes, found))
  name := "strata$value:" + target
  if !_l.requested.contains(name) {
    mut _l.requested.insert(name)
    mut b := new_builder(name, count + 1)
    mut arguments: List[Int] = []
    for position in 0..count {
      mut arguments.push(position + 1)
    }
    result := word(mut b, CallNamed { function: target, arguments })
    dead := new_block(mut b)
    end_block(mut b, ReturnValue { value: result }, dead)
    match interface_at(_home) {
      Some(interface) => {
        mut bindings: Dict[Int, Expression] = Dict {}
        for node in nodes {
          mut bindings.insert(node, found.get(node) or unknown_type())
        }
        given := without_names(_l.index, substituted(bindings, interface.result))
        mut b.result_kind = kind_of(mut _l, given)
      },
      None => {},
    }
    mut _l.routines.push(finish(b))
  }
  address := word(mut _f.builder, FunctionAddress { function: name })
  none := constant(mut _f.builder, 0)
  make_block(mut _l, mut _f, 0, [address, none, none])
}

/// The variables an expression reads, by the nodes that bind them.
fn collect_locals(_node: Node, mut _found: List[Int]) {
  match _node {
    ExpressionNode(expression) => match expression.form {
      Local { binder } => {
        if !_found.contains(binder) {
          mut _found.push(binder)
        }
      },
      _ => {},
    },
    _ => {},
  }
  for child in children(_node) {
    collect_locals(child, mut _found)
  }
}

/// A lambda: a routine that takes the closure's block and the parameters, and a block holding the routine's address and the values of the variables it reads.
fn lower_lambda(mut _l: Lowering, mut _f: Frame, _parameters: List[Parameter], _body: Expression) -> Int {
  lower_closure(mut _l, mut _f, _parameters, _body, None)
}

/// `lower_lambda`, for a task's body too: with `wrapped`, the type `Result[T, Panic]` of a supervised task's value, the routine gives `Ok` of the body's value (SPEC.md 9.2). The block is the routine's address, the release routine and the copy routine of what it captured, then the captured values.
fn lower_closure(mut _l: Lowering, mut _f: Frame, _parameters: List[Parameter], _body: Expression, _wrapped: Expression?) -> Int {
  mut used: List[Int] = []
  collect_locals(ExpressionNode(_body), mut used)
  mut captured: List[Int] = []
  for binder in used {
    if _f.variables.contains(binder) {
      mut captured.push(binder)
    }
  }
  mut _l.lambdas = _l.lambdas + 1
  name := f"{_l.instance}$lambda{_l.lambdas}"
  mut inner := new_frame(name, _parameters.len() + 1)
  set_kind(mut inner.builder, 0, closure_kind(mut _l))
  mut inner.builder.result_kind = match _wrapped {
    Some(whole) => kind_of(mut _l, whole),
    None => kind_read(mut _l, _body._type),
  }
  poll(mut _l, mut inner)
  mut kinds: List[Kind] = []
  mut offset := 4
  for binder in captured {
    kind := _f.kinds.get(binder) or Plain
    mut kinds.push(kind)
    value := word(mut inner.builder, Load { address: 0, offset })
    set_kind(mut inner.builder, value, kind)
    slot := kept(mut inner, value)
    mut inner.variables.insert(binder, SlotVariable { slot })
    mut inner.kinds.insert(binder, kind)
    offset += 1
  }
  if _f.it_slot >= 0 {
    mut kinds.push(_f.it_kind)
    value := word(mut inner.builder, Load { address: 0, offset })
    set_kind(mut inner.builder, value, _f.it_kind)
    mut inner.it_slot = kept(mut inner, value)
    mut inner.it_kind = _f.it_kind
  }
  mut position := 1
  for parameter in _parameters {
    kind := kind_read(mut _l, Some(parameter._type))
    skip(mut _l, ExpressionNode(parameter._type))
    match parameter.default {
      Some(value) => skip(mut _l, ExpressionNode(value)),
      None => {},
    }
    node := take(mut _l)
    set_kind(mut inner.builder, position, kind)
    slot := kept(mut inner, position)
    mut inner.variables.insert(node, SlotVariable { slot })
    mut inner.kinds.insert(node, kind)
    position += 1
  }
  result := lower_expression(mut _l, mut inner, _body)
  finish_frame(mut _l, mut inner, result)
  match _wrapped {
    Some(whole) => {
      slot := inner.result_slot
      value := word(mut inner.builder, ReadSlot { slot })
      ok_tag := core_tag(mut _l, "types", "Ok")
      made := make_block(mut _l, mut inner, ok_tag, [value])
      set_kind(mut inner.builder, made, kind_of(mut _l, whole))
      dead := new_block(mut inner.builder)
      end_block(mut inner.builder, ReturnValue { value: made }, dead)
      mut _l.routines.push(finish(inner.builder))
    },
    None => return_frame(mut _l, mut inner),
  }
  address := word(mut _f.builder, FunctionAddress { function: name })
  release := closure_release(mut _l, mut _f, name, kinds)
  copier := closure_copy(mut _l, mut _f, name, kinds)
  mut values: List[Int] = [address, release, copier]
  for binder in captured {
    match _f.variables.get(binder) {
      Some(variable) => {
        value := read_variable(mut _f, variable)
        kind := _f.kinds.get(binder) or Plain
        set_kind(mut _f.builder, value, kind)
        mut values.push(value)
      },
      None => {},
    }
  }
  if _f.it_slot >= 0 {
    slot := _f.it_slot
    value := read_slot(mut _f, slot)
    kind := _f.it_kind
    set_kind(mut _f.builder, value, kind)
    mut values.push(value)
  }
  make_block(mut _l, mut _f, 0, values)
}

/// The name of the routine that copies a value for another task, from its type's release routine: the runtime's for a block that holds no other value, a closure and a channel's end; a generated one for the type the release routine is of.
fn copy_routine(mut _l: Lowering, _release: String) -> String {
  if _release == "strata_drop" {
    declare_foreign(mut _l, "strata_copy_leaf", 1)
    return "strata_copy_leaf"
  }
  if _release == "strata_drop_closure" {
    declare_foreign(mut _l, "strata_copy_closure", 1)
    return "strata_copy_closure"
  }
  if _release == "strata_resource_drop" {
    declare_foreign(mut _l, "strata_resource_copy", 1)
    return "strata_resource_copy"
  }
  match _l.released.get(_release) {
    Some(subject) => request_generated(mut _l, "strata$copy", subject, CopyInstance { subject }),
    None => {
      report(mut _l, f"a copy for another task of a value released by `{_release}`, whose type is not known")
      declare_foreign(mut _l, "strata_copy_leaf", 1)
      "strata_copy_leaf"
    },
  }
}

/// The address of the copy routine of the values of a kind, or the word 0 for plain ones.
fn copy_address(mut _l: Lowering, mut _f: Frame, _kind: Kind) -> Int {
  match _kind {
    Counted { release } => {
      routine := copy_routine(mut _l, release)
      word(mut _f.builder, FunctionAddress { function: routine })
    },
    Plain => constant(mut _f.builder, 0),
  }
}

/// The address of the release routine of the values of a kind, or the word 0 for plain ones.
fn release_address(mut _l: Lowering, mut _f: Frame, _kind: Kind) -> Int {
  match _kind {
    Counted { release } => word(mut _f.builder, FunctionAddress { function: release }),
    Plain => constant(mut _f.builder, 0),
  }
}

/// The address of the routine that copies, in a copy of a lambda's block, the counted values it captured; the word 0 when none of it is counted.
fn closure_copy(mut _l: Lowering, mut _f: Frame, _lambda: String, _kinds: List[Kind]) -> Int {
  mut counted := false
  for kind in _kinds {
    if kind is Counted {
      counted = true
    }
  }
  if !counted {
    return constant(mut _f.builder, 0)
  }
  name := _lambda + "$copy"
  mut b := new_builder(name, 1)
  mut b.by_hand = true
  mut offset := 4
  for kind in _kinds {
    match kind {
      Counted { release } => {
        routine := copy_routine(mut _l, release)
        held := word(mut b, Load { address: 0, offset })
        copied := word(mut b, CallNamed { function: routine, arguments: [held] })
        effect(mut b, Store { address: 0, offset, value: copied })
      },
      Plain => {},
    }
    offset += 1
  }
  zero := constant(mut b, 0)
  dead := new_block(mut b)
  end_block(mut b, ReturnValue { value: zero }, dead)
  mut _l.routines.push(finish(b))
  word(mut _f.builder, FunctionAddress { function: name })
}

/// The check at a function's entry and at a loop's back edge (SPEC.md 9.5, 9.7): when the runtime asks, the task yields, or stops if it was cancelled.
fn poll(mut _l: Lowering, mut _f: Frame) {
  declare_foreign(mut _l, "strata.poll", 0)
  _ := word(mut _f.builder, CallNamed { function: "strata.poll", arguments: [] })
}

/// A type of core applied to arguments.
fn core_type(_l: Lowering, _module: String, _name: String, _arguments: List[Expression]) -> Expression {
  match core_key(_l.index, _module, _name) {
    Some(key) => if _arguments.len() == 0 {
      Expression { _type: None, form: Global { key } }
    } else {
      Expression { _type: None, form: TypeApplication { generic: Expression { _type: None, form: Global { key } }, arguments: _arguments } }
    },
    None => unknown_type(),
  }
}

/// The code that leaves the regions opened after the first `keep` of them, the innermost first, with the value that leaves; that value outside them.
fn leave_regions(mut _l: Lowering, mut _f: Frame, _keep: Int, _value: Int, _kind: Kind) -> Int {
  mut value := _value
  mut position := _f.regions.len()
  while position > _keep {
    position -= 1
    match _f.regions.get(position) {
      Some(region) => {
        value = leave_region(mut _l, mut _f, region, value, _kind)
      },
      None => {},
    }
  }
  value
}

/// The code that leaves one region with a value of a kind; the value outside it. A scope waits for its tasks. An arena copies the value, and the outer variables its body may have changed, to the heap around it, and is freed in a block of its own, after what the code held inside was let go of (SPEC.md 10.3). A frozen region is freed the same way.
fn leave_region(mut _l: Lowering, mut _f: Frame, _region: Region, _value: Int, _kind: Kind) -> Int {
  match _region {
    ScopeRegion { slot } => {
      scope_handle := read_slot(mut _f, slot)
      _ := foreign_call(mut _l, mut _f, "strata_scope_end", [scope_handle])
      _value
    },
    FrozenRegion { slot } => {
      set_kind(mut _f.builder, _value, _kind)
      out := kept(mut _f, _value)
      next := new_block(mut _f.builder)
      end_block(mut _f.builder, Jump { block: next }, next)
      region := read_slot(mut _f, slot)
      _ := foreign_call(mut _l, mut _f, "strata_frozen_end", [region])
      read_slot(mut _f, out)
    },
    ArenaRegion { slot, changed } => {
      arena_handle := read_slot(mut _f, slot)
      routine := copy_address(mut _l, mut _f, _kind)
      copied := foreign_call(mut _l, mut _f, "strata_arena_copy", [arena_handle, _value, routine])
      taken := word(mut _f.builder, Take { value: copied })
      set_kind(mut _f.builder, taken, _kind)
      out := kept(mut _f, taken)
      for binder in changed {
        kind := _f.kinds.get(binder) or Plain
        if kind is Counted {
          zero := constant(mut _f.builder, 0)
          own := copy_address(mut _l, mut _f, kind)
          match _f.variables.get(binder) {
            Some(variable) => match variable {
              SlotVariable { slot: place } => {
                former := word(mut _f.builder, SwapSlot { slot: place, value: zero })
                set_kind(mut _f.builder, former, kind)
                moved := foreign_call(mut _l, mut _f, "strata_arena_copy", [arena_handle, former, own])
                outside := word(mut _f.builder, Take { value: moved })
                set_kind(mut _f.builder, outside, kind)
                effect(mut _f.builder, WriteSlot { slot: place, value: outside })
              },
              AddressVariable { slot: place } => {
                address := word(mut _f.builder, ReadSlot { slot: place })
                former := word(mut _f.builder, Replace { address, offset: 0, value: zero })
                set_kind(mut _f.builder, former, kind)
                moved := foreign_call(mut _l, mut _f, "strata_arena_copy", [arena_handle, former, own])
                outside := word(mut _f.builder, Take { value: moved })
                set_kind(mut _f.builder, outside, kind)
                effect(mut _f.builder, Store { address, offset: 0, value: outside })
              },
            },
            None => {},
          }
        }
      }
      next := new_block(mut _f.builder)
      end_block(mut _f.builder, Jump { block: next }, next)
      again := read_slot(mut _f, slot)
      _ := foreign_call(mut _l, mut _f, "strata_arena_end", [again])
      read_slot(mut _f, out)
    },
  }
}

/// The slot of the handle of the innermost scope open in a routine, or -1: a `spawn` in a lambda's body goes to the innermost scope its task has open.
fn scope_slot(_f: Frame) -> Int {
  mut found := -1
  for region in _f.regions {
    match region {
      ScopeRegion { slot } => {
        found = slot
      },
      _ => {},
    }
  }
  found
}

/// The routine a supervised task's panic is made a value by: `Err(Panic { message, trace })` from the runtime's message and trace.
fn panicked_routine(mut _l: Lowering) -> String {
  name := "strata$panicked"
  if !_l.requested.contains(name) {
    mut _l.requested.insert(name)
    made := core_routine(mut _l, "task", "panic_of", [])
    mut f := new_frame(name, 2)
    mut f.builder.by_hand = true
    panic_value := word(mut f.builder, CallNamed { function: made, arguments: [0, 1] })
    err_tag := core_tag(mut _l, "types", "Err")
    block := make_block(mut _l, mut f, err_tag, [panic_value])
    finish_frame(mut _l, mut f, block)
    return_frame(mut _l, mut f)
  }
  name
}

/// A call of the runtime that starts a task in the scope whose handle is in `scope` (-1: the innermost the running task has open): the task's handle. `result` is the type of the task's value; `stack` and `placement` are slots, or -1 for the program's stack and anywhere.
fn spawn_task(mut _l: Lowering, mut _f: Frame, _scope: Int, _closure: Int, _result: Expression, _is_supervised: Bool, _stack: Int, _placement: Int) -> Int {
  kind := kind_of(mut _l, _result)
  scope_handle := if _scope >= 0 {
    read_slot(mut _f, _scope)
  } else {
    constant(mut _f.builder, 0)
  }
  copier := copy_address(mut _l, mut _f, kind)
  release := release_address(mut _l, mut _f, kind)
  mut on_panic := constant(mut _f.builder, 0)
  mut flag := constant(mut _f.builder, 0)
  if _is_supervised {
    routine := panicked_routine(mut _l)
    on_panic = word(mut _f.builder, FunctionAddress { function: routine })
    flag = constant(mut _f.builder, 1)
  }
  stack := if _stack >= 0 {
    read_slot(mut _f, _stack)
  } else {
    constant(mut _f.builder, 0)
  }
  placement := if _placement >= 0 {
    read_slot(mut _f, _placement)
  } else {
    constant(mut _f.builder, -1)
  }
  foreign_call(mut _l, mut _f, "strata_task_spawn", [scope_handle, _closure, copier, release, on_panic, stack, placement, flag])
}

/// `spawn e` (SPEC.md 9.1, 9.2, 9.9): the expression as a closure of no parameter, which the runtime copies for the task.
fn lower_spawn(mut _l: Lowering, mut _f: Frame, _expression: Expression, _is_supervised: Bool, _stack: Expression?, _on: Expression?, _task: Expression) -> Int {
  mut stack := -1
  match _stack {
    Some(bytes_wanted) => {
      given := lower_expression(mut _l, mut _f, bytes_wanted)
      bytes := foreign_call(mut _l, mut _f, "strata_int_word", [given])
      stack = kept(mut _f, bytes)
    },
    None => {},
  }
  mut placement := -1
  match _on {
    Some(place) => {
      given := lower_expression(mut _l, mut _f, place)
      routine := core_routine(mut _l, "task", "placement_word", [])
      number := word(mut _f.builder, CallNamed { function: routine, arguments: [given] })
      placement = kept(mut _f, number)
    },
    None => {},
  }
  result := type_arguments(concrete(_l, _expression._type)).get(0) or unknown_type()
  closure := lower_closure(mut _l, mut _f, [], _task, if _is_supervised {
    Some(result)
  } else {
    None
  })
  set_kind(mut _f.builder, closure, closure_kind(mut _l))
  scope_handle := scope_slot(_f)
  spawn_task(mut _l, mut _f, scope_handle, closure, result, _is_supervised, stack, placement)
}

/// `await` of a value of a type (SPEC.md 9.1): a task's value, the values of a list of tasks, or a tuple of what `await` of each element gives.
fn await_value(mut _l: Lowering, mut _f: Frame, _type: Expression, _value: Int) -> Int {
  if is_core(_l, _type, "task", "Task") {
    routine := core_routine(mut _l, "task", "awaited", type_arguments(_type))
    return word(mut _f.builder, CallNamed { function: routine, arguments: [_value] })
  }
  if is_core(_l, _type, "collections", "List") {
    element := without_names(_l.index, type_arguments(_type).get(0) or unknown_type())
    if is_core(_l, element, "task", "Task") {
      routine := core_routine(mut _l, "task", "awaited_all", type_arguments(element))
      return word(mut _f.builder, CallNamed { function: routine, arguments: [_value] })
    }
  }
  match _type.form {
    TupleType { elements } => {
      whole := kept(mut _f, _value)
      mut slots: List[Int] = []
      mut offset := 1
      for element in elements {
        tuple := read_slot(mut _f, whole)
        part := word(mut _f.builder, Load { address: tuple, offset })
        part_type := without_names(_l.index, element)
        got := await_value(mut _l, mut _f, part_type, part)
        mut slots.push(kept(mut _f, got))
        offset += 1
      }
      mut values: List[Int] = []
      for slot in slots {
        mut values.push(read_slot(mut _f, slot))
      }
      make_block(mut _l, mut _f, 0, values)
    },
    _ => {
      report(mut _l, f"an `await` of a value of the type {type_key(_type)}: a task, a list of tasks and a tuple of those are lowered")
      constant(mut _f.builder, 0)
    },
  }
}

/// What a `select` arm binds, in a new slot, from the outcome the runtime gives for the arm it carried out (0: a value was taken or sent): for a `recv`, whose type is an `Option`, `Some` of the value taken or `None`; for a `send`, `Ok(())` or `Err(NoReceiver)`.
fn select_bound(mut _l: Lowering, mut _f: Frame, _operation: Expression, _outcome: Int) -> Int {
  result := new_slot(mut _f.builder)
  zero := constant(mut _f.builder, 0)
  bit := emit(mut _f.builder, Bit, Compare { comparison: Equal, left: _outcome, right: zero })
  done := new_block(mut _f.builder)
  ended := new_block(mut _f.builder)
  after := new_block(mut _f.builder)
  end_block(mut _f.builder, Branch { condition: bit, then: done, otherwise: ended }, done)
  if is_core(_l, _operation, "types", "Option") {
    received := foreign_call(mut _l, mut _f, "strata_channel_received", [])
    taken := word(mut _f.builder, Take { value: received })
    taken_type := without_names(_l.index, type_arguments(_operation).get(0) or unknown_type())
    _ := typed(mut _l, mut _f, taken, taken_type)
    some_tag := core_tag(mut _l, "types", "Some")
    some := make_block(mut _l, mut _f, some_tag, [taken])
    _ := typed(mut _l, mut _f, some, _operation)
    effect(mut _f.builder, WriteSlot { slot: result, value: some })
    end_block(mut _f.builder, Jump { block: after }, ended)
    none := constant(mut _f.builder, core_tag(mut _l, "types", "None"))
    effect(mut _f.builder, WriteSlot { slot: result, value: none })
  } else {
    unit := constant(mut _f.builder, 0)
    ok_tag := core_tag(mut _l, "types", "Ok")
    ok := make_block(mut _l, mut _f, ok_tag, [unit])
    _ := typed(mut _l, mut _f, ok, _operation)
    effect(mut _f.builder, WriteSlot { slot: result, value: ok })
    end_block(mut _f.builder, Jump { block: after }, ended)
    atom := constant(mut _f.builder, core_tag(mut _l, "channel", "NoReceiver"))
    err_tag := core_tag(mut _l, "types", "Err")
    err := make_block(mut _l, mut _f, err_tag, [atom])
    _ := typed(mut _l, mut _f, err, _operation)
    effect(mut _f.builder, WriteSlot { slot: result, value: err })
  }
  end_block(mut _f.builder, Jump { block: after }, after)
  result
}

/// `select` (SPEC.md 9.4): each arm's operation is evaluated while the runtime takes a send or a receive as an arm to add, not to carry out; the runtime then waits, carries out one arm, and the code goes to that arm's body with what it binds.
fn lower_select(mut _l: Lowering, mut _f: Frame, _arms: List[SelectArm]) -> Int {
  _ := foreign_call(mut _l, mut _f, "strata_select_begin", [])
  mut bodies: List[Int] = []
  mut number := 0
  for arm in _arms {
    given := lower_expression(mut _l, mut _f, arm.operation)
    if is_core(_l, concrete(_l, arm.operation._type), "channel", "Deadline") {
      at := word(mut _f.builder, Load { address: given, offset: 1 })
      _ := foreign_call(mut _l, mut _f, "strata_select_deadline", [at])
    }
    index := constant(mut _f.builder, number)
    _ := foreign_call(mut _l, mut _f, "strata_select_arm", [index])
    mut bodies.push(_l.next)
    match arm.binding {
      Some(pattern) => skip(mut _l, PatternNode(pattern)),
      None => {},
    }
    skip(mut _l, ExpressionNode(arm.body))
    _ := take(mut _l)
    number += 1
  }
  end := _l.next
  chosen := foreign_call(mut _l, mut _f, "strata_select_wait", [])
  which := kept(mut _f, chosen)
  result := new_slot(mut _f.builder)
  after := new_block(mut _f.builder)
  number = 0
  for arm in _arms {
    now := read_slot(mut _f, which)
    wanted := constant(mut _f.builder, number)
    bit := emit(mut _f.builder, Bit, Compare { comparison: Equal, left: now, right: wanted })
    here := new_block(mut _f.builder)
    other := new_block(mut _f.builder)
    end_block(mut _f.builder, Branch { condition: bit, then: here, otherwise: other }, here)
    mut _l.next = bodies.get(number) or 0
    operation := concrete(_l, arm.operation._type)
    if !is_core(_l, operation, "channel", "Deadline") {
      outcome := foreign_call(mut _l, mut _f, "strata_select_outcome", [])
      bound := select_bound(mut _l, mut _f, operation, outcome)
      match arm.binding {
        Some(pattern) => {
          start := _l.next
          skip(mut _l, PatternNode(pattern))
          bind_pattern(mut _l, mut _f, bound, pattern, start)
        },
        None => {},
      }
    }
    value := lower_expression(mut _l, mut _f, arm.body)
    effect(mut _f.builder, WriteSlot { slot: result, value })
    end_block(mut _f.builder, Jump { block: after }, other)
    number += 1
  }
  panic(mut _l, mut _f, "a `select` carried out no arm")
  end_block(mut _f.builder, Unreachable, after)
  mut _l.next = end
  read_slot(mut _f, result)
}

/// `race` (SPEC.md 9.5): each arm's operation is a task of a scope of its own; the runtime gives the first arm to end, once every other arm was cancelled and has stopped; the winner's body runs with its value after that scope has ended.
fn lower_race(mut _l: Lowering, mut _f: Frame, _arms: List[RaceArm]) -> Int {
  made := foreign_call(mut _l, mut _f, "strata_race_begin", [])
  race_slot := kept(mut _f, made)
  mut bodies: List[Int] = []
  mut handles: List[Int] = []
  mut results: List[Expression] = []
  for arm in _arms {
    given := concrete(_l, arm.task._type)
    if is_core(_l, given, "channel", "Deadline") {
      deadline := lower_expression(mut _l, mut _f, arm.task)
      at := word(mut _f.builder, Load { address: deadline, offset: 1 })
      scope_handle := read_slot(mut _f, race_slot)
      _ := foreign_call(mut _l, mut _f, "strata_race_deadline", [scope_handle, at])
      mut handles.push(-1)
      mut results.push(given)
    } else {
      whole := if arm._supervised {
        core_type(_l, "types", "Result", [given, core_type(_l, "task", "Panic", [])])
      } else {
        given
      }
      closure := lower_closure(mut _l, mut _f, [], arm.task, if arm._supervised {
        Some(whole)
      } else {
        None
      })
      set_kind(mut _f.builder, closure, closure_kind(mut _l))
      handle := spawn_task(mut _l, mut _f, race_slot, closure, whole, arm._supervised, -1, -1)
      mut handles.push(kept(mut _f, handle))
      mut results.push(whole)
    }
    mut bodies.push(_l.next)
    match arm.binding {
      Some(pattern) => skip(mut _l, PatternNode(pattern)),
      None => {},
    }
    skip(mut _l, ExpressionNode(arm.body))
    _ := take(mut _l)
  }
  end := _l.next
  waited := read_slot(mut _f, race_slot)
  won := foreign_call(mut _l, mut _f, "strata_race_wait", [waited])
  which := kept(mut _f, won)
  result := new_slot(mut _f.builder)
  after := new_block(mut _f.builder)
  mut number := 0
  for arm in _arms {
    now := read_slot(mut _f, which)
    wanted := constant(mut _f.builder, number)
    bit := emit(mut _f.builder, Bit, Compare { comparison: Equal, left: now, right: wanted })
    here := new_block(mut _f.builder)
    other := new_block(mut _f.builder)
    end_block(mut _f.builder, Branch { condition: bit, then: here, otherwise: other }, here)
    mut _l.next = bodies.get(number) or 0
    handle := handles.get(number) or -1
    mut bound := -1
    if handle >= 0 {
      task_handle := read_slot(mut _f, handle)
      value := foreign_call(mut _l, mut _f, "strata_task_await", [task_handle])
      _ := typed(mut _l, mut _f, value, results.get(number) or unknown_type())
      bound = kept(mut _f, value)
    }
    scope_handle := read_slot(mut _f, race_slot)
    _ := foreign_call(mut _l, mut _f, "strata_scope_end", [scope_handle])
    match arm.binding {
      Some(pattern) => {
        start := _l.next
        skip(mut _l, PatternNode(pattern))
        if bound >= 0 {
          bind_pattern(mut _l, mut _f, bound, pattern, start)
        }
      },
      None => {},
    }
    body := lower_expression(mut _l, mut _f, arm.body)
    effect(mut _f.builder, WriteSlot { slot: result, value: body })
    end_block(mut _f.builder, Jump { block: after }, other)
    number += 1
  }
  panic(mut _l, mut _f, "a `race` had no winner")
  end_block(mut _f.builder, Unreachable, after)
  mut _l.next = end
  read_slot(mut _f, result)
}

/// The address of the routine that lets go of what a lambda's block captured, whose kinds are `kinds` in the block's order; the word 0 when none of it is counted.
fn closure_release(mut _l: Lowering, mut _f: Frame, _lambda: String, _kinds: List[Kind]) -> Int {
  mut counted := false
  for kind in _kinds {
    if kind is Counted {
      counted = true
    }
  }
  if !counted {
    return constant(mut _f.builder, 0)
  }
  name := _lambda + "$release"
  mut b := new_builder(name, 1)
  mut b.by_hand = true
  mut offset := 4
  for kind in _kinds {
    match kind {
      Counted { release } => {
        held := word(mut b, Load { address: 0, offset })
        effect(mut b, Release { value: held, release })
      },
      Plain => {},
    }
    offset += 1
  }
  zero := constant(mut b, 0)
  dead := new_block(mut b)
  end_block(mut b, ReturnValue { value: zero }, dead)
  mut _l.routines.push(finish(b))
  word(mut _f.builder, FunctionAddress { function: name })
}

/// The default of the field `id` of the type defined at `owner`, lowered in that definition.
fn lower_field_default(mut _l: Lowering, mut _f: Frame, _owner: Home?, _id: Id) -> Int {
  match _owner {
    Some(home) => match field_types(home.top).get(_id) {
      Some(placed) => match placed.default {
        Some(default) => {
          return lower_default(mut _l, mut _f, home, placed.start + size(ExpressionNode(placed.declared)), default, Dict {})
        },
        None => {},
      },
      None => {},
    },
    None => {},
  }
  report(mut _l, "a record literal leaves out a field with no default")
  constant(mut _f.builder, 0)
}

/// A record's block: `tag`, then a word for each field of `declared`, from the fields given, else from `base`, else the field's default.
fn lower_record(mut _l: Lowering, mut _f: Frame, _tag: Int, _declared: List[Id], _types: List[Expression], _base: Expression?, _given: List[FieldValue], _owner: Home?) -> Int {
  mut expressions: List[Expression] = []
  mut first := 0
  match _base {
    Some(expression) => {
      mut expressions.push(expression)
      first = 1
    },
    None => {},
  }
  for field in _given {
    mut expressions.push(field.value)
  }
  operands := lower_operands(mut _l, mut _f, expressions)
  mut values: List[Int] = []
  mut offset := 1
  for id in _declared {
    mut found := -1
    mut position := first
    for field in _given {
      if field.field.id == id {
        found = operands.get(position) or 0
      }
      position += 1
    }
    if found < 0 {
      if first == 1 {
        loaded := word(mut _f.builder, Load { address: operands.get(0) or 0, offset })
        found = typed(mut _l, mut _f, loaded, _types.get(offset - 1) or unknown_type())
      } else {
        found = lower_field_default(mut _l, mut _f, _owner, id)
      }
    }
    mut values.push(found)
    offset += 1
  }
  make_block(mut _l, mut _f, _tag, values)
}

/// A value of a named type built from its contents, checked against the refinements of its fields' types and of its own.
fn lower_construct(mut _l: Lowering, mut _f: Frame, _expression: Expression, _named: Key, _value: Expression) -> Int {
  built := build_construct(mut _l, mut _f, _expression, _named, _value)
  mut owner: Home? = None
  match entry_of(_l.index, _named) {
    Some(entry) => match entry {
      MemberEntry { module, owner: definition, .. } => {
        owner = Some(Home { module, top: definition, method: 0 })
      },
      TypeEntry { module, definition, .. } => {
        owner = Some(Home { module, top: definition, method: 0 })
      },
      _ => {},
    },
    None => {},
  }
  slot := kept(mut _f, built)
  match owner {
    Some(home) => {
      match _value.form {
        RecordLiteral { .. } => {
          placed := field_types(home.top)
          payload := payload_type(_l.index, concrete(_l, _expression._type), _named) or unknown_type()
          match payload.form {
            RecordType { fields, .. } => {
              mut offset := 1
              for field in fields {
                match placed.get(field.id) {
                  Some(found) => {
                    if refines(_l, found.declared) {
                      whole := read_slot(mut _f, slot)
                      loaded := word(mut _f.builder, Load { address: whole, offset })
                      held := typed(mut _l, mut _f, loaded, field._type)
                      part := kept(mut _f, held)
                      check_in_definition(mut _l, mut _f, home.module, home.top, found, part, "a field")
                    }
                  },
                  None => {},
                }
                offset += 1
              }
            },
            _ => {},
          }
        },
        _ => {},
      }
    },
    None => {},
  }
  match _expression._type {
    Some(declared) => check_refinement(mut _l, mut _f, declared, -1, slot, "a value built"),
    None => {},
  }
  read_slot(mut _f, slot)
}

fn build_construct(mut _l: Lowering, mut _f: Frame, _expression: Expression, _named: Key, _value: Expression) -> Int {
  mut tag := 0
  match entry_of(_l.index, _named) {
    Some(entry) => match entry {
      MemberEntry { tag: found, .. } => {
        tag = found
      },
      TypeEntry { tag: found, .. } => {
        tag = found
      },
      _ => {
        name := name_of(_l.index, _named)
        report(mut _l, f"`{name}` is not a type to build a value of")
      },
    },
    None => report(mut _l, f"nothing defines {key_text(_named)}"),
  }
  payload := payload_type(_l.index, concrete(_l, _expression._type), _named) or unknown_type()
  match payload.form {
    RecordType { fields, .. } => match _value.form {
      RecordLiteral { base, fields: given } => {
        mut declared: List[Id] = []
        mut types: List[Expression] = []
        for field in fields {
          mut declared.push(field.id)
          mut types.push(field._type)
        }
        mut owner: Home? = None
        match entry_of(_l.index, _named) {
          Some(entry) => match entry {
            MemberEntry { module, owner: definition, .. } => {
              owner = Some(Home { module, top: definition, method: 0 })
            },
            TypeEntry { module, definition, .. } => {
              owner = Some(Home { module, top: definition, method: 0 })
            },
            _ => {},
          },
          None => {},
        }
        block := lower_record(mut _l, mut _f, tag, declared, types, base, given, owner)
        _ := take(mut _l)
        block
      },
      _ => {
        report(mut _l, "a record built from a value that is not a record literal")
        skip_type(mut _l, mut _f, _value)
      },
    },
    TupleType { elements } => match _value.form {
      Tuple { elements: given } => {
        values := lower_operands(mut _l, mut _f, given)
        _ := take(mut _l)
        make_block(mut _l, mut _f, tag, values)
      },
      _ => {
        whole := lower_expression(mut _l, mut _f, _value)
        mut values: List[Int] = []
        mut position := 0
        for element in elements {
          loaded := word(mut _f.builder, Load { address: whole, offset: position + 1 })
          mut values.push(typed(mut _l, mut _f, loaded, element))
          position += 1
        }
        make_block(mut _l, mut _f, tag, values)
      },
    },
    _ => {
      inner := lower_expression(mut _l, mut _f, _value)
      make_block(mut _l, mut _f, tag, [inner])
    },
  }
}

/// The type arguments a call gives its callee: what the arguments' types and the call's type say of each type parameter.
fn call_type_arguments(_l: Lowering, _home: Home, _layout: FunctionLayout, _interface: Interface, _arguments: List[Argument], _result: Expression?) -> List[Expression] {
  mut found: Dict[Int, Expression] = Dict {}
  for parameter in _interface.parameters {
    for argument in _arguments {
      match parameter.id {
        Some(id) => {
          if argument.parameter.id == id {
            declared := if parameter._type.form is SelfType {
              match _home.top.form {
                Impl { target, .. } => target,
                _ => parameter._type,
              }
            } else {
              parameter._type
            }
            bind_type_parameters(_layout.type_parameters, declared, concrete(_l, argument.value._type), mut found)
          }
        },
        None => {},
      }
    }
  }
  bind_type_parameters(_layout.type_parameters, _interface.result, concrete(_l, _result), mut found)
  arguments_in_order(_layout.type_parameters, found)
}

/// Whether an expression is a place that can be changed where it is: a variable, or a field or an element of one.
fn is_place(_expression: Expression) -> Bool {
  match _expression.form {
    Local { .. } => true,
    FieldAccess { record, .. } => is_place(record),
    TupleElement { tuple, .. } => is_place(tuple),
    _ => false,
  }
}

/// A parameter's default, lowered in its function's definition for a call that leaves the parameter out.
fn lower_default(mut _l: Lowering, mut _f: Frame, _home: Home, _start: Int, _default: Expression, _given: Dict[Int, Variable]) -> Int {
  module := _l.module
  source := _l.source
  definition := _l.definition
  next := _l.next
  bindings := _l.bindings
  variables := _f.variables
  mut _l.module = _home.module
  mut _l.source = _l.index.modules.get(module_text(_home.module)) or source
  mut _l.definition = _home.top.id
  mut _l.next = _start
  mut _l.bindings = Dict {}
  mut _f.variables = _given
  value := lower_expression(mut _l, mut _f, _default)
  mut _l.module = module
  mut _l.source = source
  mut _l.definition = definition
  mut _l.next = next
  mut _l.bindings = bindings
  mut _f.variables = variables
  value
}

fn lower_call(mut _l: Lowering, mut _f: Frame, _expression: Expression, _target: Target, _arguments: List[Argument]) -> Int {
  match _target {
    Static { definition, .. } => match entry_of(_l.index, definition) {
      Some(entry) => match entry {
        FunctionEntry { home } => match _l.count_operations.get(key_text(definition)) {
          Some(operation) => lower_count_operation(mut _l, mut _f, operation, _arguments),
          None => lower_function_call(mut _l, mut _f, _expression, definition, home, _arguments),
        },
        ForeignEntry { symbol, waits, .. } => {
          values := lower_arguments(mut _l, mut _f, _arguments)
          if waits {
            // the arguments in a block the caller holds while a helper thread makes the call (SPEC.md 9.13)
            block := allocate(mut _l, mut _f, values.len())
            mut offset := 0
            for value in values {
              effect(mut _f.builder, Store { address: block, offset, value })
              offset += 1
            }
            held := word(mut _f.builder, Take { value: block })
            set_kind(mut _f.builder, held, leaf_kind(mut _l))
            declare_foreign(mut _l, symbol, values.len())
            function := word(mut _f.builder, FunctionAddress { function: symbol })
            count := constant(mut _f.builder, values.len())
            foreign_call(mut _l, mut _f, "strata_blocking_call", [function, held, count])
          } else {
            foreign_call(mut _l, mut _f, symbol, values)
          }
        },
        PrimitiveEntry { name } => {
          mut subject := unknown_type()
          match _arguments.get(0) {
            Some(first) => {
              subject = concrete(_l, first.value._type)
            },
            None => {},
          }
          values := lower_arguments(mut _l, mut _f, _arguments)
          if name == "copy_routine_of" {
            kind := kind_of(mut _l, subject)
            copy_address(mut _l, mut _f, kind)
          } else if name == "hash_of" {
            hash_value(mut _l, mut _f, subject, values.get(0) or 0)
          } else if name == "same_value" {
            equal_values(mut _l, mut _f, subject, values.get(0) or 0, values.get(1) or 0)
          } else if name == ".List.sorted" {
            element := type_arguments(subject)
            less := request_generated(mut _l, "strata$less", element.get(0) or unknown_type(), LessInstance { subject: element.get(0) or unknown_type() })
            address := word(mut _f.builder, FunctionAddress { function: less })
            none := constant(mut _f.builder, 0)
            closure := make_block(mut _l, mut _f, 0, [address, none, none])
            set_kind(mut _f.builder, closure, closure_kind(mut _l))
            sorted := core_routine(mut _l, "collections", "List.sorted_by", element)
            word(mut _f.builder, CallNamed { function: sorted, arguments: [values.get(0) or 0, closure] })
          } else {
            lower_primitive(mut _l, mut _f, name, values)
          }
        },
        TraitMethodEntry { implemented, name, .. } => {
          mut subject := unknown_type()
          match _arguments.get(0) {
            Some(first) => {
              subject = concrete(_l, first.value._type)
            },
            None => {},
          }
          values := lower_arguments(mut _l, mut _f, _arguments)
          call_method(mut _l, mut _f, implemented, name, subject, values)
        },
        _ => {
          name := name_of(_l.index, definition)
          report(mut _l, f"a call of `{name}`, which is not a function")
          skip_type(mut _l, mut _f, _expression)
        },
      },
      None => {
        report(mut _l, f"a call of {key_text(definition)}, which nothing defines")
        skip_type(mut _l, mut _f, _expression)
      },
    },
    Value { function } => {
      mut expressions: List[Expression] = [function]
      for argument in _arguments {
        mut expressions.push(argument.value)
      }
      values := lower_operands(mut _l, mut _f, expressions)
      closure := values.get(0) or 0
      address := word(mut _f.builder, Load { address: closure, offset: 1 })
      word(mut _f.builder, CallAddress { address, arguments: values })
    },
    Bound { type_parameter, method } => {
      subject := _l.bindings.get(type_parameter) or _l.self_type
      match entry_of(_l.index, method) {
        Some(entry) => match entry {
          TraitMethodEntry { implemented, name, .. } => {
            values := lower_arguments(mut _l, mut _f, _arguments)
            call_method(mut _l, mut _f, implemented, name, subject, values)
          },
          _ => {
            report(mut _l, "a call of a bound's method that is not a trait's")
            skip_type(mut _l, mut _f, _expression)
          },
        },
        None => {
          report(mut _l, "a call of a bound's method nothing defines")
          skip_type(mut _l, mut _f, _expression)
        },
      }
    },
    Dynamic { method } => match entry_of(_l.index, method) {
      Some(entry) => match entry {
        TraitMethodEntry { implemented, name, home, .. } => {
          values := lower_arguments(mut _l, mut _f, _arguments)
          routine := request(mut _l, Instance {
            name: "strata$dynamic<" + key_text(method) + ">",
            home,
            arguments: [],
            kind: DynamicInstance { implemented, method: name },
          })
          word(mut _f.builder, CallNamed { function: routine, arguments: values })
        },
        _ => {
          report(mut _l, "a call through a trait value of a method that is not a trait's")
          skip_type(mut _l, mut _f, _expression)
        },
      },
      None => {
        report(mut _l, "a call through a trait value of a method nothing defines")
        skip_type(mut _l, mut _f, _expression)
      },
    },
  }
}

/// The code of a primitive of core: a word seen as another type, or an integer operation as a call of the runtime.
fn lower_primitive(mut _l: Lowering, mut _f: Frame, _name: String, _values: List[Int]) -> Int {
  first := _values.get(0) or 0
  if _name == "word_of" || _name == "value_of" {
    return word(mut _f.builder, Same { value: first })
  }
  match integer_primitive(_name) {
    Some(call) => match call {
      SameWord => word(mut _f.builder, Same { value: first }),
      RuntimeCall { symbol, swapped, constants } => {
        mut arguments: List[Int] = []
        if swapped {
          mut arguments.push(_values.get(1) or 0)
          mut arguments.push(first)
        } else {
          arguments = _values
        }
        for value in constants {
          mut arguments.push(constant(mut _f.builder, value))
        }
        given := foreign_call(mut _l, mut _f, symbol, arguments)
        if gives_int(symbol) {
          made := word(mut _f.builder, Take { value: given })
          set_kind(mut _f.builder, made, leaf_kind(mut _l))
          made
        } else {
          given
        }
      },
      CheckedFromInt { width: wide, signed } => {
        given := kept(mut _f, first)
        width := constant(mut _f.builder, wide)
        to := constant(mut _f.builder, signed)
        fits := foreign_call(mut _l, mut _f, "strata_int_fits", [first, width, to])
        bit := truth(mut _f.builder, fits)
        result := new_slot(mut _f.builder)
        inside := new_block(mut _f.builder)
        outside := new_block(mut _f.builder)
        after := new_block(mut _f.builder)
        end_block(mut _f.builder, Branch { condition: bit, then: inside, otherwise: outside }, inside)
        held := read_slot(mut _f, given)
        value := foreign_call(mut _l, mut _f, "strata_int_word", [held])
        ok_tag := core_tag(mut _l, "types", "Ok")
        ok := make_block(mut _l, mut _f, ok_tag, [value])
        effect(mut _f.builder, WriteSlot { slot: result, value: ok })
        end_block(mut _f.builder, Jump { block: after }, outside)
        reason := core_tag(mut _l, "numbers", "OutOfRange")
        atom := constant(mut _f.builder, reason)
        err_tag := core_tag(mut _l, "types", "Err")
        err := make_block(mut _l, mut _f, err_tag, [atom])
        effect(mut _f.builder, WriteSlot { slot: result, value: err })
        end_block(mut _f.builder, Jump { block: after }, after)
        read_slot(mut _f, result)
      },
      CheckedConversion { from_signed, width: wide, signed } => {
        given := kept(mut _f, first)
        from := constant(mut _f.builder, from_signed)
        width := constant(mut _f.builder, wide)
        to := constant(mut _f.builder, signed)
        fits := foreign_call(mut _l, mut _f, "strata_integer_fits", [first, from, width, to])
        bit := truth(mut _f.builder, fits)
        result := new_slot(mut _f.builder)
        inside := new_block(mut _f.builder)
        outside := new_block(mut _f.builder)
        after := new_block(mut _f.builder)
        end_block(mut _f.builder, Branch { condition: bit, then: inside, otherwise: outside }, inside)
        value := read_slot(mut _f, given)
        ok_tag := core_tag(mut _l, "types", "Ok")
        ok := make_block(mut _l, mut _f, ok_tag, [value])
        effect(mut _f.builder, WriteSlot { slot: result, value: ok })
        end_block(mut _f.builder, Jump { block: after }, outside)
        reason := core_tag(mut _l, "numbers", "OutOfRange")
        atom := constant(mut _f.builder, reason)
        err_tag := core_tag(mut _l, "types", "Err")
        err := make_block(mut _l, mut _f, err_tag, [atom])
        effect(mut _f.builder, WriteSlot { slot: result, value: err })
        end_block(mut _f.builder, Jump { block: after }, after)
        read_slot(mut _f, result)
      },
    },
    None => {
      report(mut _l, f"the primitive `{_name}` has no code")
      constant(mut _f.builder, 0)
    },
  }
}

/// Whether a C function of the runtime gives an `Int` the caller holds.
fn gives_int(_symbol: String) -> Bool {
  _symbol == "strata_int_add" || _symbol == "strata_int_sub" || _symbol == "strata_int_mul" || _symbol == "strata_int_div" || _symbol == "strata_int_rem" || _symbol == "strata_int_pow" || _symbol == "strata_int_neg" || _symbol == "strata_int_abs" || _symbol == "strata_int_shl" || _symbol == "strata_int_shr" || _symbol == "strata_int_and" || _symbol == "strata_int_or" || _symbol == "strata_int_xor" || _symbol == "strata_int_min" || _symbol == "strata_int_max" || _symbol == "strata_int_from_word" || _symbol == "strata_int_parse"
}

/// A call of one of core's count operations: `retain` and `release` change a count by hand, `held_once` reads one, `owned_of` says a word came with a count. The argument is lowered where it is used, with no slot of its own, so that it is not held once more while its count is read.
fn lower_count_operation(mut _l: Lowering, mut _f: Frame, _name: String, _arguments: List[Argument]) -> Int {
  mut value := 0
  for argument in _arguments {
    value = lower_expression(mut _l, mut _f, argument.value)
  }
  if _name == "retain" {
    effect(mut _f.builder, Retain { value })
    constant(mut _f.builder, 0)
  } else if _name == "release" {
    effect(mut _f.builder, Release { value, release: "strata_drop" })
    declare_foreign(mut _l, "strata_drop", 1)
    constant(mut _f.builder, 0)
  } else if _name == "held_once" {
    foreign_call(mut _l, mut _f, "strata_held_once", [value])
  } else {
    word(mut _f.builder, Take { value })
  }
}

/// The tag of a member or an atom of core, by the name core declares it with.
fn core_tag(mut _l: Lowering, _module: String, _name: String) -> Int {
  match core_key(_l.index, _module, _name) {
    Some(key) => match entry_of(_l.index, key) {
      Some(entry) => match entry {
        MemberEntry { tag, .. } => {
          return tag
        },
        AtomEntry { tag } => {
          return tag
        },
        _ => {},
      },
      None => {},
    },
    None => {},
  }
  report(mut _l, f"core declares no member `{_module}.{_name}`")
  0
}

fn lower_arguments(mut _l: Lowering, mut _f: Frame, _arguments: List[Argument]) -> List[Int] {
  mut expressions: List[Expression] = []
  for argument in _arguments {
    mut expressions.push(argument.value)
  }
  lower_operands(mut _l, mut _f, expressions)
}

/// A call of a function with a body: its arguments in parameter order, a default for each left out, the address of the place for each `mut` parameter.
fn lower_function_call(mut _l: Lowering, mut _f: Frame, _expression: Expression, _key: Key, _home: Home, _arguments: List[Argument]) -> Int {
  interface := match interface_at(_home) {
    Some(found) => found,
    None => {
      report(mut _l, "a call of a function whose definition was not found")
      return skip_type(mut _l, mut _f, _expression)
    },
  }
  layout := match layout_at(_home) {
    Some(found) => found,
    None => {
      return skip_type(mut _l, mut _f, _expression)
    },
  }
  type_arguments_given := call_type_arguments(_l, _home, layout, interface, _arguments, _expression._type)
  routine := request_function(mut _l, _key, _home, type_arguments_given)
  mut slots: List[Int] = []
  mut places: Dict[Int, Expression] = Dict {}
  mut lent: Dict[Int, Expression] = Dict {}
  mut pending: List[WriteBack] = []
  mut bound: Dict[Int, Variable] = Dict {}
  mut in_order: List[Expression] = []
  mut defaulted := false
  for parameter in interface.parameters {
    mut found := false
    for argument in _arguments {
      match parameter.id {
        Some(id) => {
          if argument.parameter.id == id {
            mut in_order.push(argument.value)
            found = true
          }
        },
        None => {},
      }
    }
    if !found {
      defaulted = true
    }
  }
  late := if defaulted {
    []
  } else {
    read_late(in_order)
  }
  mut position := 0
  for parameter in interface.parameters {
    mut given: Expression? = None
    for argument in _arguments {
      match parameter.id {
        Some(id) => {
          if argument.parameter.id == id {
            given = Some(argument.value)
          }
        },
        None => {},
      }
    }
    mut slot := -1
    match given {
      Some(expression) => {
        if !(parameter.mode is Mutable) && (late.get(position) or false) {
          skip(mut _l, ExpressionNode(expression))
          mut lent.insert(position, expression)
        } else if parameter.mode is Mutable {
          if is_place(expression) {
            skip(mut _l, ExpressionNode(expression))
            mut places.insert(position, expression)
          } else {
            value := lower_expression(mut _l, mut _f, expression)
            slot = kept(mut _f, value)
            mut pending.push(WriteBack { place: expression, slot })
            address := word(mut _f.builder, SlotAddress { slot })
            slot = kept(mut _f, address)
          }
        } else {
          value := lower_expression(mut _l, mut _f, expression)
          slot = kept(mut _f, value)
        }
      },
      None => match parameter.default {
        Some(default) => {
          value := lower_default(mut _l, mut _f, _home, layout.defaults.get(position) or 0, default, bound)
          slot = kept(mut _f, value)
        },
        None => {
          name := name_of(_l.index, _key)
          report(mut _l, f"a call of `{name}` leaves out a parameter with no default")
          zero := constant(mut _f.builder, 0)
          slot = kept(mut _f, zero)
        },
      },
    }
    mut slots.push(slot)
    if slot >= 0 {
      if parameter.mode is Mutable {
        mut bound.insert(layout.parameters.get(position) or 0, AddressVariable { slot })
      } else {
        mut bound.insert(layout.parameters.get(position) or 0, SlotVariable { slot })
      }
    }
    position += 1
  }
  mut values: List[Int] = []
  position = 0
  for slot in slots {
    if slot >= 0 {
      mut values.push(read_slot(mut _f, slot))
    } else {
      match places.get(position) {
        Some(place) => {
          mut values.push(place_address(mut _l, mut _f, place))
        },
        None => match lent.get(position) {
          Some(place) => {
            mut values.push(read_place(mut _l, mut _f, place))
          },
          None => {
            mut values.push(constant(mut _f.builder, 0))
          },
        },
      }
    }
    position += 1
  }
  result := word(mut _f.builder, CallNamed { function: routine, arguments: values })
  if pending.len() == 0 {
    return result
  }
  saved := kept(mut _f, result)
  for item in pending {
    store_place(mut _l, mut _f, item.place, item.slot)
  }
  read_slot(mut _f, saved)
}

fn lower_match(mut _l: Lowering, mut _f: Frame, _subject: Expression, _name: Pattern?, _arms: List[Arm]) -> Int {
  value := lower_expression(mut _l, mut _f, _subject)
  subject := kept(mut _f, value)
  match _name {
    Some(pattern) => {
      never := new_block(mut _f.builder)
      lower_pattern(mut _l, mut _f, subject, pattern, never)
    },
    None => {},
  }
  result := new_slot(mut _f.builder)
  done := new_block(mut _f.builder)
  for arm in _arms {
    next_arm := new_block(mut _f.builder)
    lower_pattern(mut _l, mut _f, subject, arm.pattern, next_arm)
    match arm.condition {
      Some(condition) => {
        outer := _f.it_slot
        outer_kind := _f.it_kind
        mut _f.it_slot = subject
        mut _f.it_kind = kind_read(mut _l, _subject._type)
        tested := lower_expression(mut _l, mut _f, condition)
        mut _f.it_slot = outer
        mut _f.it_kind = outer_kind
        bit := truth(mut _f.builder, tested)
        branch_or_fail(mut _f, bit, next_arm)
      },
      None => {},
    }
    body := lower_expression(mut _l, mut _f, arm.body)
    effect(mut _f.builder, WriteSlot { slot: result, value: body })
    _ := take(mut _l)
    end_block(mut _f.builder, Jump { block: done }, next_arm)
  }
  panic(mut _l, mut _f, "no arm of a match takes the value")
  end_block(mut _f.builder, Unreachable, done)
  read_slot(mut _f, result)
}

/// Tests the value in `slot` against a pattern and binds its variables: goes on in the open block when it matches, and to `fail` when it doesn't.
fn lower_pattern(mut _l: Lowering, mut _f: Frame, _slot: Int, _pattern: Pattern, _fail: Int) {
  match _pattern.form {
    Wildcard => {
      _ := take(mut _l)
    },
    Binding { mutable } => {
      node := take(mut _l)
      if mutable {
        mut _f.changeable.push(node)
      }
      read := read_slot(mut _f, _slot)
      kind := kind_read(mut _l, _pattern._type)
      set_kind(mut _f.builder, read, kind)
      slot := kept(mut _f, read)
      mut _f.variables.insert(node, SlotVariable { slot })
      mut _f.kinds.insert(node, kind)
      mut _f.bound.push(node)
    },
    LiteralPattern { value } => {
      mut tag := -1
      match value.form {
        Global { key } => match entry_of(_l.index, key) {
          Some(entry) => match entry {
            AtomEntry { tag: found } => {
              tag = found
            },
            _ => {},
          },
          None => {},
        },
        _ => {},
      }
      if tag >= 0 {
        skip(mut _l, ExpressionNode(value))
        subject := read_slot(mut _f, _slot)
        wanted := constant(mut _f.builder, tag)
        bit := emit(mut _f.builder, Bit, Compare { comparison: Equal, left: subject, right: wanted })
        branch_or_fail(mut _f, bit, _fail)
      } else {
        literal := lower_expression(mut _l, mut _f, value)
        subject := read_slot(mut _f, _slot)
        literal_type := concrete(_l, value._type)
        same := equal_values(mut _l, mut _f, literal_type, subject, literal)
        bit := truth(mut _f.builder, same)
        branch_or_fail(mut _f, bit, _fail)
      }
      _ := take(mut _l)
    },
    NamedPattern { named, inner } => {
      mut tag := 0
      match entry_of(_l.index, named) {
        Some(entry) => match entry {
          MemberEntry { tag: found, .. } => {
            tag = found
          },
          TypeEntry { tag: found, .. } => {
            tag = found
          },
          AtomEntry { tag: found } => {
            tag = found
          },
          _ => report(mut _l, "a pattern names something that is not a type"),
        },
        None => report(mut _l, "a pattern names something nothing defines"),
      }
      subject := read_slot(mut _f, _slot)
      held := tag_of(mut _f, subject)
      wanted := constant(mut _f.builder, tag)
      bit := emit(mut _f.builder, Bit, Compare { comparison: Equal, left: held, right: wanted })
      branch_or_fail(mut _f, bit, _fail)
      payload := payload_type(_l.index, concrete(_l, _pattern._type), named) or unknown_type()
      match payload.form {
        RecordType { fields, .. } => match inner.form {
          RecordPattern { fields: wanted_fields, .. } => {
            mut declared: List[Id] = []
            for field in fields {
              mut declared.push(field.id)
            }
            lower_field_patterns(mut _l, mut _f, _slot, declared, wanted_fields, _fail)
            _ := take(mut _l)
          },
          _ => lower_pattern(mut _l, mut _f, _slot, inner, _fail),
        },
        TupleType { elements } => match inner.form {
          TuplePattern { elements: wanted_elements } => {
            lower_element_patterns(mut _l, mut _f, _slot, wanted_elements, _fail)
            _ := take(mut _l)
          },
          _ => {
            if elements.len() >= 2 {
              lower_pattern(mut _l, mut _f, _slot, inner, _fail)
            } else {
              lower_inner_pattern(mut _l, mut _f, _slot, inner, _fail)
            }
          },
        },
        _ => lower_inner_pattern(mut _l, mut _f, _slot, inner, _fail),
      }
      _ := take(mut _l)
    },
    RecordPattern { fields, .. } => {
      mut declared: List[Id] = []
      match record_fields(_l.index, _l.source, concrete(_l, _pattern._type)) {
        Some(found) => {
          for field in found {
            mut declared.push(field.id)
          }
        },
        None => report(mut _l, "a record pattern whose type is not a record"),
      }
      lower_field_patterns(mut _l, mut _f, _slot, declared, fields, _fail)
      _ := take(mut _l)
    },
    TuplePattern { elements } => {
      lower_element_patterns(mut _l, mut _f, _slot, elements, _fail)
      _ := take(mut _l)
    },
    TypeTest { tested, binding } => {
      tags := tags_of(_l.index, concrete(_l, Some(tested)))
      if tags.len() == 0 {
        tested_type := type_key(concrete(_l, Some(tested)))
        report(mut _l, f"a test for the type {tested_type}, whose values hold no tag")
      }
      skip(mut _l, ExpressionNode(tested))
      ok := new_block(mut _f.builder)
      for tag in tags {
        subject := read_slot(mut _f, _slot)
        held := tag_of(mut _f, subject)
        wanted := constant(mut _f.builder, tag)
        bit := emit(mut _f.builder, Bit, Compare { comparison: Equal, left: held, right: wanted })
        other := new_block(mut _f.builder)
        end_block(mut _f.builder, Branch { condition: bit, then: ok, otherwise: other }, other)
      }
      end_block(mut _f.builder, Jump { block: _fail }, ok)
      match binding {
        Some(inner) => lower_pattern(mut _l, mut _f, _slot, inner, _fail),
        None => {},
      }
      _ := take(mut _l)
    },
    Alternatives { patterns } => {
      ok := new_block(mut _f.builder)
      mut first: List[Int] = []
      mut place := 0
      for alternative in patterns {
        other := new_block(mut _f.builder)
        mark := _f.bound.len()
        lower_pattern(mut _l, mut _f, _slot, alternative, other)
        own := _f.bound.drop(mark)
        if place == 0 {
          first = own
        } else {
          // the arm's body reads the first alternative's variables: each later alternative gives them its own, in the order it binds them
          mut position := 0
          for binder in own {
            match first.get(position) {
              Some(target) => match _f.variables.get(binder) {
                Some(variable) => match _f.variables.get(target) {
                  Some(shared) => {
                    value := read_variable(mut _f, variable)
                    write_variable(mut _f, shared, value)
                  },
                  None => {},
                },
                None => {},
              },
              None => {},
            }
            position += 1
          }
        }
        place += 1
        end_block(mut _f.builder, Jump { block: ok }, other)
      }
      end_block(mut _f.builder, Jump { block: _fail }, ok)
      _ := take(mut _l)
    },
    ListPattern { elements, rest } => {
      element := type_arguments(concrete(_l, _pattern._type))
      length := core_routine(mut _l, "collections", "List.len", element)
      item := core_routine(mut _l, "collections", "List.item", element)
      subject := read_slot(mut _f, _slot)
      count := word(mut _f.builder, CallNamed { function: length, arguments: [subject] })
      wanted := int_constant(mut _f, elements.len())
      fits := if rest is Some {
        emit(mut _f.builder, Bit, Compare { comparison: LessOrEqualSigned, left: wanted, right: count })
      } else {
        emit(mut _f.builder, Bit, Compare { comparison: Equal, left: wanted, right: count })
      }
      branch_or_fail(mut _f, fits, _fail)
      mut position := 0
      for inner in elements {
        whole := read_slot(mut _f, _slot)
        at := int_constant(mut _f, position)
        held := word(mut _f.builder, CallNamed { function: item, arguments: [whole, at] })
        part := kept(mut _f, held)
        lower_pattern(mut _l, mut _f, part, inner, _fail)
        position += 1
      }
      match rest {
        Some(inner) => {
          slice := core_routine(mut _l, "collections", "List.slice", element)
          whole := read_slot(mut _f, _slot)
          from := int_constant(mut _f, elements.len())
          to := word(mut _f.builder, CallNamed { function: length, arguments: [whole] })
          held := word(mut _f.builder, CallNamed { function: slice, arguments: [whole, from, to] })
          part := kept(mut _f, held)
          lower_pattern(mut _l, mut _f, part, inner, _fail)
        },
        None => {},
      }
      _ := take(mut _l)
    },
  }
}

/// The one word a wrapper holds, matched against `inner`.
fn lower_inner_pattern(mut _l: Lowering, mut _f: Frame, _slot: Int, _inner: Pattern, _fail: Int) {
  subject := read_slot(mut _f, _slot)
  loaded := word(mut _f.builder, Load { address: subject, offset: 1 })
  held := typed_read(mut _l, mut _f, loaded, _inner._type)
  slot := kept(mut _f, held)
  lower_pattern(mut _l, mut _f, slot, _inner, _fail)
}

fn lower_field_patterns(mut _l: Lowering, mut _f: Frame, _slot: Int, _declared: List[Id], _fields: List[FieldPattern], _fail: Int) {
  for field in _fields {
    mut offset := 0
    mut position := 1
    for id in _declared {
      if id == field.field.id {
        offset = position
      }
      position += 1
    }
    if offset == 0 {
      report(mut _l, "a record pattern names a field its type does not have")
    }
    subject := read_slot(mut _f, _slot)
    loaded := word(mut _f.builder, Load { address: subject, offset })
    held := typed_read(mut _l, mut _f, loaded, field.pattern._type)
    slot := kept(mut _f, held)
    lower_pattern(mut _l, mut _f, slot, field.pattern, _fail)
  }
}

fn lower_element_patterns(mut _l: Lowering, mut _f: Frame, _slot: Int, _elements: List[Pattern], _fail: Int) {
  mut offset := 1
  for element in _elements {
    subject := read_slot(mut _f, _slot)
    loaded := word(mut _f.builder, Load { address: subject, offset })
    held := typed_read(mut _l, mut _f, loaded, element._type)
    slot := kept(mut _f, held)
    lower_pattern(mut _l, mut _f, slot, element, _fail)
    offset += 1
  }
}

/// Binds an irrefutable pattern of a statement to the value in `slot`. The pattern's nodes start at `start`.
fn bind_pattern(mut _l: Lowering, mut _f: Frame, _slot: Int, _pattern: Pattern, _start: Int) {
  after := _l.next
  mut _l.next = _start
  fail := new_block(mut _f.builder)
  lower_pattern(mut _l, mut _f, _slot, _pattern, fail)
  ok := new_block(mut _f.builder)
  end_block(mut _f.builder, Jump { block: ok }, fail)
  panic(mut _l, mut _f, "a binding's pattern does not take the value")
  end_block(mut _f.builder, Unreachable, ok)
  mut _l.next = after
}

fn lower_statement(mut _l: Lowering, mut _f: Frame, _statement: Statement) {
  match _statement {
    Bind { pattern, value } => {
      start := _l.next
      skip(mut _l, PatternNode(pattern))
      bound := lower_expression(mut _l, mut _f, value)
      slot := kept(mut _f, bound)
      bind_pattern(mut _l, mut _f, slot, pattern, start)
      match pattern._type {
        Some(declared) => {
          if pattern.form is Binding {
            check_refinement(mut _l, mut _f, declared, -1, slot, "a binding")
          }
        },
        None => {},
      }
      _ := take(mut _l)
    },
    Assign { place, value } => {
      skip(mut _l, ExpressionNode(place))
      given := lower_expression(mut _l, mut _f, value)
      slot := kept(mut _f, given)
      store_place(mut _l, mut _f, place, slot)
      _ := take(mut _l)
    },
    While { condition, invariants, _decreases, body } => {
      head := new_block(mut _f.builder)
      inside := new_block(mut _f.builder)
      after := new_block(mut _f.builder)
      end_block(mut _f.builder, Jump { block: head }, head)
      poll(mut _l, mut _f)
      tested := lower_expression(mut _l, mut _f, condition)
      bit := truth(mut _f.builder, tested)
      end_block(mut _f.builder, Branch { condition: bit, then: inside, otherwise: after }, inside)
      for clause in invariants {
        skip(mut _l, ExpressionNode(clause))
      }
      for measure in _decreases {
        skip(mut _l, ExpressionNode(measure))
      }
      mut _f.loops.push(Loop { continue_to: head, break_to: after, regions: _f.regions.len() })
      _ := lower_expression(mut _l, mut _f, body)
      _ := mut _f.loops.pop()
      end_block(mut _f.builder, Jump { block: head }, after)
      _ := take(mut _l)
    },
    For { pattern, iterable, invariants, _decreases, body, .. } => {
      lower_for(mut _l, mut _f, pattern, iterable, invariants + _decreases, body)
      _ := take(mut _l)
    },
    Assert { condition, proof } => {
      tested := lower_expression(mut _l, mut _f, condition)
      check(mut _l, mut _f, tested, "an assertion is false")
      match proof {
        Some(steps) => skip(mut _l, ExpressionNode(steps)),
        None => {},
      }
      _ := take(mut _l)
    },
    Evaluate { value } => {
      _ := lower_expression(mut _l, mut _f, value)
      _ := take(mut _l)
    },
    _ => skip(mut _l, StatementNode(_statement)),
  }
}

fn same_key(_left: Key?, _right: Key?) -> Bool {
  match _left {
    Some(first) => match _right {
      Some(second) => key_text(first) == key_text(second),
      None => false,
    },
    None => false,
  }
}

/// A `for` over a range of integers or over a list: a counter from the first index to the limit, the pattern bound to each item.
fn lower_for(mut _l: Lowering, mut _f: Frame, _pattern: Pattern, _iterable: Expression, _clauses: List[Expression], _body: Expression) {
  start := _l.next
  skip(mut _l, PatternNode(_pattern))
  subject := concrete(_l, _iterable._type)
  whole := lower_expression(mut _l, mut _f, _iterable)
  source := kept(mut _f, whole)
  for clause in _clauses {
    skip(mut _l, ExpressionNode(clause))
  }
  head_of := head_key(subject)
  counter := new_slot(mut _f.builder)
  limit := new_slot(mut _f.builder)
  mut list := false
  mut length := ""
  mut item := ""
  mut step := 1
  if same_key(head_of, core_key(_l.index, "collections", "Range")) || same_key(head_of, core_key(_l.index, "collections", "RangeInclusive")) {
    if is_core(_l, without_names(_l.index, type_arguments(subject).get(0) or unknown_type()), "numbers", "Int") {
      step = 2
    }
    first := word(mut _f.builder, Load { address: whole, offset: 1 })
    effect(mut _f.builder, WriteSlot { slot: counter, value: first })
    last := word(mut _f.builder, Load { address: whole, offset: 2 })
    if same_key(head_of, core_key(_l.index, "collections", "RangeInclusive")) {
      one := constant(mut _f.builder, step)
      past := word(mut _f.builder, WordArithmetic { operator: WrappingAdd, left: last, right: one })
      effect(mut _f.builder, WriteSlot { slot: limit, value: past })
    } else {
      effect(mut _f.builder, WriteSlot { slot: limit, value: last })
    }
  } else if same_key(head_of, core_key(_l.index, "collections", "List")) || same_key(head_of, core_key(_l.index, "collections", "Set")) || same_key(head_of, core_key(_l.index, "collections", "Dict")) {
    list = true
    mut element := type_arguments(subject)
    mut items := whole
    if same_key(head_of, core_key(_l.index, "collections", "Set")) {
      listed := core_routine(mut _l, "collections", "Set.to_list", element)
      items = word(mut _f.builder, CallNamed { function: listed, arguments: [whole] })
      effect(mut _f.builder, WriteSlot { slot: source, value: items })
    }
    if same_key(head_of, core_key(_l.index, "collections", "Dict")) {
      listed := core_routine(mut _l, "collections", "Dict.items", element)
      items = word(mut _f.builder, CallNamed { function: listed, arguments: [whole] })
      effect(mut _f.builder, WriteSlot { slot: source, value: items })
      element = [Expression { _type: None, form: TupleType { elements: element } }]
    }
    length = core_routine(mut _l, "collections", "List.len", element)
    item = core_routine(mut _l, "collections", "List.item", element)
    step = 2
    zero := int_constant(mut _f, 0)
    effect(mut _f.builder, WriteSlot { slot: counter, value: zero })
    count := word(mut _f.builder, CallNamed { function: length, arguments: [items] })
    effect(mut _f.builder, WriteSlot { slot: limit, value: count })
  } else if same_key(head_of, core_key(_l.index, "channel", "Receiver")) {
    // a receiver gives values until its channel has ended (SPEC.md 9.3)
    receive := core_routine(mut _l, "channel", "Receiver.recv", type_arguments(subject))
    again := new_block(mut _f.builder)
    taken := new_block(mut _f.builder)
    ended := new_block(mut _f.builder)
    end_block(mut _f.builder, Jump { block: again }, again)
    poll(mut _l, mut _f)
    receiver := read_slot(mut _f, source)
    got := word(mut _f.builder, CallNamed { function: receive, arguments: [receiver] })
    option := kept(mut _f, got)
    own := tag_of(mut _f, got)
    wanted := constant(mut _f.builder, core_tag(mut _l, "types", "Some"))
    some := emit(mut _f.builder, Bit, Compare { comparison: Equal, left: own, right: wanted })
    end_block(mut _f.builder, Branch { condition: some, then: taken, otherwise: ended }, taken)
    some_block := read_slot(mut _f, option)
    value := word(mut _f.builder, Load { address: some_block, offset: 1 })
    item_type := without_names(_l.index, type_arguments(subject).get(0) or unknown_type())
    _ := typed(mut _l, mut _f, value, item_type)
    item_slot := kept(mut _f, value)
    bind_pattern(mut _l, mut _f, item_slot, _pattern, start)
    mut _f.loops.push(Loop { continue_to: again, break_to: ended, regions: _f.regions.len() })
    _ := lower_expression(mut _l, mut _f, _body)
    _ := mut _f.loops.pop()
    end_block(mut _f.builder, Jump { block: again }, ended)
    return
  } else {
    report(mut _l, f"a `for` over the type {type_key(subject)}: only a list, a set, a dict, a range and a receiver are lowered yet")
  }
  head := new_block(mut _f.builder)
  inside := new_block(mut _f.builder)
  advance := new_block(mut _f.builder)
  after := new_block(mut _f.builder)
  end_block(mut _f.builder, Jump { block: head }, head)
  poll(mut _l, mut _f)
  now := read_slot(mut _f, counter)
  bound := read_slot(mut _f, limit)
  more := emit(mut _f.builder, Bit, Compare { comparison: LessSigned, left: now, right: bound })
  end_block(mut _f.builder, Branch { condition: more, then: inside, otherwise: after }, inside)
  position := read_slot(mut _f, counter)
  mut current := position
  if list {
    held := read_slot(mut _f, source)
    current = word(mut _f.builder, CallNamed { function: item, arguments: [held, position] })
  }
  element := kept(mut _f, current)
  bind_pattern(mut _l, mut _f, element, _pattern, start)
  mut _f.loops.push(Loop { continue_to: advance, break_to: after, regions: _f.regions.len() })
  _ := lower_expression(mut _l, mut _f, _body)
  _ := mut _f.loops.pop()
  end_block(mut _f.builder, Jump { block: advance }, advance)
  before := read_slot(mut _f, counter)
  one := constant(mut _f.builder, step)
  next := word(mut _f.builder, WordArithmetic { operator: WrappingAdd, left: before, right: one })
  effect(mut _f.builder, WriteSlot { slot: counter, value: next })
  end_block(mut _f.builder, Jump { block: head }, after)
}

fn enter(mut _l: Lowering, _instance: Instance) {
  mut _l.module = _instance.home.module
  mut _l.source = _l.index.modules.get(module_text(_instance.home.module)) or _l.source
  mut _l.definition = _instance.home.top.id
  mut _l.next = 0
  mut _l.bindings = Dict {}
  mut _l.self_type = unknown_type()
  mut _l.instance = _instance.name
  mut _l.lambdas = 0
}

/// An `old e` of an `ensures`: the first node of `e`, and `e`.
type OldValue = { start: Int, value: Expression }

/// The `old` expressions under a node whose first node is `start`.
fn find_olds(_node: Node, _start: Int, mut _found: List[OldValue]) {
  match _node {
    ExpressionNode(expression) => match expression.form {
      Old { value } => {
        mut _found.push(OldValue { start: _start, value })
        return
      },
      _ => {},
    },
    _ => {},
  }
  mut next := _start
  for child in children(_node) {
    find_olds(child, next, mut _found)
    next += size(child)
  }
}

/// A function compiled for its instance's type arguments: its `requires` checked on entry, its `ensures` before it returns.
fn lower_function_instance(mut _l: Lowering, _instance: Instance) {
  enter(mut _l, _instance)
  interface := match interface_at(_instance.home) {
    Some(found) => found,
    None => {
      return report(mut _l, "a function whose definition was not found")
    },
  }
  layout := match layout_at(_instance.home) {
    Some(found) => found,
    None => {
      return report(mut _l, "a function whose layout was not found")
    },
  }
  mut position := 0
  for node in layout.type_parameters {
    mut _l.bindings.insert(node, _instance.arguments.get(position) or unknown_type())
    position += 1
  }
  match _instance.home.top.form {
    Impl { target, .. } => {
      mut _l.self_type = without_names(_l.index, substituted(_l.bindings, target))
    },
    Trait { .. } => {
      mut _l.self_type = _instance.arguments.get(0) or unknown_type()
    },
    _ => {},
  }
  mut f := new_frame(_instance.name, interface.parameters.len())
  mut f.builder.result_kind = kind_read(mut _l, Some(interface.result))
  poll(mut _l, mut f)
  position = 0
  for parameter in interface.parameters {
    kind := kind_read(mut _l, Some(parameter._type))
    node := layout.parameters.get(position) or 0
    mut f.kinds.insert(node, kind)
    if parameter.mode is Mutable {
      slot := kept(mut f, position)
      mut f.variables.insert(node, AddressVariable { slot })
      mut f.changeable.push(node)
    } else {
      set_kind(mut f.builder, position, kind)
      slot := kept(mut f, position)
      mut f.variables.insert(node, SlotVariable { slot })
    }
    position += 1
  }
  position = 0
  for parameter in interface.parameters {
    if refines(_l, parameter._type) {
      given := if parameter.mode is Mutable {
        loaded := word(mut f.builder, Load { address: position, offset: 0 })
        held := typed_read(mut _l, mut f, loaded, Some(parameter._type))
        kept(mut f, held)
      } else {
        kept(mut f, position)
      }
      check_refinement(mut _l, mut f, parameter._type, layout.parameter_types.get(position) or 0, given, f"an argument of `{_instance.name}`")
    }
    position += 1
  }
  position = 0
  for contract in interface.contracts {
    match contract.form {
      Requires { condition } => {
        if !contract._assumed {
          mut _l.next = layout.contracts.get(position) or 0
          tested := lower_expression(mut _l, mut f, condition)
          name := name_of(_l.index, Key { module: _l.module, id: _l.definition })
          check(mut _l, mut f, tested, f"a `requires` of `{name}` is false")
        }
      },
      _ => {},
    }
    position += 1
  }
  position = 0
  for contract in interface.contracts {
    match contract.form {
      Ensures { condition } => {
        if !contract._assumed {
          mut found: List[OldValue] = []
          find_olds(ExpressionNode(condition), layout.contracts.get(position) or 0, mut found)
          for early in found {
            mut _l.next = early.start
            value := lower_expression(mut _l, mut f, early.value)
            slot := kept(mut f, value)
            mut f.olds.insert(early.start, slot)
          }
        }
      },
      _ => {},
    }
    position += 1
  }
  match interface.body {
    Some(body) => {
      mut _l.next = layout.body
      result := lower_expression(mut _l, mut f, body)
      finish_frame(mut _l, mut f, result)
    },
    None => {
      report(mut _l, "a function with no body")
      zero := constant(mut f.builder, 0)
      finish_frame(mut _l, mut f, zero)
    },
  }
  position = 0
  for contract in interface.contracts {
    match contract.form {
      Ensures { condition } => {
        if !contract._assumed {
          mut _l.next = layout.contracts.get(position) or 0
          mut f.it_slot = f.result_slot
          mut f.it_kind = f.builder.result_kind
          tested := lower_expression(mut _l, mut f, condition)
          check(mut _l, mut f, tested, "an `ensures` is false")
        }
      },
      _ => {},
    }
    position += 1
  }
  result_slot := f.result_slot
  check_refinement(mut _l, mut f, interface.result, layout.result, result_slot, f"the result of `{_instance.name}`")
  return_frame(mut _l, mut f)
}

fn lower_constant_instance(mut _l: Lowering, _instance: Instance) {
  enter(mut _l, _instance)
  mut f := new_frame(_instance.name, 0)
  match _instance.home.top.form {
    Constant { value, .. } => {
      mut f.builder.result_kind = kind_read(mut _l, value._type)
      mut _l.next = constant_value_start(_instance.home.top)
      result := lower_expression(mut _l, mut f, value)
      finish_frame(mut _l, mut f, result)
    },
    _ => report(mut _l, "a constant whose definition was not found"),
  }
  return_frame(mut _l, mut f)
}

/// Leaves the routine with the word `value` when the truth word `same` is false.
fn unless_equal(mut _f: Frame, _same: Int) {
  bit := truth(mut _f.builder, _same)
  ok := new_block(mut _f.builder)
  differ := new_block(mut _f.builder)
  end_block(mut _f.builder, Branch { condition: bit, then: ok, otherwise: differ }, differ)
  zero := constant(mut _f.builder, 0)
  slot := _f.result_slot
  exit := _f.exit_block
  effect(mut _f.builder, WriteSlot { slot, value: zero })
  end_block(mut _f.builder, Jump { block: exit }, ok)
}

/// Compares the words at `offset` of the blocks the routine's two parameters hold, as values of `type`.
fn compare_words(mut _l: Lowering, mut _f: Frame, _type: Expression, _offset: Int) {
  first := word(mut _f.builder, Load { address: 0, offset: _offset })
  left := typed(mut _l, mut _f, first, _type)
  second := word(mut _f.builder, Load { address: 1, offset: _offset })
  right := typed(mut _l, mut _f, second, _type)
  same := equal_values(mut _l, mut _f, _type, left, right)
  unless_equal(mut _f, same)
}

/// Compares what two blocks of one tag hold after it: a record's fields, a tuple's elements, or the one word of a wrapper.
fn compare_payload(mut _l: Lowering, mut _f: Frame, _payload: Expression) {
  match _payload.form {
    RecordType { fields, .. } => {
      mut offset := 1
      for field in fields {
        compare_words(mut _l, mut _f, field._type, offset)
        offset += 1
      }
    },
    TupleType { elements } => {
      mut offset := 1
      for element in elements {
        compare_words(mut _l, mut _f, element, offset)
        offset += 1
      }
    },
    _ => compare_words(mut _l, mut _f, _payload, 1),
  }
}

/// The members of a sum type, each as its tag and what its values hold after it (nothing for an atom).
type MemberShape = { tag: Int, payload: Expression?, name: String, fields: List[RecordField] }

fn member_shapes(_l: Lowering, _type: Expression, mut _found: List[MemberShape]) {
  match _type.form {
    SumType { members } => {
      for member in members {
        member_shapes(_l, member, mut _found)
      }
      return
    },
    _ => {},
  }
  match head_key(_type) {
    Some(key) => match entry_of(_l.index, key) {
      Some(entry) => match entry {
        AtomEntry { tag } => {
          mut _found.push(MemberShape { tag, payload: None, name: name_of(_l.index, key), fields: [] })
        },
        MemberEntry { tag, .. } => {
          mut _found.push(MemberShape { tag, payload: payload_type(_l.index, _type, key), name: name_of(_l.index, key), fields: record_fields(_l.index, _l.source, _type) or [] })
        },
        TypeEntry { module, definition, tag } => match definition.form {
          TypeDefinition { is_distinct, value, .. } => {
            match value.form {
              SumType { members } => {
                if !is_distinct {
                  for member in members {
                    match member.form {
                      Named { id, .. } => {
                        member_key := Key { module, id }
                        match entry_of(_l.index, member_key) {
                          Some(found) => match found {
                            MemberEntry { tag: member_tag, .. } => {
                              member_type := Expression { _type: None, form: TypeApplication { generic: Expression { _type: None, form: Global { key: member_key } }, arguments: type_arguments(_type) } }
                              mut _found.push(MemberShape { tag: member_tag, payload: payload_type(_l.index, _type, member_key), name: name_of(_l.index, member_key), fields: record_fields(_l.index, _l.source, member_type) or [] })
                            },
                            _ => {},
                          },
                          None => {},
                        }
                      },
                      Atom { id } => {
                        match entry_of(_l.index, Key { module, id }) {
                          Some(found) => match found {
                            AtomEntry { tag: member_tag } => {
                              mut _found.push(MemberShape { tag: member_tag, payload: None, name: name_of(_l.index, Key { module, id }), fields: [] })
                            },
                            _ => {},
                          },
                          None => {},
                        }
                      },
                      _ => member_shapes(_l, member, mut _found),
                    }
                  }
                  return
                }
              },
              _ => {},
            }
            mut _found.push(MemberShape { tag, payload: payload_type(_l.index, _type, key), name: name_of(_l.index, key), fields: record_fields(_l.index, _l.source, _type) or [] })
          },
          _ => {},
        },
        _ => {},
      },
      None => {},
    },
    None => {},
  }
}

/// The structural `==` of a type: two values are equal when they hold the same tag and equal parts.
fn lower_equal_instance(mut _l: Lowering, _instance: Instance, _subject: Expression) {
  enter(mut _l, _instance)
  mut f := new_frame(_instance.name, 2)
  match _subject.form {
    TupleType { elements } => {
      if elements.len() > 0 {
        compare_payload(mut _l, mut f, _subject)
      }
    },
    RecordType { .. } => {
      mut offset := 1
      for field in record_fields(_l.index, _l.source, _subject) or [] {
        compare_words(mut _l, mut f, field.declared, offset)
        offset += 1
      }
    },
    _ => {
      mut shapes: List[MemberShape] = []
      member_shapes(_l, _subject, mut shapes)
      if shapes.len() == 0 {
        report(mut _l, f"`==` on the type {type_key(_subject)}, whose values the backend cannot compare")
      }
      left := tag_of(mut f, 0)
      right := tag_of(mut f, 1)
      same := emit(mut f.builder, Bit, Compare { comparison: Equal, left, right })
      tags := word(mut f.builder, BitWord { bit: same })
      unless_equal(mut f, tags)
      for shape in shapes {
        match shape.payload {
          Some(payload) => {
            held := tag_of(mut f, 0)
            wanted := constant(mut f.builder, shape.tag)
            bit := emit(mut f.builder, Bit, Compare { comparison: Equal, left: held, right: wanted })
            here := new_block(mut f.builder)
            other := new_block(mut f.builder)
            end_block(mut f.builder, Branch { condition: bit, then: here, otherwise: other }, here)
            compare_payload(mut _l, mut f, payload)
            one := constant(mut f.builder, 1)
            slot := f.result_slot
            exit := f.exit_block
            effect(mut f.builder, WriteSlot { slot, value: one })
            end_block(mut f.builder, Jump { block: exit }, other)
          },
          None => {},
        }
      }
    },
  }
  one := constant(mut f.builder, 1)
  finish_frame(mut _l, mut f, one)
  return_frame(mut _l, mut f)
}

/// A counted word of a block: where it is and its kind.
type Part = { offset: Int, kind: Kind }

/// The counted words of the blocks that hold `tag`; -1 for a type whose blocks are all alike.
type TaggedParts = { tag: Int, parts: List[Part] }

fn add_part(mut _l: Lowering, mut _parts: List[Part], _type: Expression, _offset: Int) {
  kind := kind_of(mut _l, _type)
  if kind is Counted {
    mut _parts.push(Part { offset: _offset, kind })
  }
}

/// The counted words of what a block holds after its tag: a record's fields, a tuple's elements, or the one word of a wrapper.
fn payload_parts(mut _l: Lowering, _payload: Expression) -> List[Part] {
  mut parts: List[Part] = []
  match _payload.form {
    RecordType { fields, .. } => {
      mut offset := 1
      for field in fields {
        add_part(mut _l, mut parts, field._type, offset)
        offset += 1
      }
    },
    TupleType { elements } => {
      mut offset := 1
      for element in elements {
        add_part(mut _l, mut parts, element, offset)
        offset += 1
      }
    },
    _ => add_part(mut _l, mut parts, _payload, 1),
  }
  parts
}

/// The counted words of the blocks of a type's values, by the tag a block holds. Nothing for a type whose blocks the backend does not know the words of.
fn parts_of(mut _l: Lowering, _subject: Expression) -> List[TaggedParts]? {
  match _subject.form {
    TupleType { .. } => Some([TaggedParts { tag: -1, parts: payload_parts(mut _l, _subject) }]),
    RecordType { .. } => {
      mut parts: List[Part] = []
      mut offset := 1
      for field in record_fields(_l.index, _l.source, _subject) or [] {
        add_part(mut _l, mut parts, field.declared, offset)
        offset += 1
      }
      Some([TaggedParts { tag: -1, parts }])
    },
    _ => {
      mut shapes: List[MemberShape] = []
      member_shapes(_l, _subject, mut shapes)
      if shapes.len() == 0 {
        return None
      }
      mut found: List[TaggedParts] = []
      for shape in shapes {
        match shape.payload {
          Some(payload) => {
            mut found.push(TaggedParts { tag: shape.tag, parts: payload_parts(mut _l, payload) })
          },
          None => {},
        }
      }
      Some(found)
    },
  }
}

/// Runs `Retain` (when `more`) or `Release` on each counted word of the block at the value `block`, a value of a type whose words `groups` gives: for the group of the tag the block holds.
fn count_parts(mut _l: Lowering, mut _f: Frame, _block_slot: Int, _groups: List[TaggedParts], _more: Bool) {
  for group in _groups {
    if group.parts.len() > 0 {
      after := new_block(mut _f.builder)
      if group.tag >= 0 {
        whole := read_slot(mut _f, _block_slot)
        own := tag_of(mut _f, whole)
        wanted := constant(mut _f.builder, group.tag)
        bit := emit(mut _f.builder, Bit, Compare { comparison: Equal, left: own, right: wanted })
        here := new_block(mut _f.builder)
        end_block(mut _f.builder, Branch { condition: bit, then: here, otherwise: after }, here)
      }
      block := read_slot(mut _f, _block_slot)
      for part in group.parts {
        held := word(mut _f.builder, Load { address: block, offset: part.offset })
        if _more {
          effect(mut _f.builder, Retain { value: held })
        } else {
          effect(mut _f.builder, Release { value: held, release: release_name(part.kind) })
        }
      }
      end_block(mut _f.builder, Jump { block: after }, after)
    }
  }
}

/// The release routine of a type (SPEC.md 10.1): one holder fewer of a value; when none is left, each counted word of its block is released by its own type's routine and the block is freed. The runtime puts a block aside when the routines calling each other are too deep, and runs its routine later (`strata_release_last`). A trait value is released as the type its tag says it is of; a list's buffer releases the items written to it.
fn lower_release_instance(mut _l: Lowering, _instance: Instance, _subject: Expression) {
  enter(mut _l, _instance)
  mut f := new_frame(_instance.name, 1)
  mut f.builder.by_hand = true
  zero := constant(mut f.builder, 0)
  slot := f.result_slot
  exit := f.exit_block
  effect(mut f.builder, WriteSlot { slot, value: zero })
  value := kept(mut f, 0)
  is_trait := match head_key(_subject) {
    Some(key) => entry_of(_l.index, key) is None && _l.index.impls.contains(key_text(key)),
    None => false,
  }
  if is_trait {
    match head_key(_subject) {
      Some(key) => {
        for candidate in _l.index.impls.get(key_text(key)) or [] {
          target := substituted(Dict {}, candidate.target)
          match kind_of(mut _l, target) {
            Counted { release } => {
              for tag in tags_of(_l.index, target) {
                own := tag_of(mut f, 0)
                wanted := constant(mut f.builder, tag)
                bit := emit(mut f.builder, Bit, Compare { comparison: Equal, left: own, right: wanted })
                here := new_block(mut f.builder)
                other := new_block(mut f.builder)
                end_block(mut f.builder, Branch { condition: bit, then: here, otherwise: other }, here)
                effect(mut f.builder, Release { value: 0, release })
                end_block(mut f.builder, Jump { block: exit }, other)
              }
            },
            Plain => {},
          }
        }
      },
      None => {},
    }
    finish_frame(mut _l, mut f, zero)
    return_frame(mut _l, mut f)
    return
  }
  own := word(mut f.builder, FunctionAddress { function: _instance.name })
  reached := foreign_call(mut _l, mut f, "strata_release_last", [0, own])
  bit := truth(mut f.builder, reached)
  last := new_block(mut f.builder)
  end_block(mut f.builder, Branch { condition: bit, then: last, otherwise: exit }, last)
  if is_core(_l, _subject, "collections", "Buffer") {
    match kind_of(mut _l, type_arguments(_subject).get(0) or unknown_type()) {
      Counted { release } => {
        used := word(mut f.builder, Load { address: 0, offset: 0 })
        limit := kept(mut f, used)
        none := constant(mut f.builder, 0)
        counter := kept(mut f, none)
        head := new_block(mut f.builder)
        inside := new_block(mut f.builder)
        after := new_block(mut f.builder)
        end_block(mut f.builder, Jump { block: head }, head)
        now := read_slot(mut f, counter)
        bound := read_slot(mut f, limit)
        more := emit(mut f.builder, Bit, Compare { comparison: LessSigned, left: now, right: bound })
        end_block(mut f.builder, Branch { condition: more, then: inside, otherwise: after }, inside)
        position := read_slot(mut f, counter)
        two := constant(mut f.builder, 2)
        at := word(mut f.builder, WordArithmetic { operator: WrappingAdd, left: position, right: two })
        item := foreign_call(mut _l, mut f, "strata_load", [0, at])
        effect(mut f.builder, Release { value: item, release })
        one := constant(mut f.builder, 1)
        next := word(mut f.builder, WordArithmetic { operator: WrappingAdd, left: position, right: one })
        effect(mut f.builder, WriteSlot { slot: counter, value: next })
        end_block(mut f.builder, Jump { block: head }, after)
      },
      Plain => {},
    }
  } else {
    match parts_of(mut _l, _subject) {
      Some(groups) => count_parts(mut _l, mut f, value, groups, false),
      None => report(mut _l, f"a release of the type {type_key(_subject)}, whose blocks the backend does not know the words of"),
    }
  }
  _ := foreign_call(mut _l, mut f, "strata_free_last", [0])
  done := constant(mut f.builder, 0)
  finish_frame(mut _l, mut f, done)
  return_frame(mut _l, mut f)
}

fn release_name(_kind: Kind) -> String {
  match _kind {
    Counted { release } => release,
    Plain => "strata_drop",
  }
}

/// The routine that makes a value of a type held once, for a change in place: the value itself when one place holds it; else a copy of its block, each counted word of which gets one more holder, while the value loses the holder it came with.
fn lower_unique_instance(mut _l: Lowering, _instance: Instance, _subject: Expression) {
  enter(mut _l, _instance)
  mut f := new_frame(_instance.name, 1)
  mut f.builder.by_hand = true
  slot := f.result_slot
  exit := f.exit_block
  effect(mut f.builder, WriteSlot { slot, value: 0 })
  alone := foreign_call(mut _l, mut f, "strata_held_once", [0])
  bit := truth(mut f.builder, alone)
  shared := new_block(mut f.builder)
  end_block(mut f.builder, Branch { condition: bit, then: exit, otherwise: shared }, shared)
  made := foreign_call(mut _l, mut f, "strata_copy_block", [0])
  copy := kept(mut f, made)
  match parts_of(mut _l, _subject) {
    Some(groups) => count_parts(mut _l, mut f, copy, groups, true),
    None => report(mut _l, f"a change in place of a value of the type {type_key(_subject)}, whose blocks the backend does not know the words of"),
  }
  _ := foreign_call(mut _l, mut f, "strata_release", [0])
  result := read_slot(mut f, copy)
  finish_frame(mut _l, mut f, result)
  return_frame(mut _l, mut f)
}

/// The copy routine of a type (SPEC.md 9.6): the runtime copies the value's block, or says there is nothing to copy (a word that is no block, a block never counted, a block already copied); each counted word of the copy is then replaced by the copy its own type's routine gives. A trait value is copied as the type its tag says it is of; a list's buffer copies the items written to it.
fn lower_copy_instance(mut _l: Lowering, _instance: Instance, _subject: Expression) {
  enter(mut _l, _instance)
  mut f := new_frame(_instance.name, 1)
  mut f.builder.by_hand = true
  slot := f.result_slot
  exit := f.exit_block
  effect(mut f.builder, WriteSlot { slot, value: 0 })
  is_trait := match head_key(_subject) {
    Some(key) => entry_of(_l.index, key) is None && _l.index.impls.contains(key_text(key)),
    None => false,
  }
  if is_trait {
    match head_key(_subject) {
      Some(key) => {
        for candidate in _l.index.impls.get(key_text(key)) or [] {
          target := substituted(Dict {}, candidate.target)
          match kind_of(mut _l, target) {
            Counted { release } => {
              routine := copy_routine(mut _l, release)
              for tag in tags_of(_l.index, target) {
                own := tag_of(mut f, 0)
                wanted := constant(mut f.builder, tag)
                bit := emit(mut f.builder, Bit, Compare { comparison: Equal, left: own, right: wanted })
                here := new_block(mut f.builder)
                other := new_block(mut f.builder)
                end_block(mut f.builder, Branch { condition: bit, then: here, otherwise: other }, here)
                copied := word(mut f.builder, CallNamed { function: routine, arguments: [0] })
                effect(mut f.builder, WriteSlot { slot, value: copied })
                end_block(mut f.builder, Jump { block: exit }, other)
              }
            },
            Plain => {},
          }
        }
      },
      None => {},
    }
    end_block(mut f.builder, Jump { block: exit }, exit)
    return_frame(mut _l, mut f)
    return
  }
  made := foreign_call(mut _l, mut f, "strata_copy_start", [0])
  copy := kept(mut f, made)
  bit := truth(mut f.builder, made)
  work := new_block(mut f.builder)
  none := new_block(mut f.builder)
  end_block(mut f.builder, Branch { condition: bit, then: work, otherwise: none }, none)
  found := foreign_call(mut _l, mut f, "strata_copy_found", [])
  effect(mut f.builder, WriteSlot { slot, value: found })
  end_block(mut f.builder, Jump { block: exit }, work)
  if is_core(_l, _subject, "collections", "Buffer") {
    match kind_of(mut _l, type_arguments(_subject).get(0) or unknown_type()) {
      Counted { release } => {
        routine := copy_routine(mut _l, release)
        block := read_slot(mut f, copy)
        used := word(mut f.builder, Load { address: block, offset: 0 })
        limit := kept(mut f, used)
        nothing := constant(mut f.builder, 0)
        counter := kept(mut f, nothing)
        head := new_block(mut f.builder)
        inside := new_block(mut f.builder)
        after := new_block(mut f.builder)
        end_block(mut f.builder, Jump { block: head }, head)
        now := read_slot(mut f, counter)
        bound := read_slot(mut f, limit)
        more := emit(mut f.builder, Bit, Compare { comparison: LessSigned, left: now, right: bound })
        end_block(mut f.builder, Branch { condition: more, then: inside, otherwise: after }, inside)
        position := read_slot(mut f, counter)
        two := constant(mut f.builder, 2)
        at := word(mut f.builder, WordArithmetic { operator: WrappingAdd, left: position, right: two })
        buffer := read_slot(mut f, copy)
        item := foreign_call(mut _l, mut f, "strata_load", [buffer, at])
        copied := word(mut f.builder, CallNamed { function: routine, arguments: [item] })
        _ := foreign_call(mut _l, mut f, "strata_store", [buffer, at, copied])
        one := constant(mut f.builder, 1)
        next := word(mut f.builder, WordArithmetic { operator: WrappingAdd, left: position, right: one })
        effect(mut f.builder, WriteSlot { slot: counter, value: next })
        end_block(mut f.builder, Jump { block: head }, after)
      },
      Plain => {},
    }
  } else {
    match parts_of(mut _l, _subject) {
      Some(groups) => {
        for group in groups {
          if group.parts.len() > 0 {
            after := new_block(mut f.builder)
            if group.tag >= 0 {
              whole := read_slot(mut f, copy)
              own := tag_of(mut f, whole)
              wanted := constant(mut f.builder, group.tag)
              same := emit(mut f.builder, Bit, Compare { comparison: Equal, left: own, right: wanted })
              here := new_block(mut f.builder)
              end_block(mut f.builder, Branch { condition: same, then: here, otherwise: after }, here)
            }
            block := read_slot(mut f, copy)
            for part in group.parts {
              routine := copy_routine(mut _l, release_name(part.kind))
              held := word(mut f.builder, Load { address: block, offset: part.offset })
              copied := word(mut f.builder, CallNamed { function: routine, arguments: [held] })
              effect(mut f.builder, Store { address: block, offset: part.offset, value: copied })
            }
            end_block(mut f.builder, Jump { block: after }, after)
          }
        }
      },
      None => report(mut _l, f"a copy for another task of a value of the type {type_key(_subject)}, whose blocks the backend does not know the words of"),
    }
  }
  result := read_slot(mut f, copy)
  finish_frame(mut _l, mut f, result)
  return_frame(mut _l, mut f)
}

/// The routine a program starts with: it runs `main` and gives the exit code. An `Int` is the code itself; an `Err` is 1, after its text on standard error; anything else is 0.
fn lower_entry(mut _l: Lowering, _main: String, _home: Home) {
  mut _l.instance = "strata$entry"
  mut f := new_frame("strata$entry", 0)
  mut capabilities: List[Int] = []
  match interface_at(_home) {
    Some(interface) => {
      for parameter in interface.parameters {
        mut capabilities.push(capability_value(mut _l, mut f, parameter._type))
      }
    },
    None => {},
  }
  given := word(mut f.builder, CallNamed { function: _main, arguments: capabilities })
  result := match interface_at(_home) {
    Some(interface) => without_names(_l.index, interface.result),
    None => unknown_type(),
  }
  mut code := given
  if is_core(_l, result, "numbers", "Int") {
    code = foreign_call(mut _l, mut f, "strata_int_word", [given])
  } else if is_core(_l, result, "types", "Result") {
    held := kept(mut f, given)
    own := tag_of(mut f, given)
    err_tag := core_tag(mut _l, "types", "Err")
    wanted := constant(mut f.builder, err_tag)
    failed := emit(mut f.builder, Bit, Compare { comparison: Equal, left: own, right: wanted })
    zero := constant(mut f.builder, 0)
    status := kept(mut f, zero)
    inside := new_block(mut f.builder)
    after := new_block(mut f.builder)
    end_block(mut f.builder, Branch { condition: failed, then: inside, otherwise: after }, inside)
    whole := read_slot(mut f, held)
    payload := word(mut f.builder, Load { address: whole, offset: 1 })
    message := match core_key(_l.index, "text", "Display") {
      Some(key) => call_method(mut _l, mut f, key, "text", type_arguments(result).get(1) or unknown_type(), [payload]),
      None => payload,
    }
    _ := foreign_call(mut _l, mut f, "strata_print_error_line", [message])
    one := constant(mut f.builder, 1)
    effect(mut f.builder, WriteSlot { slot: status, value: one })
    end_block(mut f.builder, Jump { block: after }, after)
    code = read_slot(mut f, status)
  }
  finish_frame(mut _l, mut f, code)
  return_frame(mut _l, mut f)
}

/// The key of the function `main` of the module `main` of a program's last package.
fn main_key(_index: Index, _packages: List[Package]) -> Key? {
  mut name := ""
  for package in _packages {
    name = package.name
  }
  _index.named.get(name + ":main.main")
}

/// Lowers every instance asked for, and those they ask for in turn.
fn lower_pending(mut _l: Lowering) {
  mut position := 0
  while position < _l.pending.len() {
    match _l.pending.get(position) {
      Some(instance) => match instance.kind {
        FunctionInstance => lower_function_instance(mut _l, instance),
        RefinementInstance => lower_refinement_instance(mut _l, instance),
        HashInstance { subject } => lower_hash_instance(mut _l, instance, subject),
        TextInstance { subject, debug } => lower_text_instance(mut _l, instance, subject, debug),
        LessInstance { subject } => lower_less_instance(mut _l, instance, subject),
        ShowInstance { subject } => lower_show_instance(mut _l, instance, subject),
        DynamicInstance { implemented, method } => lower_dynamic_instance(mut _l, instance, implemented, method),
        ConstantInstance => lower_constant_instance(mut _l, instance),
        EqualInstance { subject } => lower_equal_instance(mut _l, instance, subject),
        ReleaseInstance { subject } => lower_release_instance(mut _l, instance, subject),
        UniqueInstance { subject } => lower_unique_instance(mut _l, instance, subject),
        CopyInstance { subject } => lower_copy_instance(mut _l, instance, subject),
      },
      None => {},
    }
    position += 1
  }
}

/// The program of stored packages, core first and the program's own package last, in the mid-level IR. Its entry runs `main` and gives its value as the exit code.
pub fn lower_program(_packages: List[Package]) -> Result[Program, List[Problem]] {
  index := build_index(_packages)
  nowhere := ModulePath { package: "", path: [] }
  key := match main_key(index, _packages) {
    Some(found) => found,
    None => {
      return Err([Problem { module: nowhere, position: 0, message: "backend: no function `main` in the module `main`" }])
    },
  }
  home := match entry_of(index, key) {
    Some(entry) => match entry {
      FunctionEntry { home: found } => found,
      _ => {
        return Err([Problem { module: key.module, position: 0, message: "backend: `main` is not a function with a body" }])
      },
    },
    None => {
      return Err([Problem { module: key.module, position: 0, message: "backend: `main` is not a function with a body" }])
    },
  }
  source := match index.modules.get(module_text(key.module)) {
    Some(found) => found,
    None => {
      return Err([Problem { module: key.module, position: 0, message: "backend: the module of `main` was not found" }])
    },
  }
  mut l := Lowering {
    index,
    routines: [tag_routine()],
    foreign: Dict {},
    texts: [],
    requested: Set {},
    pending: [],
    problems: [],
    module: key.module,
    source,
    definition: key.id,
    next: 0,
    bindings: Dict {},
    self_type: unknown_type(),
    instance: "",
    lambdas: 0,
    kinds: Dict {},
    count_operations: Dict {},
    released: Dict {},
  }
  for name in ["retain", "release", "held_once", "owned_of"] {
    match core_key(l.index, "runtime", name) {
      Some(found) => {
        mut l.count_operations.insert(key_text(found), name)
      },
      None => {},
    }
  }
  entry := request_function(mut l, key, home, [])
  lower_pending(mut l)
  lower_entry(mut l, entry, home)
  if l.problems.len() > 0 {
    return Err(l.problems)
  }
  Ok(Program { functions: l.routines, externs: l.foreign.values(), texts: l.texts, entry: "strata$entry" })
}

/// What lowering gives is well formed once counted: the types of the stored tree's values, all words, are the types the mid-level IR's instructions take, and every routine's counts balance.
law lowering_is_well_formed(_packages: List[Package])
  holds match lower_program(_packages) {
    Ok(lowered) => well_formed(counted_program(lowered)),
    Err(_) => true,
  }

/// A test of the program's own package: its name after its module's, and its description.
pub type LoweredTest = { pub name: String, pub description: List[String] }

/// A program of tests, and the tests in the order of their positions.
pub type TestProgram = { pub program: Program, pub tests: List[LoweredTest] }

/// The tests of the last package whose names hold `filter`, as a program: given a test's position as its first argument, it runs that test and exits with 0. A failed `assert` panics, so the run ends with another code.
pub fn lower_tests(_packages: List[Package], _filter: String) -> Result[TestProgram, List[Problem]] {
  index := build_index(_packages)
  nowhere := ModulePath { package: "", path: [] }
  mut own: List[Package] = []
  for package in _packages {
    own = [package]
  }
  mut homes: List[Home] = []
  mut keys: List[Key] = []
  mut tests: List[LoweredTest] = []
  mut counts: List[Int] = []
  mut first: Module? = None
  for package in own {
    for item in package.modules {
      if first is None {
        first = Some(item.module)
      }
      for definition in item.module.definitions {
        name := item.module.names.get(definition.id) or ""
        match definition.form {
          Test { parameters, .. } => {
            if name.contains(_filter) {
              mut counts.push(parameters.len())
              mut own_node := 0
              for parameter in parameters {
                own_node += size(ParameterNode(parameter))
              }
              mut homes.push(Home { module: item.path, top: definition, method: 0 })
              mut keys.push(Key { module: item.path, id: definition.id })
              mut tests.push(LoweredTest {
                name: join(item.path.path, ".") + "." + name,
                description: item.module.docs.get(NodeKey { definition: definition.id, node: own_node }) or [],
              })
            }
          },
          _ => {},
        }
      }
    }
  }
  source := match first {
    Some(found) => found,
    None => {
      return Err([Problem { module: nowhere, position: 0, message: "backend: the package has no module" }])
    },
  }
  mut l := Lowering {
    index,
    routines: [tag_routine()],
    foreign: Dict {},
    texts: [],
    requested: Set {},
    pending: [],
    problems: [],
    module: nowhere,
    source,
    definition: 1,
    next: 0,
    bindings: Dict {},
    self_type: unknown_type(),
    instance: "",
    lambdas: 0,
    kinds: Dict {},
    count_operations: Dict {},
    released: Dict {},
  }
  for name in ["retain", "release", "held_once", "owned_of"] {
    match core_key(l.index, "runtime", name) {
      Some(found) => {
        mut l.count_operations.insert(key_text(found), name)
      },
      None => {},
    }
  }
  mut routines: List[String] = []
  mut place := 0
  for home in homes {
    match keys.get(place) {
      Some(key) => mut routines.push(request_function(mut l, key, home, [])),
      None => {},
    }
    place += 1
  }
  lower_pending(mut l)
  mut l.instance = "strata$entry"
  mut f := new_frame("strata$entry", 0)
  given := foreign_call(mut l, mut f, "strata_test_number", [])
  chosen := kept(mut f, given)
  mut position := 0
  for routine in routines {
    current := read_slot(mut f, chosen)
    wanted := constant(mut f.builder, position)
    same := emit(mut f.builder, Bit, Compare { comparison: Equal, left: current, right: wanted })
    here := new_block(mut f.builder)
    other := new_block(mut f.builder)
    end_block(mut f.builder, Branch { condition: same, then: here, otherwise: other }, here)
    mut mocks: List[Int] = []
    for _ in 0..(counts.get(position) or 0) {
      mut mocks.push(constant(mut f.builder, mock_tag()))
    }
    _ := word(mut f.builder, CallNamed { function: routine, arguments: mocks })
    end_block(mut f.builder, Jump { block: other }, other)
    position += 1
  }
  zero := constant(mut f.builder, 0)
  finish_frame(mut l, mut f, zero)
  return_frame(mut l, mut f)
  if l.problems.len() > 0 {
    return Err(l.problems)
  }
  Ok(TestProgram {
    program: Program { functions: l.routines, externs: l.foreign.values(), texts: l.texts, entry: "strata$entry" },
    tests,
  })
}
