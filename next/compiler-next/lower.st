//! Lowering: a program of stored packages to the mid-level IR. Each function is compiled for the types it is used with; every value is a word; a record, a tuple and a member with contents are blocks whose first word is a tag; an atom is its tag.

use tree.{
  Module,
  ModulePath,
  Key,
  Id,
  Definition,
  Expression,
  Parameter,
  Argument,
  FieldValue,
  Statement,
  Pattern,
  FieldPattern,
  Arm,
  Target,
  TypeDefinition,
  Constant,
  Integer,
  Text,
  Local,
  Global,
  Call,
  Lambda,
  Construct,
  RecordLiteral,
  Tuple,
  ListLiteral,
  FieldAccess,
  TupleElement,
  Block,
  If,
  Match,
  Return,
  Break,
  Continue,
  And,
  Or,
  Implies,
  Iff,
  Not,
  Is,
  It,
  SelfValue,
  Move,
  Comptime,
  Scope,
  Spawn,
  Await,
  Select,
  Race,
  Arena,
  Frozen,
  SelectArm,
  RaceArm,
  RecordType,
  TupleType,
  SumType,
  Named,
  Atom,
  FunctionType,
  Hole,
  Refinement,
  TypeApplication,
  Static,
  Value,
  Bound,
  Dynamic,
  Small,
  Large,
  Mutable,
  SelfType,
  Impl,
  Trait,
  Bind,
  Assign,
  While,
  For,
  Assert,
  Evaluate,
  Wildcard,
  Binding,
  LiteralPattern,
  NamedPattern,
  RecordPattern,
  TuplePattern,
  TypeTest,
  Alternatives,
  ListPattern,
  Requires,
  Ensures,
  Test,
  NodeKey,
  Old,
  Mock,
  DoesNothing,
}
use program.{Package, Problem}
use walk.{
  Node,
  size,
  children,
  ExpressionNode,
  PatternNode,
  StatementNode,
  ParameterNode,
}
use mir.{
  Program,
  Routine,
  ForeignFunction,
  ValueType,
  Kind,
  Plain,
  Counted,
  Word,
  Bit,
  well_formed,
  TextAddress,
  FunctionAddress,
  WordArithmetic,
  Compare,
  BitWord,
  Load,
  Store,
  Replace,
  PartAddress,
  ReadSlot,
  WriteSlot,
  SwapSlot,
  SlotAddress,
  Same,
  Take,
  Unique,
  CallNamed,
  CallAddress,
  Retain,
  Release,
  WrappingAdd,
  AndBits,
  Equal,
  LessSigned,
  LessOrEqualSigned,
  LessUnsigned,
  Jump,
  Branch,
  ReturnValue,
  Unreachable,
}
use mir_builder.{
  Builder,
  new_builder,
  emit,
  word,
  effect,
  constant,
  truth,
  new_block,
  new_slot,
  end_block,
  finish,
  set_kind,
}
use count.counted_program
use lower_index.{
  Index,
  Home,
  FunctionEntry,
  PrimitiveEntry,
  ForeignEntry,
  TraitMethodEntry,
  TypeEntry,
  MemberEntry,
  AtomEntry,
  ConstantEntry,
  build_index,
  module_text,
  key_text,
  tag_limit,
  head_key,
  core_key,
  entry_of,
  name_of,
}
use lower_layout.{
  FunctionLayout,
  Interface,
  PlacedType,
  interfaces,
  function_layouts,
  constant_value_start,
  impl_type_parameters,
  type_definition_parameters,
  type_value_start,
  field_types,
}
use lower_numbers.{
  RuntimeCall,
  SameWord,
  CheckedConversion,
  CheckedFromInt,
  integer_primitive,
  integer_kind,
  decimal_of_bytes,
}
use lower_types.{
  RecordField,
  unknown_type,
  unrefined,
  substituted,
  without_names,
  type_key,
  type_arguments,
  record_fields,
  field_offset,
  payload_type,
  tags_of,
  bind_type_parameters,
}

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
type Instance = {
  name: String,
  home: Home,
  arguments: List[Expression],
  kind: InstanceKind,
}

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
  /// The key of the function being lowered, as the prover names it: a method's own, never its impl's.
  function: String,
  /// The checks left out: those whose obligations are proven (SPEC.md 7.6), as `proven_checks` names them.
  left_out: Set[String],
  /// The type each generated release routine is of, by the routine's name.
  released: Dict[String, Expression],
}

fn report(mut l: Lowering, message: String) {
  mut l.problems.push(
    Problem {
      module: l.module,
      position: 0,
      message: "backend: " + message + ", in " + l.instance,
    },
  )
}

fn take(mut _l: Lowering) -> Int {
  index := _l.next
  mut _l.next = index + 1
  index
}

fn skip(mut l: Lowering, node: Node) {
  mut l.next += size(node)
}

/// A type read in the definition being walked, with its type parameters put in and the names of refinements at its top replaced by what they refine.
fn concrete(l: Lowering, type_: Option[Expression]) -> Expression {
  match type_ {
    Some(found) => if found.form is SelfType {
      l.self_type
    } else {
      without_names(
        index: l.index,
        type_: substituted(bindings: l.bindings, type_: found),
      )
    },
    None => unknown_type(),
  }
}

fn new_frame(name: String, parameters: Int) -> Frame {
  mut builder := new_builder(name, parameters)
  result_slot := new_slot(mut builder)
  exit_block := new_block(mut builder)
  Frame {
    builder,
    variables: Dict {},
    kinds: Dict {},
    bound: [],
    loops: [],
    regions: [],
    changeable: [],
    it_slot: -1,
    it_kind: Plain,
    result_slot,
    exit_block,
    olds: Dict {},
  }
}

/// Ends a routine whose value is `value`: every `return` and this end meet at the exit block.
fn finish_frame(mut l: Lowering, mut f: Frame, value: Int) {
  slot := f.result_slot
  exit := f.exit_block
  effect(b: mut f.builder, operation: WriteSlot { slot, value })
  end_block(b: mut f.builder, end: Jump { block: exit }, next: exit)
}

fn return_frame(mut l: Lowering, mut f: Frame) {
  slot := f.result_slot
  result := word(b: mut f.builder, operation: ReadSlot { slot })
  dead := new_block(mut f.builder)
  end_block(b: mut f.builder, end: ReturnValue { value: result }, next: dead)
  mut l.routines.push(finish(f.builder))
}

/// A call of a C function of the runtime, which takes and gives words.
fn foreign_call(
  mut l: Lowering,
  mut f: Frame,
  symbol: String,
  arguments: List[Int],
) -> Int {
  if !l.foreign.contains(symbol) {
    mut parameters: List[ValueType] = []
    for _ in arguments {
      mut parameters.push(Word)
    }
    mut l.foreign.insert(
      key: symbol,
      value: ForeignFunction { name: symbol, parameters, result: Word },
    )
  }
  word(b: mut f.builder, operation: CallNamed { function: symbol, arguments })
}

/// Says the program uses a C function of the runtime that takes `parameters` words.
fn declare_foreign(mut l: Lowering, symbol: String, parameters: Int) {
  if !l.foreign.contains(symbol) {
    mut parameters_: List[ValueType] = []
    for _ in 0..parameters {
      mut parameters_.push(Word)
    }
    mut l.foreign.insert(
      key: symbol,
      value: ForeignFunction {
        name: symbol,
        parameters: parameters_,
        result: Word,
      },
    )
  }
}

/// The kind of a value whose block holds no other value: a text, a large `Int`, a buffer of plain words.
fn leaf_kind(mut _l: Lowering) -> Kind {
  declare_foreign(l: mut _l, symbol: "strata_drop", parameters: 1)
  Counted { release: "strata_drop" }
}

/// The kind of a function value: its block names the routine that lets go of what it captured.
fn closure_kind(mut _l: Lowering) -> Kind {
  declare_foreign(l: mut _l, symbol: "strata_drop_closure", parameters: 1)
  Counted { release: "strata_drop_closure" }
}

/// The kind of the values of a type whose blocks the backend writes a release routine for.
fn released_kind(mut l: Lowering, type_: Expression) -> Kind {
  release := request_generated(
    mut l,
    stem: "strata$release",
    subject: type_,
    kind: ReleaseInstance { subject: type_ },
  )
  if !l.released.contains(release) {
    mut l.released.insert(key: release, value: type_)
  }
  Counted { release }
}

/// The type `Buffer[T]` of core: the block a list keeps its items in.
fn buffer_type(l: Lowering, element: List[Expression]) -> Expression {
  match core_key(index: l.index, module: "collections", name: "Buffer") {
    Some(key) => Expression {
      type_: None,
      form: TypeApplication {
        generic: Expression { type_: None, form: Global { key } },
        arguments: element,
      },
    },
    None => unknown_type(),
  }
}

/// The kind of a sum's values: plain when every member is an atom.
fn sum_kind(mut l: Lowering, type_: Expression) -> Kind {
  mut shapes: List[MemberShape] = []
  member_shapes(l, type_, found: mut shapes)
  for shape in shapes {
    if shape.payload is Some {
      return released_kind(mut l, type_)
    }
  }
  Plain
}

fn find_kind(mut l: Lowering, type_: Expression) -> Kind {
  match type_.form {
    TupleType { elements } => {
      return if elements.len() == 0 {
        Plain
      } else {
        released_kind(mut l, type_)
      }
    },
    FunctionType { .. } => {
      return closure_kind(mut l)
    },
    RecordType { .. } => {
      return released_kind(mut l, type_)
    },
    SumType { .. } => {
      return sum_kind(mut l, type_)
    },
    _ => {},
  }
  key := match head_key(type_) {
    Some(found) => found,
    None => {
      return Plain
    },
  }
  match entry_of(index: l.index, key) {
    Some(entry) => match entry {
      MemberEntry { .. } => released_kind(mut l, type_),
      TypeEntry { definition, .. } => match definition.form {
        TypeDefinition { distinct_: is_distinct, value, .. } => {
          if is_distinct {
            return released_kind(mut l, type_)
          }
          match unrefined(value).form {
            Hole { .. } => {
              name := name_of(index: l.index, key)
              if key.module.package == "core"
                && (name == "Int" || name == "String") {
                leaf_kind(mut l)
              } else if key.module.package == "core"
                && (name == "Sender" || name == "Receiver" || name == "Reply") {
                declare_foreign(
                  mut l,
                  symbol: "strata_resource_drop",
                  parameters: 1,
                )
                Counted { release: "strata_resource_drop" }
              } else {
                Plain
              }
            },
            RecordType { .. } => {
              if is_core(l, type_, module: "collections", name: "Buffer")
                && !(kind_of(
                  mut l,
                  given: type_arguments(type_).get(0) or unknown_type(),
                ) is Counted) {
                leaf_kind(mut l)
              } else {
                released_kind(mut l, type_)
              }
            },
            TupleType { .. } => released_kind(mut l, type_),
            SumType { .. } => sum_kind(mut l, type_),
            _ => {
              inner := payload_type(
                index: l.index,
                type_,
                key,
              ) or unknown_type()
              kind_of(mut l, given: inner)
            },
          }
        },
        _ => Plain,
      },
      _ => Plain,
    },
    None => if l.index.impls.contains(key_text(key)) {
      released_kind(mut l, type_)
    } else {
      Plain
    },
  }
}

/// The kind of the values of a type: plain for a machine integer, a sum of atoms and the empty tuple; counted for everything held in a block, with the routine that releases it. A type lowering could not find is plain: its values are only passed on.
fn kind_of(mut l: Lowering, given: Expression) -> Kind {
  type_ := without_names(index: l.index, type_: given)
  match type_.form {
    Hole { .. } => {
      return Plain
    },
    Local { .. } => {
      return Plain
    },
    _ => {},
  }
  key := type_key(type_)
  match l.kinds.get(key) {
    Some(found) => {
      return found
    },
    None => {},
  }
  kind := find_kind(mut l, type_: type_)
  mut l.kinds.insert(key, value: kind)
  kind
}

/// `kind_of` for a type as the definition being walked writes it.
fn kind_read(mut l: Lowering, type_: Option[Expression]) -> Kind {
  subject := concrete(l, type_)
  kind_of(mut l, given: subject)
}

/// `typed` for a type as the definition being walked writes it.
fn typed_read(
  mut l: Lowering,
  mut f: Frame,
  value: Int,
  type_: Option[Expression],
) -> Int {
  subject := concrete(l, type_)
  typed(mut l, mut f, value, type_: subject)
}

/// Says a value is of a type, for counting; the value.
fn typed(mut l: Lowering, mut f: Frame, value: Int, type_: Expression) -> Int {
  kind := kind_of(mut l, given: type_)
  set_kind(b: mut f.builder, value, kind)
  value
}

fn text_address(mut l: Lowering, mut f: Frame, text: String) -> Int {
  mut l.texts.push(text)
  word(b: mut f.builder, operation: TextAddress { text: l.texts.len() - 1 })
}

/// Stops the program with a message. The open block goes on, unreachable.
fn panic(mut l: Lowering, mut f: Frame, message: String) {
  message_ := text_address(mut l, mut f, text: message)
  _ := foreign_call(mut l, mut f, symbol: "strata_panic", arguments: [message_])
}

/// A new block of `words` words, zeroed.
fn allocate(mut l: Lowering, mut f: Frame, words: Int) -> Int {
  count := constant(b: mut f.builder, value: words)
  foreign_call(mut l, mut f, symbol: "strata_allocate", arguments: [count])
}

/// A new block holding `tag`, then `values`: a value the routine holds.
fn make_block(
  mut l: Lowering,
  mut f: Frame,
  tag: Int,
  values: List[Int],
) -> Int {
  block := allocate(mut l, mut f, words: values.len() + 1)
  tag_ := constant(b: mut f.builder, value: tag)
  effect(
    b: mut f.builder,
    operation: Store { address: block, offset: 0, value: tag_ },
  )
  mut offset := 1
  for value in values {
    effect(b: mut f.builder, operation: Store { address: block, offset, value })
    offset += 1
  }
  word(b: mut f.builder, operation: Take { value: block })
}

/// The tag of a value of a sum: an atom's word, or the first word of a block.
fn tag_of(mut f: Frame, value: Int) -> Int {
  word(
    b: mut f.builder,
    operation: CallNamed { function: "strata$tag", arguments: [value] },
  )
}

/// The routine `strata$tag`.
fn tag_routine() -> Routine {
  mut b := new_builder(name: "strata$tag", parameters: 1)
  limit := constant(mut b, value: tag_limit())
  small := emit(
    mut b,
    gives: Bit,
    operation: Compare { comparison: LessUnsigned, left: 0, right: limit },
  )
  atom := new_block(mut b)
  block := new_block(mut b)
  end_block(
    mut b,
    end: Branch { condition: small, then: atom, otherwise: block },
    next: atom,
  )
  end_block(mut b, end: ReturnValue { value: 0 }, next: block)
  tag := word(mut b, operation: Load { address: 0, offset: 0 })
  dead := new_block(mut b)
  end_block(mut b, end: ReturnValue { value: tag }, next: dead)
  finish(b)
}

fn read_variable(mut f: Frame, variable: Variable) -> Int {
  match variable {
    SlotVariable { slot } => word(
      b: mut f.builder,
      operation: ReadSlot { slot },
    ),
    AddressVariable { slot } => {
      address := word(b: mut f.builder, operation: ReadSlot { slot })
      word(b: mut f.builder, operation: Load { address, offset: 0 })
    },
  }
}

fn write_variable(mut f: Frame, variable: Variable, value: Int) {
  match variable {
    SlotVariable { slot } => effect(
      b: mut f.builder,
      operation: WriteSlot { slot, value },
    ),
    AddressVariable { slot } => {
      address := word(b: mut f.builder, operation: ReadSlot { slot })
      _ := word(
        b: mut f.builder,
        operation: Replace { address, offset: 0, value },
      )
    },
  }
}

fn variable_address(mut f: Frame, variable: Variable) -> Int {
  match variable {
    SlotVariable { slot } => word(
      b: mut f.builder,
      operation: SlotAddress { slot },
    ),
    AddressVariable { slot } => word(
      b: mut f.builder,
      operation: ReadSlot { slot },
    ),
  }
}

/// The word of a small `Int`: the integer in the bits above the lowest, which is set.
fn int_constant(mut f: Frame, value: Int) -> Int {
  constant(b: mut f.builder, value: value * 2 + 1)
}

/// A value kept in a new slot, for use after the open block has changed.
fn kept(mut f: Frame, value: Int) -> Int {
  slot := new_slot(mut f.builder)
  effect(b: mut f.builder, operation: WriteSlot { slot, value })
  slot
}

fn read_slot(mut f: Frame, slot: Int) -> Int {
  word(b: mut f.builder, operation: ReadSlot { slot })
}

/// Goes on in a new block when `bit` holds, and to `fail` otherwise.
fn branch_or_fail(mut f: Frame, bit, fail: Int) {
  ok := new_block(mut f.builder)
  end_block(
    b: mut f.builder,
    end: Branch { condition: bit, then: ok, otherwise: fail },
    next: ok,
  )
}

/// Stops the program with `message` unless the word `value` is true.
fn check(mut l: Lowering, mut f: Frame, value: Int, message: String) {
  bit := truth(b: mut f.builder, word: value)
  ok := new_block(mut f.builder)
  fail := new_block(mut f.builder)
  end_block(
    b: mut f.builder,
    end: Branch { condition: bit, then: ok, otherwise: fail },
    next: fail,
  )
  panic(mut l, mut f, message)
  end_block(b: mut f.builder, end: Unreachable, next: ok)
}

fn routine_name(l: Lowering, key: Key, arguments: List[Expression]) -> String {
  base := f"{module_text(key.module)}.{name_of(index: l.index, key)}#{key.id}"
  if arguments.len() == 0 {
    return base
  }
  mut parts: List[String] = []
  for argument in arguments {
    mut parts.push(type_key(argument))
  }
  base + "<" + join(parts, separator: ",") + ">"
}

/// Asks for a routine; its name.
fn request(mut l: Lowering, instance: Instance) -> String {
  if !l.requested.contains(instance.name) {
    mut l.requested.insert(instance.name)
    mut l.pending.push(instance)
  }
  instance.name
}

fn request_function(
  mut l: Lowering,
  key: Key,
  home: Home,
  arguments: List[Expression],
) -> String {
  name := routine_name(l, key, arguments)
  request(
    mut l,
    instance: Instance { name, home, arguments, kind: FunctionInstance },
  )
}

fn interface_at(_home: Home) -> Option[Interface] {
  interfaces(_home.top).get(_home.method)
}

fn layout_at(_home: Home) -> Option[FunctionLayout] {
  function_layouts(_home.top).get(_home.method)
}

/// The type arguments in the order of the callee's type parameters: what `found` holds for each, or the unknown type.
fn arguments_in_order(
  nodes: List[Int],
  found: Dict[Int, Expression],
) -> List[Expression] {
  mut ordered: List[Expression] = []
  for node in nodes {
    mut ordered.push(found.get(node) or unknown_type())
  }
  ordered
}

/// The routine of a core function for type arguments, by the name core declares it with.
fn core_routine(
  mut l: Lowering,
  module, name: String,
  arguments: List[Expression],
) -> String {
  match core_key(index: l.index, module, name) {
    Some(key) => match entry_of(index: l.index, key) {
      Some(entry) => match entry {
        FunctionEntry { home } => {
          return request_function(mut l, key, home, arguments)
        },
        _ => {},
      },
      None => {},
    },
    None => {},
  }
  report(mut l, message: f"core declares no function `{module}.{name}`")
  "strata$tag"
}

/// Asks for a routine the backend generates for a type; its name.
fn request_generated(
  mut l: Lowering,
  stem: String,
  subject: Expression,
  kind: InstanceKind,
) -> String {
  module := l.module
  request(
    mut l,
    instance: Instance {
      name: stem + "<" + type_key(subject) + ">",
      home: Home {
        module,
        top: Definition {
          id: 1,
          public: false,
          form: Constant { type_: subject, value: subject },
        },
        method: 0,
      },
      arguments: [],
      kind,
    },
  )
}

/// Whether a type is the one core declares with a name: `is_core(l, type, "text", "String")`.
fn is_core(l: Lowering, type_: Expression, module, name: String) -> Bool {
  same_key(left: head_key(type_), right: core_key(index: l.index, module, name))
}

/// The hash of a value of a type, a word that is never negative.
fn hash_value(
  mut l: Lowering,
  mut f: Frame,
  given: Expression,
  value: Int,
) -> Int {
  type_ := without_names(index: l.index, type_: given)
  if is_core(l, type_: type_, module: "text", name: "String") {
    return foreign_call(
      mut l,
      mut f,
      symbol: "strata_text_hash",
      arguments: [value],
    )
  }
  integer := match head_key(type_) {
    Some(key) => key.module.package == "core"
      && integer_kind(name_of(index: l.index, key)) is Some,
    None => false,
  }
  if integer {
    seed := constant(b: mut f.builder, value: 17)
    return foreign_call(
      mut l,
      mut f,
      symbol: "strata_hash_mix",
      arguments: [seed, value],
    )
  }
  if is_core(l, type_: type_, module: "numbers", name: "Int") {
    return foreign_call(
      mut l,
      mut f,
      symbol: "strata_int_hash",
      arguments: [value],
    )
  }
  routine := request_generated(
    mut l,
    stem: "strata$hash",
    subject: type_,
    kind: HashInstance { subject: type_ },
  )
  word(
    b: mut f.builder,
    operation: CallNamed { function: routine, arguments: [value] },
  )
}

/// Mixes the word at `offset` of the block the routine's parameter holds, a value of `type`, into the hash in `total`.
fn hash_part(
  mut l: Lowering,
  mut f: Frame,
  total: Int,
  type_: Expression,
  offset: Int,
) {
  loaded := word(b: mut f.builder, operation: Load { address: 0, offset })
  held := typed(mut l, mut f, value: loaded, type_)
  part := hash_value(mut l, mut f, given: type_, value: held)
  before := read_slot(mut f, slot: total)
  mixed := foreign_call(
    mut l,
    mut f,
    symbol: "strata_hash_mix",
    arguments: [before, part],
  )
  effect(b: mut f.builder, operation: WriteSlot { slot: total, value: mixed })
}

fn hash_payload(
  mut l: Lowering,
  mut f: Frame,
  total: Int,
  payload: Expression,
) {
  match payload.form {
    RecordType { fields, .. } => {
      mut offset := 1
      for field in fields {
        hash_part(mut l, mut f, total, type_: field.type_, offset)
        offset += 1
      }
    },
    TupleType { elements } => {
      mut offset := 1
      for element in elements {
        hash_part(mut l, mut f, total, type_: element, offset)
        offset += 1
      }
    },
    _ => hash_part(mut l, mut f, total, type_: payload, offset: 1),
  }
}

/// The structural hash of a type: its values' tag and parts mixed, so that equal values have one hash. A list's is its items'.
fn lower_hash_instance(
  mut l: Lowering,
  instance: Instance,
  subject: Expression,
) {
  enter(mut l, instance)
  mut f := new_frame(name: instance.name, parameters: 1)
  seed := constant(b: mut f.builder, value: 7)
  total := kept(mut f, value: seed)
  if is_core(l, type_: subject, module: "collections", name: "List") {
    element := type_arguments(subject)
    length := core_routine(
      mut l,
      module: "collections",
      name: "List.len",
      arguments: element,
    )
    item := core_routine(
      mut l,
      module: "collections",
      name: "List.item",
      arguments: element,
    )
    count := word(
      b: mut f.builder,
      operation: CallNamed { function: length, arguments: [0] },
    )
    limit := kept(mut f, value: count)
    zero := int_constant(mut f, value: 0)
    counter := kept(mut f, value: zero)
    head := new_block(mut f.builder)
    inside := new_block(mut f.builder)
    after := new_block(mut f.builder)
    end_block(b: mut f.builder, end: Jump { block: head }, next: head)
    now := read_slot(mut f, slot: counter)
    bound := read_slot(mut f, slot: limit)
    more := emit(
      b: mut f.builder,
      gives: Bit,
      operation: Compare { comparison: LessSigned, left: now, right: bound },
    )
    end_block(
      b: mut f.builder,
      end: Branch { condition: more, then: inside, otherwise: after },
      next: inside,
    )
    position := read_slot(mut f, slot: counter)
    held := word(
      b: mut f.builder,
      operation: CallNamed { function: item, arguments: [0, position] },
    )
    part := hash_value(
      mut l,
      mut f,
      given: element.get(0) or unknown_type(),
      value: held,
    )
    before := read_slot(mut f, slot: total)
    mixed := foreign_call(
      mut l,
      mut f,
      symbol: "strata_hash_mix",
      arguments: [before, part],
    )
    effect(b: mut f.builder, operation: WriteSlot { slot: total, value: mixed })
    again := read_slot(mut f, slot: counter)
    one := constant(b: mut f.builder, value: 2)
    next := word(
      b: mut f.builder,
      operation: WordArithmetic {
        operator: WrappingAdd,
        left: again,
        right: one,
      },
    )
    effect(
      b: mut f.builder,
      operation: WriteSlot { slot: counter, value: next },
    )
    end_block(b: mut f.builder, end: Jump { block: head }, next: after)
  } else {
    match subject.form {
      TupleType { elements } => {
        if elements.len() > 0 {
          hash_payload(mut l, mut f, total, payload: subject)
        }
      },
      RecordType { .. } => {
        mut offset := 1
        for field in record_fields(
          index: l.index,
          source: l.source,
          type_: subject,
        ) or [] {
          hash_part(mut l, mut f, total, type_: field.declared, offset)
          offset += 1
        }
      },
      _ => {
        mut shapes: List[MemberShape] = []
        member_shapes(l, type_: subject, found: mut shapes)
        if shapes.len() == 0 {
          report(
            mut l,
            message: f"a hash of the type {type_key(subject)}, whose values the backend cannot hash",
          )
        }
        own := tag_of(mut f, value: 0)
        before := read_slot(mut f, slot: total)
        mixed := foreign_call(
          mut l,
          mut f,
          symbol: "strata_hash_mix",
          arguments: [before, own],
        )
        effect(
          b: mut f.builder,
          operation: WriteSlot { slot: total, value: mixed },
        )
        for shape in shapes {
          match shape.payload {
            Some(payload) => {
              held := tag_of(mut f, value: 0)
              wanted := constant(b: mut f.builder, value: shape.tag)
              bit := emit(
                b: mut f.builder,
                gives: Bit,
                operation: Compare {
                  comparison: Equal,
                  left: held,
                  right: wanted,
                },
              )
              here := new_block(mut f.builder)
              other := new_block(mut f.builder)
              end_block(
                b: mut f.builder,
                end: Branch { condition: bit, then: here, otherwise: other },
                next: here,
              )
              hash_payload(mut l, mut f, total, payload)
              end_block(
                b: mut f.builder,
                end: Jump { block: other },
                next: other,
              )
            },
            None => {},
          }
        }
      },
    }
  }
  result := read_slot(mut f, slot: total)
  finish_frame(mut l, mut f, value: result)
  return_frame(mut l, mut f)
}

/// A trait's method on a trait value: the value's tag says which type it is of, and that type's impl runs. A value that holds no tag (an integer, a text) can't be a trait value yet.
fn lower_dynamic_instance(
  mut l: Lowering,
  instance: Instance,
  implemented: Key,
  method: String,
) {
  enter(mut l, instance)
  count := match interface_at(instance.home) {
    Some(interface) => interface.parameters.len(),
    None => 1,
  }
  mut f := new_frame(name: instance.name, parameters: count)
  match interface_at(instance.home) {
    Some(interface) => {
      mut f.builder.result_kind = kind_read(mut l, type_: interface.result)
    },
    None => {},
  }
  mut arguments: List[Int] = []
  for position in 0..count {
    mut arguments.push(position)
  }
  mocked := tag_of(mut f, value: 0)
  mock_value := constant(b: mut f.builder, value: mock_tag())
  is_mock := emit(
    b: mut f.builder,
    gives: Bit,
    operation: Compare { comparison: Equal, left: mocked, right: mock_value },
  )
  nothing := new_block(mut f.builder)
  real := new_block(mut f.builder)
  end_block(
    b: mut f.builder,
    end: Branch { condition: is_mock, then: nothing, otherwise: real },
    next: nothing,
  )
  given := match interface_at(instance.home) {
    Some(interface) => {
      wanted_type := without_names(index: l.index, type_: interface.result)
      zero_value(mut l, mut f, type_: wanted_type)
    },
    None => None,
  }
  nothing_value := match given {
    Some(zero) => zero,
    None => {
      report(
        mut l,
        message: f"a mock's `{method}`: its result type has no zero for a do-nothing method to give",
      )
      constant(b: mut f.builder, value: 0)
    },
  }
  result_slot := f.result_slot
  exit_block := f.exit_block
  effect(
    b: mut f.builder,
    operation: WriteSlot { slot: result_slot, value: nothing_value },
  )
  end_block(b: mut f.builder, end: Jump { block: exit_block }, next: real)
  for candidate in l.index.impls.get(key_text(implemented)) or [] {
    subject := substituted(bindings: Dict {}, type_: candidate.target)
    for tag in tags_of(index: l.index, type_: subject) {
      own := tag_of(mut f, value: 0)
      wanted := constant(b: mut f.builder, value: tag)
      bit := emit(
        b: mut f.builder,
        gives: Bit,
        operation: Compare { comparison: Equal, left: own, right: wanted },
      )
      here := new_block(mut f.builder)
      other := new_block(mut f.builder)
      end_block(
        b: mut f.builder,
        end: Branch { condition: bit, then: here, otherwise: other },
        next: here,
      )
      result := call_method(
        mut l,
        mut f,
        implemented,
        name: method,
        subject,
        values: arguments,
      )
      slot := f.result_slot
      exit := f.exit_block
      effect(b: mut f.builder, operation: WriteSlot { slot, value: result })
      end_block(b: mut f.builder, end: Jump { block: exit }, next: other)
    }
  }
  panic(
    mut l,
    mut f,
    message: "a trait value of a type with no impl of the trait",
  )
  zero := constant(b: mut f.builder, value: 0)
  finish_frame(mut l, mut f, value: zero)
  return_frame(mut l, mut f)
}

/// The tag of a do-nothing mock: a value of any trait, whose methods give zeros (SPEC.md 6.10).
fn mock_tag() -> Int {
  tag_limit() - 1
}

/// What a do-nothing method gives for a result type (SPEC.md 6.10): `()`, `None`, `Ok(())`, the `Err` of a record of zeros, `false`, 0, `""`, a record of zeros. `None` for a type with no zero the backend makes.
fn zero_value(mut l: Lowering, mut f: Frame, type_: Expression) -> Option[Int] {
  match type_.form {
    TupleType { elements } => {
      if elements.len() == 0 {
        return constant(b: mut f.builder, value: 0)
      }
      return None
    },
    _ => {},
  }
  if is_core(l, type_, module: "types", name: "Option") {
    tag := core_tag(mut l, module: "types", name: "None")
    return constant(b: mut f.builder, value: tag)
  }
  if is_core(l, type_, module: "types", name: "Bool") {
    return constant(b: mut f.builder, value: 0)
  }
  if is_core(l, type_, module: "types", name: "Result") {
    parts := type_arguments(type_)
    held := parts.get(0) or unknown_type()
    unit := match held.form {
      TupleType { elements } => elements.len() == 0,
      _ => false,
    }
    if unit {
      tag := core_tag(mut l, module: "types", name: "Ok")
      nothing := constant(b: mut f.builder, value: 0)
      return make_block(mut l, mut f, tag, values: [nothing])
    }
    failure := without_names(
      index: l.index,
      type_: parts.get(1) or unknown_type(),
    )
    problem := zero_value(mut l, mut f, type_: failure)?
    tag := core_tag(mut l, module: "types", name: "Err")
    return make_block(mut l, mut f, tag, values: [problem])
  }
  if is_core(l, type_, module: "text", name: "String") {
    return text_address(mut l, mut f, text: "")
  }
  if is_core(l, type_, module: "numbers", name: "Int") {
    zero := constant(b: mut f.builder, value: 0)
    one := constant(b: mut f.builder, value: 1)
    return foreign_call(
      mut l,
      mut f,
      symbol: "strata_int_from_word",
      arguments: [zero, one],
    )
  }
  for name in ["s8", "u8", "s16", "u16", "s32", "u32", "s64", "u64"] {
    if is_core(l, type_, module: "numbers", name) {
      return constant(b: mut f.builder, value: 0)
    }
  }
  fields := record_fields(index: l.index, source: l.source, type_)?
  mut values: List[Int] = []
  for field in fields {
    declared := without_names(index: l.index, type_: field.declared)
    mut values.push(zero_value(mut l, mut f, type_: declared)?)
  }
  tag := tags_of(index: l.index, type_).get(0) or 0
  make_block(mut l, mut f, tag, values)
}

/// The value the runtime gives for a capability parameter of `main` or of a test: the one value of std's type that implements the trait.
fn capability_value(mut l: Lowering, mut f: Frame, type_: Expression) -> Int {
  match head_key(type_) {
    Some(key) => {
      for candidate in l.index.impls.get(key_text(key)) or [] {
        match head_key(candidate.target) {
          Some(target) => {
            if target.module.package == "std" {
              for tag in tags_of(index: l.index, type_: candidate.target) {
                return constant(b: mut f.builder, value: tag)
              }
            }
          },
          None => {},
        }
      }
    },
    None => {},
  }
  report(
    mut l,
    message: f"nothing gives the program a value of the capability {type_key(type_)}",
  )
  constant(b: mut f.builder, value: 0)
}

/// `<` of a type as the routine of a function value: it takes the closure's block and the two values.
fn lower_less_instance(
  mut l: Lowering,
  instance: Instance,
  subject: Expression,
) {
  enter(mut l, instance)
  mut f := new_frame(name: instance.name, parameters: 3)
  result := match core_key(index: l.index, module: "ops", name: "Ord") {
    Some(key) => call_method(
      mut l,
      mut f,
      implemented: key,
      name: "lt",
      subject,
      values: [1, 2],
    ),
    None => {
      report(mut l, message: "core declares no trait `ops.Ord`")
      constant(b: mut f.builder, value: 0)
    },
  }
  finish_frame(mut l, mut f, value: result)
  return_frame(mut l, mut f)
}

/// Adds the text `piece` to the text in `total`.
fn add_text(mut l: Lowering, mut f: Frame, total, piece: Int) {
  join := core_routine(
    mut l,
    module: "text",
    name: "joined_pair",
    arguments: [],
  )
  before := read_slot(mut f, slot: total)
  whole := word(
    b: mut f.builder,
    operation: CallNamed { function: join, arguments: [before, piece] },
  )
  effect(b: mut f.builder, operation: WriteSlot { slot: total, value: whole })
}

fn add_literal(mut l: Lowering, mut f: Frame, total: Int, text: String) {
  piece := text_address(mut l, mut f, text)
  add_text(mut l, mut f, total, piece)
}

/// Adds the text of the word at `offset` of the routine's parameter, a value of `type`.
fn add_part_text(
  mut l: Lowering,
  mut f: Frame,
  total: Int,
  type_: Expression,
  offset: Int,
  debug: Bool,
) {
  loaded := word(b: mut f.builder, operation: Load { address: 0, offset })
  held := typed(mut l, mut f, value: loaded, type_)
  shown := if debug {
    core_key(index: l.index, module: "text", name: "Debug")
  } else {
    core_key(index: l.index, module: "text", name: "Display")
  }
  method := if debug {
    "debug"
  } else {
    "text"
  }
  piece := match shown {
    Some(key) => call_method(
      mut l,
      mut f,
      implemented: key,
      name: method,
      subject: type_,
      values: [held],
    ),
    None => held,
  }
  add_text(mut l, mut f, total, piece)
}

/// Adds what a value holds after its tag: ` { name: value, … }` for a record, `(a, b)` for a tuple or a wrapper.
fn add_payload_text(
  mut l: Lowering,
  mut f: Frame,
  total: Int,
  payload: Expression,
  fields: List[RecordField],
  debug: Bool,
) {
  match payload.form {
    RecordType { .. } => {
      add_literal(mut l, mut f, total, text: " { ")
      mut offset := 1
      for field in fields {
        if offset > 1 {
          add_literal(mut l, mut f, total, text: ", ")
        }
        add_literal(mut l, mut f, total, text: field.name + ": ")
        add_part_text(mut l, mut f, total, type_: field.declared, offset, debug)
        offset += 1
      }
      add_literal(mut l, mut f, total, text: " }")
    },
    TupleType { elements } => {
      add_literal(mut l, mut f, total, text: "(")
      mut offset := 1
      for element in elements {
        if offset > 1 {
          add_literal(mut l, mut f, total, text: ", ")
        }
        add_part_text(mut l, mut f, total, type_: element, offset, debug)
        offset += 1
      }
      add_literal(mut l, mut f, total, text: ")")
    },
    _ => {
      add_literal(mut l, mut f, total, text: "(")
      add_part_text(mut l, mut f, total, type_: payload, offset: 1, debug)
      add_literal(mut l, mut f, total, text: ")")
    },
  }
}

/// `Debug.debug` of a type as the routine of a function value: it takes the closure's block and the value.
fn lower_show_instance(
  mut l: Lowering,
  instance: Instance,
  subject: Expression,
) {
  enter(mut l, instance)
  mut f := new_frame(name: instance.name, parameters: 2)
  mut f.builder.result_kind = leaf_kind(mut l)
  set_kind(b: mut f.builder, value: 1, kind: kind_of(mut l, given: subject))
  result := match core_key(index: l.index, module: "text", name: "Debug") {
    Some(key) => call_method(
      mut l,
      mut f,
      implemented: key,
      name: "debug",
      subject,
      values: [1],
    ),
    None => {
      report(mut l, message: "core declares no trait `text.Debug`")
      constant(b: mut f.builder, value: 0)
    },
  }
  finish_frame(mut l, mut f, value: result)
  return_frame(mut l, mut f)
}

/// A function value that shows a value of a type by its `Debug`.
fn show_value(mut l: Lowering, mut f: Frame, subject: Expression) -> Int {
  show := request_generated(
    mut l,
    stem: "strata$show",
    subject,
    kind: ShowInstance { subject },
  )
  address := word(
    b: mut f.builder,
    operation: FunctionAddress { function: show },
  )
  none := constant(b: mut f.builder, value: 0)
  make_block(mut l, mut f, tag: 0, values: [address, none, none])
}

/// The `Debug` text of one of core's collections, as its literal: core's function for it, given how to show its elements. `None` for any other type.
fn collection_text(
  mut l: Lowering,
  mut f: Frame,
  subject: Expression,
) -> Option[Int] {
  parts := type_arguments(subject)
  function := if is_core(
    l,
    type_: subject,
    module: "collections",
    name: "List",
  ) {
    "shown_list"
  } else if is_core(l, type_: subject, module: "collections", name: "Dict") {
    "shown_dict"
  } else if is_core(l, type_: subject, module: "collections", name: "Set") {
    "shown_set"
  } else {
    return None
  }
  mut arguments := [0]
  for part in parts {
    mut arguments.push(show_value(mut l, mut f, subject: part))
  }
  routine := core_routine(
    mut l,
    module: "text",
    name: function,
    arguments: parts,
  )
  word(b: mut f.builder, operation: CallNamed { function: routine, arguments })
}

/// A member's name as a value of it is written: core's `True` and `False` are `true` and `false`.
fn shown_member(mut l: Lowering, shape: MemberShape) -> String {
  if shape.name == "True"
    && shape.tag == core_tag(mut l, module: "types", name: "True") {
    return "true"
  }
  if shape.name == "False"
    && shape.tag == core_tag(mut l, module: "types", name: "False") {
    return "false"
  }
  shape.name
}

/// The structural text of a type: a value as it is written, `Name { field: value }`, `Name(value)`, `Name`, `(a, b)`.
fn lower_text_instance(
  mut l: Lowering,
  instance: Instance,
  subject: Expression,
  debug: Bool,
) {
  enter(mut l, instance)
  mut f := new_frame(name: instance.name, parameters: 1)
  mut f.builder.result_kind = leaf_kind(mut l)
  set_kind(b: mut f.builder, value: 0, kind: kind_of(mut l, given: subject))
  if debug {
    match collection_text(mut l, mut f, subject) {
      Some(shown) => {
        finish_frame(mut l, mut f, value: shown)
        return return_frame(mut l, mut f)
      },
      None => {},
    }
  }
  empty := text_address(mut l, mut f, text: "")
  total := kept(mut f, value: empty)
  match subject.form {
    TupleType { elements } => {
      if elements.len() == 0 {
        add_literal(mut l, mut f, total, text: "()")
      } else {
        add_payload_text(
          mut l,
          mut f,
          total,
          payload: subject,
          fields: [],
          debug,
        )
      }
    },
    RecordType { .. } => {
      fields := record_fields(
        index: l.index,
        source: l.source,
        type_: subject,
      ) or []
      add_payload_text(mut l, mut f, total, payload: subject, fields, debug)
    },
    _ => {
      mut shapes: List[MemberShape] = []
      member_shapes(l, type_: subject, found: mut shapes)
      if shapes.len() == 0 {
        report(
          mut l,
          message: f"the text of the type {type_key(subject)}, whose values the backend cannot show",
        )
      }
      after := new_block(mut f.builder)
      for shape in shapes {
        held := tag_of(mut f, value: 0)
        wanted := constant(b: mut f.builder, value: shape.tag)
        bit := emit(
          b: mut f.builder,
          gives: Bit,
          operation: Compare { comparison: Equal, left: held, right: wanted },
        )
        here := new_block(mut f.builder)
        other := new_block(mut f.builder)
        end_block(
          b: mut f.builder,
          end: Branch { condition: bit, then: here, otherwise: other },
          next: here,
        )
        shown := shown_member(mut l, shape)
        add_literal(mut l, mut f, total, text: shown)
        match shape.payload {
          Some(payload) => add_payload_text(
            mut l,
            mut f,
            total,
            payload,
            fields: shape.fields,
            debug,
          ),
          None => {},
        }
        end_block(b: mut f.builder, end: Jump { block: after }, next: other)
      }
      end_block(b: mut f.builder, end: Jump { block: after }, next: after)
    },
  }
  result := read_slot(mut f, slot: total)
  finish_frame(mut l, mut f, value: result)
  return_frame(mut l, mut f)
}

/// The routine of a trait's method with a body of its own, for the type `subject` as `Self`.
fn default_method(
  mut l: Lowering,
  implemented: Key,
  name: String,
  subject: Expression,
) -> Option[String] {
  source := l.index.modules.get(module_text(implemented.module))?
  for candidate in source.definitions {
    if candidate.id == implemented.id {
      match candidate.form {
        Trait { methods, .. } => {
          for method in methods {
            method_key := Key { module: implemented.module, id: method.id }
            if name_of(index: l.index, key: method_key) == name {
              match entry_of(index: l.index, key: method_key) {
                Some(entry) => match entry {
                  TraitMethodEntry { home, has_body, .. } => {
                    if has_body {
                      mut arguments := [subject]
                      match layout_at(home) {
                        Some(layout) => {
                          while arguments.len() < layout.type_parameters.len() {
                            mut arguments.push(unknown_type())
                          }
                        },
                        None => {},
                      }
                      return request_function(
                        mut l,
                        key: method_key,
                        home,
                        arguments,
                      )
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
fn call_method(
  mut l: Lowering,
  mut f: Frame,
  implemented: Key,
  name: String,
  subject: Expression,
  values: List[Int],
) -> Int {
  match method_target(mut l, implemented, name, given: subject) {
    RoutineTarget { name: name_ } => word(
      b: mut f.builder,
      operation: CallNamed { function: name_, arguments: values },
    ),
    PrimitiveTarget { name: name_ } => lower_primitive(
      mut l,
      mut f,
      name: name_,
      values,
    ),
  }
}

/// Whether an impl of the trait is for the type `subject`.
fn has_impl(l: Lowering, implemented: Key, subject: Expression) -> Bool {
  for candidate in l.index.impls.get(key_text(implemented)) or [] {
    nodes := impl_type_parameters(candidate.home.top)
    mut found: Dict[Int, Expression] = Dict {}
    bind_type_parameters(
      nodes,
      declared: candidate.target,
      actual: subject,
      mut found,
    )
    if type_key(substituted(bindings: found, type_: candidate.target))
      == type_key(subject) {
      return true
    }
  }
  false
}

/// What a trait's method is for the type `subject`: an impl's method, or the generated structural `==`.
fn method_target(
  mut l: Lowering,
  implemented: Key,
  name: String,
  given: Expression,
) -> MethodTarget {
  subject := without_names(index: l.index, type_: given)
  for candidate in l.index.impls.get(key_text(implemented)) or [] {
    nodes := impl_type_parameters(candidate.home.top)
    mut found: Dict[Int, Expression] = Dict {}
    bind_type_parameters(
      nodes,
      declared: candidate.target,
      actual: subject,
      mut found,
    )
    if type_key(substituted(bindings: found, type_: candidate.target))
      == type_key(subject) {
      match candidate.methods.get(name) {
        Some(method) => match entry_of(index: l.index, key: method) {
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
              return RoutineTarget {
                name: request_function(mut l, key: method, home, arguments),
              }
            },
            PrimitiveEntry { name: name_ } => {
              return PrimitiveTarget { name: name_ }
            },
            _ => {},
          },
          None => {},
        },
        None => {},
      }
    }
  }
  match default_method(mut l, implemented, name, subject: subject) {
    Some(routine) => {
      return RoutineTarget { name: routine }
    },
    None => {},
  }
  if name == "eq" && !(subject.form is Hole) {
    return RoutineTarget {
      name: request_generated(
        mut l,
        stem: "strata$equal",
        subject: subject,
        kind: EqualInstance { subject: subject },
      ),
    }
  }
  if name == "debug" && !(subject.form is Hole) {
    // a type with no `Debug` of its own is shown by its `Display` when it has one (numbers, `Bool`), else by its structure, its parts by their `Debug`
    match core_key(index: l.index, module: "text", name: "Display") {
      Some(display) => {
        if key_text(display) != key_text(implemented)
          && has_impl(l, implemented: display, subject: subject) {
          return method_target(
            mut l,
            implemented: display,
            name: "text",
            given: subject,
          )
        }
      },
      None => {},
    }
    return RoutineTarget {
      name: request_generated(
        mut l,
        stem: "strata$debug",
        subject: subject,
        kind: TextInstance { subject: subject, debug: true },
      ),
    }
  }
  if name == "text" && !(subject.form is Hole) {
    return RoutineTarget {
      name: request_generated(
        mut l,
        stem: "strata$text",
        subject: subject,
        kind: TextInstance { subject: subject, debug: false },
      ),
    }
  }
  trait_name := name_of(index: l.index, key: implemented)
  report(
    mut l,
    message: f"no impl of `{trait_name}` gives `{name}` for the type {type_key(subject)}",
  )
  RoutineTarget { name: "strata$tag" }
}

/// Whether two values of a type are equal, as a truth word.
fn equal_values(
  mut l: Lowering,
  mut f: Frame,
  type_: Expression,
  left, right: Int,
) -> Int {
  match core_key(index: l.index, module: "ops", name: "Eq") {
    Some(key) => {
      call_method(
        mut l,
        mut f,
        implemented: key,
        name: "eq",
        subject: type_,
        values: [left, right],
      )
    },
    None => {
      report(mut l, message: "core declares no trait `ops.Eq`")
      constant(b: mut f.builder, value: 0)
    },
  }
}

/// The definition a named refinement is, when a type names one: `Natural`, a record declared with a `where`.
fn refinement_home(l: Lowering, declared: Expression) -> Option[Home] {
  key := head_key(declared)?
  match entry_of(index: l.index, key)? {
    TypeEntry { module, definition, .. } => match definition.form {
      TypeDefinition { value, .. } => if value.form is Refinement {
        Home { module, top: definition, method: 0 }
      } else {
        None
      },
      _ => None,
    },
    _ => None,
  }
}

/// Whether the value in `slot` is in the refinements of a type, as a truth word; nothing for a type that refines nothing. The type is written at node `start` of the definition being walked, or is no node of it (-1).
fn refinement_holds(
  mut l: Lowering,
  mut f: Frame,
  declared: Expression,
  start, slot: Int,
) -> Option[Int] {
  match declared.form {
    Refinement { base, predicate } => {
      outer := refinement_holds(mut l, mut f, declared: base, start, slot)
      kept_so_far := match outer {
        Some(value) => value,
        None => constant(b: mut f.builder, value: 1),
      }
      result := kept(mut f, value: kept_so_far)
      next := l.next
      it_before := f.it_slot
      if start < 0 {
        mut l.next = 1000000000
      } else {
        mut l.next = start + size(ExpressionNode(base))
      }
      kind_before := f.it_kind
      mut f.it_slot = slot
      mut f.it_kind = kind_read(mut l, type_: base)
      value := lower_expression(mut l, mut f, expression: predicate)
      mut l.next = next
      mut f.it_slot = it_before
      mut f.it_kind = kind_before
      before := read_slot(mut f, slot: result)
      word(
        b: mut f.builder,
        operation: WordArithmetic {
          operator: AndBits,
          left: before,
          right: value,
        },
      )
    },
    _ => {
      home := refinement_home(l, declared)?
      subject := substituted(bindings: l.bindings, type_: declared)
      routine := request(
        mut l,
        instance: Instance {
          name: "strata$refined<" + type_key(subject) + ">",
          home,
          arguments: type_arguments(subject),
          kind: RefinementInstance,
        },
      )
      value := read_slot(mut f, slot)
      word(
        b: mut f.builder,
        operation: CallNamed { function: routine, arguments: [value] },
      )
    },
  }
}

/// Stops the program unless the value in `slot` is in the refinements of the type it is given.
fn check_refinement(
  mut l: Lowering,
  mut f: Frame,
  declared: Expression,
  start, slot: Int,
  what: String,
) {
  match refinement_holds(mut l, mut f, declared, start, slot) {
    Some(truth_word) => check(
      mut l,
      mut f,
      value: truth_word,
      message: "a value is outside its refined type: " + what,
    ),
    None => {},
  }
}

/// Whether a type refines anything at its top.
fn refines(l: Lowering, declared: Expression) -> Bool {
  declared.form is Refinement || refinement_home(l, declared) is Some
}

/// `check_refinement` for a type written in another definition: a field's.
fn check_in_definition(
  mut l: Lowering,
  mut f: Frame,
  module: ModulePath,
  top: Definition,
  placed: PlacedType,
  slot: Int,
  what: String,
) {
  if !refines(l, declared: placed.declared) {
    return
  }
  module_ := l.module
  source := l.source
  definition := l.definition
  next := l.next
  bindings := l.bindings
  variables := f.variables
  mut l.module = module
  mut l.source = l.index.modules.get(module_text(module)) or source
  mut l.definition = top.id
  mut l.bindings = Dict {}
  mut f.variables = Dict {}
  check_refinement(
    mut l,
    mut f,
    declared: placed.declared,
    start: placed.start,
    slot,
    what,
  )
  mut l.module = module_
  mut l.source = source
  mut l.definition = definition
  mut l.next = next
  mut l.bindings = bindings
  mut f.variables = variables
}

/// The routine of a named refinement: whether its one parameter is in it.
fn lower_refinement_instance(mut l: Lowering, instance: Instance) {
  enter(mut l, instance)
  mut position := 0
  for node in type_definition_parameters(instance.home.top) {
    mut l.bindings.insert(
      key: node,
      value: instance.arguments.get(position) or unknown_type(),
    )
    position += 1
  }
  mut f := new_frame(name: instance.name, parameters: 1)
  match instance.home.top.form {
    TypeDefinition { value, .. } => {
      set_kind(b: mut f.builder, value: 0, kind: kind_read(mut l, type_: value))
    },
    _ => {},
  }
  slot := kept(mut f, value: 0)
  mut result := -1
  match instance.home.top.form {
    TypeDefinition { value, .. } => {
      match refinement_holds(
        mut l,
        mut f,
        declared: value,
        start: type_value_start(instance.home.top),
        slot,
      ) {
        Some(truth_word) => {
          result = truth_word
        },
        None => {},
      }
    },
    _ => {},
  }
  if result < 0 {
    result = constant(b: mut f.builder, value: 1)
  }
  finish_frame(mut l, mut f, value: result)
  return_frame(mut l, mut f)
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
fn read_place(mut l: Lowering, mut f: Frame, place: Expression) -> Int {
  read := match place.form {
    Local { binder } => match f.variables.get(binder) {
      Some(variable) => read_variable(mut f, variable),
      None => {
        report(mut l, message: "a place names a variable with no slot")
        constant(b: mut f.builder, value: 0)
      },
    },
    FieldAccess { record, field } => {
      base := read_place(mut l, mut f, place: record)
      word(
        b: mut f.builder,
        operation: Load {
          address: base,
          offset: field_place(mut l, record, field),
        },
      )
    },
    TupleElement { tuple, index } => {
      base := read_place(mut l, mut f, place: tuple)
      word(
        b: mut f.builder,
        operation: Load { address: base, offset: index + 1 },
      )
    },
    _ => {
      report(
        mut l,
        message: "a place that is not a variable, a field or an element",
      )
      constant(b: mut f.builder, value: 0)
    },
  }
  typed_read(mut l, mut f, value: read, type_: place.type_)
}

/// Expressions lowered in order; their values, each usable in the block open afterwards. A place nothing after it can change is read last, lent (`read_late`).
fn lower_operands(
  mut l: Lowering,
  mut f: Frame,
  expressions: List[Expression],
) -> List[Int] {
  late := read_late(expressions)
  mut slots: List[Int] = []
  mut position := 0
  for expression in expressions {
    if late.get(position) or false {
      skip(mut l, node: ExpressionNode(expression))
      mut slots.push(-1)
    } else {
      value := lower_expression(mut l, mut f, expression)
      mut slots.push(kept(mut f, value))
    }
    position += 1
  }
  mut values: List[Int] = []
  position = 0
  for slot in slots {
    if slot >= 0 {
      mut values.push(read_slot(mut f, slot))
    } else {
      match expressions.get(position) {
        Some(place) => {
          mut values.push(read_place(mut l, mut f, place))
        },
        None => {},
      }
    }
    position += 1
  }
  values
}

/// The word of a record's block that holds a field.
fn field_place(mut l: Lowering, record: Expression, field: Key) -> Int {
  subject := concrete(l, type_: record.type_)
  match field_offset(index: l.index, source: l.source, type_: subject, field) {
    Some(offset) => offset,
    None => {
      if is_wrapper(l, type_: subject) {
        return 1
      }
      report(
        mut l,
        message: f"no field {key_text(field)} in the type {type_key(subject)}",
      )
      1
    },
  }
}

/// Whether a type's values are a tag and one word: a `distinct` type.
fn is_wrapper(l: Lowering, type_: Expression) -> Bool {
  match head_key(type_) {
    Some(key) => match entry_of(index: l.index, key) {
      Some(entry) => match entry {
        TypeEntry { definition, .. } => match definition.form {
          TypeDefinition { distinct_: is_distinct, .. } => is_distinct,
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
fn place_word(mut l: Lowering, mut f: Frame, place: Expression) -> PlaceWord {
  match place.form {
    Local { binder } => match f.variables.get(binder) {
      Some(variable) => match variable {
        SlotVariable { slot } => InSlot { slot },
        AddressVariable { slot } => AtAddress {
          address: word(b: mut f.builder, operation: ReadSlot { slot }),
          offset: 0,
        },
      },
      None => {
        report(mut l, message: "a place names a variable with no slot")
        NoPlace
      },
    },
    FieldAccess { record, field } => {
      offset := field_place(mut l, record, field)
      match unique_block(mut l, mut f, place: record) {
        Some(block) => AtAddress { address: block, offset },
        None => NoPlace,
      }
    },
    TupleElement { tuple, index } => match unique_block(
      mut l,
      mut f,
      place: tuple,
    ) {
      Some(block) => AtAddress { address: block, offset: index + 1 },
      None => NoPlace,
    },
    _ => {
      report(
        mut l,
        message: "a place that is not a variable, a field or an element",
      )
      NoPlace
    },
  }
}

/// The block a place holds, made held once: the value is taken out of the place, copied when another place holds it too, and put back. Its words can then be changed where they are.
fn unique_block(
  mut l: Lowering,
  mut f: Frame,
  place: Expression,
) -> Option[Int] {
  subject := concrete(l, type_: place.type_)
  kind := kind_of(mut l, given: subject)
  copy := request_generated(
    mut l,
    stem: "strata$unique",
    subject,
    kind: UniqueInstance { subject },
  )
  zero := constant(b: mut f.builder, value: 0)
  match place_word(mut l, mut f, place) {
    InSlot { slot } => {
      former := word(
        b: mut f.builder,
        operation: SwapSlot { slot, value: zero },
      )
      set_kind(b: mut f.builder, value: former, kind)
      made := word(b: mut f.builder, operation: Unique { value: former, copy })
      set_kind(b: mut f.builder, value: made, kind)
      effect(b: mut f.builder, operation: WriteSlot { slot, value: made })
      made
    },
    AtAddress { address, offset } => {
      former := word(
        b: mut f.builder,
        operation: Replace { address, offset, value: zero },
      )
      set_kind(b: mut f.builder, value: former, kind)
      made := word(b: mut f.builder, operation: Unique { value: former, copy })
      set_kind(b: mut f.builder, value: made, kind)
      effect(
        b: mut f.builder,
        operation: Store { address, offset, value: made },
      )
      made
    },
    NoPlace => None,
  }
}

/// Gives a place the value in `slot`: a variable is written; a field or an element is written in its record's block, made held once first.
fn store_place(mut l: Lowering, mut f: Frame, place: Expression, slot: Int) {
  match place_word(mut l, mut f, place) {
    InSlot { slot: slot_ } => {
      value := read_slot(mut f, slot)
      effect(b: mut f.builder, operation: WriteSlot { slot: slot_, value })
    },
    AtAddress { address, offset } => {
      value := read_slot(mut f, slot)
      former := word(
        b: mut f.builder,
        operation: Replace { address, offset, value },
      )
      _ := typed_read(mut l, mut f, value: former, type_: place.type_)
    },
    NoPlace => {},
  }
}

/// The address of a place's word, for a callee that changes the place.
fn place_address(mut l: Lowering, mut f: Frame, place: Expression) -> Int {
  match place_word(mut l, mut f, place) {
    InSlot { slot } => word(b: mut f.builder, operation: SlotAddress { slot }),
    AtAddress { address, offset } => if offset == 0 {
      address
    } else {
      word(b: mut f.builder, operation: PartAddress { block: address, offset })
    },
    NoPlace => constant(b: mut f.builder, value: 0),
  }
}

/// An expression's value, a word in the open block. The expression's nodes are walked: `next` ends after its own.
fn lower_expression(
  mut l: Lowering,
  mut f: Frame,
  expression: Expression,
) -> Int {
  value := lower_form(mut l, mut f, expression)
  _ := take(mut l)
  match expression.type_ {
    Some(_) => typed_read(mut l, mut f, value, type_: expression.type_),
    None => value,
  }
}

fn lower_form(mut l: Lowering, mut f: Frame, expression: Expression) -> Int {
  match expression.form {
    Integer { value } => {
      if is_core(
        l,
        type_: concrete(l, type_: expression.type_),
        module: "numbers",
        name: "Int",
      ) {
        match value {
          Small(number) => if number < 2305843009213693952 {
            int_constant(mut f, value: number)
          } else {
            digits := text_address(mut l, mut f, text: f"{number}")
            parsed := foreign_call(
              mut l,
              mut f,
              symbol: "strata_int_parse",
              arguments: [digits],
            )
            word(b: mut f.builder, operation: Take { value: parsed })
          },
          Large(bytes) => {
            digits := text_address(mut l, mut f, text: decimal_of_bytes(bytes))
            parsed := foreign_call(
              mut l,
              mut f,
              symbol: "strata_int_parse",
              arguments: [digits],
            )
            word(b: mut f.builder, operation: Take { value: parsed })
          },
        }
      } else {
        match value {
          Small(number) => constant(b: mut f.builder, value: number),
          Large(_) => {
            report(
              mut l,
              message: "a machine integer literal of more than 64 bits",
            )
            constant(b: mut f.builder, value: 0)
          },
        }
      }
    },
    Text { value } => text_address(mut l, mut f, text: value),
    Local { binder } => match f.variables.get(binder) {
      Some(variable) => read_variable(mut f, variable),
      None => {
        report(
          mut l,
          message: f"the variable bound at node {binder} has no slot",
        )
        constant(b: mut f.builder, value: 0)
      },
    },
    Global { key } => lower_global(mut l, mut f, expression, key),
    Call { target, arguments } => lower_call(
      mut l,
      mut f,
      expression,
      target,
      arguments,
    ),
    Lambda { parameters, body } => lower_lambda(mut l, mut f, parameters, body),
    Construct { named, value } => lower_construct(
      mut l,
      mut f,
      expression,
      named,
      value,
    ),
    RecordLiteral { base, fields } => {
      mut declared: List[Id] = []
      mut types: List[Expression] = []
      match record_fields(
        index: l.index,
        source: l.source,
        type_: concrete(l, type_: expression.type_),
      ) {
        Some(found) => {
          for field in found {
            mut declared.push(field.id)
            mut types.push(field.declared)
          }
        },
        None => report(
          mut l,
          message: "a record literal whose type is not a record",
        ),
      }
      lower_record(
        mut l,
        mut f,
        tag: 0,
        declared,
        types,
        base,
        given: fields,
        owner: None,
      )
    },
    Tuple { elements } => {
      if elements.len() == 0 {
        constant(b: mut f.builder, value: 0)
      } else {
        values := lower_operands(mut l, mut f, expressions: elements)
        make_block(mut l, mut f, tag: 0, values)
      }
    },
    ListLiteral { elements } => {
      element := type_arguments(concrete(l, type_: expression.type_))
      values := lower_operands(mut l, mut f, expressions: elements)
      if values.len() == 0 {
        empty := core_routine(
          mut l,
          module: "collections",
          name: "empty_list",
          arguments: element,
        )
        word(
          b: mut f.builder,
          operation: CallNamed { function: empty, arguments: [] },
        )
      } else {
        made := core_routine(
          mut l,
          module: "collections",
          name: "list_of_block",
          arguments: element,
        )
        block := allocate(mut l, mut f, words: values.len() + 2)
        count := constant(b: mut f.builder, value: values.len())
        effect(
          b: mut f.builder,
          operation: Store { address: block, offset: 0, value: count },
        )
        effect(
          b: mut f.builder,
          operation: Store { address: block, offset: 1, value: count },
        )
        mut offset := 2
        for value in values {
          effect(
            b: mut f.builder,
            operation: Store { address: block, offset, value },
          )
          offset += 1
        }
        taken := word(b: mut f.builder, operation: Take { value: block })
        buffers := buffer_type(l, element)
        buffer := typed(mut l, mut f, value: taken, type_: buffers)
        word(
          b: mut f.builder,
          operation: CallNamed { function: made, arguments: [buffer, count] },
        )
      }
    },
    FieldAccess { record, field } => {
      base := lower_expression(mut l, mut f, expression: record)
      word(
        b: mut f.builder,
        operation: Load {
          address: base,
          offset: field_place(mut l, record, field),
        },
      )
    },
    TupleElement { tuple, index } => {
      base := lower_expression(mut l, mut f, expression: tuple)
      word(
        b: mut f.builder,
        operation: Load { address: base, offset: index + 1 },
      )
    },
    Block { statements, result } => {
      for statement in statements {
        lower_statement(mut l, mut f, statement)
      }
      lower_expression(mut l, mut f, expression: result)
    },
    If { condition, then, otherwise } => {
      tested := lower_expression(mut l, mut f, expression: condition)
      bit := truth(b: mut f.builder, word: tested)
      result := new_slot(mut f.builder)
      first := new_block(mut f.builder)
      second := new_block(mut f.builder)
      after := new_block(mut f.builder)
      end_block(
        b: mut f.builder,
        end: Branch { condition: bit, then: first, otherwise: second },
        next: first,
      )
      taken := lower_expression(mut l, mut f, expression: then)
      effect(
        b: mut f.builder,
        operation: WriteSlot { slot: result, value: taken },
      )
      end_block(b: mut f.builder, end: Jump { block: after }, next: second)
      other := lower_expression(mut l, mut f, expression: otherwise)
      effect(
        b: mut f.builder,
        operation: WriteSlot { slot: result, value: other },
      )
      end_block(b: mut f.builder, end: Jump { block: after }, next: after)
      read_slot(mut f, slot: result)
    },
    Match { subject, name, arms } => lower_match(
      mut l,
      mut f,
      subject,
      name,
      arms,
    ),
    Return { value } => {
      given := lower_expression(mut l, mut f, expression: value)
      leaving := f.builder.result_kind
      result := leave_regions(
        mut l,
        mut f,
        keep: 0,
        value: given,
        kind: leaving,
      )
      slot := f.result_slot
      exit := f.exit_block
      effect(b: mut f.builder, operation: WriteSlot { slot, value: result })
      dead := new_block(mut f.builder)
      end_block(b: mut f.builder, end: Jump { block: exit }, next: dead)
      constant(b: mut f.builder, value: 0)
    },
    Break { loops } => {
      match f.loops.get(f.loops.len() - loops) {
        Some(around) => {
          nothing := constant(b: mut f.builder, value: 0)
          _ := leave_regions(
            mut l,
            mut f,
            keep: around.regions,
            value: nothing,
            kind: Plain,
          )
          dead := new_block(mut f.builder)
          end_block(
            b: mut f.builder,
            end: Jump { block: around.break_to },
            next: dead,
          )
        },
        None => report(
          mut l,
          message: "a `break` with too few loops around it",
        ),
      }
      constant(b: mut f.builder, value: 0)
    },
    Continue => {
      match f.loops.get(f.loops.len() - 1) {
        Some(around) => {
          nothing := constant(b: mut f.builder, value: 0)
          _ := leave_regions(
            mut l,
            mut f,
            keep: around.regions,
            value: nothing,
            kind: Plain,
          )
          dead := new_block(mut f.builder)
          end_block(
            b: mut f.builder,
            end: Jump { block: around.continue_to },
            next: dead,
          )
        },
        None => report(mut l, message: "a `continue` with no loop around it"),
      }
      constant(b: mut f.builder, value: 0)
    },
    And { left, right } => lower_choice(mut l, mut f, left, right, both: true),
    Or { left, right } => lower_choice(mut l, mut f, left, right, both: false),
    Implies { left, right } => {
      result := new_slot(mut f.builder)
      one := constant(b: mut f.builder, value: 1)
      effect(
        b: mut f.builder,
        operation: WriteSlot { slot: result, value: one },
      )
      first := lower_expression(mut l, mut f, expression: left)
      bit := truth(b: mut f.builder, word: first)
      more := new_block(mut f.builder)
      after := new_block(mut f.builder)
      end_block(
        b: mut f.builder,
        end: Branch { condition: bit, then: more, otherwise: after },
        next: more,
      )
      second := lower_expression(mut l, mut f, expression: right)
      effect(
        b: mut f.builder,
        operation: WriteSlot { slot: result, value: second },
      )
      end_block(b: mut f.builder, end: Jump { block: after }, next: after)
      read_slot(mut f, slot: result)
    },
    Iff { left, right } => {
      values := lower_operands(mut l, mut f, expressions: [left, right])
      same := emit(
        b: mut f.builder,
        gives: Bit,
        operation: Compare {
          comparison: Equal,
          left: values.get(0) or 0,
          right: values.get(1) or 0,
        },
      )
      word(b: mut f.builder, operation: BitWord { bit: same })
    },
    Not { value } => {
      inner := lower_expression(mut l, mut f, expression: value)
      zero := constant(b: mut f.builder, value: 0)
      same := emit(
        b: mut f.builder,
        gives: Bit,
        operation: Compare { comparison: Equal, left: inner, right: zero },
      )
      word(b: mut f.builder, operation: BitWord { bit: same })
    },
    Is { subject, pattern } => {
      value := lower_expression(mut l, mut f, expression: subject)
      slot := kept(mut f, value)
      result := new_slot(mut f.builder)
      zero := constant(b: mut f.builder, value: 0)
      effect(
        b: mut f.builder,
        operation: WriteSlot { slot: result, value: zero },
      )
      after := new_block(mut f.builder)
      lower_pattern(mut l, mut f, slot, pattern, fail: after)
      one := constant(b: mut f.builder, value: 1)
      effect(
        b: mut f.builder,
        operation: WriteSlot { slot: result, value: one },
      )
      end_block(b: mut f.builder, end: Jump { block: after }, next: after)
      read_slot(mut f, slot: result)
    },
    It => {
      if f.it_slot < 0 {
        report(mut l, message: "`it` where nothing gives it a value")
        constant(b: mut f.builder, value: 0)
      } else {
        slot := f.it_slot
        read_slot(mut f, slot)
      }
    },
    Comptime { value } => lower_expression(mut l, mut f, expression: value),
    Move { value } => lower_expression(mut l, mut f, expression: value),
    Scope { body } => {
      made := foreign_call(
        mut l,
        mut f,
        symbol: "strata_scope_begin",
        arguments: [],
      )
      slot := kept(mut f, value: made)
      mut f.regions.push(ScopeRegion { slot })
      value := lower_expression(mut l, mut f, expression: body)
      _ := mut f.regions.pop()
      leave_region(
        mut l,
        mut f,
        region: ScopeRegion { slot },
        value,
        kind: Plain,
      )
    },
    Spawn { supervised_: is_supervised, stack, on, task: spawned } => lower_spawn(
      mut l,
      mut f,
      expression,
      is_supervised,
      stack,
      on,
      task: spawned,
    ),
    Await { tasks } => {
      handles := lower_expression(mut l, mut f, expression: tasks)
      awaited_type := concrete(l, type_: tasks.type_)
      await_value(mut l, mut f, type_: awaited_type, value: handles)
    },
    Select { arms } => lower_select(mut l, mut f, arms),
    Race { arms } => lower_race(mut l, mut f, arms),
    Arena { body } => {
      made := foreign_call(
        mut l,
        mut f,
        symbol: "strata_arena_begin",
        arguments: [],
      )
      slot := kept(mut f, value: made)
      mut used: List[Int] = []
      collect_locals(node: ExpressionNode(body), found: mut used)
      mut changed: List[Int] = []
      for binder in used {
        if f.variables.contains(binder) && f.changeable.contains(binder) {
          mut changed.push(binder)
        }
      }
      mut f.regions.push(ArenaRegion { slot, changed })
      value := lower_expression(mut l, mut f, expression: body)
      _ := mut f.regions.pop()
      kind := kind_read(mut l, type_: expression.type_)
      leave_region(
        mut l,
        mut f,
        region: ArenaRegion { slot, changed },
        value,
        kind,
      )
    },
    Frozen { value, binding, body } => {
      given := lower_expression(mut l, mut f, expression: value)
      kind := kind_read(mut l, type_: value.type_)
      routine := copy_address(mut l, mut f, kind)
      made := foreign_call(
        mut l,
        mut f,
        symbol: "strata_freeze",
        arguments: [given, routine],
      )
      slot := kept(mut f, value: made)
      shared := foreign_call(
        mut l,
        mut f,
        symbol: "strata_frozen_value",
        arguments: [made],
      )
      set_kind(b: mut f.builder, value: shared, kind)
      bound := kept(mut f, value: shared)
      start := l.next
      skip(mut l, node: PatternNode(binding))
      bind_pattern(mut l, mut f, slot: bound, pattern: binding, start)
      mut f.regions.push(FrozenRegion { slot })
      result := lower_expression(mut l, mut f, expression: body)
      _ := mut f.regions.pop()
      whole := kind_read(mut l, type_: expression.type_)
      leave_region(
        mut l,
        mut f,
        region: FrozenRegion { slot },
        value: result,
        kind: whole,
      )
    },
    SelfValue => {
      report(
        mut l,
        message: "`self` of a trait's own rule or of a ghost value is never run",
      )
      constant(b: mut f.builder, value: 0)
    },
    Mock { mocked, behaviour } => {
      skip(mut l, node: ExpressionNode(mocked))
      if !(behaviour is DoesNothing) {
        report(
          mut l,
          message: "a mock `with Ghost` or `with Generated`, which is not built",
        )
      }
      constant(b: mut f.builder, value: mock_tag())
    },
    Old { value } => {
      start := l.next
      match f.olds.get(start) {
        Some(slot) => {
          skip(mut l, node: ExpressionNode(value))
          read_slot(mut f, slot)
        },
        None => lower_expression(mut l, mut f, expression: value),
      }
    },
    RecordType { .. } => skip_type(mut l, mut f, expression),
    TupleType { .. } => skip_type(mut l, mut f, expression),
    SumType { .. } => skip_type(mut l, mut f, expression),
    FunctionType { .. } => skip_type(mut l, mut f, expression),
    Hole { .. } => {
      hole := l.source.local_names.get(
        NodeKey {
          definition: l.definition,
          node: l.next + size(ExpressionNode(expression)) - 1,
        },
      ) or ""
      report(mut l, message: f"the code reaches the hole `?{hole}`")
      skip_type(mut l, mut f, expression)
    },
    _ => {
      report(mut l, message: "a form the backend does not lower yet")
      skip_type(mut l, mut f, expression)
    },
  }
}

/// Walks past the nodes below an expression that is not lowered; the word 0.
fn skip_type(mut l: Lowering, mut f: Frame, expression: Expression) -> Int {
  mut l.next = l.next + size(ExpressionNode(expression)) - 1
  constant(b: mut f.builder, value: 0)
}

/// `left && right` when `both`, else `left || right`: the right side runs only when the left doesn't decide.
fn lower_choice(
  mut l: Lowering,
  mut f: Frame,
  left, right: Expression,
  both: Bool,
) -> Int {
  result := new_slot(mut f.builder)
  first := lower_expression(mut l, mut f, expression: left)
  effect(b: mut f.builder, operation: WriteSlot { slot: result, value: first })
  bit := truth(b: mut f.builder, word: first)
  more := new_block(mut f.builder)
  after := new_block(mut f.builder)
  if both {
    end_block(
      b: mut f.builder,
      end: Branch { condition: bit, then: more, otherwise: after },
      next: more,
    )
  } else {
    end_block(
      b: mut f.builder,
      end: Branch { condition: bit, then: after, otherwise: more },
      next: more,
    )
  }
  second := lower_expression(mut l, mut f, expression: right)
  effect(b: mut f.builder, operation: WriteSlot { slot: result, value: second })
  end_block(b: mut f.builder, end: Jump { block: after }, next: after)
  read_slot(mut f, slot: result)
}

/// A use of a definition as a value: an atom's tag, a constant's value, a function as a closure.
fn lower_global(
  mut l: Lowering,
  mut f: Frame,
  expression: Expression,
  key: Key,
) -> Int {
  match entry_of(index: l.index, key) {
    Some(entry) => match entry {
      AtomEntry { tag } => constant(b: mut f.builder, value: tag),
      ConstantEntry { home } => {
        name := routine_name(l, key, arguments: [])
        routine := request(
          mut l,
          instance: Instance {
            name,
            home,
            arguments: [],
            kind: ConstantInstance,
          },
        )
        word(
          b: mut f.builder,
          operation: CallNamed { function: routine, arguments: [] },
        )
      },
      FunctionEntry { home } => function_value(
        mut l,
        mut f,
        expression,
        key,
        home,
      ),
      TypeEntry { .. } => constant(b: mut f.builder, value: 0),
      _ => {
        name := name_of(index: l.index, key)
        report(mut l, message: f"`{name}` used as a value")
        constant(b: mut f.builder, value: 0)
      },
    },
    None => {
      report(mut l, message: f"nothing defines {key_text(key)}")
      constant(b: mut f.builder, value: 0)
    },
  }
}

/// A named function as a closure: a block holding a routine that takes the block and the arguments, and calls the function.
fn function_value(
  mut l: Lowering,
  mut f: Frame,
  expression: Expression,
  key: Key,
  home: Home,
) -> Int {
  mut found: Dict[Int, Expression] = Dict {}
  mut nodes: List[Int] = []
  mut count := 0
  match interface_at(home) {
    Some(interface) => {
      count = interface.parameters.len()
      match layout_at(home) {
        Some(layout) => {
          nodes = layout.type_parameters
          match concrete(l, type_: expression.type_).form {
            FunctionType { parameters, result } => {
              mut position := 0
              for parameter in interface.parameters {
                match parameters.get(position) {
                  Some(given) => bind_type_parameters(
                    nodes,
                    declared: parameter.type_,
                    actual: given.type_,
                    mut found,
                  ),
                  None => {},
                }
                position += 1
              }
              bind_type_parameters(
                nodes,
                declared: interface.result,
                actual: result,
                mut found,
              )
            },
            _ => {},
          }
        },
        None => {},
      }
    },
    None => {},
  }
  target := request_function(
    mut l,
    key,
    home,
    arguments: arguments_in_order(nodes, found),
  )
  name := "strata$value:" + target
  if !l.requested.contains(name) {
    mut l.requested.insert(name)
    mut b := new_builder(name, parameters: count + 1)
    mut arguments: List[Int] = []
    for position in 0..count {
      mut arguments.push(position + 1)
    }
    result := word(mut b, operation: CallNamed { function: target, arguments })
    dead := new_block(mut b)
    end_block(mut b, end: ReturnValue { value: result }, next: dead)
    match interface_at(home) {
      Some(interface) => {
        mut bindings: Dict[Int, Expression] = Dict {}
        for node in nodes {
          mut bindings.insert(
            key: node,
            value: found.get(node) or unknown_type(),
          )
        }
        given := without_names(
          index: l.index,
          type_: substituted(bindings, type_: interface.result),
        )
        mut b.result_kind = kind_of(mut l, given)
      },
      None => {},
    }
    mut l.routines.push(finish(b))
  }
  address := word(
    b: mut f.builder,
    operation: FunctionAddress { function: name },
  )
  none := constant(b: mut f.builder, value: 0)
  make_block(mut l, mut f, tag: 0, values: [address, none, none])
}

/// The variables an expression reads, by the nodes that bind them.
fn collect_locals(node: Node, mut found: List[Int]) {
  match node {
    ExpressionNode(expression) => match expression.form {
      Local { binder } => {
        if !found.contains(binder) {
          mut found.push(binder)
        }
      },
      _ => {},
    },
    _ => {},
  }
  for child in children(node) {
    collect_locals(node: child, mut found)
  }
}

/// A lambda: a routine that takes the closure's block and the parameters, and a block holding the routine's address and the values of the variables it reads.
fn lower_lambda(
  mut l: Lowering,
  mut f: Frame,
  parameters: List[Parameter],
  body: Expression,
) -> Int {
  lower_closure(mut l, mut f, parameters, body, wrapped: None)
}

/// `lower_lambda`, for a task's body too: with `wrapped`, the type `Result[T, Panic]` of a supervised task's value, the routine gives `Ok` of the body's value (SPEC.md 9.2). The block is the routine's address, the release routine and the copy routine of what it captured, then the captured values.
fn lower_closure(
  mut l: Lowering,
  mut f: Frame,
  parameters: List[Parameter],
  body: Expression,
  wrapped: Option[Expression],
) -> Int {
  mut used: List[Int] = []
  collect_locals(node: ExpressionNode(body), found: mut used)
  mut captured: List[Int] = []
  for binder in used {
    if f.variables.contains(binder) {
      mut captured.push(binder)
    }
  }
  mut l.lambdas += 1
  name := f"{l.instance}$lambda{l.lambdas}"
  mut inner := new_frame(name, parameters: parameters.len() + 1)
  set_kind(b: mut inner.builder, value: 0, kind: closure_kind(mut l))
  mut inner.builder.result_kind = match wrapped {
    Some(whole) => kind_of(mut l, given: whole),
    None => kind_read(mut l, type_: body.type_),
  }
  poll(mut l, f: mut inner)
  mut kinds: List[Kind] = []
  mut offset := 4
  for binder in captured {
    kind := f.kinds.get(binder) or Plain
    mut kinds.push(kind)
    value := word(b: mut inner.builder, operation: Load { address: 0, offset })
    set_kind(b: mut inner.builder, value, kind)
    slot := kept(f: mut inner, value)
    mut inner.variables.insert(key: binder, value: SlotVariable { slot })
    mut inner.kinds.insert(key: binder, value: kind)
    offset += 1
  }
  if f.it_slot >= 0 {
    mut kinds.push(f.it_kind)
    value := word(b: mut inner.builder, operation: Load { address: 0, offset })
    set_kind(b: mut inner.builder, value, kind: f.it_kind)
    mut inner.it_slot = kept(f: mut inner, value)
    mut inner.it_kind = f.it_kind
  }
  mut position := 1
  for parameter in parameters {
    kind := kind_read(mut l, type_: parameter.type_)
    skip(mut l, node: ExpressionNode(parameter.type_))
    match parameter.default {
      Some(value) => skip(mut l, node: ExpressionNode(value)),
      None => {},
    }
    node := take(mut l)
    set_kind(b: mut inner.builder, value: position, kind)
    slot := kept(f: mut inner, value: position)
    mut inner.variables.insert(key: node, value: SlotVariable { slot })
    mut inner.kinds.insert(key: node, value: kind)
    position += 1
  }
  result := lower_expression(mut l, f: mut inner, expression: body)
  finish_frame(mut l, f: mut inner, value: result)
  match wrapped {
    Some(whole) => {
      slot := inner.result_slot
      value := word(b: mut inner.builder, operation: ReadSlot { slot })
      wrap := core_routine(
        mut l,
        module: "task",
        name: "succeeded",
        arguments: [type_arguments(whole).get(0) or unknown_type()],
      )
      made := word(
        b: mut inner.builder,
        operation: CallNamed { function: wrap, arguments: [value] },
      )
      dead := new_block(mut inner.builder)
      end_block(
        b: mut inner.builder,
        end: ReturnValue { value: made },
        next: dead,
      )
      mut l.routines.push(finish(inner.builder))
    },
    None => return_frame(mut l, f: mut inner),
  }
  address := word(
    b: mut f.builder,
    operation: FunctionAddress { function: name },
  )
  release := closure_release(mut l, mut f, lambda: name, kinds)
  copier := closure_copy(mut l, mut f, lambda: name, kinds)
  mut values := [address, release, copier]
  for binder in captured {
    match f.variables.get(binder) {
      Some(variable) => {
        value := read_variable(mut f, variable)
        kind := f.kinds.get(binder) or Plain
        set_kind(b: mut f.builder, value, kind)
        mut values.push(value)
      },
      None => {},
    }
  }
  if f.it_slot >= 0 {
    slot := f.it_slot
    value := read_slot(mut f, slot)
    kind := f.it_kind
    set_kind(b: mut f.builder, value, kind)
    mut values.push(value)
  }
  make_block(mut l, mut f, tag: 0, values)
}

/// The name of the routine that copies a value for another task, from its type's release routine: the runtime's for a block that holds no other value, a closure and a channel's end; a generated one for the type the release routine is of.
fn copy_routine(mut l: Lowering, release: String) -> String {
  if release == "strata_drop" {
    declare_foreign(mut l, symbol: "strata_copy_leaf", parameters: 1)
    return "strata_copy_leaf"
  }
  if release == "strata_drop_closure" {
    declare_foreign(mut l, symbol: "strata_copy_closure", parameters: 1)
    return "strata_copy_closure"
  }
  if release == "strata_resource_drop" {
    declare_foreign(mut l, symbol: "strata_resource_copy", parameters: 1)
    return "strata_resource_copy"
  }
  match l.released.get(release) {
    Some(subject) => request_generated(
      mut l,
      stem: "strata$copy",
      subject,
      kind: CopyInstance { subject },
    ),
    None => {
      report(
        mut l,
        message: f"a copy for another task of a value released by `{release}`, whose type is not known",
      )
      declare_foreign(mut l, symbol: "strata_copy_leaf", parameters: 1)
      "strata_copy_leaf"
    },
  }
}

/// The address of the copy routine of the values of a kind, or the word 0 for plain ones.
fn copy_address(mut l: Lowering, mut f: Frame, kind: Kind) -> Int {
  match kind {
    Counted { release } => {
      routine := copy_routine(mut l, release)
      word(b: mut f.builder, operation: FunctionAddress { function: routine })
    },
    Plain => constant(b: mut f.builder, value: 0),
  }
}

/// The address of the release routine of the values of a kind, or the word 0 for plain ones.
fn release_address(mut l: Lowering, mut f: Frame, kind: Kind) -> Int {
  match kind {
    Counted { release } => word(
      b: mut f.builder,
      operation: FunctionAddress { function: release },
    ),
    Plain => constant(b: mut f.builder, value: 0),
  }
}

/// The address of the routine that copies, in a copy of a lambda's block, the counted values it captured; the word 0 when none of it is counted.
fn closure_copy(
  mut l: Lowering,
  mut f: Frame,
  lambda: String,
  kinds: List[Kind],
) -> Int {
  mut counted := false
  for kind in kinds {
    if kind is Counted {
      counted = true
    }
  }
  if !counted {
    return constant(b: mut f.builder, value: 0)
  }
  name := lambda + "$copy"
  mut b := new_builder(name, parameters: 1)
  mut b.by_hand = true
  mut offset := 4
  for kind in kinds {
    match kind {
      Counted { release } => {
        routine := copy_routine(mut l, release)
        held := word(mut b, operation: Load { address: 0, offset })
        copied := word(
          mut b,
          operation: CallNamed { function: routine, arguments: [held] },
        )
        effect(mut b, operation: Store { address: 0, offset, value: copied })
      },
      Plain => {},
    }
    offset += 1
  }
  zero := constant(mut b, value: 0)
  dead := new_block(mut b)
  end_block(mut b, end: ReturnValue { value: zero }, next: dead)
  mut l.routines.push(finish(b))
  word(b: mut f.builder, operation: FunctionAddress { function: name })
}

/// The check at a function's entry and at a loop's back edge (SPEC.md 9.5, 9.7): when the runtime asks, the task yields, or stops if it was cancelled.
fn poll(mut l: Lowering, mut f: Frame) {
  declare_foreign(mut l, symbol: "strata.poll", parameters: 0)
  _ := word(
    b: mut f.builder,
    operation: CallNamed { function: "strata.poll", arguments: [] },
  )
}

/// A type of core applied to arguments.
fn core_type(
  l: Lowering,
  module, name: String,
  arguments: List[Expression],
) -> Expression {
  match core_key(index: l.index, module, name) {
    Some(key) => if arguments.len() == 0 {
      Expression { type_: None, form: Global { key } }
    } else {
      Expression {
        type_: None,
        form: TypeApplication {
          generic: Expression { type_: None, form: Global { key } },
          arguments,
        },
      }
    },
    None => unknown_type(),
  }
}

/// The code that leaves the regions opened after the first `keep` of them, the innermost first, with the value that leaves; that value outside them.
fn leave_regions(
  mut l: Lowering,
  mut f: Frame,
  keep, value: Int,
  kind: Kind,
) -> Int {
  mut value_ := value
  mut position := f.regions.len()
  while position > keep {
    position -= 1
    match f.regions.get(position) {
      Some(region) => {
        value_ = leave_region(mut l, mut f, region, value: value_, kind)
      },
      None => {},
    }
  }
  value_
}

/// The code that leaves one region with a value of a kind; the value outside it. A scope waits for its tasks. An arena copies the value, and the outer variables its body may have changed, to the heap around it, and is freed in a block of its own, after what the code held inside was let go of (SPEC.md 10.3). A frozen region is freed the same way.
fn leave_region(
  mut l: Lowering,
  mut f: Frame,
  region: Region,
  value: Int,
  kind: Kind,
) -> Int {
  match region {
    ScopeRegion { slot } => {
      scope_handle := read_slot(mut f, slot)
      _ := foreign_call(
        mut l,
        mut f,
        symbol: "strata_scope_end",
        arguments: [scope_handle],
      )
      value
    },
    FrozenRegion { slot } => {
      set_kind(b: mut f.builder, value, kind)
      out := kept(mut f, value)
      next := new_block(mut f.builder)
      end_block(b: mut f.builder, end: Jump { block: next }, next)
      region_ := read_slot(mut f, slot)
      _ := foreign_call(
        mut l,
        mut f,
        symbol: "strata_frozen_end",
        arguments: [region_],
      )
      read_slot(mut f, slot: out)
    },
    ArenaRegion { slot, changed } => {
      arena_handle := read_slot(mut f, slot)
      routine := copy_address(mut l, mut f, kind)
      copied := foreign_call(
        mut l,
        mut f,
        symbol: "strata_arena_copy",
        arguments: [arena_handle, value, routine],
      )
      taken := word(b: mut f.builder, operation: Take { value: copied })
      set_kind(b: mut f.builder, value: taken, kind)
      out := kept(mut f, value: taken)
      for binder in changed {
        kind_ := f.kinds.get(binder) or Plain
        if kind_ is Counted {
          zero := constant(b: mut f.builder, value: 0)
          own := copy_address(mut l, mut f, kind: kind_)
          match f.variables.get(binder) {
            Some(variable) => match variable {
              SlotVariable { slot: place } => {
                former := word(
                  b: mut f.builder,
                  operation: SwapSlot { slot: place, value: zero },
                )
                set_kind(b: mut f.builder, value: former, kind: kind_)
                moved := foreign_call(
                  mut l,
                  mut f,
                  symbol: "strata_arena_copy",
                  arguments: [arena_handle, former, own],
                )
                outside := word(
                  b: mut f.builder,
                  operation: Take { value: moved },
                )
                set_kind(b: mut f.builder, value: outside, kind: kind_)
                effect(
                  b: mut f.builder,
                  operation: WriteSlot { slot: place, value: outside },
                )
              },
              AddressVariable { slot: place } => {
                address := word(
                  b: mut f.builder,
                  operation: ReadSlot { slot: place },
                )
                former := word(
                  b: mut f.builder,
                  operation: Replace { address, offset: 0, value: zero },
                )
                set_kind(b: mut f.builder, value: former, kind: kind_)
                moved := foreign_call(
                  mut l,
                  mut f,
                  symbol: "strata_arena_copy",
                  arguments: [arena_handle, former, own],
                )
                outside := word(
                  b: mut f.builder,
                  operation: Take { value: moved },
                )
                set_kind(b: mut f.builder, value: outside, kind: kind_)
                effect(
                  b: mut f.builder,
                  operation: Store { address, offset: 0, value: outside },
                )
              },
            },
            None => {},
          }
        }
      }
      next := new_block(mut f.builder)
      end_block(b: mut f.builder, end: Jump { block: next }, next)
      again := read_slot(mut f, slot)
      _ := foreign_call(
        mut l,
        mut f,
        symbol: "strata_arena_end",
        arguments: [again],
      )
      read_slot(mut f, slot: out)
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

/// The routine a supervised task's panic is made a value by: core's `panicked`, which gives `Err(Panic { message, trace })` from the runtime's message and trace.
fn panicked_routine(mut _l: Lowering) -> String {
  unit := Expression { type_: None, form: TupleType { elements: [] } }
  core_routine(l: mut _l, module: "task", name: "panicked", arguments: [unit])
}

/// A call of the runtime that starts a task in the scope whose handle is in `scope` (-1: the innermost the running task has open): the task's handle. `result` is the type of the task's value; `stack` and `placement` are slots, or -1 for the program's stack and anywhere.
fn spawn_task(
  mut l: Lowering,
  mut f: Frame,
  scope_, closure: Int,
  result: Expression,
  is_supervised: Bool,
  stack, placement: Int,
) -> Int {
  kind := kind_of(mut l, given: result)
  scope_handle := if scope_ >= 0 {
    read_slot(mut f, slot: scope_)
  } else {
    constant(b: mut f.builder, value: 0)
  }
  copier := copy_address(mut l, mut f, kind)
  release := release_address(mut l, mut f, kind)
  mut on_panic := constant(b: mut f.builder, value: 0)
  mut flag := constant(b: mut f.builder, value: 0)
  if is_supervised {
    routine := panicked_routine(mut l)
    on_panic = word(
      b: mut f.builder,
      operation: FunctionAddress { function: routine },
    )
    flag = constant(b: mut f.builder, value: 1)
  }
  stack_ := if stack >= 0 {
    read_slot(mut f, slot: stack)
  } else {
    constant(b: mut f.builder, value: 0)
  }
  placement_ := if placement >= 0 {
    read_slot(mut f, slot: placement)
  } else {
    constant(b: mut f.builder, value: -1)
  }
  foreign_call(
    mut l,
    mut f,
    symbol: "strata_task_spawn",
    arguments: [
      scope_handle,
      closure,
      copier,
      release,
      on_panic,
      stack_,
      placement_,
      flag,
    ],
  )
}

/// `spawn e` (SPEC.md 9.1, 9.2, 9.9): the expression as a closure of no parameter, which the runtime copies for the task.
fn lower_spawn(
  mut l: Lowering,
  mut f: Frame,
  expression: Expression,
  is_supervised: Bool,
  stack, on: Option[Expression],
  task: Expression,
) -> Int {
  mut stack_ := -1
  match stack {
    Some(bytes_wanted) => {
      given := lower_expression(mut l, mut f, expression: bytes_wanted)
      bytes := foreign_call(
        mut l,
        mut f,
        symbol: "strata_int_word",
        arguments: [given],
      )
      stack_ = kept(mut f, value: bytes)
    },
    None => {},
  }
  mut placement := -1
  match on {
    Some(place) => {
      given := lower_expression(mut l, mut f, expression: place)
      routine := core_routine(
        mut l,
        module: "task",
        name: "placement_word",
        arguments: [],
      )
      number := word(
        b: mut f.builder,
        operation: CallNamed { function: routine, arguments: [given] },
      )
      placement = kept(mut f, value: number)
    },
    None => {},
  }
  result := type_arguments(concrete(l, type_: expression.type_)).get(
    0,
  ) or unknown_type()
  closure := lower_closure(
    mut l,
    mut f,
    parameters: [],
    body: task,
    wrapped: if is_supervised {
      result
    } else {
      None
    },
  )
  set_kind(b: mut f.builder, value: closure, kind: closure_kind(mut l))
  scope_handle := scope_slot(f)
  handle := spawn_task(
    mut l,
    mut f,
    scope_: scope_handle,
    closure,
    result,
    is_supervised,
    stack: stack_,
    placement,
  )
  // the closure is let go of here, in a block of its own: a sender it captured was the spawner's last use of it, and closes now
  started := kept(mut f, value: handle)
  next := new_block(mut f.builder)
  end_block(b: mut f.builder, end: Jump { block: next }, next)
  read_slot(mut f, slot: started)
}

/// `await` of a value of a type (SPEC.md 9.1): a task's value, the values of a list of tasks, or a tuple of what `await` of each element gives.
fn await_value(
  mut l: Lowering,
  mut f: Frame,
  type_: Expression,
  value: Int,
) -> Int {
  if is_core(l, type_, module: "task", name: "Task") {
    routine := core_routine(
      mut l,
      module: "task",
      name: "awaited",
      arguments: type_arguments(type_),
    )
    return word(
      b: mut f.builder,
      operation: CallNamed { function: routine, arguments: [value] },
    )
  }
  if is_core(l, type_, module: "collections", name: "List") {
    element := without_names(
      index: l.index,
      type_: type_arguments(type_).get(0) or unknown_type(),
    )
    if is_core(l, type_: element, module: "task", name: "Task") {
      routine := core_routine(
        mut l,
        module: "task",
        name: "awaited_all",
        arguments: type_arguments(element),
      )
      return word(
        b: mut f.builder,
        operation: CallNamed { function: routine, arguments: [value] },
      )
    }
  }
  match type_.form {
    TupleType { elements } => {
      whole := kept(mut f, value)
      mut slots: List[Int] = []
      mut offset := 1
      for element in elements {
        tuple := read_slot(mut f, slot: whole)
        part := word(
          b: mut f.builder,
          operation: Load { address: tuple, offset },
        )
        part_type := without_names(index: l.index, type_: element)
        got := await_value(mut l, mut f, type_: part_type, value: part)
        mut slots.push(kept(mut f, value: got))
        offset += 1
      }
      mut values: List[Int] = []
      for slot in slots {
        mut values.push(read_slot(mut f, slot))
      }
      make_block(mut l, mut f, tag: 0, values)
    },
    _ => {
      report(
        mut l,
        message: f"an `await` of a value of the type {type_key(type_)}: a task, a list of tasks and a tuple of those are lowered",
      )
      constant(b: mut f.builder, value: 0)
    },
  }
}

/// What a `select` arm binds, in a new slot, from the outcome the runtime gives for the arm it carried out: core's `select_received` for a `recv`, whose type is an `Option`, and `select_sent` for a `send`.
fn select_bound(
  mut l: Lowering,
  mut f: Frame,
  operation: Expression,
  outcome: Int,
) -> Int {
  made := if is_core(l, type_: operation, module: "types", name: "Option") {
    routine := core_routine(
      mut l,
      module: "channel",
      name: "select_received",
      arguments: type_arguments(operation),
    )
    word(
      b: mut f.builder,
      operation: CallNamed { function: routine, arguments: [outcome] },
    )
  } else {
    routine := core_routine(
      mut l,
      module: "channel",
      name: "select_sent",
      arguments: [],
    )
    word(
      b: mut f.builder,
      operation: CallNamed { function: routine, arguments: [outcome] },
    )
  }
  kept(mut f, value: made)
}

/// `select` (SPEC.md 9.4): each arm's operation is evaluated while the runtime takes a send or a receive as an arm to add, not to carry out; the runtime then waits, carries out one arm, and the code goes to that arm's body with what it binds.
fn lower_select(mut l: Lowering, mut f: Frame, arms: List[SelectArm]) -> Int {
  _ := foreign_call(mut l, mut f, symbol: "strata_select_begin", arguments: [])
  mut bodies: List[Int] = []
  mut number := 0
  for arm in arms {
    given := lower_expression(mut l, mut f, expression: arm.operation)
    if is_core(
      l,
      type_: concrete(l, type_: arm.operation.type_),
      module: "channel",
      name: "Deadline",
    ) {
      at := word(
        b: mut f.builder,
        operation: Load { address: given, offset: 1 },
      )
      _ := foreign_call(
        mut l,
        mut f,
        symbol: "strata_select_deadline",
        arguments: [at],
      )
    }
    index := constant(b: mut f.builder, value: number)
    _ := foreign_call(
      mut l,
      mut f,
      symbol: "strata_select_arm",
      arguments: [index],
    )
    mut bodies.push(l.next)
    match arm.binding {
      Some(pattern) => skip(mut l, node: PatternNode(pattern)),
      None => {},
    }
    skip(mut l, node: ExpressionNode(arm.body))
    _ := take(mut l)
    number += 1
  }
  end := l.next
  chosen := foreign_call(
    mut l,
    mut f,
    symbol: "strata_select_wait",
    arguments: [],
  )
  which := kept(mut f, value: chosen)
  result := new_slot(mut f.builder)
  after := new_block(mut f.builder)
  number = 0
  for arm in arms {
    now := read_slot(mut f, slot: which)
    wanted := constant(b: mut f.builder, value: number)
    bit := emit(
      b: mut f.builder,
      gives: Bit,
      operation: Compare { comparison: Equal, left: now, right: wanted },
    )
    here := new_block(mut f.builder)
    other := new_block(mut f.builder)
    end_block(
      b: mut f.builder,
      end: Branch { condition: bit, then: here, otherwise: other },
      next: here,
    )
    mut l.next = bodies.get(number) or 0
    operation := concrete(l, type_: arm.operation.type_)
    if !is_core(l, type_: operation, module: "channel", name: "Deadline") {
      outcome := foreign_call(
        mut l,
        mut f,
        symbol: "strata_select_outcome",
        arguments: [],
      )
      bound := select_bound(mut l, mut f, operation, outcome)
      match arm.binding {
        Some(pattern) => {
          start := l.next
          skip(mut l, node: PatternNode(pattern))
          bind_pattern(mut l, mut f, slot: bound, pattern, start)
        },
        None => {},
      }
    }
    value := lower_expression(mut l, mut f, expression: arm.body)
    effect(b: mut f.builder, operation: WriteSlot { slot: result, value })
    end_block(b: mut f.builder, end: Jump { block: after }, next: other)
    number += 1
  }
  panic(mut l, mut f, message: "a `select` carried out no arm")
  end_block(b: mut f.builder, end: Unreachable, next: after)
  mut l.next = end
  read_slot(mut f, slot: result)
}

/// `race` (SPEC.md 9.5): each arm's operation is a task of a scope of its own; the runtime gives the first arm to end, once every other arm was cancelled and has stopped; the winner's body runs with its value after that scope has ended.
fn lower_race(mut l: Lowering, mut f: Frame, arms: List[RaceArm]) -> Int {
  made := foreign_call(mut l, mut f, symbol: "strata_race_begin", arguments: [])
  race_slot := kept(mut f, value: made)
  mut bodies: List[Int] = []
  mut handles: List[Int] = []
  mut results: List[Expression] = []
  for arm in arms {
    given := concrete(l, type_: arm.task.type_)
    if is_core(l, type_: given, module: "channel", name: "Deadline") {
      deadline := lower_expression(mut l, mut f, expression: arm.task)
      at := word(
        b: mut f.builder,
        operation: Load { address: deadline, offset: 1 },
      )
      scope_handle := read_slot(mut f, slot: race_slot)
      _ := foreign_call(
        mut l,
        mut f,
        symbol: "strata_race_deadline",
        arguments: [scope_handle, at],
      )
      mut handles.push(-1)
      mut results.push(given)
    } else {
      whole := if arm.supervised_ {
        core_type(
          l,
          module: "types",
          name: "Result",
          arguments: [
            given,
            core_type(l, module: "task", name: "Panic", arguments: []),
          ],
        )
      } else {
        given
      }
      closure := lower_closure(
        mut l,
        mut f,
        parameters: [],
        body: arm.task,
        wrapped: if arm.supervised_ {
          whole
        } else {
          None
        },
      )
      set_kind(b: mut f.builder, value: closure, kind: closure_kind(mut l))
      handle := spawn_task(
        mut l,
        mut f,
        scope_: race_slot,
        closure,
        result: whole,
        is_supervised: arm.supervised_,
        stack: -1,
        placement: -1,
      )
      mut handles.push(kept(mut f, value: handle))
      mut results.push(whole)
    }
    mut bodies.push(l.next)
    match arm.binding {
      Some(pattern) => skip(mut l, node: PatternNode(pattern)),
      None => {},
    }
    skip(mut l, node: ExpressionNode(arm.body))
    _ := take(mut l)
  }
  end := l.next
  waited := read_slot(mut f, slot: race_slot)
  won := foreign_call(
    mut l,
    mut f,
    symbol: "strata_race_wait",
    arguments: [waited],
  )
  which := kept(mut f, value: won)
  result := new_slot(mut f.builder)
  after := new_block(mut f.builder)
  mut number := 0
  for arm in arms {
    now := read_slot(mut f, slot: which)
    wanted := constant(b: mut f.builder, value: number)
    bit := emit(
      b: mut f.builder,
      gives: Bit,
      operation: Compare { comparison: Equal, left: now, right: wanted },
    )
    here := new_block(mut f.builder)
    other := new_block(mut f.builder)
    end_block(
      b: mut f.builder,
      end: Branch { condition: bit, then: here, otherwise: other },
      next: here,
    )
    mut l.next = bodies.get(number) or 0
    handle := handles.get(number) or -1
    mut bound := -1
    if handle >= 0 {
      task_handle := read_slot(mut f, slot: handle)
      value := foreign_call(
        mut l,
        mut f,
        symbol: "strata_task_await",
        arguments: [task_handle],
      )
      _ := typed(
        mut l,
        mut f,
        value,
        type_: results.get(number) or unknown_type(),
      )
      bound = kept(mut f, value)
    }
    scope_handle := read_slot(mut f, slot: race_slot)
    _ := foreign_call(
      mut l,
      mut f,
      symbol: "strata_scope_end",
      arguments: [scope_handle],
    )
    match arm.binding {
      Some(pattern) => {
        start := l.next
        skip(mut l, node: PatternNode(pattern))
        if bound >= 0 {
          bind_pattern(mut l, mut f, slot: bound, pattern, start)
        }
      },
      None => {},
    }
    body := lower_expression(mut l, mut f, expression: arm.body)
    effect(b: mut f.builder, operation: WriteSlot { slot: result, value: body })
    end_block(b: mut f.builder, end: Jump { block: after }, next: other)
    number += 1
  }
  panic(mut l, mut f, message: "a `race` had no winner")
  end_block(b: mut f.builder, end: Unreachable, next: after)
  mut l.next = end
  read_slot(mut f, slot: result)
}

/// The address of the routine that lets go of what a lambda's block captured, whose kinds are `kinds` in the block's order; the word 0 when none of it is counted.
fn closure_release(
  mut l: Lowering,
  mut f: Frame,
  lambda: String,
  kinds: List[Kind],
) -> Int {
  mut counted := false
  for kind in kinds {
    if kind is Counted {
      counted = true
    }
  }
  if !counted {
    return constant(b: mut f.builder, value: 0)
  }
  name := lambda + "$release"
  mut b := new_builder(name, parameters: 1)
  mut b.by_hand = true
  mut offset := 4
  for kind in kinds {
    match kind {
      Counted { release } => {
        held := word(mut b, operation: Load { address: 0, offset })
        effect(mut b, operation: Release { value: held, release })
      },
      Plain => {},
    }
    offset += 1
  }
  zero := constant(mut b, value: 0)
  dead := new_block(mut b)
  end_block(mut b, end: ReturnValue { value: zero }, next: dead)
  mut l.routines.push(finish(b))
  word(b: mut f.builder, operation: FunctionAddress { function: name })
}

/// The default of the field `id` of the type defined at `owner`, lowered in that definition.
fn lower_field_default(
  mut l: Lowering,
  mut f: Frame,
  owner: Option[Home],
  id: Id,
) -> Int {
  match owner {
    Some(home) => match field_types(home.top).get(id) {
      Some(placed) => match placed.default {
        Some(default) => {
          return lower_default(
            mut l,
            mut f,
            home,
            start: placed.start + size(ExpressionNode(placed.declared)),
            default,
            given: Dict {},
          )
        },
        None => {},
      },
      None => {},
    },
    None => {},
  }
  report(mut l, message: "a record literal leaves out a field with no default")
  constant(b: mut f.builder, value: 0)
}

/// A record's block: `tag`, then a word for each field of `declared`, from the fields given, else from `base`, else the field's default.
fn lower_record(
  mut l: Lowering,
  mut f: Frame,
  tag: Int,
  declared: List[Id],
  types: List[Expression],
  base: Option[Expression],
  given: List[FieldValue],
  owner: Option[Home],
) -> Int {
  mut expressions: List[Expression] = []
  mut first := 0
  match base {
    Some(expression) => {
      mut expressions.push(expression)
      first = 1
    },
    None => {},
  }
  for field in given {
    mut expressions.push(field.value)
  }
  operands := lower_operands(mut l, mut f, expressions)
  mut values: List[Int] = []
  mut offset := 1
  for id in declared {
    mut found := -1
    mut position := first
    for field in given {
      if field.field.id == id {
        found = operands.get(position) or 0
      }
      position += 1
    }
    if found < 0 {
      if first == 1 {
        loaded := word(
          b: mut f.builder,
          operation: Load { address: operands.get(0) or 0, offset },
        )
        found = typed(
          mut l,
          mut f,
          value: loaded,
          type_: types.get(offset - 1) or unknown_type(),
        )
      } else {
        found = lower_field_default(mut l, mut f, owner, id)
      }
    }
    mut values.push(found)
    offset += 1
  }
  make_block(mut l, mut f, tag, values)
}

/// A value of a named type built from its contents, checked against the refinements of its fields' types and of its own.
fn lower_construct(
  mut l: Lowering,
  mut f: Frame,
  expression: Expression,
  named: Key,
  value: Expression,
) -> Int {
  built := build_construct(mut l, mut f, expression, named, value)
  mut owner: Option[Home] = None
  match entry_of(index: l.index, key: named) {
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
  slot := kept(mut f, value: built)
  match owner {
    Some(home) => {
      match value.form {
        RecordLiteral { .. } => {
          placed := field_types(home.top)
          payload := payload_type(
            index: l.index,
            type_: concrete(l, type_: expression.type_),
            key: named,
          ) or unknown_type()
          match payload.form {
            RecordType { fields, .. } => {
              mut offset := 1
              for field in fields {
                match placed.get(field.id) {
                  Some(found) => {
                    if refines(l, declared: found.declared) {
                      whole := read_slot(mut f, slot)
                      loaded := word(
                        b: mut f.builder,
                        operation: Load { address: whole, offset },
                      )
                      held := typed(
                        mut l,
                        mut f,
                        value: loaded,
                        type_: field.type_,
                      )
                      part := kept(mut f, value: held)
                      check_in_definition(
                        mut l,
                        mut f,
                        module: home.module,
                        top: home.top,
                        placed: found,
                        slot: part,
                        what: "a field",
                      )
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
  match expression.type_ {
    Some(declared) => check_refinement(
      mut l,
      mut f,
      declared,
      start: -1,
      slot,
      what: "a value built",
    ),
    None => {},
  }
  read_slot(mut f, slot)
}

fn build_construct(
  mut l: Lowering,
  mut f: Frame,
  expression: Expression,
  named: Key,
  value: Expression,
) -> Int {
  mut tag := 0
  match entry_of(index: l.index, key: named) {
    Some(entry) => match entry {
      MemberEntry { tag: found, .. } => {
        tag = found
      },
      TypeEntry { tag: found, .. } => {
        tag = found
      },
      _ => {
        name := name_of(index: l.index, key: named)
        report(mut l, message: f"`{name}` is not a type to build a value of")
      },
    },
    None => report(mut l, message: f"nothing defines {key_text(named)}"),
  }
  payload := payload_type(
    index: l.index,
    type_: concrete(l, type_: expression.type_),
    key: named,
  ) or unknown_type()
  match payload.form {
    RecordType { fields, .. } => match value.form {
      RecordLiteral { base, fields: given } => {
        mut declared: List[Id] = []
        mut types: List[Expression] = []
        for field in fields {
          mut declared.push(field.id)
          mut types.push(field.type_)
        }
        mut owner: Option[Home] = None
        match entry_of(index: l.index, key: named) {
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
        block := lower_record(
          mut l,
          mut f,
          tag,
          declared,
          types,
          base,
          given,
          owner,
        )
        _ := take(mut l)
        block
      },
      _ => {
        report(
          mut l,
          message: "a record built from a value that is not a record literal",
        )
        skip_type(mut l, mut f, expression: value)
      },
    },
    TupleType { elements } => match value.form {
      Tuple { elements: given } => {
        values := lower_operands(mut l, mut f, expressions: given)
        _ := take(mut l)
        make_block(mut l, mut f, tag, values)
      },
      _ => {
        whole := lower_expression(mut l, mut f, expression: value)
        mut values: List[Int] = []
        mut position := 0
        for element in elements {
          loaded := word(
            b: mut f.builder,
            operation: Load { address: whole, offset: position + 1 },
          )
          mut values.push(typed(mut l, mut f, value: loaded, type_: element))
          position += 1
        }
        make_block(mut l, mut f, tag, values)
      },
    },
    _ => {
      inner := lower_expression(mut l, mut f, expression: value)
      make_block(mut l, mut f, tag, values: [inner])
    },
  }
}

/// The type arguments a call gives its callee: what the arguments' types and the call's type say of each type parameter.
fn call_type_arguments(
  l: Lowering,
  home: Home,
  layout: FunctionLayout,
  interface: Interface,
  arguments: List[Argument],
  result: Option[Expression],
) -> List[Expression] {
  mut found: Dict[Int, Expression] = Dict {}
  for parameter in interface.parameters {
    for argument in arguments {
      match parameter.id {
        Some(id) => {
          if argument.parameter.id == id {
            declared := if parameter.type_.form is SelfType {
              match home.top.form {
                Impl { target, .. } => target,
                _ => parameter.type_,
              }
            } else {
              parameter.type_
            }
            bind_type_parameters(
              nodes: layout.type_parameters,
              declared,
              actual: concrete(l, type_: argument.value.type_),
              mut found,
            )
          }
        },
        None => {},
      }
    }
  }
  bind_type_parameters(
    nodes: layout.type_parameters,
    declared: interface.result,
    actual: concrete(l, type_: result),
    mut found,
  )
  arguments_in_order(nodes: layout.type_parameters, found)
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
fn lower_default(
  mut l: Lowering,
  mut f: Frame,
  home: Home,
  start: Int,
  default: Expression,
  given: Dict[Int, Variable],
) -> Int {
  module := l.module
  source := l.source
  definition := l.definition
  next := l.next
  bindings := l.bindings
  variables := f.variables
  mut l.module = home.module
  mut l.source = l.index.modules.get(module_text(home.module)) or source
  mut l.definition = home.top.id
  mut l.next = start
  mut l.bindings = Dict {}
  mut f.variables = given
  value := lower_expression(mut l, mut f, expression: default)
  mut l.module = module
  mut l.source = source
  mut l.definition = definition
  mut l.next = next
  mut l.bindings = bindings
  mut f.variables = variables
  value
}

fn lower_call(
  mut l: Lowering,
  mut f: Frame,
  expression: Expression,
  target: Target,
  arguments: List[Argument],
) -> Int {
  match target {
    Static { definition, .. } => match entry_of(
      index: l.index,
      key: definition,
    ) {
      Some(entry) => match entry {
        FunctionEntry { home } => match l.count_operations.get(
          key_text(definition),
        ) {
          Some(operation) => lower_count_operation(
            mut l,
            mut f,
            name: operation,
            arguments,
          ),
          None => lower_function_call(
            mut l,
            mut f,
            expression,
            key: definition,
            home,
            arguments,
          ),
        },
        ForeignEntry { symbol, waits, .. } => {
          values := lower_arguments(mut l, mut f, arguments)
          if waits {
            // the arguments in a block the caller holds while a helper thread makes the call (SPEC.md 9.13)
            block := allocate(mut l, mut f, words: values.len())
            mut offset := 0
            for value in values {
              effect(
                b: mut f.builder,
                operation: Store { address: block, offset, value },
              )
              offset += 1
            }
            held := word(b: mut f.builder, operation: Take { value: block })
            set_kind(b: mut f.builder, value: held, kind: leaf_kind(mut l))
            declare_foreign(mut l, symbol, parameters: values.len())
            function := word(
              b: mut f.builder,
              operation: FunctionAddress { function: symbol },
            )
            count := constant(b: mut f.builder, value: values.len())
            foreign_call(
              mut l,
              mut f,
              symbol: "strata_blocking_call",
              arguments: [function, held, count],
            )
          } else {
            foreign_call(mut l, mut f, symbol, arguments: values)
          }
        },
        PrimitiveEntry { name } => {
          mut subject := unknown_type()
          match arguments.get(0) {
            Some(first) => {
              subject = concrete(l, type_: first.value.type_)
            },
            None => {},
          }
          values := lower_arguments(mut l, mut f, arguments)
          if name == "copy_routine_of" {
            kind := kind_of(mut l, given: subject)
            copy_address(mut l, mut f, kind)
          } else if name == "hash_of" {
            hash_value(mut l, mut f, given: subject, value: values.get(0) or 0)
          } else if name == "same_value" {
            equal_values(
              mut l,
              mut f,
              type_: subject,
              left: values.get(0) or 0,
              right: values.get(1) or 0,
            )
          } else if name == ".List.sorted" {
            element := type_arguments(subject)
            less := request_generated(
              mut l,
              stem: "strata$less",
              subject: element.get(0) or unknown_type(),
              kind: LessInstance { subject: element.get(0) or unknown_type() },
            )
            address := word(
              b: mut f.builder,
              operation: FunctionAddress { function: less },
            )
            none := constant(b: mut f.builder, value: 0)
            closure := make_block(
              mut l,
              mut f,
              tag: 0,
              values: [address, none, none],
            )
            set_kind(
              b: mut f.builder,
              value: closure,
              kind: closure_kind(mut l),
            )
            sorted := core_routine(
              mut l,
              module: "collections",
              name: "List.sorted_by",
              arguments: element,
            )
            word(
              b: mut f.builder,
              operation: CallNamed {
                function: sorted,
                arguments: [values.get(0) or 0, closure],
              },
            )
          } else {
            lower_primitive(mut l, mut f, name, values)
          }
        },
        TraitMethodEntry { implemented, name, .. } => {
          mut subject := unknown_type()
          match arguments.get(0) {
            Some(first) => {
              subject = concrete(l, type_: first.value.type_)
            },
            None => {},
          }
          values := lower_arguments(mut l, mut f, arguments)
          call_method(mut l, mut f, implemented, name, subject, values)
        },
        _ => {
          name := name_of(index: l.index, key: definition)
          report(mut l, message: f"a call of `{name}`, which is not a function")
          skip_type(mut l, mut f, expression)
        },
      },
      None => {
        report(
          mut l,
          message: f"a call of {key_text(definition)}, which nothing defines",
        )
        skip_type(mut l, mut f, expression)
      },
    },
    Value { function } => {
      mut expressions := [function]
      for argument in arguments {
        mut expressions.push(argument.value)
      }
      values := lower_operands(mut l, mut f, expressions)
      closure := values.get(0) or 0
      address := word(
        b: mut f.builder,
        operation: Load { address: closure, offset: 1 },
      )
      word(
        b: mut f.builder,
        operation: CallAddress { address, arguments: values },
      )
    },
    Bound { type_parameter, method } => {
      subject := l.bindings.get(type_parameter) or l.self_type
      match entry_of(index: l.index, key: method) {
        Some(entry) => match entry {
          TraitMethodEntry { implemented, name, .. } => {
            values := lower_arguments(mut l, mut f, arguments)
            call_method(mut l, mut f, implemented, name, subject, values)
          },
          _ => {
            report(
              mut l,
              message: "a call of a bound's method that is not a trait's",
            )
            skip_type(mut l, mut f, expression)
          },
        },
        None => {
          report(mut l, message: "a call of a bound's method nothing defines")
          skip_type(mut l, mut f, expression)
        },
      }
    },
    Dynamic { method } => match entry_of(index: l.index, key: method) {
      Some(entry) => match entry {
        TraitMethodEntry { implemented, name, home, .. } => {
          values := lower_arguments(mut l, mut f, arguments)
          routine := request(
            mut l,
            instance: Instance {
              name: "strata$dynamic<" + key_text(method) + ">",
              home,
              arguments: [],
              kind: DynamicInstance { implemented, method: name },
            },
          )
          word(
            b: mut f.builder,
            operation: CallNamed { function: routine, arguments: values },
          )
        },
        _ => {
          report(
            mut l,
            message: "a call through a trait value of a method that is not a trait's",
          )
          skip_type(mut l, mut f, expression)
        },
      },
      None => {
        report(
          mut l,
          message: "a call through a trait value of a method nothing defines",
        )
        skip_type(mut l, mut f, expression)
      },
    },
  }
}

/// The code of a primitive of core: a word seen as another type, or an integer operation as a call of the runtime.
fn lower_primitive(
  mut l: Lowering,
  mut f: Frame,
  name: String,
  values: List[Int],
) -> Int {
  first := values.get(0) or 0
  if name == "word_of" || name == "value_of" {
    return word(b: mut f.builder, operation: Same { value: first })
  }
  match integer_primitive(name) {
    Some(call) => match call {
      SameWord => word(b: mut f.builder, operation: Same { value: first }),
      RuntimeCall { symbol, swapped, constants } => {
        mut arguments: List[Int] = []
        if swapped {
          mut arguments.push(values.get(1) or 0)
          mut arguments.push(first)
        } else {
          arguments = values
        }
        for value in constants {
          mut arguments.push(constant(b: mut f.builder, value))
        }
        given := foreign_call(mut l, mut f, symbol, arguments)
        if gives_int(symbol) {
          made := word(b: mut f.builder, operation: Take { value: given })
          set_kind(b: mut f.builder, value: made, kind: leaf_kind(mut l))
          made
        } else {
          given
        }
      },
      CheckedFromInt { width: wide, signed } => {
        given := kept(mut f, value: first)
        width := constant(b: mut f.builder, value: wide)
        to := constant(b: mut f.builder, value: signed)
        fits := foreign_call(
          mut l,
          mut f,
          symbol: "strata_int_fits",
          arguments: [first, width, to],
        )
        bit := truth(b: mut f.builder, word: fits)
        result := new_slot(mut f.builder)
        inside := new_block(mut f.builder)
        outside := new_block(mut f.builder)
        after := new_block(mut f.builder)
        end_block(
          b: mut f.builder,
          end: Branch { condition: bit, then: inside, otherwise: outside },
          next: inside,
        )
        held := read_slot(mut f, slot: given)
        value := foreign_call(
          mut l,
          mut f,
          symbol: "strata_int_word",
          arguments: [held],
        )
        ok_tag := core_tag(mut l, module: "types", name: "Ok")
        ok := make_block(mut l, mut f, tag: ok_tag, values: [value])
        effect(
          b: mut f.builder,
          operation: WriteSlot { slot: result, value: ok },
        )
        end_block(b: mut f.builder, end: Jump { block: after }, next: outside)
        reason := core_tag(mut l, module: "numbers", name: "OutOfRange")
        atom := constant(b: mut f.builder, value: reason)
        err_tag := core_tag(mut l, module: "types", name: "Err")
        err := make_block(mut l, mut f, tag: err_tag, values: [atom])
        effect(
          b: mut f.builder,
          operation: WriteSlot { slot: result, value: err },
        )
        end_block(b: mut f.builder, end: Jump { block: after }, next: after)
        read_slot(mut f, slot: result)
      },
      CheckedConversion { from_signed, width: wide, signed } => {
        given := kept(mut f, value: first)
        from := constant(b: mut f.builder, value: from_signed)
        width := constant(b: mut f.builder, value: wide)
        to := constant(b: mut f.builder, value: signed)
        fits := foreign_call(
          mut l,
          mut f,
          symbol: "strata_integer_fits",
          arguments: [first, from, width, to],
        )
        bit := truth(b: mut f.builder, word: fits)
        result := new_slot(mut f.builder)
        inside := new_block(mut f.builder)
        outside := new_block(mut f.builder)
        after := new_block(mut f.builder)
        end_block(
          b: mut f.builder,
          end: Branch { condition: bit, then: inside, otherwise: outside },
          next: inside,
        )
        value := read_slot(mut f, slot: given)
        ok_tag := core_tag(mut l, module: "types", name: "Ok")
        ok := make_block(mut l, mut f, tag: ok_tag, values: [value])
        effect(
          b: mut f.builder,
          operation: WriteSlot { slot: result, value: ok },
        )
        end_block(b: mut f.builder, end: Jump { block: after }, next: outside)
        reason := core_tag(mut l, module: "numbers", name: "OutOfRange")
        atom := constant(b: mut f.builder, value: reason)
        err_tag := core_tag(mut l, module: "types", name: "Err")
        err := make_block(mut l, mut f, tag: err_tag, values: [atom])
        effect(
          b: mut f.builder,
          operation: WriteSlot { slot: result, value: err },
        )
        end_block(b: mut f.builder, end: Jump { block: after }, next: after)
        read_slot(mut f, slot: result)
      },
    },
    None => {
      report(mut l, message: f"the primitive `{name}` has no code")
      constant(b: mut f.builder, value: 0)
    },
  }
}

/// Whether a C function of the runtime gives an `Int` the caller holds.
fn gives_int(_symbol: String) -> Bool {
  _symbol == "strata_int_add"
    || _symbol == "strata_int_sub"
    || _symbol == "strata_int_mul"
    || _symbol == "strata_int_div"
    || _symbol == "strata_int_rem"
    || _symbol == "strata_int_pow"
    || _symbol == "strata_int_neg"
    || _symbol == "strata_int_abs"
    || _symbol == "strata_int_shl"
    || _symbol == "strata_int_shr"
    || _symbol == "strata_int_and"
    || _symbol == "strata_int_or"
    || _symbol == "strata_int_xor"
    || _symbol == "strata_int_min"
    || _symbol == "strata_int_max"
    || _symbol == "strata_int_from_word"
    || _symbol == "strata_int_parse"
}

/// A call of one of core's count operations: `retain` and `release` change a count by hand, `held_once` reads one, `owned_of` says a word came with a count. The argument is lowered where it is used, with no slot of its own, so that it is not held once more while its count is read.
fn lower_count_operation(
  mut l: Lowering,
  mut f: Frame,
  name: String,
  arguments: List[Argument],
) -> Int {
  mut value := 0
  for argument in arguments {
    value = lower_expression(mut l, mut f, expression: argument.value)
  }
  if name == "retain" {
    effect(b: mut f.builder, operation: Retain { value })
    constant(b: mut f.builder, value: 0)
  } else if name == "release" {
    effect(
      b: mut f.builder,
      operation: Release { value, release: "strata_drop" },
    )
    declare_foreign(mut l, symbol: "strata_drop", parameters: 1)
    constant(b: mut f.builder, value: 0)
  } else if name == "held_once" {
    foreign_call(mut l, mut f, symbol: "strata_held_once", arguments: [value])
  } else {
    word(b: mut f.builder, operation: Take { value })
  }
}

/// The tag of a member or an atom of core, by the name core declares it with.
fn core_tag(mut l: Lowering, module, name: String) -> Int {
  match core_key(index: l.index, module, name) {
    Some(key) => match entry_of(index: l.index, key) {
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
  report(mut l, message: f"core declares no member `{module}.{name}`")
  0
}

fn lower_arguments(
  mut l: Lowering,
  mut f: Frame,
  arguments: List[Argument],
) -> List[Int] {
  mut expressions: List[Expression] = []
  for argument in arguments {
    mut expressions.push(argument.value)
  }
  lower_operands(mut l, mut f, expressions)
}

/// A call of a function with a body: its arguments in parameter order, a default for each left out, the address of the place for each `mut` parameter.
fn lower_function_call(
  mut l: Lowering,
  mut f: Frame,
  expression: Expression,
  key: Key,
  home: Home,
  arguments: List[Argument],
) -> Int {
  interface := match interface_at(home) {
    Some(found) => found,
    None => {
      report(
        mut l,
        message: "a call of a function whose definition was not found",
      )
      return skip_type(mut l, mut f, expression)
    },
  }
  layout := match layout_at(home) {
    Some(found) => found,
    None => {
      return skip_type(mut l, mut f, expression)
    },
  }
  type_arguments_given := call_type_arguments(
    l,
    home,
    layout,
    interface,
    arguments,
    result: expression.type_,
  )
  routine := request_function(mut l, key, home, arguments: type_arguments_given)
  mut slots: List[Int] = []
  mut places: Dict[Int, Expression] = Dict {}
  mut lent: Dict[Int, Expression] = Dict {}
  mut pending: List[WriteBack] = []
  mut bound: Dict[Int, Variable] = Dict {}
  mut in_order: List[Expression] = []
  mut defaulted := false
  for parameter in interface.parameters {
    mut found := false
    for argument in arguments {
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
    mut given: Option[Expression] = None
    for argument in arguments {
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
      Some(expression_) => {
        if !(parameter.mode is Mutable) && (late.get(position) or false) {
          skip(mut l, node: ExpressionNode(expression_))
          mut lent.insert(key: position, value: expression_)
        } else if parameter.mode is Mutable {
          if is_place(expression_) {
            skip(mut l, node: ExpressionNode(expression_))
            mut places.insert(key: position, value: expression_)
          } else {
            value := lower_expression(mut l, mut f, expression: expression_)
            slot = kept(mut f, value)
            mut pending.push(WriteBack { place: expression_, slot })
            address := word(b: mut f.builder, operation: SlotAddress { slot })
            slot = kept(mut f, value: address)
          }
        } else {
          value := lower_expression(mut l, mut f, expression: expression_)
          slot = kept(mut f, value)
        }
      },
      None => match parameter.default {
        Some(default) => {
          value := lower_default(
            mut l,
            mut f,
            home,
            start: layout.defaults.get(position) or 0,
            default,
            given: bound,
          )
          slot = kept(mut f, value)
        },
        None => {
          name := name_of(index: l.index, key)
          report(
            mut l,
            message: f"a call of `{name}` leaves out a parameter with no default",
          )
          zero := constant(b: mut f.builder, value: 0)
          slot = kept(mut f, value: zero)
        },
      },
    }
    mut slots.push(slot)
    if slot >= 0 {
      if parameter.mode is Mutable {
        mut bound.insert(
          key: layout.parameters.get(position) or 0,
          value: AddressVariable { slot },
        )
      } else {
        mut bound.insert(
          key: layout.parameters.get(position) or 0,
          value: SlotVariable { slot },
        )
      }
    }
    position += 1
  }
  mut values: List[Int] = []
  position = 0
  for slot in slots {
    if slot >= 0 {
      mut values.push(read_slot(mut f, slot))
    } else {
      match places.get(position) {
        Some(place) => {
          mut values.push(place_address(mut l, mut f, place))
        },
        None => match lent.get(position) {
          Some(place) => {
            mut values.push(read_place(mut l, mut f, place))
          },
          None => {
            mut values.push(constant(b: mut f.builder, value: 0))
          },
        },
      }
    }
    position += 1
  }
  result := word(
    b: mut f.builder,
    operation: CallNamed { function: routine, arguments: values },
  )
  if pending.len() == 0 {
    return result
  }
  saved := kept(mut f, value: result)
  for item in pending {
    store_place(mut l, mut f, place: item.place, slot: item.slot)
  }
  read_slot(mut f, slot: saved)
}

fn lower_match(
  mut l: Lowering,
  mut f: Frame,
  subject: Expression,
  name: Option[Pattern],
  arms: List[Arm],
) -> Int {
  value := lower_expression(mut l, mut f, expression: subject)
  subject_ := kept(mut f, value)
  match name {
    Some(pattern) => {
      never := new_block(mut f.builder)
      lower_pattern(mut l, mut f, slot: subject_, pattern, fail: never)
    },
    None => {},
  }
  result := new_slot(mut f.builder)
  done := new_block(mut f.builder)
  for arm in arms {
    next_arm := new_block(mut f.builder)
    lower_pattern(
      mut l,
      mut f,
      slot: subject_,
      pattern: arm.pattern,
      fail: next_arm,
    )
    match arm.condition {
      Some(condition) => {
        outer := f.it_slot
        outer_kind := f.it_kind
        mut f.it_slot = subject_
        mut f.it_kind = kind_read(mut l, type_: subject.type_)
        tested := lower_expression(mut l, mut f, expression: condition)
        mut f.it_slot = outer
        mut f.it_kind = outer_kind
        bit := truth(b: mut f.builder, word: tested)
        branch_or_fail(mut f, bit, fail: next_arm)
      },
      None => {},
    }
    body := lower_expression(mut l, mut f, expression: arm.body)
    effect(b: mut f.builder, operation: WriteSlot { slot: result, value: body })
    _ := take(mut l)
    end_block(b: mut f.builder, end: Jump { block: done }, next: next_arm)
  }
  panic(mut l, mut f, message: "no arm of a match takes the value")
  end_block(b: mut f.builder, end: Unreachable, next: done)
  read_slot(mut f, slot: result)
}

/// Tests the value in `slot` against a pattern and binds its variables: goes on in the open block when it matches, and to `fail` when it doesn't.
fn lower_pattern(
  mut l: Lowering,
  mut f: Frame,
  slot: Int,
  pattern: Pattern,
  fail: Int,
) {
  match pattern.form {
    Wildcard => {
      _ := take(mut l)
    },
    Binding { mutable } => {
      node := take(mut l)
      if mutable {
        mut f.changeable.push(node)
      }
      read := read_slot(mut f, slot)
      kind := kind_read(mut l, type_: pattern.type_)
      set_kind(b: mut f.builder, value: read, kind)
      slot_ := kept(mut f, value: read)
      mut f.variables.insert(key: node, value: SlotVariable { slot: slot_ })
      mut f.kinds.insert(key: node, value: kind)
      mut f.bound.push(node)
    },
    LiteralPattern { value } => {
      mut tag := -1
      match value.form {
        Global { key } => match entry_of(index: l.index, key) {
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
        skip(mut l, node: ExpressionNode(value))
        subject := read_slot(mut f, slot)
        wanted := constant(b: mut f.builder, value: tag)
        bit := emit(
          b: mut f.builder,
          gives: Bit,
          operation: Compare { comparison: Equal, left: subject, right: wanted },
        )
        branch_or_fail(mut f, bit, fail)
      } else {
        literal := lower_expression(mut l, mut f, expression: value)
        subject := read_slot(mut f, slot)
        literal_type := concrete(l, type_: value.type_)
        same := equal_values(
          mut l,
          mut f,
          type_: literal_type,
          left: subject,
          right: literal,
        )
        bit := truth(b: mut f.builder, word: same)
        branch_or_fail(mut f, bit, fail)
      }
      _ := take(mut l)
    },
    NamedPattern { named, inner } => {
      mut tag := 0
      match entry_of(index: l.index, key: named) {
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
          _ => report(
            mut l,
            message: "a pattern names something that is not a type",
          ),
        },
        None => report(
          mut l,
          message: "a pattern names something nothing defines",
        ),
      }
      subject := read_slot(mut f, slot)
      held := tag_of(mut f, value: subject)
      wanted := constant(b: mut f.builder, value: tag)
      bit := emit(
        b: mut f.builder,
        gives: Bit,
        operation: Compare { comparison: Equal, left: held, right: wanted },
      )
      branch_or_fail(mut f, bit, fail)
      payload := payload_type(
        index: l.index,
        type_: concrete(l, type_: pattern.type_),
        key: named,
      ) or unknown_type()
      match payload.form {
        RecordType { fields, .. } => match inner.form {
          RecordPattern { fields: wanted_fields, .. } => {
            mut declared: List[Id] = []
            for field in fields {
              mut declared.push(field.id)
            }
            lower_field_patterns(
              mut l,
              mut f,
              slot,
              declared,
              fields: wanted_fields,
              fail,
            )
            _ := take(mut l)
          },
          _ => lower_pattern(mut l, mut f, slot, pattern: inner, fail),
        },
        TupleType { elements } => match inner.form {
          TuplePattern { elements: wanted_elements } => {
            lower_element_patterns(
              mut l,
              mut f,
              slot,
              elements: wanted_elements,
              fail,
            )
            _ := take(mut l)
          },
          _ => {
            if elements.len() >= 2 {
              lower_pattern(mut l, mut f, slot, pattern: inner, fail)
            } else {
              lower_inner_pattern(mut l, mut f, slot, inner, fail)
            }
          },
        },
        _ => lower_inner_pattern(mut l, mut f, slot, inner, fail),
      }
      _ := take(mut l)
    },
    RecordPattern { fields, .. } => {
      mut declared: List[Id] = []
      match record_fields(
        index: l.index,
        source: l.source,
        type_: concrete(l, type_: pattern.type_),
      ) {
        Some(found) => {
          for field in found {
            mut declared.push(field.id)
          }
        },
        None => report(
          mut l,
          message: "a record pattern whose type is not a record",
        ),
      }
      lower_field_patterns(mut l, mut f, slot, declared, fields, fail)
      _ := take(mut l)
    },
    TuplePattern { elements } => {
      lower_element_patterns(mut l, mut f, slot, elements, fail)
      _ := take(mut l)
    },
    TypeTest { tested, binding } => {
      tags := tags_of(index: l.index, type_: concrete(l, type_: tested))
      if tags.len() == 0 {
        tested_type := type_key(concrete(l, type_: tested))
        report(
          mut l,
          message: f"a test for the type {tested_type}, whose values hold no tag",
        )
      }
      skip(mut l, node: ExpressionNode(tested))
      ok := new_block(mut f.builder)
      for tag in tags {
        subject := read_slot(mut f, slot)
        held := tag_of(mut f, value: subject)
        wanted := constant(b: mut f.builder, value: tag)
        bit := emit(
          b: mut f.builder,
          gives: Bit,
          operation: Compare { comparison: Equal, left: held, right: wanted },
        )
        other := new_block(mut f.builder)
        end_block(
          b: mut f.builder,
          end: Branch { condition: bit, then: ok, otherwise: other },
          next: other,
        )
      }
      end_block(b: mut f.builder, end: Jump { block: fail }, next: ok)
      match binding {
        Some(inner) => lower_pattern(mut l, mut f, slot, pattern: inner, fail),
        None => {},
      }
      _ := take(mut l)
    },
    Alternatives { patterns } => {
      ok := new_block(mut f.builder)
      mut first: List[Int] = []
      mut place := 0
      for alternative in patterns {
        other := new_block(mut f.builder)
        mark := f.bound.len()
        lower_pattern(mut l, mut f, slot, pattern: alternative, fail: other)
        own := f.bound.drop(mark)
        if place == 0 {
          first = own
        } else {
          // the arm's body reads the first alternative's variables: each later alternative gives them its own, in the order it binds them
          mut position := 0
          for binder in own {
            match first.get(position) {
              Some(target) => match f.variables.get(binder) {
                Some(variable) => match f.variables.get(target) {
                  Some(shared) => {
                    value := read_variable(mut f, variable)
                    write_variable(mut f, variable: shared, value)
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
        end_block(b: mut f.builder, end: Jump { block: ok }, next: other)
      }
      end_block(b: mut f.builder, end: Jump { block: fail }, next: ok)
      _ := take(mut l)
    },
    ListPattern { elements, rest } => {
      element := type_arguments(concrete(l, type_: pattern.type_))
      length := core_routine(
        mut l,
        module: "collections",
        name: "List.len",
        arguments: element,
      )
      item := core_routine(
        mut l,
        module: "collections",
        name: "List.item",
        arguments: element,
      )
      subject := read_slot(mut f, slot)
      count := word(
        b: mut f.builder,
        operation: CallNamed { function: length, arguments: [subject] },
      )
      wanted := int_constant(mut f, value: elements.len())
      fits := if rest is Some {
        emit(
          b: mut f.builder,
          gives: Bit,
          operation: Compare {
            comparison: LessOrEqualSigned,
            left: wanted,
            right: count,
          },
        )
      } else {
        emit(
          b: mut f.builder,
          gives: Bit,
          operation: Compare { comparison: Equal, left: wanted, right: count },
        )
      }
      branch_or_fail(mut f, bit: fits, fail)
      mut position := 0
      for inner in elements {
        whole := read_slot(mut f, slot)
        at := int_constant(mut f, value: position)
        held := word(
          b: mut f.builder,
          operation: CallNamed { function: item, arguments: [whole, at] },
        )
        part := kept(mut f, value: held)
        lower_pattern(mut l, mut f, slot: part, pattern: inner, fail)
        position += 1
      }
      match rest {
        Some(inner) => {
          slice := core_routine(
            mut l,
            module: "collections",
            name: "List.slice",
            arguments: element,
          )
          whole := read_slot(mut f, slot)
          from := int_constant(mut f, value: elements.len())
          to := word(
            b: mut f.builder,
            operation: CallNamed { function: length, arguments: [whole] },
          )
          held := word(
            b: mut f.builder,
            operation: CallNamed {
              function: slice,
              arguments: [whole, from, to],
            },
          )
          part := kept(mut f, value: held)
          lower_pattern(mut l, mut f, slot: part, pattern: inner, fail)
        },
        None => {},
      }
      _ := take(mut l)
    },
  }
}

/// The one word a wrapper holds, matched against `inner`.
fn lower_inner_pattern(
  mut l: Lowering,
  mut f: Frame,
  slot: Int,
  inner: Pattern,
  fail: Int,
) {
  subject := read_slot(mut f, slot)
  loaded := word(
    b: mut f.builder,
    operation: Load { address: subject, offset: 1 },
  )
  held := typed_read(mut l, mut f, value: loaded, type_: inner.type_)
  slot_ := kept(mut f, value: held)
  lower_pattern(mut l, mut f, slot: slot_, pattern: inner, fail)
}

fn lower_field_patterns(
  mut l: Lowering,
  mut f: Frame,
  slot: Int,
  declared: List[Id],
  fields: List[FieldPattern],
  fail: Int,
) {
  for field in fields {
    mut offset := 0
    mut position := 1
    for id in declared {
      if id == field.field.id {
        offset = position
      }
      position += 1
    }
    if offset == 0 {
      report(
        mut l,
        message: "a record pattern names a field its type does not have",
      )
    }
    subject := read_slot(mut f, slot)
    loaded := word(
      b: mut f.builder,
      operation: Load { address: subject, offset },
    )
    held := typed_read(mut l, mut f, value: loaded, type_: field.pattern.type_)
    slot_ := kept(mut f, value: held)
    lower_pattern(mut l, mut f, slot: slot_, pattern: field.pattern, fail)
  }
}

fn lower_element_patterns(
  mut l: Lowering,
  mut f: Frame,
  slot: Int,
  elements: List[Pattern],
  fail: Int,
) {
  mut offset := 1
  for element in elements {
    subject := read_slot(mut f, slot)
    loaded := word(
      b: mut f.builder,
      operation: Load { address: subject, offset },
    )
    held := typed_read(mut l, mut f, value: loaded, type_: element.type_)
    slot_ := kept(mut f, value: held)
    lower_pattern(mut l, mut f, slot: slot_, pattern: element, fail)
    offset += 1
  }
}

/// Binds an irrefutable pattern of a statement to the value in `slot`. The pattern's nodes start at `start`.
fn bind_pattern(
  mut l: Lowering,
  mut f: Frame,
  slot: Int,
  pattern: Pattern,
  start: Int,
) {
  after := l.next
  mut l.next = start
  fail := new_block(mut f.builder)
  lower_pattern(mut l, mut f, slot, pattern, fail)
  ok := new_block(mut f.builder)
  end_block(b: mut f.builder, end: Jump { block: ok }, next: fail)
  panic(mut l, mut f, message: "a binding's pattern does not take the value")
  end_block(b: mut f.builder, end: Unreachable, next: ok)
  mut l.next = after
}

fn lower_statement(mut l: Lowering, mut f: Frame, statement: Statement) {
  match statement {
    Bind { pattern, value } => {
      start := l.next
      skip(mut l, node: PatternNode(pattern))
      bound := lower_expression(mut l, mut f, expression: value)
      slot := kept(mut f, value: bound)
      bind_pattern(mut l, mut f, slot, pattern, start)
      match pattern.type_ {
        Some(declared) => {
          if pattern.form is Binding {
            check_refinement(
              mut l,
              mut f,
              declared,
              start: -1,
              slot,
              what: "a binding",
            )
          }
        },
        None => {},
      }
      _ := take(mut l)
    },
    Assign { place, value } => {
      skip(mut l, node: ExpressionNode(place))
      given := lower_expression(mut l, mut f, expression: value)
      slot := kept(mut f, value: given)
      store_place(mut l, mut f, place, slot)
      _ := take(mut l)
    },
    While { condition, invariants, decreases_: decreases_, body } => {
      head := new_block(mut f.builder)
      inside := new_block(mut f.builder)
      after := new_block(mut f.builder)
      end_block(b: mut f.builder, end: Jump { block: head }, next: head)
      poll(mut l, mut f)
      tested := lower_expression(mut l, mut f, expression: condition)
      bit := truth(b: mut f.builder, word: tested)
      end_block(
        b: mut f.builder,
        end: Branch { condition: bit, then: inside, otherwise: after },
        next: inside,
      )
      for clause in invariants {
        skip(mut l, node: ExpressionNode(clause))
      }
      for measure in decreases_ {
        skip(mut l, node: ExpressionNode(measure))
      }
      mut f.loops.push(
        Loop { continue_to: head, break_to: after, regions: f.regions.len() },
      )
      _ := lower_expression(mut l, mut f, expression: body)
      _ := mut f.loops.pop()
      end_block(b: mut f.builder, end: Jump { block: head }, next: after)
      _ := take(mut l)
    },
    For { pattern, iterable, invariants, decreases_: decreases_, body, .. } => {
      lower_for(
        mut l,
        mut f,
        pattern,
        iterable,
        clauses: invariants + decreases_,
        body,
      )
      _ := take(mut l)
    },
    Assert { condition, proof } => {
      tested := lower_expression(mut l, mut f, expression: condition)
      node := l.next
        + match proof {
          Some(steps) => size(ExpressionNode(steps)),
          None => 0,
        }
      if !l.left_out.contains(f"{l.function} assert {node}") {
        check(mut l, mut f, value: tested, message: "an assertion is false")
      }
      match proof {
        Some(steps) => skip(mut l, node: ExpressionNode(steps)),
        None => {},
      }
      _ := take(mut l)
    },
    Evaluate { value } => {
      _ := lower_expression(mut l, mut f, expression: value)
      _ := take(mut l)
    },
    _ => skip(mut l, node: StatementNode(statement)),
  }
}

fn same_key(left, right: Option[Key]) -> Bool {
  match left {
    Some(first) => match right {
      Some(second) => key_text(first) == key_text(second),
      None => false,
    },
    None => false,
  }
}

/// A `for` over a range of integers or over a list: a counter from the first index to the limit, the pattern bound to each item.
fn lower_for(
  mut l: Lowering,
  mut f: Frame,
  pattern: Pattern,
  iterable: Expression,
  clauses: List[Expression],
  body: Expression,
) {
  start := l.next
  skip(mut l, node: PatternNode(pattern))
  subject := concrete(l, type_: iterable.type_)
  whole := lower_expression(mut l, mut f, expression: iterable)
  source := kept(mut f, value: whole)
  for clause in clauses {
    skip(mut l, node: ExpressionNode(clause))
  }
  head_of := head_key(subject)
  counter := new_slot(mut f.builder)
  limit := new_slot(mut f.builder)
  mut list := false
  mut length := ""
  mut item := ""
  mut step := 1
  if same_key(
    left: head_of,
    right: core_key(index: l.index, module: "collections", name: "Range"),
  )
    || same_key(
      left: head_of,
      right: core_key(
        index: l.index,
        module: "collections",
        name: "RangeInclusive",
      ),
    ) {
    if is_core(
      l,
      type_: without_names(
        index: l.index,
        type_: type_arguments(subject).get(0) or unknown_type(),
      ),
      module: "numbers",
      name: "Int",
    ) {
      step = 2
    }
    first := word(
      b: mut f.builder,
      operation: Load { address: whole, offset: 1 },
    )
    effect(
      b: mut f.builder,
      operation: WriteSlot { slot: counter, value: first },
    )
    last := word(
      b: mut f.builder,
      operation: Load { address: whole, offset: 2 },
    )
    if same_key(
      left: head_of,
      right: core_key(
        index: l.index,
        module: "collections",
        name: "RangeInclusive",
      ),
    ) {
      one := constant(b: mut f.builder, value: step)
      past := word(
        b: mut f.builder,
        operation: WordArithmetic {
          operator: WrappingAdd,
          left: last,
          right: one,
        },
      )
      effect(
        b: mut f.builder,
        operation: WriteSlot { slot: limit, value: past },
      )
    } else {
      effect(
        b: mut f.builder,
        operation: WriteSlot { slot: limit, value: last },
      )
    }
  } else if same_key(
    left: head_of,
    right: core_key(index: l.index, module: "collections", name: "List"),
  )
    || same_key(
      left: head_of,
      right: core_key(index: l.index, module: "collections", name: "Set"),
    )
    || same_key(
      left: head_of,
      right: core_key(index: l.index, module: "collections", name: "Dict"),
    ) {
    list = true
    mut element := type_arguments(subject)
    mut items := whole
    if same_key(
      left: head_of,
      right: core_key(index: l.index, module: "collections", name: "Set"),
    ) {
      listed := core_routine(
        mut l,
        module: "collections",
        name: "Set.to_list",
        arguments: element,
      )
      items = word(
        b: mut f.builder,
        operation: CallNamed { function: listed, arguments: [whole] },
      )
      effect(
        b: mut f.builder,
        operation: WriteSlot { slot: source, value: items },
      )
    }
    if same_key(
      left: head_of,
      right: core_key(index: l.index, module: "collections", name: "Dict"),
    ) {
      listed := core_routine(
        mut l,
        module: "collections",
        name: "Dict.items",
        arguments: element,
      )
      items = word(
        b: mut f.builder,
        operation: CallNamed { function: listed, arguments: [whole] },
      )
      effect(
        b: mut f.builder,
        operation: WriteSlot { slot: source, value: items },
      )
      element = [
        Expression { type_: None, form: TupleType { elements: element } },
      ]
    }
    length = core_routine(
      mut l,
      module: "collections",
      name: "List.len",
      arguments: element,
    )
    item = core_routine(
      mut l,
      module: "collections",
      name: "List.item",
      arguments: element,
    )
    step = 2
    zero := int_constant(mut f, value: 0)
    effect(
      b: mut f.builder,
      operation: WriteSlot { slot: counter, value: zero },
    )
    count := word(
      b: mut f.builder,
      operation: CallNamed { function: length, arguments: [items] },
    )
    effect(b: mut f.builder, operation: WriteSlot { slot: limit, value: count })
  } else if same_key(
    left: head_of,
    right: core_key(index: l.index, module: "channel", name: "Receiver"),
  ) {
    // a receiver gives values until its channel has ended (SPEC.md 9.3)
    again := new_block(mut f.builder)
    taken := new_block(mut f.builder)
    ended := new_block(mut f.builder)
    end_block(b: mut f.builder, end: Jump { block: again }, next: again)
    poll(mut l, mut f)
    receiver := read_slot(mut f, slot: source)
    got := foreign_call(
      mut l,
      mut f,
      symbol: "strata_channel_receive",
      arguments: [receiver],
    )
    some := truth(b: mut f.builder, word: got)
    end_block(
      b: mut f.builder,
      end: Branch { condition: some, then: taken, otherwise: ended },
      next: taken,
    )
    received := foreign_call(
      mut l,
      mut f,
      symbol: "strata_channel_received",
      arguments: [],
    )
    value := word(b: mut f.builder, operation: Take { value: received })
    item_type := without_names(
      index: l.index,
      type_: type_arguments(subject).get(0) or unknown_type(),
    )
    _ := typed(mut l, mut f, value, type_: item_type)
    item_slot := kept(mut f, value)
    bind_pattern(mut l, mut f, slot: item_slot, pattern, start)
    mut f.loops.push(
      Loop { continue_to: again, break_to: ended, regions: f.regions.len() },
    )
    _ := lower_expression(mut l, mut f, expression: body)
    _ := mut f.loops.pop()
    end_block(b: mut f.builder, end: Jump { block: again }, next: ended)
    return
  } else {
    report(
      mut l,
      message: f"a `for` over the type {type_key(subject)}: only a list, a set, a dict, a range and a receiver are lowered yet",
    )
  }
  head := new_block(mut f.builder)
  inside := new_block(mut f.builder)
  advance := new_block(mut f.builder)
  after := new_block(mut f.builder)
  end_block(b: mut f.builder, end: Jump { block: head }, next: head)
  poll(mut l, mut f)
  now := read_slot(mut f, slot: counter)
  bound := read_slot(mut f, slot: limit)
  more := emit(
    b: mut f.builder,
    gives: Bit,
    operation: Compare { comparison: LessSigned, left: now, right: bound },
  )
  end_block(
    b: mut f.builder,
    end: Branch { condition: more, then: inside, otherwise: after },
    next: inside,
  )
  position := read_slot(mut f, slot: counter)
  mut current := position
  if list {
    held := read_slot(mut f, slot: source)
    current = word(
      b: mut f.builder,
      operation: CallNamed { function: item, arguments: [held, position] },
    )
  }
  element := kept(mut f, value: current)
  bind_pattern(mut l, mut f, slot: element, pattern, start)
  mut f.loops.push(
    Loop { continue_to: advance, break_to: after, regions: f.regions.len() },
  )
  _ := lower_expression(mut l, mut f, expression: body)
  _ := mut f.loops.pop()
  end_block(b: mut f.builder, end: Jump { block: advance }, next: advance)
  before := read_slot(mut f, slot: counter)
  one := constant(b: mut f.builder, value: step)
  next := word(
    b: mut f.builder,
    operation: WordArithmetic {
      operator: WrappingAdd,
      left: before,
      right: one,
    },
  )
  effect(b: mut f.builder, operation: WriteSlot { slot: counter, value: next })
  end_block(b: mut f.builder, end: Jump { block: head }, next: after)
}

fn enter(mut l: Lowering, instance: Instance) {
  mut l.module = instance.home.module
  mut l.source = l.index.modules.get(
    module_text(instance.home.module),
  ) or l.source
  mut l.definition = instance.home.top.id
  mut l.function = key_text(Key {
    module: instance.home.module,
    id: match instance.home.top.form {
      Impl { methods, .. } => match methods.get(instance.home.method) {
        Some(method) => method.id,
        None => instance.home.top.id,
      },
      _ => instance.home.top.id,
    },
  })
  mut l.next = 0
  mut l.bindings = Dict {}
  mut l.self_type = unknown_type()
  mut l.instance = instance.name
  mut l.lambdas = 0
}

/// An `old e` of an `ensures`: the first node of `e`, and `e`.
type OldValue = { start: Int, value: Expression }

/// The `old` expressions under a node whose first node is `start`.
fn find_olds(node: Node, start: Int, mut found: List[OldValue]) {
  match node {
    ExpressionNode(expression) => match expression.form {
      Old { value } => {
        mut found.push(OldValue { start, value })
        return
      },
      _ => {},
    },
    _ => {},
  }
  mut next := start
  for child in children(node) {
    find_olds(node: child, start: next, mut found)
    next += size(child)
  }
}

/// A function compiled for its instance's type arguments: its `requires` checked on entry, its `ensures` before it returns.
fn lower_function_instance(mut l: Lowering, instance: Instance) {
  enter(mut l, instance)
  interface := match interface_at(instance.home) {
    Some(found) => found,
    None => {
      return report(mut l, message: "a function whose definition was not found")
    },
  }
  layout := match layout_at(instance.home) {
    Some(found) => found,
    None => {
      return report(mut l, message: "a function whose layout was not found")
    },
  }
  mut position := 0
  for node in layout.type_parameters {
    mut l.bindings.insert(
      key: node,
      value: instance.arguments.get(position) or unknown_type(),
    )
    position += 1
  }
  match instance.home.top.form {
    Impl { target, .. } => {
      mut l.self_type = without_names(
        index: l.index,
        type_: substituted(bindings: l.bindings, type_: target),
      )
    },
    Trait { .. } => {
      mut l.self_type = instance.arguments.get(0) or unknown_type()
    },
    _ => {},
  }
  mut f := new_frame(
    name: instance.name,
    parameters: interface.parameters.len(),
  )
  mut f.builder.result_kind = kind_read(mut l, type_: interface.result)
  poll(mut l, mut f)
  position = 0
  for parameter in interface.parameters {
    kind := kind_read(mut l, type_: parameter.type_)
    node := layout.parameters.get(position) or 0
    mut f.kinds.insert(key: node, value: kind)
    if parameter.mode is Mutable {
      slot := kept(mut f, value: position)
      mut f.variables.insert(key: node, value: AddressVariable { slot })
      mut f.changeable.push(node)
    } else {
      set_kind(b: mut f.builder, value: position, kind)
      slot := kept(mut f, value: position)
      mut f.variables.insert(key: node, value: SlotVariable { slot })
    }
    position += 1
  }
  position = 0
  for parameter in interface.parameters {
    if refines(l, declared: parameter.type_) {
      given := if parameter.mode is Mutable {
        loaded := word(
          b: mut f.builder,
          operation: Load { address: position, offset: 0 },
        )
        held := typed_read(mut l, mut f, value: loaded, type_: parameter.type_)
        kept(mut f, value: held)
      } else {
        kept(mut f, value: position)
      }
      check_refinement(
        mut l,
        mut f,
        declared: parameter.type_,
        start: layout.parameter_types.get(position) or 0,
        slot: given,
        what: f"an argument of `{instance.name}`",
      )
    }
    position += 1
  }
  position = 0
  for contract in interface.contracts {
    match contract.form {
      Requires { condition } => {
        if !contract.assumed_ {
          mut l.next = layout.contracts.get(position) or 0
          tested := lower_expression(mut l, mut f, expression: condition)
          name := name_of(
            index: l.index,
            key: Key { module: l.module, id: l.definition },
          )
          check(
            mut l,
            mut f,
            value: tested,
            message: f"a `requires` of `{name}` is false",
          )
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
        if !contract.assumed_ {
          mut found: List[OldValue] = []
          find_olds(
            node: ExpressionNode(condition),
            start: layout.contracts.get(position) or 0,
            mut found,
          )
          for early in found {
            mut l.next = early.start
            value := lower_expression(mut l, mut f, expression: early.value)
            slot := kept(mut f, value)
            mut f.olds.insert(key: early.start, value: slot)
          }
        }
      },
      _ => {},
    }
    position += 1
  }
  match interface.body {
    Some(body) => {
      mut l.next = layout.body
      result := lower_expression(mut l, mut f, expression: body)
      finish_frame(mut l, mut f, value: result)
    },
    None => {
      report(mut l, message: "a function with no body")
      zero := constant(b: mut f.builder, value: 0)
      finish_frame(mut l, mut f, value: zero)
    },
  }
  position = 0
  for contract in interface.contracts {
    match contract.form {
      Ensures { condition } => {
        if !contract.assumed_ {
          mut l.next = layout.contracts.get(position) or 0
          mut f.it_slot = f.result_slot
          mut f.it_kind = f.builder.result_kind
          tested := lower_expression(mut l, mut f, expression: condition)
          if !l.left_out.contains(f"{l.function} ensures") {
            check(mut l, mut f, value: tested, message: "an `ensures` is false")
          }
        }
      },
      _ => {},
    }
    position += 1
  }
  result_slot := f.result_slot
  check_refinement(
    mut l,
    mut f,
    declared: interface.result,
    start: layout.result,
    slot: result_slot,
    what: f"the result of `{instance.name}`",
  )
  return_frame(mut l, mut f)
}

fn lower_constant_instance(mut l: Lowering, instance: Instance) {
  enter(mut l, instance)
  mut f := new_frame(name: instance.name, parameters: 0)
  match instance.home.top.form {
    Constant { value, .. } => {
      mut f.builder.result_kind = kind_read(mut l, type_: value.type_)
      mut l.next = constant_value_start(instance.home.top)
      result := lower_expression(mut l, mut f, expression: value)
      finish_frame(mut l, mut f, value: result)
    },
    _ => report(mut l, message: "a constant whose definition was not found"),
  }
  return_frame(mut l, mut f)
}

/// Leaves the routine with the word `value` when the truth word `same` is false.
fn unless_equal(mut f: Frame, same: Int) {
  bit := truth(b: mut f.builder, word: same)
  ok := new_block(mut f.builder)
  differ := new_block(mut f.builder)
  end_block(
    b: mut f.builder,
    end: Branch { condition: bit, then: ok, otherwise: differ },
    next: differ,
  )
  zero := constant(b: mut f.builder, value: 0)
  slot := f.result_slot
  exit := f.exit_block
  effect(b: mut f.builder, operation: WriteSlot { slot, value: zero })
  end_block(b: mut f.builder, end: Jump { block: exit }, next: ok)
}

/// Compares the words at `offset` of the blocks the routine's two parameters hold, as values of `type`.
fn compare_words(
  mut l: Lowering,
  mut f: Frame,
  type_: Expression,
  offset: Int,
) {
  first := word(b: mut f.builder, operation: Load { address: 0, offset })
  left := typed(mut l, mut f, value: first, type_)
  second := word(b: mut f.builder, operation: Load { address: 1, offset })
  right := typed(mut l, mut f, value: second, type_)
  same := equal_values(mut l, mut f, type_, left, right)
  unless_equal(mut f, same)
}

/// Compares what two blocks of one tag hold after it: a record's fields, a tuple's elements, or the one word of a wrapper.
fn compare_payload(mut l: Lowering, mut f: Frame, payload: Expression) {
  match payload.form {
    RecordType { fields, .. } => {
      mut offset := 1
      for field in fields {
        compare_words(mut l, mut f, type_: field.type_, offset)
        offset += 1
      }
    },
    TupleType { elements } => {
      mut offset := 1
      for element in elements {
        compare_words(mut l, mut f, type_: element, offset)
        offset += 1
      }
    },
    _ => compare_words(mut l, mut f, type_: payload, offset: 1),
  }
}

/// The members of a sum type, each as its tag and what its values hold after it (nothing for an atom).
type MemberShape = {
  tag: Int,
  payload: Option[Expression],
  name: String,
  fields: List[RecordField],
}

fn member_shapes(l: Lowering, type_: Expression, mut found: List[MemberShape]) {
  match type_.form {
    SumType { members } => {
      for member in members {
        member_shapes(l, type_: member, mut found)
      }
      return
    },
    _ => {},
  }
  match head_key(type_) {
    Some(key) => match entry_of(index: l.index, key) {
      Some(entry) => match entry {
        AtomEntry { tag } => {
          mut found.push(
            MemberShape {
              tag,
              payload: None,
              name: name_of(index: l.index, key),
              fields: [],
            },
          )
        },
        MemberEntry { tag, .. } => {
          mut found.push(
            MemberShape {
              tag,
              payload: payload_type(index: l.index, type_, key),
              name: name_of(index: l.index, key),
              fields: record_fields(
                index: l.index,
                source: l.source,
                type_,
              ) or [],
            },
          )
        },
        TypeEntry { module, definition, tag } => match definition.form {
          TypeDefinition { distinct_: is_distinct, value, .. } => {
            match value.form {
              SumType { members } => {
                if !is_distinct {
                  for member in members {
                    match member.form {
                      Named { id, .. } => {
                        member_key := Key { module, id }
                        match entry_of(index: l.index, key: member_key) {
                          Some(found_) => match found_ {
                            MemberEntry { tag: member_tag, .. } => {
                              member_type := Expression {
                                type_: None,
                                form: TypeApplication {
                                  generic: Expression {
                                    type_: None,
                                    form: Global { key: member_key },
                                  },
                                  arguments: type_arguments(type_),
                                },
                              }
                              mut found.push(
                                MemberShape {
                                  tag: member_tag,
                                  payload: payload_type(
                                    index: l.index,
                                    type_,
                                    key: member_key,
                                  ),
                                  name: name_of(
                                    index: l.index,
                                    key: member_key,
                                  ),
                                  fields: record_fields(
                                    index: l.index,
                                    source: l.source,
                                    type_: member_type,
                                  ) or [],
                                },
                              )
                            },
                            _ => {},
                          },
                          None => {},
                        }
                      },
                      Atom { id } => {
                        match entry_of(
                          index: l.index,
                          key: Key { module, id },
                        ) {
                          Some(found_) => match found_ {
                            AtomEntry { tag: member_tag } => {
                              mut found.push(
                                MemberShape {
                                  tag: member_tag,
                                  payload: None,
                                  name: name_of(
                                    index: l.index,
                                    key: Key { module, id },
                                  ),
                                  fields: [],
                                },
                              )
                            },
                            _ => {},
                          },
                          None => {},
                        }
                      },
                      _ => member_shapes(l, type_: member, mut found),
                    }
                  }
                  return
                }
              },
              _ => {},
            }
            mut found.push(
              MemberShape {
                tag,
                payload: payload_type(index: l.index, type_, key),
                name: name_of(index: l.index, key),
                fields: record_fields(
                  index: l.index,
                  source: l.source,
                  type_,
                ) or [],
              },
            )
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
fn lower_equal_instance(
  mut l: Lowering,
  instance: Instance,
  subject: Expression,
) {
  enter(mut l, instance)
  mut f := new_frame(name: instance.name, parameters: 2)
  match subject.form {
    TupleType { elements } => {
      if elements.len() > 0 {
        compare_payload(mut l, mut f, payload: subject)
      }
    },
    RecordType { .. } => {
      mut offset := 1
      for field in record_fields(
        index: l.index,
        source: l.source,
        type_: subject,
      ) or [] {
        compare_words(mut l, mut f, type_: field.declared, offset)
        offset += 1
      }
    },
    _ => {
      mut shapes: List[MemberShape] = []
      member_shapes(l, type_: subject, found: mut shapes)
      if shapes.len() == 0 {
        report(
          mut l,
          message: f"`==` on the type {type_key(subject)}, whose values the backend cannot compare",
        )
      }
      left := tag_of(mut f, value: 0)
      right := tag_of(mut f, value: 1)
      same := emit(
        b: mut f.builder,
        gives: Bit,
        operation: Compare { comparison: Equal, left, right },
      )
      tags := word(b: mut f.builder, operation: BitWord { bit: same })
      unless_equal(mut f, same: tags)
      for shape in shapes {
        match shape.payload {
          Some(payload) => {
            held := tag_of(mut f, value: 0)
            wanted := constant(b: mut f.builder, value: shape.tag)
            bit := emit(
              b: mut f.builder,
              gives: Bit,
              operation: Compare {
                comparison: Equal,
                left: held,
                right: wanted,
              },
            )
            here := new_block(mut f.builder)
            other := new_block(mut f.builder)
            end_block(
              b: mut f.builder,
              end: Branch { condition: bit, then: here, otherwise: other },
              next: here,
            )
            compare_payload(mut l, mut f, payload)
            one := constant(b: mut f.builder, value: 1)
            slot := f.result_slot
            exit := f.exit_block
            effect(b: mut f.builder, operation: WriteSlot { slot, value: one })
            end_block(b: mut f.builder, end: Jump { block: exit }, next: other)
          },
          None => {},
        }
      }
    },
  }
  one := constant(b: mut f.builder, value: 1)
  finish_frame(mut l, mut f, value: one)
  return_frame(mut l, mut f)
}

/// A counted word of a block: where it is and its kind.
type Part = { offset: Int, kind: Kind }

/// The counted words of the blocks that hold `tag`; -1 for a type whose blocks are all alike.
type TaggedParts = { tag: Int, parts: List[Part] }

fn add_part(
  mut l: Lowering,
  mut parts: List[Part],
  type_: Expression,
  offset: Int,
) {
  kind := kind_of(mut l, given: type_)
  if kind is Counted {
    mut parts.push(Part { offset, kind })
  }
}

/// The counted words of what a block holds after its tag: a record's fields, a tuple's elements, or the one word of a wrapper.
fn payload_parts(mut l: Lowering, payload: Expression) -> List[Part] {
  mut parts: List[Part] = []
  match payload.form {
    RecordType { fields, .. } => {
      mut offset := 1
      for field in fields {
        add_part(mut l, mut parts, type_: field.type_, offset)
        offset += 1
      }
    },
    TupleType { elements } => {
      mut offset := 1
      for element in elements {
        add_part(mut l, mut parts, type_: element, offset)
        offset += 1
      }
    },
    _ => add_part(mut l, mut parts, type_: payload, offset: 1),
  }
  parts
}

/// The counted words of the blocks of a type's values, by the tag a block holds. Nothing for a type whose blocks the backend does not know the words of.
fn parts_of(mut l: Lowering, subject: Expression) -> Option[List[TaggedParts]] {
  match subject.form {
    TupleType { .. } => Some(
      [TaggedParts { tag: -1, parts: payload_parts(mut l, payload: subject) }],
    ),
    RecordType { .. } => {
      mut parts: List[Part] = []
      mut offset := 1
      for field in record_fields(
        index: l.index,
        source: l.source,
        type_: subject,
      ) or [] {
        add_part(mut l, mut parts, type_: field.declared, offset)
        offset += 1
      }
      Some([TaggedParts { tag: -1, parts }])
    },
    _ => {
      mut shapes: List[MemberShape] = []
      member_shapes(l, type_: subject, found: mut shapes)
      if shapes.len() == 0 {
        return None
      }
      mut found: List[TaggedParts] = []
      for shape in shapes {
        match shape.payload {
          Some(payload) => {
            mut found.push(
              TaggedParts {
                tag: shape.tag,
                parts: payload_parts(mut l, payload),
              },
            )
          },
          None => {},
        }
      }
      found
    },
  }
}

/// Runs `Retain` (when `more`) or `Release` on each counted word of the block at the value `block`, a value of a type whose words `groups` gives: for the group of the tag the block holds.
fn count_parts(
  mut l: Lowering,
  mut f: Frame,
  block_slot: Int,
  groups: List[TaggedParts],
  more: Bool,
) {
  for group in groups {
    if group.parts.len() > 0 {
      after := new_block(mut f.builder)
      if group.tag >= 0 {
        whole := read_slot(mut f, slot: block_slot)
        own := tag_of(mut f, value: whole)
        wanted := constant(b: mut f.builder, value: group.tag)
        bit := emit(
          b: mut f.builder,
          gives: Bit,
          operation: Compare { comparison: Equal, left: own, right: wanted },
        )
        here := new_block(mut f.builder)
        end_block(
          b: mut f.builder,
          end: Branch { condition: bit, then: here, otherwise: after },
          next: here,
        )
      }
      block := read_slot(mut f, slot: block_slot)
      for part in group.parts {
        held := word(
          b: mut f.builder,
          operation: Load { address: block, offset: part.offset },
        )
        if more {
          effect(b: mut f.builder, operation: Retain { value: held })
        } else {
          effect(
            b: mut f.builder,
            operation: Release { value: held, release: release_name(part.kind) },
          )
        }
      }
      end_block(b: mut f.builder, end: Jump { block: after }, next: after)
    }
  }
}

/// The release routine of a type (SPEC.md 10.1): one holder fewer of a value; when none is left, each counted word of its block is released by its own type's routine and the block is freed. The runtime puts a block aside when the routines calling each other are too deep, and runs its routine later (`strata_release_last`). A trait value is released as the type its tag says it is of; a list's buffer releases the items written to it.
fn lower_release_instance(
  mut l: Lowering,
  instance: Instance,
  subject: Expression,
) {
  enter(mut l, instance)
  mut f := new_frame(name: instance.name, parameters: 1)
  mut f.builder.by_hand = true
  zero := constant(b: mut f.builder, value: 0)
  slot := f.result_slot
  exit := f.exit_block
  effect(b: mut f.builder, operation: WriteSlot { slot, value: zero })
  value := kept(mut f, value: 0)
  is_trait := match head_key(subject) {
    Some(key) => entry_of(index: l.index, key) is None
      && l.index.impls.contains(key_text(key)),
    None => false,
  }
  if is_trait {
    match head_key(subject) {
      Some(key) => {
        for candidate in l.index.impls.get(key_text(key)) or [] {
          target := substituted(bindings: Dict {}, type_: candidate.target)
          match kind_of(mut l, given: target) {
            Counted { release } => {
              for tag in tags_of(index: l.index, type_: target) {
                own := tag_of(mut f, value: 0)
                wanted := constant(b: mut f.builder, value: tag)
                bit := emit(
                  b: mut f.builder,
                  gives: Bit,
                  operation: Compare {
                    comparison: Equal,
                    left: own,
                    right: wanted,
                  },
                )
                here := new_block(mut f.builder)
                other := new_block(mut f.builder)
                end_block(
                  b: mut f.builder,
                  end: Branch { condition: bit, then: here, otherwise: other },
                  next: here,
                )
                effect(
                  b: mut f.builder,
                  operation: Release { value: 0, release },
                )
                end_block(
                  b: mut f.builder,
                  end: Jump { block: exit },
                  next: other,
                )
              }
            },
            Plain => {},
          }
        }
      },
      None => {},
    }
    finish_frame(mut l, mut f, value: zero)
    return_frame(mut l, mut f)
    return
  }
  own := word(
    b: mut f.builder,
    operation: FunctionAddress { function: instance.name },
  )
  reached := foreign_call(
    mut l,
    mut f,
    symbol: "strata_release_last",
    arguments: [0, own],
  )
  bit := truth(b: mut f.builder, word: reached)
  last := new_block(mut f.builder)
  end_block(
    b: mut f.builder,
    end: Branch { condition: bit, then: last, otherwise: exit },
    next: last,
  )
  if is_core(l, type_: subject, module: "collections", name: "Buffer") {
    match kind_of(
      mut l,
      given: type_arguments(subject).get(0) or unknown_type(),
    ) {
      Counted { release } => {
        used := word(
          b: mut f.builder,
          operation: Load { address: 0, offset: 0 },
        )
        limit := kept(mut f, value: used)
        none := constant(b: mut f.builder, value: 0)
        counter := kept(mut f, value: none)
        head := new_block(mut f.builder)
        inside := new_block(mut f.builder)
        after := new_block(mut f.builder)
        end_block(b: mut f.builder, end: Jump { block: head }, next: head)
        now := read_slot(mut f, slot: counter)
        bound := read_slot(mut f, slot: limit)
        more := emit(
          b: mut f.builder,
          gives: Bit,
          operation: Compare { comparison: LessSigned, left: now, right: bound },
        )
        end_block(
          b: mut f.builder,
          end: Branch { condition: more, then: inside, otherwise: after },
          next: inside,
        )
        position := read_slot(mut f, slot: counter)
        two := constant(b: mut f.builder, value: 2)
        at := word(
          b: mut f.builder,
          operation: WordArithmetic {
            operator: WrappingAdd,
            left: position,
            right: two,
          },
        )
        item := foreign_call(
          mut l,
          mut f,
          symbol: "strata_load",
          arguments: [0, at],
        )
        effect(b: mut f.builder, operation: Release { value: item, release })
        one := constant(b: mut f.builder, value: 1)
        next := word(
          b: mut f.builder,
          operation: WordArithmetic {
            operator: WrappingAdd,
            left: position,
            right: one,
          },
        )
        effect(
          b: mut f.builder,
          operation: WriteSlot { slot: counter, value: next },
        )
        end_block(b: mut f.builder, end: Jump { block: head }, next: after)
      },
      Plain => {},
    }
  } else {
    match parts_of(mut l, subject) {
      Some(groups) => count_parts(
        mut l,
        mut f,
        block_slot: value,
        groups,
        more: false,
      ),
      None => report(
        mut l,
        message: f"a release of the type {type_key(subject)}, whose blocks the backend does not know the words of",
      ),
    }
  }
  _ := foreign_call(mut l, mut f, symbol: "strata_free_last", arguments: [0])
  done := constant(b: mut f.builder, value: 0)
  finish_frame(mut l, mut f, value: done)
  return_frame(mut l, mut f)
}

fn release_name(_kind: Kind) -> String {
  match _kind {
    Counted { release } => release,
    Plain => "strata_drop",
  }
}

/// The routine that makes a value of a type held once, for a change in place: the value itself when one place holds it; else a copy of its block, each counted word of which gets one more holder, while the value loses the holder it came with.
fn lower_unique_instance(
  mut l: Lowering,
  instance: Instance,
  subject: Expression,
) {
  enter(mut l, instance)
  mut f := new_frame(name: instance.name, parameters: 1)
  mut f.builder.by_hand = true
  slot := f.result_slot
  exit := f.exit_block
  effect(b: mut f.builder, operation: WriteSlot { slot, value: 0 })
  alone := foreign_call(
    mut l,
    mut f,
    symbol: "strata_held_once",
    arguments: [0],
  )
  bit := truth(b: mut f.builder, word: alone)
  shared := new_block(mut f.builder)
  end_block(
    b: mut f.builder,
    end: Branch { condition: bit, then: exit, otherwise: shared },
    next: shared,
  )
  made := foreign_call(
    mut l,
    mut f,
    symbol: "strata_copy_block",
    arguments: [0],
  )
  copy := kept(mut f, value: made)
  match parts_of(mut l, subject) {
    Some(groups) => count_parts(
      mut l,
      mut f,
      block_slot: copy,
      groups,
      more: true,
    ),
    None => report(
      mut l,
      message: f"a change in place of a value of the type {type_key(subject)}, whose blocks the backend does not know the words of",
    ),
  }
  _ := foreign_call(mut l, mut f, symbol: "strata_release", arguments: [0])
  result := read_slot(mut f, slot: copy)
  finish_frame(mut l, mut f, value: result)
  return_frame(mut l, mut f)
}

/// The copy routine of a type (SPEC.md 9.6): the runtime copies the value's block, or says there is nothing to copy (a word that is no block, a block never counted, a block already copied); each counted word of the copy is then replaced by the copy its own type's routine gives. A trait value is copied as the type its tag says it is of; a list's buffer copies the items written to it.
fn lower_copy_instance(
  mut l: Lowering,
  instance: Instance,
  subject: Expression,
) {
  enter(mut l, instance)
  mut f := new_frame(name: instance.name, parameters: 1)
  mut f.builder.by_hand = true
  slot := f.result_slot
  exit := f.exit_block
  effect(b: mut f.builder, operation: WriteSlot { slot, value: 0 })
  is_trait := match head_key(subject) {
    Some(key) => entry_of(index: l.index, key) is None
      && l.index.impls.contains(key_text(key)),
    None => false,
  }
  if is_trait {
    match head_key(subject) {
      Some(key) => {
        for candidate in l.index.impls.get(key_text(key)) or [] {
          target := substituted(bindings: Dict {}, type_: candidate.target)
          match kind_of(mut l, given: target) {
            Counted { release } => {
              routine := copy_routine(mut l, release)
              for tag in tags_of(index: l.index, type_: target) {
                own := tag_of(mut f, value: 0)
                wanted := constant(b: mut f.builder, value: tag)
                bit := emit(
                  b: mut f.builder,
                  gives: Bit,
                  operation: Compare {
                    comparison: Equal,
                    left: own,
                    right: wanted,
                  },
                )
                here := new_block(mut f.builder)
                other := new_block(mut f.builder)
                end_block(
                  b: mut f.builder,
                  end: Branch { condition: bit, then: here, otherwise: other },
                  next: here,
                )
                copied := word(
                  b: mut f.builder,
                  operation: CallNamed { function: routine, arguments: [0] },
                )
                effect(
                  b: mut f.builder,
                  operation: WriteSlot { slot, value: copied },
                )
                end_block(
                  b: mut f.builder,
                  end: Jump { block: exit },
                  next: other,
                )
              }
            },
            Plain => {},
          }
        }
      },
      None => {},
    }
    end_block(b: mut f.builder, end: Jump { block: exit }, next: exit)
    return_frame(mut l, mut f)
    return
  }
  made := foreign_call(
    mut l,
    mut f,
    symbol: "strata_copy_start",
    arguments: [0],
  )
  copy := kept(mut f, value: made)
  bit := truth(b: mut f.builder, word: made)
  work := new_block(mut f.builder)
  none := new_block(mut f.builder)
  end_block(
    b: mut f.builder,
    end: Branch { condition: bit, then: work, otherwise: none },
    next: none,
  )
  found := foreign_call(
    mut l,
    mut f,
    symbol: "strata_copy_found",
    arguments: [],
  )
  effect(b: mut f.builder, operation: WriteSlot { slot, value: found })
  end_block(b: mut f.builder, end: Jump { block: exit }, next: work)
  if is_core(l, type_: subject, module: "memory", name: "Owned")
    && release_name(
      kind_of(mut l, given: type_arguments(subject).get(0) or unknown_type()),
    )
      == "strata_drop" {
    // an `Owned` has one owner, who gave it away (SPEC.md 10.7, to try): a block that holds no other value moves to the message with no copy, and the owner's own block no longer holds it
    made_copy := read_slot(mut f, slot: copy)
    held := word(
      b: mut f.builder,
      operation: Load { address: made_copy, offset: 1 },
    )
    moved := foreign_call(
      mut l,
      mut f,
      symbol: "strata_move_leaf",
      arguments: [held],
    )
    effect(
      b: mut f.builder,
      operation: Store { address: made_copy, offset: 1, value: moved },
    )
    same := emit(
      b: mut f.builder,
      gives: Bit,
      operation: Compare { comparison: Equal, left: moved, right: held },
    )
    given := new_block(mut f.builder)
    after := new_block(mut f.builder)
    end_block(
      b: mut f.builder,
      end: Branch { condition: same, then: given, otherwise: after },
      next: given,
    )
    nothing := constant(b: mut f.builder, value: 0)
    effect(
      b: mut f.builder,
      operation: Store { address: 0, offset: 1, value: nothing },
    )
    end_block(b: mut f.builder, end: Jump { block: after }, next: after)
  } else if is_core(l, type_: subject, module: "collections", name: "Buffer") {
    match kind_of(
      mut l,
      given: type_arguments(subject).get(0) or unknown_type(),
    ) {
      Counted { release } => {
        routine := copy_routine(mut l, release)
        block := read_slot(mut f, slot: copy)
        used := word(
          b: mut f.builder,
          operation: Load { address: block, offset: 0 },
        )
        limit := kept(mut f, value: used)
        nothing := constant(b: mut f.builder, value: 0)
        counter := kept(mut f, value: nothing)
        head := new_block(mut f.builder)
        inside := new_block(mut f.builder)
        after := new_block(mut f.builder)
        end_block(b: mut f.builder, end: Jump { block: head }, next: head)
        now := read_slot(mut f, slot: counter)
        bound := read_slot(mut f, slot: limit)
        more := emit(
          b: mut f.builder,
          gives: Bit,
          operation: Compare { comparison: LessSigned, left: now, right: bound },
        )
        end_block(
          b: mut f.builder,
          end: Branch { condition: more, then: inside, otherwise: after },
          next: inside,
        )
        position := read_slot(mut f, slot: counter)
        two := constant(b: mut f.builder, value: 2)
        at := word(
          b: mut f.builder,
          operation: WordArithmetic {
            operator: WrappingAdd,
            left: position,
            right: two,
          },
        )
        buffer := read_slot(mut f, slot: copy)
        item := foreign_call(
          mut l,
          mut f,
          symbol: "strata_load",
          arguments: [buffer, at],
        )
        copied := word(
          b: mut f.builder,
          operation: CallNamed { function: routine, arguments: [item] },
        )
        _ := foreign_call(
          mut l,
          mut f,
          symbol: "strata_store",
          arguments: [buffer, at, copied],
        )
        one := constant(b: mut f.builder, value: 1)
        next := word(
          b: mut f.builder,
          operation: WordArithmetic {
            operator: WrappingAdd,
            left: position,
            right: one,
          },
        )
        effect(
          b: mut f.builder,
          operation: WriteSlot { slot: counter, value: next },
        )
        end_block(b: mut f.builder, end: Jump { block: head }, next: after)
      },
      Plain => {},
    }
  } else {
    match parts_of(mut l, subject) {
      Some(groups) => {
        for group in groups {
          if group.parts.len() > 0 {
            after := new_block(mut f.builder)
            if group.tag >= 0 {
              whole := read_slot(mut f, slot: copy)
              own := tag_of(mut f, value: whole)
              wanted := constant(b: mut f.builder, value: group.tag)
              same := emit(
                b: mut f.builder,
                gives: Bit,
                operation: Compare {
                  comparison: Equal,
                  left: own,
                  right: wanted,
                },
              )
              here := new_block(mut f.builder)
              end_block(
                b: mut f.builder,
                end: Branch { condition: same, then: here, otherwise: after },
                next: here,
              )
            }
            block := read_slot(mut f, slot: copy)
            for part in group.parts {
              routine := copy_routine(mut l, release: release_name(part.kind))
              held := word(
                b: mut f.builder,
                operation: Load { address: block, offset: part.offset },
              )
              copied := word(
                b: mut f.builder,
                operation: CallNamed { function: routine, arguments: [held] },
              )
              effect(
                b: mut f.builder,
                operation: Store {
                  address: block,
                  offset: part.offset,
                  value: copied,
                },
              )
            }
            end_block(b: mut f.builder, end: Jump { block: after }, next: after)
          }
        }
      },
      None => report(
        mut l,
        message: f"a copy for another task of a value of the type {type_key(subject)}, whose blocks the backend does not know the words of",
      ),
    }
  }
  result := read_slot(mut f, slot: copy)
  finish_frame(mut l, mut f, value: result)
  return_frame(mut l, mut f)
}

/// The routine a program starts with: it runs `main` and gives the exit code. An `Int` is the code itself; an `Err` is 1, after its text on standard error; anything else is 0.
fn lower_entry(mut l: Lowering, main: String, home: Home) {
  mut l.instance = "strata$entry"
  mut f := new_frame(name: "strata$entry", parameters: 0)
  mut capabilities: List[Int] = []
  match interface_at(home) {
    Some(interface) => {
      for parameter in interface.parameters {
        mut capabilities.push(
          capability_value(mut l, mut f, type_: parameter.type_),
        )
      }
    },
    None => {},
  }
  given := word(
    b: mut f.builder,
    operation: CallNamed { function: main, arguments: capabilities },
  )
  result := match interface_at(home) {
    Some(interface) => without_names(index: l.index, type_: interface.result),
    None => unknown_type(),
  }
  mut code := given
  if is_core(l, type_: result, module: "numbers", name: "Int") {
    code = foreign_call(
      mut l,
      mut f,
      symbol: "strata_int_word",
      arguments: [given],
    )
  } else if is_core(l, type_: result, module: "types", name: "Result") {
    held := kept(mut f, value: given)
    own := tag_of(mut f, value: given)
    err_tag := core_tag(mut l, module: "types", name: "Err")
    wanted := constant(b: mut f.builder, value: err_tag)
    failed := emit(
      b: mut f.builder,
      gives: Bit,
      operation: Compare { comparison: Equal, left: own, right: wanted },
    )
    zero := constant(b: mut f.builder, value: 0)
    status := kept(mut f, value: zero)
    inside := new_block(mut f.builder)
    after := new_block(mut f.builder)
    end_block(
      b: mut f.builder,
      end: Branch { condition: failed, then: inside, otherwise: after },
      next: inside,
    )
    whole := read_slot(mut f, slot: held)
    payload := word(
      b: mut f.builder,
      operation: Load { address: whole, offset: 1 },
    )
    message := match core_key(index: l.index, module: "text", name: "Display") {
      Some(key) => call_method(
        mut l,
        mut f,
        implemented: key,
        name: "text",
        subject: type_arguments(result).get(1) or unknown_type(),
        values: [payload],
      ),
      None => payload,
    }
    _ := foreign_call(
      mut l,
      mut f,
      symbol: "strata_print_error_line",
      arguments: [message],
    )
    one := constant(b: mut f.builder, value: 1)
    effect(b: mut f.builder, operation: WriteSlot { slot: status, value: one })
    end_block(b: mut f.builder, end: Jump { block: after }, next: after)
    code = read_slot(mut f, slot: status)
  }
  finish_frame(mut l, mut f, value: code)
  return_frame(mut l, mut f)
}

/// The key of the function `main` of the module `main` of a program's last package.
fn main_key(index: Index, packages: List[Package]) -> Option[Key] {
  mut name := ""
  for package in packages {
    name = package.name
  }
  index.named.get(name + ":main.main")
}

/// Lowers every instance asked for, and those they ask for in turn.
fn lower_pending(mut _l: Lowering) {
  mut position := 0
  while position < _l.pending.len() {
    match _l.pending.get(position) {
      Some(instance) => match instance.kind {
        FunctionInstance => lower_function_instance(l: mut _l, instance),
        RefinementInstance => lower_refinement_instance(l: mut _l, instance),
        HashInstance { subject } => lower_hash_instance(
          l: mut _l,
          instance,
          subject,
        ),
        TextInstance { subject, debug } => lower_text_instance(
          l: mut _l,
          instance,
          subject,
          debug,
        ),
        LessInstance { subject } => lower_less_instance(
          l: mut _l,
          instance,
          subject,
        ),
        ShowInstance { subject } => lower_show_instance(
          l: mut _l,
          instance,
          subject,
        ),
        DynamicInstance { implemented, method } => lower_dynamic_instance(
          l: mut _l,
          instance,
          implemented,
          method,
        ),
        ConstantInstance => lower_constant_instance(l: mut _l, instance),
        EqualInstance { subject } => lower_equal_instance(
          l: mut _l,
          instance,
          subject,
        ),
        ReleaseInstance { subject } => lower_release_instance(
          l: mut _l,
          instance,
          subject,
        ),
        UniqueInstance { subject } => lower_unique_instance(
          l: mut _l,
          instance,
          subject,
        ),
        CopyInstance { subject } => lower_copy_instance(
          l: mut _l,
          instance,
          subject,
        ),
      },
      None => {},
    }
    position += 1
  }
}

/// The program of stored packages, core first and the program's own package last, in the mid-level IR. Its entry runs `main` and gives its value as the exit code.
pub fn lower_program(
  packages: List[Package],
  left_out: Set[String],
) -> Result[Program, List[Problem]] {
  index := build_index(packages)
  nowhere := ModulePath { package: "", path: [] }
  key := match main_key(index, packages) {
    Some(found) => found,
    None => {
      return Err(
        [
          Problem {
            module: nowhere,
            position: 0,
            message: "backend: no function `main` in the module `main`",
          },
        ],
      )
    },
  }
  home := match entry_of(index, key) {
    Some(entry) => match entry {
      FunctionEntry { home: found } => found,
      _ => {
        return Err(
          [
            Problem {
              module: key.module,
              position: 0,
              message: "backend: `main` is not a function with a body",
            },
          ],
        )
      },
    },
    None => {
      return Err(
        [
          Problem {
            module: key.module,
            position: 0,
            message: "backend: `main` is not a function with a body",
          },
        ],
      )
    },
  }
  source := match index.modules.get(module_text(key.module)) {
    Some(found) => found,
    None => {
      return Err(
        [
          Problem {
            module: key.module,
            position: 0,
            message: "backend: the module of `main` was not found",
          },
        ],
      )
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
    function: "",
    left_out,
    released: Dict {},
  }
  for name in ["retain", "release", "held_once", "owned_of"] {
    match core_key(index: l.index, module: "runtime", name) {
      Some(found) => {
        mut l.count_operations.insert(key: key_text(found), value: name)
      },
      None => {},
    }
  }
  entry := request_function(mut l, key, home, arguments: [])
  lower_pending(mut l)
  lower_entry(mut l, main: entry, home)
  if l.problems.len() > 0 {
    return l.problems
  }
  Program {
    functions: l.routines,
    externs: l.foreign.values(),
    texts: l.texts,
    entry: "strata$entry",
  }
}

/// What lowering gives is well formed once counted: the types of the stored tree's values, all words, are the types the mid-level IR's instructions take, and every routine's counts balance.
law lowering_is_well_formed(_packages: List[Package])
  holds match lower_program(packages: _packages, left_out: Set {}) {
    Ok(lowered) => well_formed(counted_program(lowered)),
    Err(_) => true,
  }

/// Whether a test's capability is std's `Files`: a test gets the real one, in the folder it runs in, where every other capability is a do-nothing mock (SPEC.md 13.1; the temporary folder is owed).
fn is_test_files(l: Lowering, type_: Expression) -> Bool {
  match head_key(type_) {
    Some(key) => key.module.package == "std"
      && name_of(index: l.index, key) == "Files",
    None => false,
  }
}

/// A test of the program's own package: its name after its module's, and its description.
pub type LoweredTest = { pub name: String, pub description: List[String] }

/// A program of tests, and the tests in the order of their positions.
pub type TestProgram = { pub program: Program, pub tests: List[LoweredTest] }

/// The tests of the last package whose names hold `filter`, as a program: given a test's position as its first argument, it runs that test and exits with 0. A failed `assert` panics, so the run ends with another code.
pub fn lower_tests(
  packages: List[Package],
  filter: String,
) -> Result[TestProgram, List[Problem]] {
  index := build_index(packages)
  nowhere := ModulePath { package: "", path: [] }
  mut own: List[Package] = []
  for package in packages {
    own = [package]
  }
  mut homes: List[Home] = []
  mut keys: List[Key] = []
  mut tests: List[LoweredTest] = []
  mut wanted_capabilities: List[List[Expression]] = []
  mut first: Option[Module] = None
  for package in own {
    for item in package.modules {
      if first is None {
        first = Some(item.module)
      }
      for definition in item.module.definitions {
        name := item.module.names.get(definition.id) or ""
        match definition.form {
          Test { parameters, .. } => {
            if name.contains(filter) {
              mut wanted: List[Expression] = []
              for parameter in parameters {
                mut wanted.push(parameter.type_)
              }
              mut wanted_capabilities.push(wanted)
              mut own_node := 0
              for parameter in parameters {
                own_node += size(ParameterNode(parameter))
              }
              mut homes.push(
                Home { module: item.path, top: definition, method: 0 },
              )
              mut keys.push(Key { module: item.path, id: definition.id })
              mut tests.push(
                LoweredTest {
                  name: join(parts: item.path.path, separator: ".")
                    + "."
                    + name,
                  description: item.module.docs.get(
                    NodeKey { definition: definition.id, node: own_node },
                  ) or [],
                },
              )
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
      return Err(
        [
          Problem {
            module: nowhere,
            position: 0,
            message: "backend: the package has no module",
          },
        ],
      )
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
    function: "",
    left_out: Set {},
    released: Dict {},
  }
  for name in ["retain", "release", "held_once", "owned_of"] {
    match core_key(index: l.index, module: "runtime", name) {
      Some(found) => {
        mut l.count_operations.insert(key: key_text(found), value: name)
      },
      None => {},
    }
  }
  mut routines: List[String] = []
  mut place := 0
  for home in homes {
    match keys.get(place) {
      Some(key) => mut routines.push(
        request_function(mut l, key, home, arguments: []),
      ),
      None => {},
    }
    place += 1
  }
  lower_pending(mut l)
  mut l.instance = "strata$entry"
  mut f := new_frame(name: "strata$entry", parameters: 0)
  given := foreign_call(
    mut l,
    mut f,
    symbol: "strata_test_number",
    arguments: [],
  )
  chosen := kept(mut f, value: given)
  mut position := 0
  for routine in routines {
    current := read_slot(mut f, slot: chosen)
    wanted := constant(b: mut f.builder, value: position)
    same := emit(
      b: mut f.builder,
      gives: Bit,
      operation: Compare { comparison: Equal, left: current, right: wanted },
    )
    here := new_block(mut f.builder)
    other := new_block(mut f.builder)
    end_block(
      b: mut f.builder,
      end: Branch { condition: same, then: here, otherwise: other },
      next: here,
    )
    mut mocks: List[Int] = []
    for asked in wanted_capabilities.get(position) or [] {
      if is_test_files(l, type_: asked) {
        mut mocks.push(capability_value(mut l, mut f, type_: asked))
      } else {
        mut mocks.push(constant(b: mut f.builder, value: mock_tag()))
      }
    }
    _ := word(
      b: mut f.builder,
      operation: CallNamed { function: routine, arguments: mocks },
    )
    end_block(b: mut f.builder, end: Jump { block: other }, next: other)
    position += 1
  }
  zero := constant(b: mut f.builder, value: 0)
  finish_frame(mut l, mut f, value: zero)
  return_frame(mut l, mut f)
  if l.problems.len() > 0 {
    return l.problems
  }
  TestProgram {
    program: Program {
      functions: l.routines,
      externs: l.foreign.values(),
      texts: l.texts,
      entry: "strata$entry",
    },
    tests,
  }
}
