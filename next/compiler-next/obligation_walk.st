//! The obligations of a stored definition (SPEC.md 8.1), each keyed by its node, with the encoder that states them: the definition is run on terms, each value a term, each fact named by its origin, each unknown by the node it stands for. A form the encoder does not read is an unknown of its node: nothing is assumed of it.
//! Call targets are read from the tree. Core's operations with a meaning of their own in the logic are found by the name core declares them with, as the backend finds them.

use tree.{
  Key, ModulePath, Definition, Expression, Pattern, Statement, Parameter, Contract, Target, Argument, TypeParameter,
  Function, Extern, Impl, Law, TypeDefinition, Value,
  Integer, Small, Local, Global, Call, Construct, RecordLiteral, Tuple, FieldAccess, TupleElement, Block, If, Match, Return,
  And, Or, Implies, Iff, Not, Is, It, Old, Break, Refinement, ListLiteral,
  Static, Mutable,
  Bind, Assign, While, For, Assert, Evaluate, Debug,
  Wildcard, Binding, LiteralPattern, NamedPattern, RecordPattern, TuplePattern,
  Requires, Ensures, Decreases,
}

use tree

use program.{Package}

use walk.{size, children, Node, ExpressionNode, PatternNode, StatementNode, ParameterNode, TypeParameterNode, ContractNode, ArmNode}

use lower_index.{PrimitiveEntry, TraitMethodEntry, entry_of, key_text, build_index, head_key, name_of}

use lower_types.{unrefined, type_arguments}

use lower_index

use lower_numbers.{IntegerKind, integer_kind}

use interim_hashes.{interim_stamp}

use hashes.{entry_hashes}

use sha256.{hexadecimal}

use smt_terms.{
  Sort, IntegerSort, BooleanSort, SequenceSort, DatatypeSort, Standing, Operator, Apply,
  empty_terms, unknown, integer, boolean, apply, datatype_named,
}

use smt_terms

use facts.{Fact, Obligation, Origin, CalleeContract, CalleeBody, TypeRefinement, PathNode, OwnCode, EncodingAxiom}

use obligations.{
  Stated, ObligationKind, CalleeRequires, EnsuresAtReturn, RefinementGiven, Asserted, InvariantOnEntry, InvariantAfterPass,
  LawHolds, IntegerInRange, DivisorNotZero, IndexInRange, PanicUnreachable, Terminates, RequiresCanBeMet,
}

use logic_sorts.{Logic, generic_name_start, find_logic_keys, sort_of, machine_integer, integer_range, whole_constructor, type_definition_of}

/// A function among a program's definitions: its module, the top-level definition that holds it, the function itself, and where it starts among the top's nodes.
pub type Placed = { pub module: ModulePath, pub top: Definition, pub function: Definition, pub start: Int }

/// What a walk keeps: the program's index and keys, each function's place, the terms, the obligations stated so far, the hashes found, and the definitions whose interface a proof relied on.
pub type Walk = {
  pub logic: Logic,
  pub places: Dict[String, Placed],
  pub stated: List[Stated],
  pub interface_hashes: Dict[String, String],
  pub code_hashes: Dict[String, String],
  /// What the definition being walked read of others, each with its hash: `contract:KEY`, `body:KEY`, `type:KEY`.
  pub depends: Dict[String, String],
  /// The code hash and the stamp of the definition walked last.
  pub code: String,
  pub stamp: String,
  pub ends_plainly: Dict[String, Bool],
  pub relied_on: List[String],
  pub first_of_definition: Int,
  pub made_unknowns: Int,
  pub gaps: Dict[Int, String],
  pub soft: Dict[Int, String],
  pub hashing: Bool,
  pub yes: Int,
  pub no: Int,
}

/// Where the facts of a frame come from.
type FrameOrigin =
  | OwnFrame
  | ContractFrame { callee: String }
  | BodyFrame { callee: String }
  | TypeFrame { refined: String }

/// One definition being run on terms: the term of each binder's node, the terms before the call (for `old`), `it`, the condition of reaching this point, the facts so far, the values returned so far with the condition of each, and how deep in callees' bodies the frame is.
type Frame = {
  module: ModulePath,
  name: String,
  prefix: String,
  env: Dict[Int, Int],
  before: Dict[Int, Int],
  subject: Int,
  guard: Int,
  facts: List[Fact],
  returned: List[(Int, Int)],
  emit: Bool,
  origin: FrameOrigin,
  stamp: String,
  code: String,
  own: Option[Placed],
  depth: Int,
}

/// The starts of a function's parts among its top's nodes: each parameter's type and node, the result type, each contract, the body.
type Layout = {
  parameter_types: List[Int],
  parameters: List[Int],
  result: Int,
  contracts: List[Int],
  body: Int,
}

/// The parts of a function, an extern or a law that the walk reads alike.
type Signature = {
  type_parameters: List[TypeParameter],
  parameters: List[Parameter],
  result: Option[Expression],
  contracts: List[Contract],
  body: Option[Expression],
}

/// A walk over a program's packages, with no obligation yet. Without `hashing` every hash is zeros: for a run that keeps no verdict.
pub fn start_walk(_packages: List[Package], _hashing: Bool) -> Walk {
  index := build_index(_packages)
  mut terms := empty_terms()
  yes := boolean(mut terms, true)
  no := boolean(mut terms, false)
  mut places: Dict[String, Placed] = Dict {}
  for package in _packages {
    for item in package.modules {
      for top in item.module.definitions {
        place_functions(mut places, item.path, top)
      }
    }
  }
  Walk {
    logic: Logic {
      index,
      keys: find_logic_keys(index),
      terms,
      range_name: generic_name_start(index, "collections", "Range"),
      range_inclusive_name: generic_name_start(index, "collections", "RangeInclusive"),
      touched: Dict {},
    },
    places,
    stated: [],
    interface_hashes: Dict {},
    code_hashes: Dict {},
    depends: Dict {},
    code: no_hash(),
    stamp: no_hash(),
    ends_plainly: Dict {},
    relied_on: [],
    first_of_definition: 0,
    made_unknowns: 0,
    gaps: Dict {},
    soft: Dict {},
    hashing: _hashing,
    yes,
    no,
  }
}

/// Records where each function of a top-level definition is: the definition itself, or each method of an impl.
fn place_functions(mut _places: Dict[String, Placed], _module: ModulePath, _top: Definition) {
  match _top.form {
    Function { .. } => mut _places.insert(key_text(Key { module: _module, id: _top.id }), Placed { module: _module, top: _top, function: _top, start: 0 }),
    Extern { .. } => mut _places.insert(key_text(Key { module: _module, id: _top.id }), Placed { module: _module, top: _top, function: _top, start: 0 }),
    Law { .. } => mut _places.insert(key_text(Key { module: _module, id: _top.id }), Placed { module: _module, top: _top, function: _top, start: 0 }),
    Impl { type_parameters, _trait: implemented, target, models, methods, .. } => {
      mut next := 0
      for type_parameter in type_parameters {
        next += size(TypeParameterNode(type_parameter))
      }
      match implemented {
        Some(named) => {
          next += size(ExpressionNode(named))
        },
        None => (),
      }
      next += size(ExpressionNode(target))
      for given in models {
        next += size(ExpressionNode(given.value))
      }
      mut bodies := 0
      for method in methods {
        mut _places.insert(key_text(Key { module: _module, id: method.id }), Placed { module: _module, top: _top, function: method, start: next })
        next += interface_size(method)
      }
    },
    _ => (),
  }
}

/// The parts of a function, an extern or a law.
fn signature_of(_definition: Definition) -> Option[Signature] {
  match _definition.form {
    Function { type_parameters, parameters, result, contracts, body } => Some(Signature { type_parameters, parameters, result: Some(result), contracts, body }),
    Extern { parameters, result, contracts, .. } => Some(Signature { type_parameters: [], parameters, result: Some(result), contracts, body: None }),
    Law { type_parameters, parameters, _requires: required, _holds: held, .. } => {
      mut contracts: List[Contract] = []
      match required {
        Some(condition) => mut contracts.push(Contract { _assumed: false, form: Requires { condition } }),
        None => (),
      }
      Some(Signature { type_parameters, parameters, result: None, contracts, body: Some(held) })
    },
    _ => None,
  }
}

/// A type under the refinements at its top, whose claims the encoder takes whole: the base of a refinement written in place or named.
fn below_top(_walk: Walk, _type: Expression) -> Expression {
  match _type.form {
    Refinement { base, .. } => below_top(_walk, base),
    Global { key } => match type_definition_of(_walk.logic.index, key) {
      Some(definition) => match definition.form {
        TypeDefinition { value, .. } => match value.form {
          Refinement { base, .. } => below_top(_walk, base),
          _ => _type,
        },
        _ => _type,
      },
      None => _type,
    },
    _ => _type,
  }
}

/// Whether a type has a part that is refined or a machine integer below its top: a field, an element, a member. The encoder states such a part's range or refinement only where the code reads the part, so a counterexample may give it a value its type has not.
fn holds_refined_parts(_walk: Walk, _node: Node, mut _seen: List[String]) -> Bool {
  match _node {
    ExpressionNode(expression) => match expression.form {
      Refinement { .. } => return true,
      Global { key } => {
        name := key_text(key)
        if !_seen.contains(name) {
          mut _seen.push(name)
          match type_definition_of(_walk.logic.index, key) {
            Some(definition) => match definition.form {
              TypeDefinition { value, .. } => {
                shape := below_top(_walk, value)
                parts := match shape.form {
                  tree.RecordType { .. } => true,
                  tree.SumType { .. } => true,
                  tree.TupleType { .. } => true,
                  _ => false,
                }
                if parts {
                  for child in children(ExpressionNode(shape)) {
                    if part_is_refined(_walk, child, mut _seen) {
                      return true
                    }
                  }
                }
              },
              _ => (),
            },
            None => (),
          }
        }
      },
      _ => (),
    },
    _ => (),
  }
  for child in children(_node) {
    if part_is_refined(_walk, child, mut _seen) {
      return true
    }
  }
  false
}

/// Whether a part of a type is refined or sized itself, or has such a part.
fn part_is_refined(_walk: Walk, _node: Node, mut _seen: List[String]) -> Bool {
  match _node {
    ExpressionNode(expression) => match expression.form {
      Global { key } => if machine_integer(_walk.logic.index, key) is Some(_) {
        return true
      } else {
        match type_definition_of(_walk.logic.index, key) {
          Some(definition) => match definition.form {
            TypeDefinition { value, .. } => if value.form is (Refinement { .. }) {
              return true
            },
            _ => (),
          },
          None => (),
        }
      },
      _ => (),
    },
    _ => (),
  }
  holds_refined_parts(_walk, _node, mut _seen)
}

/// A parameter's type as the logic reads it: `Self` in an impl's method is the impl's target.
fn own_type(_placed: Placed, _type: Expression) -> Expression {
  match _type.form {
    tree.SelfType => match _placed.top.form {
      Impl { target, .. } => target,
      _ => _type,
    },
    _ => _type,
  }
}

/// The number of nodes of a function's interface: its own node and everything but its body.
fn interface_size(_definition: Definition) -> Int {
  match signature_of(_definition) {
    Some(signature) => {
      mut count := 1
      for type_parameter in signature.type_parameters {
        count += size(TypeParameterNode(type_parameter))
      }
      for parameter in signature.parameters {
        count += size(ParameterNode(parameter))
      }
      match signature.result {
        Some(result) => {
          count += size(ExpressionNode(result))
        },
        None => (),
      }
      for contract in signature.contracts {
        count += size(ContractNode(contract))
      }
      count
    },
    None => 1,
  }
}

/// The number of nodes of a top-level definition's interface, its bodies left out.
fn top_interface_size(_top: Definition) -> Int {
  match _top.form {
    Impl { type_parameters, _trait: implemented, target, models, methods, .. } => {
      mut count := 1
      for type_parameter in type_parameters {
        count += size(TypeParameterNode(type_parameter))
      }
      match implemented {
        Some(named) => {
          count += size(ExpressionNode(named))
        },
        None => (),
      }
      count += size(ExpressionNode(target))
      for given in models {
        count += size(ExpressionNode(given.value))
      }
      for method in methods {
        count += interface_size(method)
      }
      count
    },
    Law { _requires: required, _holds: held, .. } => interface_size(_top),
    _ => interface_size(_top),
  }
}

/// Where a placed function's parts start. A law's statement is its body; an impl's bodies follow its interface in the order of its methods.
fn layout_of(_placed: Placed) -> Layout {
  signature := signature_of(_placed.function) or {
    return Layout { parameter_types: [], parameters: [], result: -1, contracts: [], body: -1 }
  }
  mut next := _placed.start
  for type_parameter in signature.type_parameters {
    next += size(TypeParameterNode(type_parameter))
  }
  mut parameter_types: List[Int] = []
  mut parameters: List[Int] = []
  for parameter in signature.parameters {
    mut parameter_types.push(next)
    next += size(ParameterNode(parameter))
    mut parameters.push(next - 1)
  }
  mut result := -1
  match signature.result {
    Some(declared) => {
      result = next
      next += size(ExpressionNode(declared))
    },
    None => (),
  }
  mut contracts: List[Int] = []
  for contract in signature.contracts {
    mut contracts.push(next)
    next += size(ContractNode(contract))
  }
  mut body := -1
  match _placed.function.form {
    Law { .. } => {
      body = next
    },
    _ => {
      mut after := top_interface_size(_placed.top)
      match _placed.top.form {
        Impl { methods, .. } => {
          for method in methods {
            if method.id == _placed.function.id {
              body = after
            }
            match signature_of(method) {
              Some(other) => match other.body {
                Some(expression) => {
                  after += size(ExpressionNode(expression))
                },
                None => (),
              },
              None => (),
            }
          }
        },
        _ => {
          body = after
        },
      }
    },
  }
  Layout { parameter_types, parameters, result, contracts, body }
}

/// The node of an expression that starts at `start`.
fn node_at(_expression: Expression, _start: Int) -> Int {
  if _start < 0 { -1 } else { _start + size(ExpressionNode(_expression)) - 1 }
}

/// A frame's origin for a fact made at a node.
fn origin_at(_frame: Frame, _node: Int) -> Origin {
  match _frame.origin {
    OwnFrame => OwnCode { node: _node },
    ContractFrame { callee } => CalleeContract { callee },
    BodyFrame { callee } => CalleeBody { callee },
    TypeFrame { refined } => TypeRefinement { refined },
  }
}

/// The sort of a term.
fn sort_at(_walk: Walk, _term: Int) -> Sort {
  if smt_terms.has_term(_walk.logic.terms, _term) { _walk.logic.terms.nodes[_term].sort } else { BooleanSort }
}

/// An unknown that stands for a node's part in a frame. Each but a parameter and a loop's item in the definition's own code is recorded with what it leaves out, so a refutation that rests on it is no counterexample. A parameter's is named by its node alone. Any other also takes its place among the unknowns made for the definition: one node read in two states gives two unknowns, so nothing is assumed equal across a change.
fn fresh(mut _walk: Walk, _frame: Frame, _node: Int, _role: String, _sort: Sort) -> Int {
  mut role := _frame.prefix + _role
  if _role != "parameter" {
    mut _walk.made_unknowns = _walk.made_unknowns + 1
    role = f"{role} #{_walk.made_unknowns}"
  }
  standing := Standing { definition: _frame.name, node: if _node < 0 { 0 } else { _node }, role }
  term := match unknown(mut _walk.logic.terms, standing, _sort) {
    Ok(found) => found,
    Err(_) => _walk.yes,
  }
  of_an_item := _role == "item" || _role == "more items" || _role == "item place"
  of_a_loop := of_an_item || _role.starts_with("in pass") || _role.starts_with("after the loop") || _role == "left the loop"
  if _role == "parameter" || (of_an_item && _frame.depth == 0) {
    return term
  }
  doubt := if of_a_loop && _frame.depth == 0 {
    "the state of a loop: an invariant is missing"
  } else if of_a_loop {
    "a loop in a callee's body"
  } else if _role.starts_with("call of ") {
    f"the {_role}, known by its contract alone"
  } else if _role.starts_with("result of ") {
    f"the {_role}, known by its contract alone"
  } else if _role == "call" {
    "a call of a function value"
  } else if _role.starts_with("after ") {
    "a `mut` argument after a call"
  } else {
    f"a form the encoder does not read ({_role})"
  }
  mut _walk.gaps.insert(term, doubt)
  term
}

/// The unknown of an expression the encoder does not read.
fn unread(mut _walk: Walk, _frame: Frame, _expression: Expression, _node: Int, _role: String) -> Int {
  result_unknown(mut _walk, _frame, _expression, _node, _role)
}

/// The unknown of an expression's value, of its type's sort: what a call the proof knows by its contract gives.
fn result_unknown(mut _walk: Walk, _frame: Frame, _expression: Expression, _node: Int, _role: String) -> Int {
  sort := match _expression._type {
    Some(declared) => sort_of(mut _walk.logic, declared),
    None => BooleanSort,
  }
  fresh(mut _walk, _frame, _node, _role, sort)
}

/// An operator applied, or the unknown of its node when its sorts don't fit.
fn made(mut _walk: Walk, _frame: Frame, _operator: Operator, _arguments: List[Int], _expression: Expression, _node: Int) -> Int {
  match apply(mut _walk.logic.terms, _operator, _arguments) {
    Ok(term) => term,
    Err(_) => unread(mut _walk, _frame, _expression, _node, "value"),
  }
}

/// `left && right`, with the constants folded.
fn both(mut _walk: Walk, _left: Int, _right: Int) -> Int {
  if _left == _walk.yes || _left == _right {
    return _right
  }
  if _right == _walk.yes {
    return _left
  }
  if _left == _walk.no || _right == _walk.no {
    return _walk.no
  }
  apply(mut _walk.logic.terms, smt_terms.And, [_left, _right]) except _walk.no
}

/// `left || right`, with the constants folded.
fn either(mut _walk: Walk, _left: Int, _right: Int) -> Int {
  if _left == _walk.no || _left == _right {
    return _right
  }
  if _right == _walk.no {
    return _left
  }
  if _left == _walk.yes || _right == _walk.yes {
    return _walk.yes
  }
  apply(mut _walk.logic.terms, smt_terms.Or, [_left, _right]) except _walk.yes
}

/// `!term`, with the constants folded.
fn negation(mut _walk: Walk, _term: Int) -> Int {
  if _term == _walk.yes {
    return _walk.no
  }
  if _term == _walk.no {
    return _walk.yes
  }
  apply(mut _walk.logic.terms, smt_terms.Not, [_term]) except _walk.no
}

/// The value that is `then` where `condition` holds and `otherwise` elsewhere.
fn chosen(mut _walk: Walk, _frame: Frame, _condition: Int, _then: Int, _otherwise: Int, _node: Int) -> Int {
  if _then == _otherwise || _condition == _walk.yes {
    return _then
  }
  if _condition == _walk.no {
    return _otherwise
  }
  match apply(mut _walk.logic.terms, smt_terms.IfThenElse, [_condition, _then, _otherwise]) {
    Ok(term) => term,
    Err(_) => {
      sort := sort_at(_walk, _then)
      fresh(mut _walk, _frame, _node, "choice", sort)
    },
  }
}

/// Adds a fact that holds where the frame's guard does.
fn take_fact(mut _walk: Walk, mut _frame: Frame, _origin: Origin, _stamp: String, _term: Int) {
  if _term == _walk.yes || sort_at(_walk, _term) != BooleanSort {
    return
  }
  guarded := if _frame.guard == _walk.yes {
    _term
  } else {
    apply(mut _walk.logic.terms, smt_terms.Implies, [_frame.guard, _term]) except _walk.yes
  }
  mut _frame.facts.push(Fact { origin: _origin, stamp: _stamp, term: guarded })
}

/// States an obligation at a node: the goal under the frame's facts and guard. A frame that is a callee's states none.
fn oblige(mut _walk: Walk, _frame: Frame, _kind: ObligationKind, _node: Int, _goal: Int, _blocked: Option[String]) {
  if !_frame.emit || _frame.guard == _walk.no {
    return
  }
  mut held := _frame.facts
  if _frame.guard != _walk.yes {
    mut held.push(Fact { origin: PathNode { node: _node }, stamp: _frame.code, term: _frame.guard })
  }
  at := if _node < 0 { 0 } else { _node }
  mut part := 0
  for earlier in _walk.stated.drop(_walk.first_of_definition) {
    if earlier.obligation.node == at {
      part += 1
    }
  }
  mut _walk.stated.push(Stated {
    kind: _kind,
    obligation: Obligation { definition: _frame.name, code_hash: _frame.code, stamp: _frame.stamp, node: at, part, facts: held, goal: _goal },
    blocked: if sort_at(_walk, _goal) == BooleanSort { _blocked } else { Some("the condition is no Boolean term") },
  })
}

/// States an obligation whose goal is `true` or `false`.
fn oblige_constant(mut _walk: Walk, _frame: Frame, _kind: ObligationKind, _node: Int, _holds: Bool, _blocked: Option[String]) {
  goal := if _holds { _walk.yes } else { _walk.no }
  oblige(mut _walk, _frame, _kind, _node, goal, _blocked)
}

/// Why an obligation with a written proof is not stated to the ladder (SPEC.md 8.2): its proof goes to the kernel alone.
pub fn kernel_reason() -> String {
  "its written proof goes to the kernel"
}

/// Whether a body is `?primitive`: the backend gives the function's code, and a proof knows it by its contracts.
fn is_primitive(_body: Expression) -> Bool {
  match _body.form {
    tree.Hole { .. } => true,
    Block { statements, result } => statements.len() == 0 && is_primitive(result),
    _ => false,
  }
}

/// The hash of a run that keeps no verdict.
fn no_hash() -> String {
  "00000000000000000000000000000000"
}

/// The two hashes of a top-level definition (SPEC.md 4.7), as hex, found once: its interface hash and its code hash.
fn hashes_of(mut _walk: Walk, _module: ModulePath, _top: Definition) -> (String, String) {
  key := key_text(Key { module: _module, id: _top.id })
  match (_walk.interface_hashes.get(key), _walk.code_hashes.get(key)) {
    (Some(interface), Some(code)) => (interface, code),
    _ => {
      found := entry_hashes(_module, _top)
      interface := hexadecimal(found.interface_hash)
      code := hexadecimal(found.code_hash)
      mut _walk.interface_hashes.insert(key, interface)
      mut _walk.code_hashes.insert(key, code)
      (interface, code)
    },
  }
}

/// The code hash of the definition that holds a placed function.
pub fn code_hash_of(mut _walk: Walk, _placed: Placed) -> String {
  hashes_of(mut _walk, _placed.module, _placed.top).1
}

/// The hash a thing a proof read has now: a callee's interface hash for `contract:KEY`, its code hash for `body:KEY`, a type definition's code hash for `type:KEY`. A text no hash equals when the thing is gone.
pub fn current_hash(mut _walk: Walk, _origin: String) -> String {
  if _origin.starts_with("contract:") {
    match _walk.places.get(_origin.slice(9, _origin.byte_len())) {
      Some(placed) => hashes_of(mut _walk, placed.module, placed.top).0,
      None => no_hash(),
    }
  } else if _origin.starts_with("body:") {
    match _walk.places.get(_origin.slice(5, _origin.byte_len())) {
      Some(placed) => hashes_of(mut _walk, placed.module, placed.top).1,
      None => "gone",
    }
  } else if _origin.starts_with("type:") {
    match _walk.logic.index.entries.get(_origin.slice(5, _origin.byte_len())) {
      Some(lower_index.TypeEntry { module, definition, .. }) => hashes_of(mut _walk, module, definition).1,
      _ => "gone",
    }
  } else {
    "gone"
  }
}

/// The interface hash of a callee, as hex; the callee's contract becomes something the definition being walked depends on.
fn interface_stamp(mut _walk: Walk, _key: String) -> String {
  text := match _walk.places.get(_key) {
    Some(placed) => if _walk.hashing { hashes_of(mut _walk, placed.module, placed.top).0 } else { no_hash() },
    None => no_hash(),
  }
  mut _walk.depends.insert("contract:" + _key, text)
  if !_walk.relied_on.contains(_key) {
    mut _walk.relied_on.push(_key)
  }
  text
}

/// A frame for reading part of another definition at a call or a type: no binder yet, the caller's guard, no obligation stated.
fn frame_for(_caller: Frame, _module: ModulePath, _name: String, _origin: FrameOrigin, _stamp: String, _at: Int) -> Frame {
  Frame {
    module: _module,
    name: _caller.name,
    prefix: f"{_caller.prefix}at {_at}: ",
    env: Dict {},
    before: Dict {},
    subject: -1,
    guard: _caller.guard,
    facts: [],
    returned: [],
    emit: false,
    origin: _origin,
    stamp: _stamp,
    code: _caller.code,
    own: None,
    depth: _caller.depth + 1,
  }
}

/// What a type says of a value: a machine integer's range, a named refinement's predicate, and a refinement written in place when its start is known. Each as a term with the origin it would have as a fact and whether it is a range.
fn type_claims(mut _walk: Walk, mut _frame: Frame, _type: Expression, _start: Int, _value: Int) -> List[(Origin, Int, Bool)] {
  mut claims: List[(Origin, Int, Bool)] = []
  match _type.form {
    Refinement { base, predicate } => {
      claims = type_claims(mut _walk, mut _frame, base, _start, _value)
      if _start >= 0 {
        kept := _frame.subject
        mut _frame.subject = _value
        term := eval(mut _walk, mut _frame, predicate, _start + size(ExpressionNode(base)))
        mut _frame.subject = kept
        mut claims.push((origin_at(_frame, node_at(_type, _start)), term, false))
      }
    },
    Global { key } => {
      match machine_integer(_walk.logic.index, key) {
        Some(kind) => {
          (least, most) := integer_range(kind)
          low := integer(mut _walk.logic.terms, least)
          high := integer(mut _walk.logic.terms, most)
          above := apply(mut _walk.logic.terms, smt_terms.LessEqual, [low, _value]) except _walk.yes
          below := apply(mut _walk.logic.terms, smt_terms.LessEqual, [_value, high]) except _walk.yes
          mut claims.push((EncodingAxiom { axiom: "range of " + key_text(key) }, both(mut _walk, above, below), true))
        },
        None => match type_definition_of(_walk.logic.index, key) {
          Some(definition) => match definition.form {
            TypeDefinition { type_parameters, value, .. } => match value.form {
              Refinement { .. } => {
                mut start := 0
                for type_parameter in type_parameters {
                  start += size(TypeParameterNode(type_parameter))
                }
                name := key_text(key)
                stamp := interface_stamp(mut _walk, name)
                mut inner := frame_for(_frame, key.module, name, TypeFrame { refined: name }, stamp, 0)
                for claim in type_claims(mut _walk, mut inner, value, start, _value) {
                  mut claims.push((if claim.2 { claim.0 } else { TypeRefinement { refined: name } }, claim.1, claim.2))
                }
              },
              _ => (),
            },
            _ => (),
          },
          None => (),
        },
      }
    },
    _ => (),
  }
  claims
}

/// Takes what a type says of a value as facts.
fn take_type_facts(mut _walk: Walk, mut _frame: Frame, _type: Expression, _start: Int, _value: Int) {
  for claim in type_claims(mut _walk, mut _frame, _type, _start, _value) {
    stamp := _frame.stamp
    take_fact(mut _walk, mut _frame, claim.0, stamp, claim.1)
  }
}

/// States what a type says of a value as obligations at a node.
fn oblige_type(mut _walk: Walk, _frame: Frame, _reader: Frame, _type: Expression, _start: Int, _value: Int, _node: Int) {
  mut reader := _reader
  for claim in type_claims(mut _walk, mut reader, _type, _start, _value) {
    kind := if claim.2 {
      IntegerInRange
    } else {
      RefinementGiven { refined: match claim.0 {
        TypeRefinement { refined } => refined,
        _ => "written in place",
      } }
    }
    oblige(mut _walk, _frame, kind, _node, claim.1, None)
  }
}

/// The datatype a term's sort names, when it names one.
fn datatype_at(_walk: Walk, _term: Int) -> Option[String] {
  match sort_at(_walk, _term) {
    DatatypeSort { name } => Some(name),
    _ => None,
  }
}

/// Whether a datatype has a constructor of a name.
fn has_constructor(_walk: Walk, _datatype: String, _constructor: String) -> Bool {
  match datatype_named(_walk.logic.terms, _datatype) {
    Some(declaration) => declaration.constructors.any(constructor -> constructor.name == _constructor),
    None => false,
  }
}

/// The constructor a key names among a datatype's: a member declared in the sum, or a type declared elsewhere that the sum lists.
fn constructor_of(_walk: Walk, _datatype: String, _named: Key) -> Option[String] {
  if has_constructor(_walk, _datatype, f"{_named.id}") {
    return Some(f"{_named.id}")
  }
  elsewhere := "is " + key_text(_named)
  if has_constructor(_walk, _datatype, elsewhere) {
    return Some(elsewhere)
  }
  if has_constructor(_walk, _datatype, whole_constructor()) {
    return Some(whole_constructor())
  }
  None
}

/// Whether a value matches a pattern, as a term; each binding's node gets its value. A pattern the encoder does not read is an unknown condition.
fn matches(mut _walk: Walk, mut _frame: Frame, _pattern: Pattern, _start: Int, _value: Int) -> Int {
  node := if _start < 0 { -1 } else { _start + size(PatternNode(_pattern)) - 1 }
  match _pattern.form {
    Wildcard => _walk.yes,
    Binding { .. } => {
      if node >= 0 {
        mut _frame.env.insert(node, _value)
      }
      match _pattern._type {
        Some(declared) => take_type_facts(mut _walk, mut _frame, declared, -1, _value),
        None => (),
      }
      _walk.yes
    },
    LiteralPattern { value } => {
      literal := eval(mut _walk, mut _frame, value, _start)
      apply(mut _walk.logic.terms, smt_terms.Equal, [_value, literal]) except fresh(mut _walk, _frame, node, "matches", BooleanSort)
    },
    NamedPattern { named, inner } => {
      datatype := datatype_at(_walk, _value) or {
        return fresh(mut _walk, _frame, node, "matches", BooleanSort)
      }
      constructor := constructor_of(_walk, datatype, named) or {
        return fresh(mut _walk, _frame, node, "matches", BooleanSort)
      }
      is_made := apply(mut _walk.logic.terms, smt_terms.IsConstructor { datatype, constructor }, [_value]) except _walk.yes
      rest := match inner.form {
        RecordPattern { .. } => parts_match(mut _walk, mut _frame, inner, _start, _value, datatype, constructor),
        TuplePattern { .. } => parts_match(mut _walk, mut _frame, inner, _start, _value, datatype, constructor),
        Wildcard => _walk.yes,
        _ => match apply(mut _walk.logic.terms, smt_terms.FieldOf { datatype, constructor, field: "0" }, [_value]) {
          Ok(payload) => matches(mut _walk, mut _frame, inner, _start, payload),
          Err(_) => matches(mut _walk, mut _frame, inner, _start, _value),
        },
      }
      both(mut _walk, is_made, rest)
    },
    RecordPattern { .. } => match datatype_at(_walk, _value) {
      Some(datatype) => parts_match(mut _walk, mut _frame, _pattern, _start, _value, datatype, whole_constructor()),
      None => fresh(mut _walk, _frame, node, "matches", BooleanSort),
    },
    TuplePattern { .. } => match datatype_at(_walk, _value) {
      Some(datatype) => parts_match(mut _walk, mut _frame, _pattern, _start, _value, datatype, whole_constructor()),
      None => fresh(mut _walk, _frame, node, "matches", BooleanSort),
    },
    _ => fresh(mut _walk, _frame, node, "matches", BooleanSort),
  }
}

/// Whether the fields of a constructed value match the parts of a record or a tuple pattern.
fn parts_match(mut _walk: Walk, mut _frame: Frame, _pattern: Pattern, _start: Int, _value: Int, _datatype: String, _constructor: String) -> Int {
  mut condition := _walk.yes
  mut next := _start
  match _pattern.form {
    RecordPattern { fields, .. } => {
      for part in fields {
        field := apply(mut _walk.logic.terms, smt_terms.FieldOf { datatype: _datatype, constructor: _constructor, field: f"{part.field.id}" }, [_value]) except fresh(mut _walk, _frame, next, "field", BooleanSort)
        matched := matches(mut _walk, mut _frame, part.pattern, next, field)
        condition = both(mut _walk, condition, matched)
        if next >= 0 {
          next += size(PatternNode(part.pattern))
        }
      }
    },
    TuplePattern { elements } => {
      mut place := 0
      for element in elements {
        field := apply(mut _walk.logic.terms, smt_terms.FieldOf { datatype: _datatype, constructor: _constructor, field: f"{place}" }, [_value]) except fresh(mut _walk, _frame, next, "field", BooleanSort)
        matched := matches(mut _walk, mut _frame, element, next, field)
        condition = both(mut _walk, condition, matched)
        if next >= 0 {
          next += size(PatternNode(element))
        }
        place += 1
      }
    },
    _ => (),
  }
  condition
}

/// The terms of two environments joined: where they differ, the first's where `condition` holds.
fn joined(mut _walk: Walk, _frame: Frame, _condition: Int, _then: Dict[Int, Int], _otherwise: Dict[Int, Int], _node: Int) -> Dict[Int, Int] {
  mut result := _otherwise
  for entry in _then.items() {
    (binder, value) := entry
    match _otherwise.get(binder) {
      Some(other) => if other != value {
        mut result.insert(binder, chosen(mut _walk, _frame, _condition, value, other, _node))
      },
      None => mut result.insert(binder, value),
    }
  }
  result
}

/// The local a place starts at: `xs` for `xs[i].f`.
fn root_local(_place: Expression) -> Option[Int] {
  match _place.form {
    Local { binder } => Some(binder),
    FieldAccess { record, .. } => root_local(record),
    TupleElement { tuple, .. } => root_local(tuple),
    Call { arguments, .. } => match arguments.first() {
      Some(first) => root_local(first.value),
      None => None,
    },
    _ => None,
  }
}

/// The mode of a callee's parameter.
fn takes_mutably(_walk: Walk, _target: Target, _parameter: Key) -> Bool {
  match _target {
    Static { definition, .. } => match _walk.places.get(key_text(definition)) {
      Some(placed) => match signature_of(placed.function) {
        Some(signature) => signature.parameters.any(parameter -> parameter.id == Some(_parameter.id) && parameter.mode == Mutable),
        None => true,
      },
      None => true,
    },
    _ => true,
  }
}

/// Adds the locals that the nodes at and below `node` may change: assigned ones, and those passed to a `mut` parameter.
fn changed_locals(_walk: Walk, _node: Node, mut _found: List[Int]) {
  match _node {
    StatementNode(statement) => match statement {
      Assign { place, .. } => match root_local(place) {
        Some(binder) => if !_found.contains(binder) {
          mut _found.push(binder)
        },
        None => (),
      },
      _ => (),
    },
    ExpressionNode(expression) => match expression.form {
      Call { target, arguments } => {
        for argument in arguments {
          if takes_mutably(_walk, target, argument.parameter) {
            match root_local(argument.value) {
              Some(binder) => if !_found.contains(binder) {
                mut _found.push(binder)
              },
              None => (),
            }
          }
        }
      },
      _ => (),
    },
    _ => (),
  }
  for child in children(_node) {
    changed_locals(_walk, child, mut _found)
  }
}

/// Whether a loop's body leaves the loop by `break`.
fn breaks(_node: Node) -> Bool {
  match _node {
    ExpressionNode(expression) => match expression.form {
      Break { .. } => true,
      _ => children(_node).any(child -> breaks(child)),
    },
    StatementNode(statement) => match statement {
      While { .. } => false,
      For { .. } => false,
      _ => children(_node).any(child -> breaks(child)),
    },
    _ => children(_node).any(child -> breaks(child)),
  }
}

/// Whether the nodes at and below `node` hold a loop or a call of `key`.
fn loops_or_calls(_node: Node, _key: String) -> Bool {
  match _node {
    StatementNode(statement) => match statement {
      While { .. } => true,
      _ => children(_node).any(child -> loops_or_calls(child, _key)),
    },
    ExpressionNode(expression) => match expression.form {
      Call { target, .. } => match target {
        Static { definition, .. } => key_text(definition) == _key || children(_node).any(child -> loops_or_calls(child, _key)),
        _ => children(_node).any(child -> loops_or_calls(child, _key)),
      },
      _ => children(_node).any(child -> loops_or_calls(child, _key)),
    },
    _ => children(_node).any(child -> loops_or_calls(child, _key)),
  }
}

/// Adds the functions the nodes at and below `node` call.
fn called(_node: Node, mut _found: List[String]) {
  match _node {
    ExpressionNode(expression) => match expression.form {
      Call { target, .. } => match target {
        Static { definition, .. } => if !_found.contains(key_text(definition)) {
          mut _found.push(key_text(definition))
        },
        _ => (),
      },
      _ => (),
    },
    _ => (),
  }
  for child in children(_node) {
    called(child, mut _found)
  }
}

/// Whether a function ends with no proof needed: its body has no loop, and it calls only functions that end so, never one that is being asked about (itself, or one that calls back). The first rung of termination (SPEC.md 8.3): a body is read in a proof only once this, or a proof, says it ends.
fn ends_plainly(mut _walk: Walk, _key: String, mut _asking: List[String]) -> Bool {
  match _walk.ends_plainly.get(_key) {
    Some(known) => return known,
    None => (),
  }
  if _asking.contains(_key) {
    return false
  }
  placed := _walk.places.get(_key) or {
    return true
  }
  body := match signature_of(placed.function) {
    Some(signature) => signature.body or {
      return true
    },
    None => return true,
  }
  mut _asking.push(_key)
  mut ends := !loops_or_calls(ExpressionNode(body), _key)
  if ends {
    mut callees: List[String] = []
    called(ExpressionNode(body), mut callees)
    for callee in callees {
      if ends && !ends_plainly(mut _walk, callee, mut _asking) {
        ends = false
      }
    }
  }
  mut _walk.ends_plainly.insert(_key, ends)
  ends
}

/// What core's primitive of a name is in the logic, for integer operands: the operator, and whether a zero divisor must be ruled out.
fn integer_operator(_name: String) -> Option[(Operator, Bool)] {
  parts := _name.split(".")
  if parts.len() != 3 {
    return None
  }
  kind := parts[1]
  if kind != "Int" && integer_kind(kind) is None {
    return None
  }
  method := parts[2]
  if method == "add" {
    Some((smt_terms.Add, false))
  } else if method == "sub" {
    Some((smt_terms.Subtract, false))
  } else if method == "mul" {
    Some((smt_terms.Multiply, false))
  } else if method == "div" {
    Some((smt_terms.Divide, true))
  } else if method == "rem" {
    Some((smt_terms.Modulo, true))
  } else if method == "neg" {
    Some((smt_terms.Negate, false))
  } else if method == "lt" {
    Some((smt_terms.Less, false))
  } else if method == "le" {
    Some((smt_terms.LessEqual, false))
  } else if method == "gt" {
    Some((smt_terms.Greater, false))
  } else if method == "ge" {
    Some((smt_terms.GreaterEqual, false))
  } else if method == "eq" {
    Some((smt_terms.Equal, false))
  } else {
    None
  }
}

/// Whether a call is written as `==`: its target is a method `eq` of core's `Eq`.
fn written_as_equal(_walk: Walk, _target: Target) -> Bool {
  match _target {
    Static { definition, written_as } => {
      in_core := definition.module.package == "core"
      match written_as {
        Some(method) => match entry_of(_walk.logic.index, method) {
          Some(TraitMethodEntry { implemented, name, .. }) => in_core && name == "eq" && Some(implemented) == _walk.logic.keys.eq_trait,
          _ => false,
        },
        None => false,
      }
    },
    _ => false,
  }
}

/// A call's value, with the obligations it carries and the facts it gives.
fn eval_call(mut _walk: Walk, mut _frame: Frame, _expression: Expression, _start: Int, _target: Target, _arguments: List[Argument]) -> Int {
  node := node_at(_expression, _start)
  mut next := _start
  match _target {
    Value { function } => {
      _ := eval(mut _walk, mut _frame, function, next)
      if next >= 0 {
        next += size(ExpressionNode(function))
      }
    },
    _ => (),
  }
  mut values: List[Int] = []
  for argument in _arguments {
    mut values.push(eval(mut _walk, mut _frame, argument.value, next))
    if next >= 0 {
      next += size(ExpressionNode(argument.value))
    }
  }
  definition := match _target {
    Static { definition: called_key, .. } => called_key,
    _ => {
      havoc_arguments(mut _walk, mut _frame, _target, _arguments, node, false)
      result := unread(mut _walk, _frame, _expression, node, "call")
      match _expression._type {
        Some(declared) => take_type_facts(mut _walk, mut _frame, declared, -1, result),
        None => (),
      }
      return result
    },
  }
  name := key_text(definition)
  call_role := "call of " + name_of(_walk.logic.index, definition)
  match entry_of(_walk.logic.index, definition) {
    Some(PrimitiveEntry { name: primitive }) => {
      match integer_operator(primitive) {
        Some(found) => {
          (operator, divides) := found
          if values.all(value -> sort_at(_walk, value) == IntegerSort) {
            if divides && values.len() == 2 {
              zero := integer(mut _walk.logic.terms, 0)
              nonzero := apply(mut _walk.logic.terms, smt_terms.Distinct, [values[1], zero]) except _walk.yes
              oblige(mut _walk, _frame, DivisorNotZero, node, nonzero, None)
            }
            result := made(mut _walk, _frame, operator, values, _expression, node)
            match _expression._type {
              Some(declared) => oblige_type(mut _walk, _frame, _frame, declared, -1, result, node),
              None => (),
            }
            return result
          }
        },
        None => (),
      }
      if (primitive == "word_of" || primitive == "value_of") && values.len() == 1 {
        match (machine_integer_of(_walk, _arguments[0].value), machine_integer_of(_walk, _expression)) {
          (Some(from), Some(to)) => if (from.width < 64 || from.signed == 1) && to.width == 64 && to.signed == 1 {
            return values[0]
          },
          _ => (),
        }
      }
      if primitive.starts_with("Conversion.") && values.len() == 1 && sort_at(_walk, values[0]) == IntegerSort {
        match _expression._type {
          Some(declared) => if sort_of(mut _walk.logic, declared) == IntegerSort {
            return values[0]
          },
          None => (),
        }
      }
    },
    _ => (),
  }
  if written_as_equal(_walk, _target) && values.len() == 2 && sort_at(_walk, values[0]) == sort_at(_walk, values[1]) {
    return made(mut _walk, _frame, smt_terms.Equal, values, _expression, node)
  }
  if (Some(definition) == _walk.logic.keys.list_len || Some(definition) == _walk.logic.keys.byte_len) && values.len() == 1 {
    match sort_at(_walk, values[0]) {
      SequenceSort { .. } => return made(mut _walk, _frame, smt_terms.SequenceLength, values, _expression, node),
      _ => (),
    }
  }
  if Some(definition) == _walk.logic.keys.panic {
    oblige_constant(mut _walk, _frame, PanicUnreachable, node, false, None)
  }
  if Some(definition) == _walk.logic.keys.list_push && values.len() == 2 {
    match root_of_argument(_arguments, 0) {
      Some(binder) => {
        unit := apply(mut _walk.logic.terms, smt_terms.SequenceUnit, [values[1]]) except _walk.no
        match apply(mut _walk.logic.terms, smt_terms.SequenceConcat, [values[0], unit]) {
          Ok(longer) => {
            mut _frame.env.insert(binder, longer)
            return _walk.yes
          },
          Err(_) => (),
        }
      },
      None => (),
    }
  }
  indexed := match _target {
    Static { written_as, .. } => match written_as {
      Some(method) => match entry_of(_walk.logic.index, method) {
        Some(TraitMethodEntry { implemented, name: method_name, .. }) => Some(implemented) == _walk.logic.keys.index_trait && method_name == "at",
        _ => false,
      },
      None => false,
    },
    _ => false,
  }
  if (indexed || Some(definition) == _walk.logic.keys.list_item) && values.len() == 2 && sort_at(_walk, values[1]) == IntegerSort {
    match sort_at(_walk, values[0]) {
      SequenceSort { .. } => {
        zero := integer(mut _walk.logic.terms, 0)
        length := apply(mut _walk.logic.terms, smt_terms.SequenceLength, [values[0]]) except zero
        low := apply(mut _walk.logic.terms, smt_terms.LessEqual, [zero, values[1]]) except _walk.yes
        high := apply(mut _walk.logic.terms, smt_terms.Less, [values[1], length]) except _walk.yes
        measured := both(mut _walk, low, high)
        oblige(mut _walk, _frame, IndexInRange, node, measured, None)
        result := made(mut _walk, _frame, smt_terms.SequenceAt, values, _expression, node)
        match _expression._type {
          Some(declared) => take_type_facts(mut _walk, mut _frame, declared, -1, result),
          None => (),
        }
        return result
      },
      _ => (),
    }
  }
  placed := _walk.places.get(name) or {
    havoc_arguments(mut _walk, mut _frame, _target, _arguments, node, false)
    result := unread(mut _walk, _frame, _expression, node, call_role)
    match _expression._type {
      Some(declared) => take_type_facts(mut _walk, mut _frame, declared, -1, result),
      None => (),
    }
    return result
  }
  signature := signature_of(placed.function) or {
    return unread(mut _walk, _frame, _expression, node, call_role)
  }
  layout := layout_of(placed)
  stamp := interface_stamp(mut _walk, name)
  mut callee := frame_for(_frame, placed.module, name, ContractFrame { callee: name }, stamp, node)
  mut place := 0
  for parameter in signature.parameters {
    value := match parameter.id {
      Some(id) => {
        mut given: Option[Int] = None
        mut at := 0
        for argument in _arguments {
          if argument.parameter.id == id && at < values.len() {
            given = Some(values[at])
          }
          at += 1
        }
        given
      },
      None => values.get(place),
    }
    match value {
      Some(term) => if place < layout.parameters.len() {
        mut callee.env.insert(layout.parameters[place], term)
      },
      None => (),
    }
    place += 1
  }
  mut callee.before = callee.env
  place = 0
  for parameter in signature.parameters {
    if place < layout.parameters.len() {
      match callee.env.get(layout.parameters[place]) {
        Some(term) => oblige_type(mut _walk, _frame, callee, parameter._type, layout.parameter_types[place], term, node),
        None => (),
      }
    }
    place += 1
  }
  place = 0
  for contract in signature.contracts {
    match contract.form {
      Requires { condition } => if place < layout.contracts.len() {
        goal := eval(mut _walk, mut callee, condition, layout.contracts[place])
        oblige(mut _walk, Frame { ..._frame, facts: _frame.facts + callee.facts }, CalleeRequires { callee: name }, node, goal, None)
      },
      _ => (),
    }
    place += 1
  }
  if _frame.emit {
    match _frame.own {
      Some(own) => if key_text(Key { module: own.module, id: own.function.id }) == name {
        state_decrease(mut _walk, _frame, own, signature, layout, callee, node)
      },
      None => (),
    }
  }
  by_contract := match signature.body {
    Some(body) => is_primitive(body),
    None => true,
  }
  shown_role := if by_contract { "result of " + name_of(_walk.logic.index, definition) } else { call_role }
  mut result := result_unknown(mut _walk, _frame, _expression, node, shown_role)
  pure_callee := match placed.function.form {
    Extern { _pure: pure_extern, .. } => pure_extern,
    _ => by_contract,
  }
  if by_contract && pure_callee && signature.type_parameters.len() == 0 && signature.parameters.all(parameter -> parameter.mode != Mutable && parameter.mode != tree.Capability) {
    result_sort := sort_at(_walk, result)
    match applied(mut _walk, name, values, result_sort) {
      Some(term) => {
        mut _walk.gaps.insert(term, f"the {shown_role}, known by its contract alone")
        result = term
      },
      None => (),
    }
  }
  mut asking: List[String] = []
  all_plain := signature.parameters.all(parameter -> parameter.mode != Mutable)
  match signature.body {
    Some(body) => if all_plain && !is_primitive(body) && _frame.depth < 2 && layout.body >= 0 && ends_plainly(mut _walk, name, mut asking) {
      code := if _walk.hashing { hashes_of(mut _walk, placed.module, placed.top).1 } else { no_hash() }
      mut _walk.depends.insert("body:" + name, code)
      mut inside := frame_for(_frame, placed.module, name, BodyFrame { callee: name }, code, node)
      mut inside.env = callee.env
      mut inside.before = callee.env
      mut inside.own = Some(placed)
      mut inside.emit = false
      last := eval(mut _walk, mut inside, body, layout.body)
      mut value := last
      mut index := inside.returned.len() - 1
      while index >= 0 {
        (condition, returned) := inside.returned[index]
        value = chosen(mut _walk, _frame, condition, returned, value, node)
        index -= 1
      }
      if sort_at(_walk, value) == sort_at(_walk, result) {
        result = value
      }
      for fact in inside.facts {
        mut _frame.facts.push(fact)
      }
    },
    None => (),
  }
  havoc_arguments(mut _walk, mut _frame, _target, _arguments, node, by_contract)
  place = 0
  for parameter in signature.parameters {
    if parameter.mode == Mutable && place < layout.parameters.len() {
      match parameter.id {
        Some(id) => {
          mut at := 0
          for argument in _arguments {
            if argument.parameter.id == id {
              match root_local(argument.value) {
                Some(binder) => match _frame.env.get(binder) {
                  Some(after) => if at < values.len() && sort_at(_walk, after) == sort_at(_walk, values[at]) {
                    mut callee.env.insert(layout.parameters[place], after)
                  },
                  None => (),
                },
                None => (),
              }
            }
            at += 1
          }
        },
        None => (),
      }
    }
    place += 1
  }
  mut callee.subject = result
  match signature.result {
    Some(declared) => {
      for claim in type_claims(mut _walk, mut callee, declared, layout.result, result) {
        mut callee.facts.push(Fact { origin: if claim.2 { claim.0 } else { CalleeContract { callee: name } }, stamp, term: guarded(mut _walk, _frame, claim.1) })
      }
    },
    None => (),
  }
  place = 0
  for contract in signature.contracts {
    match contract.form {
      Ensures { condition } => if place < layout.contracts.len() {
        promised := eval(mut _walk, mut callee, condition, layout.contracts[place])
        if sort_at(_walk, promised) == BooleanSort {
          mut callee.facts.push(Fact { origin: CalleeContract { callee: name }, stamp, term: guarded(mut _walk, _frame, promised) })
        }
      },
      _ => (),
    }
    place += 1
  }
  for fact in callee.facts {
    mut _frame.facts.push(fact)
  }
  result
}

/// A pure callee with no body to read and no type parameter, applied to its arguments: one function of the logic for each callee and sorts, so two calls with equal arguments give equal results (SPEC.md 8.3). None when its sorts can't be declared.
fn applied(mut _walk: Walk, _callee: String, _arguments: List[Int], _result: Sort) -> Option[Int] {
  sorts := _arguments.map(argument -> sort_at(_walk, argument))
  function := f"{_callee}({join(sorts.map(sort -> smt_terms.sort_text(sort).replace("|", "")), ",")})"
  if !smt_terms.is_symbol_text(function) {
    return None
  }
  match smt_terms.function_named(_walk.logic.terms, function) {
    Some(declared) => if declared.result != _result {
      return None
    },
    None => match smt_terms.declare_function(mut _walk.logic.terms, smt_terms.FunctionDeclaration { name: function, parameters: sorts, result: _result }) {
      Ok(_) => (),
      Err(_) => return None,
    },
  }
  match apply(mut _walk.logic.terms, smt_terms.Call { function }, _arguments) {
    Ok(term) => Some(term),
    Err(_) => None,
  }
}

/// The machine integer type of an expression, when it has one. A word holds a value of a signed type, or of an unsigned one under 64 bits, as itself: `word_of` from such a type to `s64`, and `value_of` to `s64`, are the value.
fn machine_integer_of(_walk: Walk, _expression: Expression) -> Option[IntegerKind] {
  machine_integer(_walk.logic.index, head_key(unrefined(_expression._type?))?)
}

/// A term that holds where the frame's guard does.
fn guarded(mut _walk: Walk, _frame: Frame, _term: Int) -> Int {
  if _frame.guard == _walk.yes {
    _term
  } else {
    apply(mut _walk.logic.terms, smt_terms.Implies, [_frame.guard, _term]) except _walk.yes
  }
}

/// The local the argument at `place` starts at.
fn root_of_argument(_arguments: List[Argument], _place: Int) -> Option[Int] {
  match _arguments.get(_place) {
    Some(argument) => root_local(argument.value),
    None => None,
  }
}

/// Gives each local passed to a `mut` parameter a value nothing is known of. With `by_contract` the callee has no body to read (an extern, a `?primitive`).
fn havoc_arguments(mut _walk: Walk, mut _frame: Frame, _target: Target, _arguments: List[Argument], _node: Int, _by_contract: Bool) {
  mut place := 0
  for argument in _arguments {
    if takes_mutably(_walk, _target, argument.parameter) {
      match root_local(argument.value) {
        Some(binder) => match _frame.env.get(binder) {
          Some(current) => {
            sort := sort_at(_walk, current)
            after := fresh(mut _walk, _frame, _node, if _by_contract { f"result of {place}" } else { f"after {place}" }, sort)
            mut _frame.env.insert(binder, after)
          },
          None => (),
        },
        None => (),
      }
    }
    place += 1
  }
}

/// States that a call of the function being walked comes nearer its end (SPEC.md 8.3): by its written `decreases`, else an argument that is a part of its parameter, else its first integer parameter going down and staying at least zero.
fn state_decrease(mut _walk: Walk, _frame: Frame, _own: Placed, _signature: Signature, _layout: Layout, _callee: Frame, _node: Int) {
  mut reader := _callee
  mut place := 0
  for contract in _signature.contracts {
    match contract.form {
      Decreases { measures } => match measures.first() {
        Some(measure) => if place < _layout.contracts.len() && measures.len() == 1 {
          after := eval(mut _walk, mut reader, measure, _layout.contracts[place])
          mut start := Frame { ..._frame, env: _frame.before, emit: false }
          start_value := eval(mut _walk, mut start, measure, _layout.contracts[place])
          zero := integer(mut _walk.logic.terms, 0)
          down := apply(mut _walk.logic.terms, smt_terms.Less, [after, start_value]) except _walk.no
          bounded := apply(mut _walk.logic.terms, smt_terms.LessEqual, [zero, start_value]) except _walk.no
          measured := both(mut _walk, down, bounded)
          oblige(mut _walk, _frame, Terminates, _node, measured, None)
          return
        } else {
          oblige_constant(mut _walk, _frame, Terminates, _node, false, Some("a `decreases` of several measures"))
          return
        },
        None => (),
      },
      _ => (),
    }
    place += 1
  }
  for parameter in _layout.parameters {
    match _callee.env.get(parameter) {
      Some(given) => match _frame.before.get(parameter) {
        Some(whole) => if is_part_of(_walk, given, whole) {
          oblige_constant(mut _walk, _frame, Terminates, _node, true, None)
          return
        },
        None => (),
      },
      None => (),
    }
  }
  for parameter in _layout.parameters {
    match _callee.env.get(parameter) {
      Some(given) => match _frame.before.get(parameter) {
        Some(whole) => if sort_at(_walk, whole) == IntegerSort {
          zero := integer(mut _walk.logic.terms, 0)
          down := apply(mut _walk.logic.terms, smt_terms.Less, [given, whole]) except _walk.no
          bounded := apply(mut _walk.logic.terms, smt_terms.LessEqual, [zero, given]) except _walk.no
          measured := both(mut _walk, down, bounded)
          mut _walk.soft.insert(_walk.stated.len(), "the measure tried (the first integer parameter) does not go down: write a `decreases`")
          oblige(mut _walk, _frame, Terminates, _node, measured, None)
          return
        },
        None => (),
      },
      None => (),
    }
  }
  oblige_constant(mut _walk, _frame, Terminates, _node, false, Some("no measure was found: write a `decreases`"))
}

/// Whether a term is a field, at any depth, of another: structural recursion on a sum.
fn is_part_of(_walk: Walk, _part: Int, _whole: Int) -> Bool
  decreases _part {
  if !smt_terms.has_term(_walk.logic.terms, _part) {
    return false
  }
  match _walk.logic.terms.nodes[_part].form {
    Apply { operator, arguments } => match operator {
      smt_terms.FieldOf { .. } => match arguments.first() {
        Some(inner) => inner == _whole || (inner < _part && is_part_of(_walk, inner, _whole)),
        None => false,
      },
      _ => false,
    },
    _ => false,
  }
}

/// The value of an expression that starts at `start` among its definition's nodes (-1 when it is no node), in a frame.
fn eval(mut _walk: Walk, mut _frame: Frame, _expression: Expression, _start: Int) -> Int {
  node := node_at(_expression, _start)
  match _expression.form {
    Integer { value } => match value {
      Small(number) => integer(mut _walk.logic.terms, number),
      tree.Large(bytes) => {
        mut number := 0
        mut place := bytes.len() - 1
        while place >= 0
          decreases place + 1 {
          number = number * 256 + bytes[place]
          place -= 1
        }
        integer(mut _walk.logic.terms, number)
      },
    },
    tree.Text { value } => {
      bytes := value.bytes()
      if bytes.len() > 64 {
        return unread(mut _walk, _frame, _expression, node, "a long text")
      }
      mut units: List[Int] = []
      for byte in bytes {
        code := integer(mut _walk.logic.terms, Int(byte))
        mut units.push(apply(mut _walk.logic.terms, smt_terms.SequenceUnit, [code]) except _walk.no)
      }
      if units.len() == 0 {
        smt_terms.empty_sequence(mut _walk.logic.terms, IntegerSort) except _walk.no
      } else if units.len() == 1 {
        units[0]
      } else {
        made(mut _walk, _frame, smt_terms.SequenceConcat, units, _expression, node)
      }
    },
    tree.Break { .. } => {
      mut _frame.guard = _walk.no
      _walk.yes
    },
    tree.Continue => {
      oblige_constant(mut _walk, _frame, InvariantAfterPass, node, false, Some("a pass that ends by `continue`"))
      mut _frame.guard = _walk.no
      _walk.yes
    },
    Local { binder } => match _frame.env.get(binder) {
      Some(term) => term,
      None => {
        made_now := unread(mut _walk, _frame, _expression, binder, "local")
        mut _frame.env.insert(binder, made_now)
        made_now
      },
    },
    Global { key } => {
      if Some(key) == _walk.logic.keys.true_atom {
        return _walk.yes
      }
      if Some(key) == _walk.logic.keys.false_atom {
        return _walk.no
      }
      sort := match _expression._type {
        Some(declared) => sort_of(mut _walk.logic, declared),
        None => BooleanSort,
      }
      match sort {
        DatatypeSort { name: datatype } => if has_constructor(_walk, datatype, f"{key.id}") {
          return made(mut _walk, _frame, smt_terms.Construct { datatype, constructor: f"{key.id}" }, [], _expression, node)
        },
        _ => (),
      }
      standing := Standing { definition: key_text(key), node: 0, role: "constant" }
      unknown(mut _walk.logic.terms, standing, sort) except _walk.yes
    },
    It => if _frame.subject >= 0 { _frame.subject } else { unread(mut _walk, _frame, _expression, node, "it") },
    Old { value } => {
      mut earlier := Frame { ..._frame, env: _frame.before, emit: false }
      eval(mut _walk, mut earlier, value, _start)
    },
    Call { target, arguments } => eval_call(mut _walk, mut _frame, _expression, _start, target, arguments),
    Construct { named, value } => {
      sort := match _expression._type {
        Some(declared) => sort_of(mut _walk.logic, declared),
        None => BooleanSort,
      }
      datatype := match sort {
        DatatypeSort { name } => name,
        _ => {
          _ := eval(mut _walk, mut _frame, value, _start)
          return unread(mut _walk, _frame, _expression, node, "value")
        },
      }
      constructor := constructor_of(_walk, datatype, named) or {
        _ := eval(mut _walk, mut _frame, value, _start)
        return unread(mut _walk, _frame, _expression, node, "value")
      }
      parts := match value.form {
        RecordLiteral { base, fields } => if base is None {
          mut next := _start
          mut found: List[Int] = []
          for field in fields {
            mut found.push(eval(mut _walk, mut _frame, field.value, next))
            if next >= 0 {
              next += size(ExpressionNode(field.value))
            }
          }
          found
        } else {
          [eval(mut _walk, mut _frame, value, _start)]
        },
        Tuple { elements } => {
          mut next := _start
          mut found: List[Int] = []
          for element in elements {
            mut found.push(eval(mut _walk, mut _frame, element, next))
            if next >= 0 {
              next += size(ExpressionNode(element))
            }
          }
          found
        },
        _ => [eval(mut _walk, mut _frame, value, _start)],
      }
      made(mut _walk, _frame, smt_terms.Construct { datatype, constructor }, parts, _expression, node)
    },
    Tuple { elements } => {
      if elements.len() == 0 {
        return _walk.yes
      }
      mut next := _start
      mut parts: List[Int] = []
      for element in elements {
        mut parts.push(eval(mut _walk, mut _frame, element, next))
        if next >= 0 {
          next += size(ExpressionNode(element))
        }
      }
      match _expression._type {
        Some(declared) => match sort_of(mut _walk.logic, declared) {
          DatatypeSort { name: datatype } => made(mut _walk, _frame, smt_terms.Construct { datatype, constructor: whole_constructor() }, parts, _expression, node),
          _ => unread(mut _walk, _frame, _expression, node, "value"),
        },
        None => unread(mut _walk, _frame, _expression, node, "value"),
      }
    },
    FieldAccess { record, field } => {
      whole := eval(mut _walk, mut _frame, record, _start)
      match datatype_at(_walk, whole) {
        Some(datatype) => {
          read := if has_constructor(_walk, datatype, whole_constructor()) {
            made(mut _walk, _frame, smt_terms.FieldOf { datatype, constructor: whole_constructor(), field: f"{field.id}" }, [whole], _expression, node)
          } else {
            shared_field(mut _walk, _frame, datatype, f"{field.id}", whole, _expression, node)
          }
          match _expression._type {
            Some(declared) => take_type_facts(mut _walk, mut _frame, declared, -1, read),
            None => (),
          }
          read
        },
        None => unread(mut _walk, _frame, _expression, node, "field"),
      }
    },
    TupleElement { tuple, index } => {
      whole := eval(mut _walk, mut _frame, tuple, _start)
      match datatype_at(_walk, whole) {
        Some(datatype) => {
          read := made(mut _walk, _frame, smt_terms.FieldOf { datatype, constructor: whole_constructor(), field: f"{index}" }, [whole], _expression, node)
          match _expression._type {
            Some(declared) => take_type_facts(mut _walk, mut _frame, declared, -1, read),
            None => (),
          }
          read
        },
        None => unread(mut _walk, _frame, _expression, node, "element"),
      }
    },
    ListLiteral { elements } => {
      mut next := _start
      mut units: List[Int] = []
      for element in elements {
        value := eval(mut _walk, mut _frame, element, next)
        mut units.push(apply(mut _walk.logic.terms, smt_terms.SequenceUnit, [value]) except _walk.no)
        if next >= 0 {
          next += size(ExpressionNode(element))
        }
      }
      if units.len() == 1 {
        units[0]
      } else if units.len() >= 2 {
        made(mut _walk, _frame, smt_terms.SequenceConcat, units, _expression, node)
      } else {
        match _expression._type {
          Some(declared) => match sort_of(mut _walk.logic, declared) {
            SequenceSort { element } => smt_terms.empty_sequence(mut _walk.logic.terms, element) except unread(mut _walk, _frame, _expression, node, "value"),
            _ => unread(mut _walk, _frame, _expression, node, "value"),
          },
          None => unread(mut _walk, _frame, _expression, node, "value"),
        }
      }
    },
    Block { statements, result } => {
      mut next := _start
      for statement in statements {
        run(mut _walk, mut _frame, statement, next)
        if next >= 0 {
          next += size(StatementNode(statement))
        }
      }
      eval(mut _walk, mut _frame, result, next)
    },
    If { condition, then, otherwise } => {
      tested := eval(mut _walk, mut _frame, condition, _start)
      then_start := if _start < 0 { -1 } else { _start + size(ExpressionNode(condition)) }
      else_start := if _start < 0 { -1 } else { then_start + size(ExpressionNode(then)) }
      outer := _frame.guard
      env := _frame.env
      mut _frame.guard = both(mut _walk, outer, tested)
      first := eval(mut _walk, mut _frame, then, then_start)
      then_env := _frame.env
      then_guard := _frame.guard
      mut _frame.env = env
      denied := negation(mut _walk, tested)
      mut _frame.guard = both(mut _walk, outer, denied)
      second := eval(mut _walk, mut _frame, otherwise, else_start)
      mut _frame.env = joined(mut _walk, _frame, tested, then_env, _frame.env, node)
      then_whole := both(mut _walk, outer, tested)
      else_whole := both(mut _walk, outer, denied)
      mut _frame.guard = if then_guard == then_whole && _frame.guard == else_whole {
        outer
      } else {
        either(mut _walk, then_guard, _frame.guard)
      }
      if sort_at(_walk, first) == sort_at(_walk, second) {
        chosen(mut _walk, _frame, tested, first, second, node)
      } else if then_guard == _walk.no {
        second
      } else if _frame.guard == _walk.no || else_whole == _walk.no {
        first
      } else {
        unread(mut _walk, _frame, _expression, node, "value")
      }
    },
    Match { subject, name, arms } => {
      value := eval(mut _walk, mut _frame, subject, _start)
      mut next := if _start < 0 { -1 } else { _start + size(ExpressionNode(subject)) }
      match name {
        Some(pattern) => {
          _ := matches(mut _walk, mut _frame, pattern, next, value)
          if next >= 0 {
            next += size(PatternNode(pattern))
          }
        },
        None => (),
      }
      outer := _frame.guard
      env := _frame.env
      mut open := outer
      mut conditions: List[Int] = []
      mut results: List[Int] = []
      mut ends: List[Int] = []
      mut envs: List[Dict[Int, Int]] = []
      for arm in arms {
        mut _frame.env = env
        mut _frame.guard = open
        mut matched := matches(mut _walk, mut _frame, arm.pattern, next, value)
        mut body_start := if next < 0 { -1 } else { next + size(PatternNode(arm.pattern)) }
        match arm.condition {
          Some(condition) => {
            mut _frame.guard = both(mut _walk, open, matched)
            held := eval(mut _walk, mut _frame, condition, body_start)
            matched = both(mut _walk, matched, held)
            if body_start >= 0 {
              body_start += size(ExpressionNode(condition))
            }
          },
          None => (),
        }
        mut _frame.guard = both(mut _walk, open, matched)
        mut results.push(eval(mut _walk, mut _frame, arm.body, body_start))
        mut conditions.push(matched)
        mut ends.push(_frame.guard)
        mut envs.push(_frame.env)
        denied := negation(mut _walk, matched)
        open = both(mut _walk, open, denied)
        if next >= 0 {
          next += size(ArmNode(arm))
        }
      }
      mut result := -1
      mut merged := env
      mut guard := _walk.no
      mut index := arms.len() - 1
      while index >= 0 {
        if result < 0 {
          result = results[index]
          merged = envs[index]
        } else if sort_at(_walk, results[index]) == sort_at(_walk, result) {
          result = chosen(mut _walk, _frame, conditions[index], results[index], result, node)
          merged = joined(mut _walk, _frame, conditions[index], envs[index], merged, node)
        } else if ends[index] != _walk.no {
          result = unread(mut _walk, _frame, _expression, node, "value")
          merged = joined(mut _walk, _frame, conditions[index], envs[index], merged, node)
        }
        guard = either(mut _walk, guard, ends[index])
        index -= 1
      }
      mut _frame.env = merged
      mut _frame.guard = if ends.all(end -> end != _walk.no) { outer } else { guard }
      if result < 0 { unread(mut _walk, _frame, _expression, node, "value") } else { result }
    },
    Return { value } => {
      returned := eval(mut _walk, mut _frame, value, _start)
      state_ensures(mut _walk, mut _frame, returned, node)
      reached := _frame.guard
      mut _frame.returned.push((reached, returned))
      mut _frame.guard = _walk.no
      unread(mut _walk, _frame, _expression, node, "never")
    },
    And { left, right } => {
      first := eval(mut _walk, mut _frame, left, _start)
      outer := _frame.guard
      mut _frame.guard = both(mut _walk, outer, first)
      second := eval(mut _walk, mut _frame, right, if _start < 0 { -1 } else { _start + size(ExpressionNode(left)) })
      mut _frame.guard = outer
      both(mut _walk, first, second)
    },
    Or { left, right } => {
      first := eval(mut _walk, mut _frame, left, _start)
      outer := _frame.guard
      denied := negation(mut _walk, first)
      mut _frame.guard = both(mut _walk, outer, denied)
      second := eval(mut _walk, mut _frame, right, if _start < 0 { -1 } else { _start + size(ExpressionNode(left)) })
      mut _frame.guard = outer
      either(mut _walk, first, second)
    },
    Implies { left, right } => {
      first := eval(mut _walk, mut _frame, left, _start)
      outer := _frame.guard
      mut _frame.guard = both(mut _walk, outer, first)
      second := eval(mut _walk, mut _frame, right, if _start < 0 { -1 } else { _start + size(ExpressionNode(left)) })
      mut _frame.guard = outer
      denied := negation(mut _walk, first)
      either(mut _walk, denied, second)
    },
    Iff { left, right } => {
      first := eval(mut _walk, mut _frame, left, _start)
      second := eval(mut _walk, mut _frame, right, if _start < 0 { -1 } else { _start + size(ExpressionNode(left)) })
      made(mut _walk, _frame, smt_terms.Iff, [first, second], _expression, node)
    },
    Not { value } => {
      inner := eval(mut _walk, mut _frame, value, _start)
      if sort_at(_walk, inner) == BooleanSort { negation(mut _walk, inner) } else { unread(mut _walk, _frame, _expression, node, "value") }
    },
    Is { subject, pattern } => {
      value := eval(mut _walk, mut _frame, subject, _start)
      matches(mut _walk, mut _frame, pattern, if _start < 0 { -1 } else { _start + size(ExpressionNode(subject)) }, value)
    },
    _ => unread(mut _walk, _frame, _expression, node, form_name(_expression)),
  }
}

/// A field every member of a sum has (SPEC.md 3.4, `with`): the field of the member the value is made by. The unknown of its node when a member lacks the field.
fn shared_field(mut _walk: Walk, _frame: Frame, _datatype: String, _field: String, _whole: Int, _expression: Expression, _node: Int) -> Int {
  declaration := datatype_named(_walk.logic.terms, _datatype) or {
    return unread(mut _walk, _frame, _expression, _node, "field")
  }
  if declaration.constructors.len() == 0 || !declaration.constructors.all(constructor -> constructor.fields.any(declared -> declared.name == _field)) {
    return unread(mut _walk, _frame, _expression, _node, "field")
  }
  mut value := -1
  for constructor in declaration.constructors {
    read := apply(mut _walk.logic.terms, smt_terms.FieldOf { datatype: _datatype, constructor: constructor.name, field: _field }, [_whole]) except {
      return unread(mut _walk, _frame, _expression, _node, "field")
    }
    if value < 0 {
      value = read
    } else {
      is_made := apply(mut _walk.logic.terms, smt_terms.IsConstructor { datatype: _datatype, constructor: constructor.name }, [_whole]) except {
        return unread(mut _walk, _frame, _expression, _node, "field")
      }
      value = chosen(mut _walk, _frame, is_made, read, value, _node)
    }
  }
  value
}

/// The name of a form the encoder does not read, for what it reports.
fn form_name(_expression: Expression) -> String {
  match _expression.form {
    tree.Text { .. } => "a text",
    tree.Decimal { .. } => "a decimal",
    tree.Lambda { .. } => "a lambda",
    tree.RecordLiteral { .. } => "a record written in place",
    tree.Comptime { .. } => "comptime",
    tree.Hole { .. } => "a hole",
    tree.Break { .. } => "break",
    tree.Continue => "continue",
    _ => "a form of types or tasks",
  }
}

/// Runs a statement that starts at `start`.
fn run(mut _walk: Walk, mut _frame: Frame, _statement: Statement, _start: Int) {
  node := if _start < 0 { -1 } else { _start + size(StatementNode(_statement)) - 1 }
  match _statement {
    Bind { pattern, value } => {
      term := eval(mut _walk, mut _frame, value, if _start < 0 { -1 } else { _start + size(PatternNode(pattern)) })
      _ := matches(mut _walk, mut _frame, pattern, _start, term)
      match pattern._type {
        Some(declared) => if pattern.form is (Binding { .. }) {
          if value._type != Some(declared) {
            oblige_type(mut _walk, _frame, _frame, declared, -1, term, node)
          }
          take_type_facts(mut _walk, mut _frame, declared, -1, term)
        },
        None => (),
      }
    },
    Assign { place, value } => {
      term := eval(mut _walk, mut _frame, value, if _start < 0 { -1 } else { _start + size(ExpressionNode(place)) })
      match place.form {
        Local { binder } => mut _frame.env.insert(binder, term),
        _ => match root_local(place) {
          Some(binder) => match _frame.env.get(binder) {
            Some(current) => {
              sort := sort_at(_walk, current)
              after := fresh(mut _walk, _frame, node, "assigned", sort)
              mut _frame.env.insert(binder, after)
            },
            None => (),
          },
          None => (),
        },
      }
    },
    Assert { condition, proof } => {
      goal := eval(mut _walk, mut _frame, condition, _start)
      oblige(mut _walk, _frame, Asserted, node, goal, if proof is Some(_) { Some(kernel_reason()) } else { None })
      origin := origin_at(_frame, node)
      code := _frame.code
      take_fact(mut _walk, mut _frame, origin, code, goal)
    },
    Evaluate { value } => {
      _ := eval(mut _walk, mut _frame, value, _start)
    },
    Debug { .. } => (),
    While { condition, invariants, _decreases: measures, body } => {
      run_loop(mut _walk, mut _frame, _statement, _start, Some(condition), invariants, measures, body, _start, node, -1, None)
    },
    For { pattern, iterable, invariants, _decreases: measures, body, .. } => {
      iterated := eval(mut _walk, mut _frame, iterable, if _start < 0 { -1 } else { _start + size(PatternNode(pattern)) })
      after_head := if _start < 0 { -1 } else { _start + size(PatternNode(pattern)) + size(ExpressionNode(iterable)) }
      element := match iterable._type {
        Some(declared) => if head_key(unrefined(declared)) == _walk.logic.keys.list { type_arguments(unrefined(declared)).first() } else { None },
        None => None,
      }
      run_loop(mut _walk, mut _frame, _statement, _start, None, invariants, measures, body, after_head, node, iterated, element)
    },
    _ => (),
  }
}

/// A loop, known by its invariants (SPEC.md 8.3): each stated on entry; every local the body may change then stands for any pass; the invariants and the condition are taken, the body run, each invariant stated after the pass and the measure stated to go down. After the loop those locals stand for the state it left, where the invariants hold and the condition does not; nothing is known of it when the body breaks out; a body that returns leaves that state reached only when the loop was left.
fn run_loop(
  mut _walk: Walk,
  mut _frame: Frame,
  _statement: Statement,
  _start: Int,
  _condition: Option[Expression],
  _invariants: List[Expression],
  _measures: List[Expression],
  _body: Expression,
  _head: Int,
  _node: Int,
  _iterated: Int,
  _element: Option[Expression],
) {
  mut invariant_start := match _condition {
    Some(condition) => if _head < 0 { -1 } else { _head + size(ExpressionNode(condition)) },
    None => _head,
  }
  first_invariant := invariant_start
  for stated_invariant in _invariants {
    goal := eval(mut _walk, mut _frame, stated_invariant, invariant_start)
    oblige(mut _walk, _frame, InvariantOnEntry, node_at(stated_invariant, invariant_start), goal, None)
    if invariant_start >= 0 {
      invariant_start += size(ExpressionNode(stated_invariant))
    }
  }
  mut measure_start := invariant_start
  mut body_start := measure_start
  for measure in _measures {
    if body_start >= 0 {
      body_start += size(ExpressionNode(measure))
    }
  }
  mut changed: List[Int] = []
  changed_locals(_walk, StatementNode(_statement), mut changed)
  for binder in changed {
    match _frame.env.get(binder) {
      Some(current) => {
        sort := sort_at(_walk, current)
        any_pass := fresh(mut _walk, _frame, _node, f"in pass {binder}", sort)
        mut _frame.env.insert(binder, any_pass)
      },
      None => (),
    }
  }
  match _statement {
    For { pattern, .. } => {
      sort := match pattern._type {
        Some(declared) => sort_of(mut _walk.logic, declared),
        None => BooleanSort,
      }
      item := fresh(mut _walk, _frame, _node, "item", sort)
      take_item_facts(mut _walk, mut _frame, _iterated, item, _node)
      match pattern._type {
        Some(declared) => take_type_facts(mut _walk, mut _frame, declared, -1, item),
        None => (),
      }
      match _element {
        Some(declared) => take_type_facts(mut _walk, mut _frame, declared, -1, item),
        None => (),
      }
      _ := matches(mut _walk, mut _frame, pattern, _start, item)
    },
    _ => (),
  }
  mut at := first_invariant
  for stated_invariant in _invariants {
    held := eval(mut _walk, mut _frame, stated_invariant, at)
    origin := origin_at(_frame, node_at(stated_invariant, at))
    code := _frame.code
    take_fact(mut _walk, mut _frame, origin, code, held)
    if at >= 0 {
      at += size(ExpressionNode(stated_invariant))
    }
  }
  outer := _frame.guard
  loop_env := _frame.env
  tested := match _condition {
    Some(condition) => eval(mut _walk, mut _frame, condition, _head),
    None => fresh(mut _walk, _frame, _node, "more items", BooleanSort),
  }
  mut _frame.guard = both(mut _walk, outer, tested)
  before := match _measures.first() {
    Some(measure) => Some(eval(mut _walk, mut _frame, measure, measure_start)),
    None => None,
  }
  _ := eval(mut _walk, mut _frame, _body, body_start)
  at = first_invariant
  for stated_invariant in _invariants {
    goal := eval(mut _walk, mut _frame, stated_invariant, at)
    oblige(mut _walk, _frame, InvariantAfterPass, node_at(stated_invariant, at), goal, None)
    if at >= 0 {
      at += size(ExpressionNode(stated_invariant))
    }
  }
  match _condition {
    Some(looped) => match before {
      Some(start_value) => match _measures.first() {
        Some(measure) => {
          after := eval(mut _walk, mut _frame, measure, measure_start)
          zero := integer(mut _walk.logic.terms, 0)
          down := apply(mut _walk.logic.terms, smt_terms.Less, [after, start_value]) except _walk.no
          bounded := apply(mut _walk.logic.terms, smt_terms.LessEqual, [zero, start_value]) except _walk.no
          measured := both(mut _walk, down, bounded)
          oblige(mut _walk, _frame, Terminates, _node, measured, if _measures.len() == 1 { None } else { Some("a `decreases` of several measures") })
        },
        None => (),
      },
      None => {
        mut reader := Frame { ..._frame, emit: false }
        again := eval(mut _walk, mut reader, looped, _head)
        inferred := if continues(ExpressionNode(_body)) {
          None
        } else {
          match (measure_of(mut _walk, tested), measure_of(mut _walk, again)) {
            (Some(start_value), Some(after)) => Some((start_value, after)),
            _ => None,
          }
        }
        match inferred {
          Some(found) => {
            zero := integer(mut _walk.logic.terms, 0)
            down := apply(mut _walk.logic.terms, smt_terms.Less, [found.1, found.0]) except _walk.no
            bounded := apply(mut _walk.logic.terms, smt_terms.LessEqual, [zero, found.0]) except _walk.no
            measured := both(mut _walk, down, bounded)
            mut _walk.soft.insert(_walk.stated.len(), "the measure tried (from the loop's condition) does not go down: write a `decreases`")
            oblige(mut _walk, _frame, Terminates, _node, measured, None)
          },
          None => oblige_constant(mut _walk, _frame, Terminates, _node, false, Some("a `while` with no `decreases`, and no measure found in its condition")),
        }
      },
    },
    None => (),
  }
  mut _frame.env = loop_env
  mut _frame.guard = outer
  for binder in changed {
    match _frame.env.get(binder) {
      Some(current) => {
        sort := sort_at(_walk, current)
        after := fresh(mut _walk, _frame, _node, f"after the loop {binder}", sort)
        mut _frame.env.insert(binder, after)
      },
      None => (),
    }
  }
  if returns(ExpressionNode(_body)) {
    left := fresh(mut _walk, _frame, _node, "left the loop", BooleanSort)
    mut _frame.guard = both(mut _walk, outer, left)
  }
  if breaks(ExpressionNode(_body)) {
    return
  }
  at = first_invariant
  for stated_invariant in _invariants {
    held := eval(mut _walk, mut _frame, stated_invariant, at)
    origin := origin_at(_frame, node_at(stated_invariant, at))
    code := _frame.code
    take_fact(mut _walk, mut _frame, origin, code, held)
    if at >= 0 {
      at += size(ExpressionNode(stated_invariant))
    }
  }
  match _condition {
    Some(condition) => {
      again := eval(mut _walk, mut _frame, condition, _head)
      denied := negation(mut _walk, again)
      origin := origin_at(_frame, _node)
      code := _frame.code
      take_fact(mut _walk, mut _frame, origin, code, denied)
    },
    None => (),
  }
}

/// What a loop's item is known to be from what the loop goes through (an instance the encoder makes, SPEC.md 8.2): an item of a list is the list's value at some place in range; an item of a range of integers lies in the range.
fn take_item_facts(mut _walk: Walk, mut _frame: Frame, _iterated: Int, _item: Int, _node: Int) {
  if _iterated < 0 {
    return
  }
  origin := origin_at(_frame, _node)
  code := _frame.code
  match sort_at(_walk, _iterated) {
    SequenceSort { element } => if element == sort_at(_walk, _item) {
      place := fresh(mut _walk, _frame, _node, "item place", IntegerSort)
      zero := integer(mut _walk.logic.terms, 0)
      length := apply(mut _walk.logic.terms, smt_terms.SequenceLength, [_iterated]) except zero
      low := apply(mut _walk.logic.terms, smt_terms.LessEqual, [zero, place]) except _walk.yes
      high := apply(mut _walk.logic.terms, smt_terms.Less, [place, length]) except _walk.yes
      at_place := apply(mut _walk.logic.terms, smt_terms.SequenceAt, [_iterated, place]) except _item
      same := apply(mut _walk.logic.terms, smt_terms.Equal, [_item, at_place]) except _walk.yes
      take_fact(mut _walk, mut _frame, origin, code, low)
      take_fact(mut _walk, mut _frame, origin, code, high)
      take_fact(mut _walk, mut _frame, origin, code, same)
    },
    DatatypeSort { name: datatype } => {
      inclusive := datatype.starts_with(_walk.logic.range_inclusive_name)
      if sort_at(_walk, _item) != IntegerSort || !(inclusive || datatype.starts_with(_walk.logic.range_name)) {
        return
      }
      declaration := datatype_named(_walk.logic.terms, datatype) or {
        return
      }
      whole := declaration.constructors.first() or {
        return
      }
      if whole.fields.len() != 2 {
        return
      }
      first := apply(mut _walk.logic.terms, smt_terms.FieldOf { datatype, constructor: whole.name, field: whole.fields[0].name }, [_iterated]) except _item
      second := apply(mut _walk.logic.terms, smt_terms.FieldOf { datatype, constructor: whole.name, field: whole.fields[1].name }, [_iterated]) except _item
      low := apply(mut _walk.logic.terms, smt_terms.LessEqual, [first, _item]) except _walk.yes
      high := apply(mut _walk.logic.terms, if inclusive { smt_terms.LessEqual } else { smt_terms.Less }, [_item, second]) except _walk.yes
      take_fact(mut _walk, mut _frame, origin, code, low)
      take_fact(mut _walk, mut _frame, origin, code, high)
    },
    _ => (),
  }
}

/// A measure inferred from a loop's condition (SPEC.md 8.3): for `low < high` or `low <= high`, alone or the first such part of an `&&`, how far `low` is from passing `high`. It is at least zero wherever the condition holds.
fn measure_of(mut _walk: Walk, _condition: Int) -> Option[Int] {
  if !smt_terms.has_term(_walk.logic.terms, _condition) {
    return None
  }
  match _walk.logic.terms.nodes[_condition].form {
    Apply { operator, arguments } => {
      if operator == smt_terms.And {
        for argument in arguments {
          match measure_of(mut _walk, argument) {
            Some(found) => return Some(found),
            None => (),
          }
        }
        return None
      }
      if arguments.len() != 2 || sort_at(_walk, arguments[0]) != IntegerSort {
        return None
      }
      if operator == smt_terms.Less {
        Some(apply(mut _walk.logic.terms, smt_terms.Subtract, [arguments[1], arguments[0]]) except { return None })
      } else if operator == smt_terms.Greater {
        Some(apply(mut _walk.logic.terms, smt_terms.Subtract, [arguments[0], arguments[1]]) except { return None })
      } else if operator == smt_terms.LessEqual {
        gap := apply(mut _walk.logic.terms, smt_terms.Subtract, [arguments[1], arguments[0]]) except { return None }
        one := integer(mut _walk.logic.terms, 1)
        Some(apply(mut _walk.logic.terms, smt_terms.Add, [gap, one]) except { return None })
      } else if operator == smt_terms.GreaterEqual {
        gap := apply(mut _walk.logic.terms, smt_terms.Subtract, [arguments[0], arguments[1]]) except { return None }
        one := integer(mut _walk.logic.terms, 1)
        Some(apply(mut _walk.logic.terms, smt_terms.Add, [gap, one]) except { return None })
      } else {
        None
      }
    },
    _ => None,
  }
}

/// Whether a loop's body ends a pass by `continue`.
fn continues(_node: Node) -> Bool {
  match _node {
    ExpressionNode(expression) => match expression.form {
      tree.Continue => true,
      _ => children(_node).any(child -> continues(child)),
    },
    StatementNode(statement) => match statement {
      While { .. } => false,
      For { .. } => false,
      _ => children(_node).any(child -> continues(child)),
    },
    _ => children(_node).any(child -> continues(child)),
  }
}

/// Whether the nodes at and below `node` return from the function.
fn returns(_node: Node) -> Bool {
  match _node {
    ExpressionNode(expression) => match expression.form {
      Return { .. } => true,
      _ => children(_node).any(child -> returns(child)),
    },
    _ => children(_node).any(child -> returns(child)),
  }
}

/// States what the function being walked promises of a value it returns: its result type's refinements and each `ensures` but an `assumed` one, which is trusted and never checked (SPEC.md 8.1).
fn state_ensures(mut _walk: Walk, mut _frame: Frame, _value: Int, _node: Int) {
  if !_frame.emit {
    return
  }
  own := _frame.own or {
    return
  }
  signature := signature_of(own.function) or {
    return
  }
  layout := layout_of(own)
  kept := _frame.subject
  mut _frame.subject = _value
  match signature.result {
    Some(declared) => {
      mut reader := Frame { ..._frame, emit: false }
      for claim in type_claims(mut _walk, mut reader, declared, layout.result, _value) {
        kind := if claim.2 { IntegerInRange } else { EnsuresAtReturn }
        oblige(mut _walk, _frame, kind, _node, claim.1, None)
      }
    },
    None => (),
  }
  mut place := 0
  for contract in signature.contracts {
    match contract.form {
      Ensures { condition } => if place < layout.contracts.len() && !contract._assumed {
        mut reader := Frame { ..._frame, emit: false }
        goal := eval(mut _walk, mut reader, condition, layout.contracts[place])
        oblige(mut _walk, _frame, EnsuresAtReturn, _node, goal, None)
      },
      _ => (),
    }
    place += 1
  }
  mut _frame.subject = kept
}

/// The obligations of one placed function or law (none for a function whose body is `?primitive`: it is known by its contracts, which nothing checks): the walk's terms and obligations start anew, and hold this definition's alone afterwards. Its parameters are unknowns that meet their types; its `requires` are facts; a law's statement is its goal.
pub fn walk_function(mut _walk: Walk, _placed: Placed) {
  mut _walk.stated = []
  mut _walk.gaps = Dict {}
  mut _walk.soft = Dict {}
  code := if _walk.hashing { hashes_of(mut _walk, _placed.module, _placed.top).1 } else { no_hash() }
  mut _walk.depends = Dict {}
  mut _walk.logic.touched = Dict {}
  mut _walk.code = code
  mut _walk.stamp = no_hash()
  signature := signature_of(_placed.function) or {
    return
  }
  body := signature.body or {
    return
  }
  if is_primitive(body) {
    return
  }
  layout := layout_of(_placed)
  name := key_text(Key { module: _placed.module, id: _placed.function.id })
  mut fresh_terms := empty_terms()
  mut _walk.yes = boolean(mut fresh_terms, true)
  mut _walk.no = boolean(mut fresh_terms, false)
  mut _walk.logic.terms = fresh_terms
  mut _walk.stated = []
  mut _walk.gaps = Dict {}
  first := 0
  mut _walk.first_of_definition = first
  mut _walk.made_unknowns = 0
  mut relied := _walk.relied_on
  mut _walk.relied_on = []
  mut frame := Frame {
    module: _placed.module,
    name,
    prefix: "",
    env: Dict {},
    before: Dict {},
    subject: -1,
    guard: _walk.yes,
    facts: [],
    returned: [],
    emit: true,
    origin: OwnFrame,
    stamp: code,
    code,
    own: Some(_placed),
    depth: 0,
  }
  mut place := 0
  for parameter in signature.parameters {
    if place < layout.parameters.len() {
      sort := sort_of(mut _walk.logic, own_type(_placed, parameter._type))
      value := fresh(mut _walk, frame, layout.parameters[place], "parameter", sort)
      mut seen: List[String] = []
      if holds_refined_parts(_walk, ExpressionNode(below_top(_walk, parameter._type)), mut seen) {
        mut _walk.gaps.insert(value, "a parameter with refined or sized parts, known only where the code reads them")
      }
      mut frame.env.insert(layout.parameters[place], value)
    }
    place += 1
  }
  mut frame.before = frame.env
  place = 0
  mut constrained := false
  for parameter in signature.parameters {
    if place < layout.parameters.len() {
      match frame.env.get(layout.parameters[place]) {
        Some(value) => {
          count := frame.facts.len()
          if parameter._type.form is tree.SelfType {
            take_type_facts(mut _walk, mut frame, own_type(_placed, parameter._type), -1, value)
          } else {
            take_type_facts(mut _walk, mut frame, parameter._type, layout.parameter_types[place], value)
          }
          if frame.facts.len() > count && parameter._type.form is (Refinement { .. }) {
            constrained = true
          }
        },
        None => (),
      }
    }
    place += 1
  }
  place = 0
  for contract in signature.contracts {
    match contract.form {
      Requires { condition } => if place < layout.contracts.len() {
        mut reader := Frame { ...frame, emit: false }
        required := eval(mut _walk, mut reader, condition, layout.contracts[place])
        mut frame.facts = reader.facts
        take_fact(mut _walk, mut frame, OwnCode { node: node_at(condition, layout.contracts[place]) }, code, required)
        constrained = true
      },
      _ => (),
    }
    place += 1
  }
  if constrained {
    oblige_constant(mut _walk, frame, RequiresCanBeMet, layout.body, false, None)
  }
  value := eval(mut _walk, mut frame, body, layout.body)
  body_node := node_at(body, layout.body)
  match _placed.function.form {
    Law { proof, .. } => {
      oblige(mut _walk, frame, LawHolds, body_node, value, if proof is Some(_) { Some(kernel_reason()) } else { None })
    },
    _ => state_ensures(mut _walk, mut frame, value, body_node),
  }
  mut dependencies: List[String] = []
  if _walk.hashing {
    for entry in _walk.logic.touched.items() {
      (type_name, type_key) := entry
      match type_definition_of(_walk.logic.index, type_key) {
        Some(definition) => {
          hash := hashes_of(mut _walk, type_key.module, definition).1
          mut _walk.depends.insert("type:" + type_name, hash)
        },
        None => (),
      }
    }
    for origin in _walk.depends.keys().sorted() {
      mut dependencies.push(f"{origin}={_walk.depends.get(origin) or no_hash()}")
    }
  }
  stamp := if _walk.hashing { interim_stamp(dependencies) } else { no_hash() }
  mut _walk.stamp = stamp
  mut restamped: List[Stated] = []
  mut index := 0
  for stated in _walk.stated {
    if index >= first {
      mut restamped.push(Stated { ...stated, obligation: Obligation { ...stated.obligation, stamp } })
    } else {
      mut restamped.push(stated)
    }
    index += 1
  }
  mut _walk.stated = restamped
  for key in _walk.relied_on {
    if !relied.contains(key) {
      mut relied.push(key)
    }
  }
  mut _walk.relied_on = relied
}

/// The functions and laws of a package's modules that have something to prove, in the order they are stored: a function with a body, an impl's method with one, a law.
pub fn provable(_walk: Walk, _package: Package) -> List[Placed] {
  mut found: List[Placed] = []
  for item in _package.modules {
    for top in item.module.definitions {
      match top.form {
        Function { .. } => match _walk.places.get(key_text(Key { module: item.path, id: top.id })) {
          Some(placed) => mut found.push(placed),
          None => (),
        },
        Law { .. } => match _walk.places.get(key_text(Key { module: item.path, id: top.id })) {
          Some(placed) => mut found.push(placed),
          None => (),
        },
        Impl { methods, .. } => {
          for method in methods {
            match _walk.places.get(key_text(Key { module: item.path, id: method.id })) {
              Some(placed) => mut found.push(placed),
              None => (),
            }
          }
        },
        _ => (),
      }
    }
  }
  found
}

/// What a refutation of an obligation rests on that the encoder did not read, when it rests on any: such a refutation is no counterexample.
pub fn doubt_of(_walk: Walk, _obligation: Obligation) -> Option[String] {
  mut roots: List[Int] = [_obligation.goal]
  for fact in _obligation.facts {
    mut roots.push(fact.term)
  }
  marks := smt_terms.reached(_walk.logic.terms, roots)
  mut roles: List[String] = []
  for entry in _walk.gaps.items() {
    (term, role) := entry
    if term >= 0 && term < marks.len() && marks[term] && !roles.contains(role) {
      mut roles.push(role)
    }
  }
  if roles.len() == 0 { None } else { Some(join(roles.sorted(), "; ")) }
}
