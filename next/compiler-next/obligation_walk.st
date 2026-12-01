//! The obligations of a stored definition (SPEC.md 8.1), each keyed by its node, with the encoder that states them: the definition is run on terms, each value a term, each fact named by its origin, each unknown by the node it stands for. A form the encoder does not read is an unknown of its node: nothing is assumed of it.
//! Call targets are read from the tree. Core's operations with a meaning of their own in the logic are found by the name core declares them with, as the backend finds them.

use tree.{
  Key,
  ModulePath,
  Definition,
  Expression,
  Pattern,
  Statement,
  Parameter,
  Contract,
  Target,
  Argument,
  TypeParameter,
  Function,
  Extern,
  Impl,
  Law,
  TypeDefinition,
  Value,
  Integer,
  Small,
  Local,
  Global,
  Call,
  Construct,
  RecordLiteral,
  Tuple,
  FieldAccess,
  TupleElement,
  Block,
  If,
  Match,
  Return,
  And,
  Or,
  Implies,
  Iff,
  Not,
  Is,
  It,
  Old,
  Break,
  Refinement,
  ListLiteral,
  Static,
  Mutable,
  Bind,
  Assign,
  While,
  For,
  Assert,
  Evaluate,
  Debug,
  Wildcard,
  Binding,
  LiteralPattern,
  NamedPattern,
  RecordPattern,
  TuplePattern,
  Requires,
  Ensures,
  Decreases,
}
use tree
use program.Package
use walk.{
  size,
  children,
  Node,
  ExpressionNode,
  PatternNode,
  StatementNode,
  ParameterNode,
  TypeParameterNode,
  ContractNode,
  ArmNode,
}
use lower_index.{
  PrimitiveEntry,
  TraitMethodEntry,
  entry_of,
  key_text,
  build_index,
  head_key,
  name_of,
}
use lower_types.{unrefined, type_arguments}
use lower_index
use lower_numbers.{IntegerKind, integer_kind}
use interim_hashes.interim_stamp
use hashes.entry_hashes
use sha256.hexadecimal
use smt_terms.{
  Sort,
  IntegerSort,
  BooleanSort,
  SequenceSort,
  DatatypeSort,
  Standing,
  Operator,
  Apply,
  empty_terms,
  unknown,
  integer,
  boolean,
  apply,
  datatype_named,
}
use smt_terms
use facts.{
  Fact,
  Obligation,
  Origin,
  CalleeContract,
  CalleeBody,
  TypeRefinement,
  PathNode,
  OwnCode,
  EncodingAxiom,
}
use obligations.{
  Stated,
  ObligationKind,
  CalleeRequires,
  EnsuresAtReturn,
  RefinementGiven,
  Asserted,
  InvariantOnEntry,
  InvariantAfterPass,
  LawHolds,
  IntegerInRange,
  DivisorNotZero,
  IndexInRange,
  PanicUnreachable,
  Terminates,
  RequiresCanBeMet,
}
use logic_sorts.{
  Logic,
  generic_name_start,
  find_logic_keys,
  sort_of,
  machine_integer,
  integer_range,
  whole_constructor,
  type_definition_of,
}

/// A function among a program's definitions: its module, the top-level definition that holds it, the function itself, and where it starts among the top's nodes.
pub type Placed = {
  pub module: ModulePath,
  pub top: Definition,
  pub function: Definition,
  pub start: Int,
}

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
pub fn start_walk(packages: List[Package], hashing: Bool) -> Walk {
  index := build_index(packages)
  mut terms := empty_terms()
  yes := boolean(mut terms, value: true)
  no := boolean(mut terms, value: false)
  mut places: Dict[String, Placed] = Dict {}
  for package in packages {
    for item in package.modules {
      for top in item.module.definitions {
        place_functions(mut places, module: item.path, top)
      }
    }
  }
  Walk {
    logic: Logic {
      index,
      keys: find_logic_keys(index),
      terms,
      range_name: generic_name_start(
        index,
        module: "collections",
        name: "Range",
      ),
      range_inclusive_name: generic_name_start(
        index,
        module: "collections",
        name: "RangeInclusive",
      ),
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
    hashing,
    yes,
    no,
  }
}

/// Records where each function of a top-level definition is: the definition itself, or each method of an impl.
fn place_functions(
  mut places: Dict[String, Placed],
  module: ModulePath,
  top: Definition,
) {
  match top.form {
    Function { .. } => mut places.insert(
      key: key_text(Key { module, id: top.id }),
      value: Placed { module, top, function: top, start: 0 },
    ),
    Extern { .. } => mut places.insert(
      key: key_text(Key { module, id: top.id }),
      value: Placed { module, top, function: top, start: 0 },
    ),
    Law { .. } => mut places.insert(
      key: key_text(Key { module, id: top.id }),
      value: Placed { module, top, function: top, start: 0 },
    ),
    Impl { type_parameters, trait_: implemented, target, models, methods, .. } => {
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
        mut places.insert(
          key: key_text(Key { module, id: method.id }),
          value: Placed { module, top, function: method, start: next },
        )
        next += interface_size(method)
      }
    },
    _ => (),
  }
}

/// The parts of a function, an extern or a law.
fn signature_of(_definition: Definition) -> Option[Signature] {
  match _definition.form {
    Function { type_parameters, parameters, result, contracts, body } => Signature {
      type_parameters,
      parameters,
      result: result,
      contracts,
      body,
    },
    Extern { parameters, result, contracts, .. } => Signature {
      type_parameters: [],
      parameters,
      result: result,
      contracts,
      body: None,
    },
    Law { type_parameters, parameters, requires_: required, holds_: held, .. } => {
      mut contracts: List[Contract] = []
      match required {
        Some(condition) => mut contracts.push(
          Contract { assumed_: false, form: Requires { condition } },
        ),
        None => (),
      }
      Signature {
        type_parameters,
        parameters,
        result: None,
        contracts,
        body: held,
      }
    },
    _ => None,
  }
}

/// A type under the refinements at its top, whose claims the encoder takes whole: the base of a refinement written in place or named.
fn below_top(walk: Walk, type_: Expression) -> Expression {
  match type_.form {
    Refinement { base, .. } => below_top(walk, type_: base),
    Global { key } => match type_definition_of(index: walk.logic.index, key) {
      Some(definition) => match definition.form {
        TypeDefinition { value, .. } => match value.form {
          Refinement { base, .. } => below_top(walk, type_: base),
          _ => type_,
        },
        _ => type_,
      },
      None => type_,
    },
    _ => type_,
  }
}

/// Whether a type has a part that is refined or a machine integer below its top: a field, an element, a member. The encoder states such a part's range or refinement only where the code reads the part, so a counterexample may give it a value its type has not.
fn holds_refined_parts(walk: Walk, node: Node, mut seen: List[String]) -> Bool {
  match node {
    ExpressionNode(expression) => match expression.form {
      Refinement { .. } => return true,
      Global { key } => {
        name := key_text(key)
        if !seen.contains(name) {
          mut seen.push(name)
          match type_definition_of(index: walk.logic.index, key) {
            Some(definition) => match definition.form {
              TypeDefinition { value, .. } => {
                shape := below_top(walk, type_: value)
                parts := match shape.form {
                  tree.RecordType { .. } => true,
                  tree.SumType { .. } => true,
                  tree.TupleType { .. } => true,
                  _ => false,
                }
                if parts {
                  for child in children(ExpressionNode(shape)) {
                    if part_is_refined(walk, node: child, mut seen) {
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
  for child in children(node) {
    if part_is_refined(walk, node: child, mut seen) {
      return true
    }
  }
  false
}

/// Whether a part of a type is refined or sized itself, or has such a part.
fn part_is_refined(walk: Walk, node: Node, mut seen: List[String]) -> Bool {
  match node {
    ExpressionNode(expression) => match expression.form {
      Global { key } => if machine_integer(
        index: walk.logic.index,
        key,
      ) is Some(_) {
        return true
      } else {
        match type_definition_of(index: walk.logic.index, key) {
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
  holds_refined_parts(walk, node, mut seen)
}

/// A parameter's type as the logic reads it: `Self` in an impl's method is the impl's target.
fn own_type(placed: Placed, type_: Expression) -> Expression {
  match type_.form {
    tree.SelfType => match placed.top.form {
      Impl { target, .. } => target,
      _ => type_,
    },
    _ => type_,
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
    Impl { type_parameters, trait_: implemented, target, models, methods, .. } => {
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
    Law { requires_: required, holds_: held, .. } => interface_size(_top),
    _ => interface_size(_top),
  }
}

/// Where a placed function's parts start. A law's statement is its body; an impl's bodies follow its interface in the order of its methods.
fn layout_of(_placed: Placed) -> Layout {
  signature := signature_of(_placed.function) or {
    return Layout {
      parameter_types: [],
      parameters: [],
      result: -1,
      contracts: [],
      body: -1,
    }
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
fn node_at(expression: Expression, start: Int) -> Int {
  if start < 0 {
    -1
  } else {
    start + size(ExpressionNode(expression)) - 1
  }
}

/// A frame's origin for a fact made at a node.
fn origin_at(frame: Frame, node: Int) -> Origin {
  match frame.origin {
    OwnFrame => OwnCode { node },
    ContractFrame { callee } => CalleeContract { callee },
    BodyFrame { callee } => CalleeBody { callee },
    TypeFrame { refined } => TypeRefinement { refined },
  }
}

/// The sort of a term.
fn sort_at(walk: Walk, term: Int) -> Sort {
  if smt_terms.has_term(terms: walk.logic.terms, id: term) {
    walk.logic.terms.nodes[term].sort
  } else {
    BooleanSort
  }
}

/// An unknown that stands for a node's part in a frame. Each but a parameter and a loop's item in the definition's own code is recorded with what it leaves out, so a refutation that rests on it is no counterexample. A parameter's is named by its node alone. Any other also takes its place among the unknowns made for the definition: one node read in two states gives two unknowns, so nothing is assumed equal across a change.
fn fresh(
  mut walk: Walk,
  frame: Frame,
  node: Int,
  role: String,
  sort: Sort,
) -> Int {
  mut role_ := frame.prefix + role
  if role != "parameter" {
    mut walk.made_unknowns += 1
    role_ = f"{role_} #{walk.made_unknowns}"
  }
  standing := Standing {
    definition: frame.name,
    node: if node < 0 {
      0
    } else {
      node
    },
    role: role_,
  }
  term := match unknown(terms: mut walk.logic.terms, standing, sort) {
    Ok(found) => found,
    Err(_) => walk.yes,
  }
  of_an_item := role == "item" || role == "more items" || role == "item place"
  of_a_loop := of_an_item
    || role.starts_with("in pass")
    || role.starts_with("after the loop")
    || role == "left the loop"
  if role == "parameter" || of_an_item && frame.depth == 0 {
    return term
  }
  doubt := if of_a_loop && frame.depth == 0 {
    "the state of a loop: an invariant is missing"
  } else if of_a_loop {
    "a loop in a callee's body"
  } else if role.starts_with("call of ") {
    f"the {role}, known by its contract alone"
  } else if role.starts_with("result of ") {
    f"the {role}, known by its contract alone"
  } else if role == "call" {
    "a call of a function value"
  } else if role.starts_with("after ") {
    "a `mut` argument after a call"
  } else {
    f"a form the encoder does not read ({role})"
  }
  mut walk.gaps.insert(key: term, value: doubt)
  term
}

/// The unknown of an expression the encoder does not read.
fn unread(
  mut walk: Walk,
  frame: Frame,
  expression: Expression,
  node: Int,
  role: String,
) -> Int {
  result_unknown(mut walk, frame, expression, node, role)
}

/// The unknown of an expression's value, of its type's sort: what a call the proof knows by its contract gives.
fn result_unknown(
  mut walk: Walk,
  frame: Frame,
  expression: Expression,
  node: Int,
  role: String,
) -> Int {
  sort := match expression.type_ {
    Some(declared) => sort_of(logic: mut walk.logic, type_: declared),
    None => BooleanSort,
  }
  fresh(mut walk, frame, node, role, sort)
}

/// An operator applied, or the unknown of its node when its sorts don't fit.
fn made(
  mut walk: Walk,
  frame: Frame,
  operator: Operator,
  arguments: List[Int],
  expression: Expression,
  node: Int,
) -> Int {
  match apply(terms: mut walk.logic.terms, operator, arguments) {
    Ok(term) => term,
    Err(_) => unread(mut walk, frame, expression, node, role: "value"),
  }
}

/// `left && right`, with the constants folded.
fn both(mut walk: Walk, left, right: Int) -> Int {
  if left == walk.yes || left == right {
    return right
  }
  if right == walk.yes {
    return left
  }
  if left == walk.no || right == walk.no {
    return walk.no
  }
  apply(
    terms: mut walk.logic.terms,
    operator: smt_terms.And,
    arguments: [left, right],
  ) except walk.no
}

/// `left || right`, with the constants folded.
fn either(mut walk: Walk, left, right: Int) -> Int {
  if left == walk.no || left == right {
    return right
  }
  if right == walk.no {
    return left
  }
  if left == walk.yes || right == walk.yes {
    return walk.yes
  }
  apply(
    terms: mut walk.logic.terms,
    operator: smt_terms.Or,
    arguments: [left, right],
  ) except walk.yes
}

/// `!term`, with the constants folded.
fn negation(mut walk: Walk, term: Int) -> Int {
  if term == walk.yes {
    return walk.no
  }
  if term == walk.no {
    return walk.yes
  }
  apply(
    terms: mut walk.logic.terms,
    operator: smt_terms.Not,
    arguments: [term],
  ) except walk.no
}

/// The value that is `then` where `condition` holds and `otherwise` elsewhere.
fn chosen(
  mut walk: Walk,
  frame: Frame,
  condition, then, otherwise, node: Int,
) -> Int {
  if then == otherwise || condition == walk.yes {
    return then
  }
  if condition == walk.no {
    return otherwise
  }
  match apply(
    terms: mut walk.logic.terms,
    operator: smt_terms.IfThenElse,
    arguments: [condition, then, otherwise],
  ) {
    Ok(term) => term,
    Err(_) => {
      sort := sort_at(walk, term: then)
      fresh(mut walk, frame, node, role: "choice", sort)
    },
  }
}

/// Adds a fact that holds where the frame's guard does.
fn take_fact(
  mut walk: Walk,
  mut frame: Frame,
  origin: Origin,
  stamp: String,
  term: Int,
) {
  if term == walk.yes || sort_at(walk, term) != BooleanSort {
    return
  }
  guarded := if frame.guard == walk.yes {
    term
  } else {
    apply(
      terms: mut walk.logic.terms,
      operator: smt_terms.Implies,
      arguments: [frame.guard, term],
    ) except walk.yes
  }
  mut frame.facts.push(Fact { origin, stamp, term: guarded })
}

/// States an obligation at a node: the goal under the frame's facts and guard. A frame that is a callee's states none.
fn oblige(
  mut walk: Walk,
  frame: Frame,
  kind: ObligationKind,
  node, goal: Int,
  blocked: Option[String],
) {
  if !frame.emit || frame.guard == walk.no {
    return
  }
  mut held := frame.facts
  if frame.guard != walk.yes {
    mut held.push(
      Fact { origin: PathNode { node }, stamp: frame.code, term: frame.guard },
    )
  }
  at := if node < 0 {
    0
  } else {
    node
  }
  mut part := 0
  for earlier in walk.stated.drop(walk.first_of_definition) {
    if earlier.obligation.node == at {
      part += 1
    }
  }
  mut walk.stated.push(Stated {
    kind,
    obligation: Obligation {
      definition: frame.name,
      code_hash: frame.code,
      stamp: frame.stamp,
      node: at,
      part,
      facts: held,
      goal,
    },
    blocked: if sort_at(walk, term: goal) == BooleanSort {
      blocked
    } else {
      "the condition is no Boolean term"
    },
  })
}

/// States an obligation whose goal is `true` or `false`.
fn oblige_constant(
  mut walk: Walk,
  frame: Frame,
  kind: ObligationKind,
  node: Int,
  holds_: Bool,
  blocked: Option[String],
) {
  goal := if holds_ {
    walk.yes
  } else {
    walk.no
  }
  oblige(mut walk, frame, kind, node, goal, blocked)
}

/// Why an obligation with a written proof is not stated to the ladder (SPEC.md 8.2): its proof goes to the kernel alone.
pub fn kernel_reason() -> String {
  "its written proof goes to the kernel"
}

/// Whether a body is `?primitive`: the backend gives the function's code, and a proof knows it by its contracts.
fn is_primitive(_body: Expression) -> Bool {
  match _body.form {
    tree.Hole { .. } => true,
    Block { statements, result } => statements.len() == 0
      && is_primitive(result),
    _ => false,
  }
}

/// The hash of a run that keeps no verdict.
fn no_hash() -> String {
  "00000000000000000000000000000000"
}

/// The two hashes of a top-level definition (SPEC.md 4.7), as hex, found once: its interface hash and its code hash.
fn hashes_of(
  mut walk: Walk,
  module: ModulePath,
  top: Definition,
) -> (String, String) {
  key := key_text(Key { module, id: top.id })
  match (walk.interface_hashes.get(key), walk.code_hashes.get(key)) {
    (Some(interface), Some(code)) => (interface, code),
    _ => {
      found := entry_hashes(own: module, definition: top)
      interface := hexadecimal(found.interface_hash)
      code := hexadecimal(found.code_hash)
      mut walk.interface_hashes.insert(key, value: interface)
      mut walk.code_hashes.insert(key, value: code)
      (interface, code)
    },
  }
}

/// The code hash of the definition that holds a placed function.
pub fn code_hash_of(mut walk: Walk, placed: Placed) -> String {
  hashes_of(mut walk, module: placed.module, top: placed.top).1
}

/// The hash a thing a proof read has now: a callee's interface hash for `contract:KEY`, its code hash for `body:KEY`, a type definition's code hash for `type:KEY`. A text no hash equals when the thing is gone.
pub fn current_hash(mut walk: Walk, origin: String) -> String {
  if origin.starts_with("contract:") {
    match walk.places.get(origin.slice(from: 9, to: origin.byte_len())) {
      Some(placed) => hashes_of(
        mut walk,
        module: placed.module,
        top: placed.top,
      ).0,
      None => no_hash(),
    }
  } else if origin.starts_with("body:") {
    match walk.places.get(origin.slice(from: 5, to: origin.byte_len())) {
      Some(placed) => hashes_of(
        mut walk,
        module: placed.module,
        top: placed.top,
      ).1,
      None => "gone",
    }
  } else if origin.starts_with("type:") {
    match walk.logic.index.entries.get(
      origin.slice(from: 5, to: origin.byte_len()),
    ) {
      Some(lower_index.TypeEntry { module, definition, .. }) => hashes_of(
        mut walk,
        module,
        top: definition,
      ).1,
      _ => "gone",
    }
  } else {
    "gone"
  }
}

/// The interface hash of a callee, as hex; the callee's contract becomes something the definition being walked depends on.
fn interface_stamp(mut walk: Walk, key: String) -> String {
  text := match walk.places.get(key) {
    Some(placed) => if walk.hashing {
      hashes_of(mut walk, module: placed.module, top: placed.top).0
    } else {
      no_hash()
    },
    None => no_hash(),
  }
  mut walk.depends.insert(key: "contract:" + key, value: text)
  if !walk.relied_on.contains(key) {
    mut walk.relied_on.push(key)
  }
  text
}

/// A frame for reading part of another definition at a call or a type: no binder yet, the caller's guard, no obligation stated.
fn frame_for(
  caller: Frame,
  module: ModulePath,
  name: String,
  origin: FrameOrigin,
  stamp: String,
  at: Int,
) -> Frame {
  Frame {
    module,
    name: caller.name,
    prefix: f"{caller.prefix}at {at}: ",
    env: Dict {},
    before: Dict {},
    subject: -1,
    guard: caller.guard,
    facts: [],
    returned: [],
    emit: false,
    origin,
    stamp,
    code: caller.code,
    own: None,
    depth: caller.depth + 1,
  }
}

/// What a type says of a value: a machine integer's range, a named refinement's predicate, and a refinement written in place when its start is known. Each as a term with the origin it would have as a fact and whether it is a range.
fn type_claims(
  mut walk: Walk,
  mut frame: Frame,
  type_: Expression,
  start, value: Int,
) -> List[(Origin, Int, Bool)] {
  mut claims: List[(Origin, Int, Bool)] = []
  match type_.form {
    Refinement { base, predicate } => {
      claims = type_claims(mut walk, mut frame, type_: base, start, value)
      if start >= 0 {
        kept := frame.subject
        mut frame.subject = value
        term := eval(
          mut walk,
          mut frame,
          expression: predicate,
          start: start + size(ExpressionNode(base)),
        )
        mut frame.subject = kept
        mut claims.push(
          (
            origin_at(frame, node: node_at(expression: type_, start)),
            term,
            false,
          ),
        )
      }
    },
    Global { key } => {
      match machine_integer(index: walk.logic.index, key) {
        Some(kind) => {
          (least, most) := integer_range(kind)
          low := integer(terms: mut walk.logic.terms, value: least)
          high := integer(terms: mut walk.logic.terms, value: most)
          above := apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.LessEqual,
            arguments: [low, value],
          ) except walk.yes
          below := apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.LessEqual,
            arguments: [value, high],
          ) except walk.yes
          mut claims.push(
            (
              EncodingAxiom { axiom: "range of " + key_text(key) },
              both(mut walk, left: above, right: below),
              true,
            ),
          )
        },
        None => match type_definition_of(index: walk.logic.index, key) {
          Some(definition) => match definition.form {
            TypeDefinition { type_parameters, value: value_, .. } => match value_.form {
              Refinement { .. } => {
                mut start_ := 0
                for type_parameter in type_parameters {
                  start_ += size(TypeParameterNode(type_parameter))
                }
                name := key_text(key)
                stamp := interface_stamp(mut walk, key: name)
                mut inner := frame_for(
                  caller: frame,
                  module: key.module,
                  name,
                  origin: TypeFrame { refined: name },
                  stamp,
                  at: 0,
                )
                for claim in type_claims(
                  mut walk,
                  frame: mut inner,
                  type_: value_,
                  start: start_,
                  value,
                ) {
                  mut claims.push((
                    if claim.2 {
                      claim.0
                    } else {
                      TypeRefinement { refined: name }
                    },
                    claim.1,
                    claim.2,
                  ))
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
fn take_type_facts(
  mut walk: Walk,
  mut frame: Frame,
  type_: Expression,
  start, value: Int,
) {
  for claim in type_claims(mut walk, mut frame, type_, start, value) {
    stamp := frame.stamp
    take_fact(mut walk, mut frame, origin: claim.0, stamp, term: claim.1)
  }
}

/// States what a type says of a value as obligations at a node.
fn oblige_type(
  mut walk: Walk,
  frame, reader: Frame,
  type_: Expression,
  start, value, node: Int,
) {
  mut reader_ := reader
  for claim in type_claims(mut walk, frame: mut reader_, type_, start, value) {
    kind := if claim.2 {
      IntegerInRange
    } else {
      RefinementGiven {
        refined: match claim.0 {
          TypeRefinement { refined } => refined,
          _ => "written in place",
        },
      }
    }
    oblige(mut walk, frame, kind, node, goal: claim.1, blocked: None)
  }
}

/// The datatype a term's sort names, when it names one.
fn datatype_at(walk: Walk, term: Int) -> Option[String] {
  match sort_at(walk, term) {
    DatatypeSort { name } => name,
    _ => None,
  }
}

/// Whether a datatype has a constructor of a name.
fn has_constructor(walk: Walk, datatype, constructor: String) -> Bool {
  match datatype_named(terms: walk.logic.terms, name: datatype) {
    Some(declaration) => declaration.constructors.any(
      constructor_ -> constructor_.name == constructor,
    ),
    None => false,
  }
}

/// The constructor a key names among a datatype's: a member declared in the sum, or a type declared elsewhere that the sum lists.
fn constructor_of(walk: Walk, datatype: String, named: Key) -> Option[String] {
  if has_constructor(walk, datatype, constructor: f"{named.id}") {
    return f"{named.id}"
  }
  elsewhere := "is " + key_text(named)
  if has_constructor(walk, datatype, constructor: elsewhere) {
    return elsewhere
  }
  if has_constructor(walk, datatype, constructor: whole_constructor()) {
    return whole_constructor()
  }
  None
}

/// Whether a value matches a pattern, as a term; each binding's node gets its value. A pattern the encoder does not read is an unknown condition.
fn matches(
  mut walk: Walk,
  mut frame: Frame,
  pattern: Pattern,
  start, value: Int,
) -> Int {
  node := if start < 0 {
    -1
  } else {
    start + size(PatternNode(pattern)) - 1
  }
  match pattern.form {
    Wildcard => walk.yes,
    Binding { .. } => {
      if node >= 0 {
        mut frame.env.insert(key: node, value)
      }
      match pattern.type_ {
        Some(declared) => take_type_facts(
          mut walk,
          mut frame,
          type_: declared,
          start: -1,
          value,
        ),
        None => (),
      }
      walk.yes
    },
    LiteralPattern { value: value_ } => {
      literal := eval(mut walk, mut frame, expression: value_, start)
      apply(
        terms: mut walk.logic.terms,
        operator: smt_terms.Equal,
        arguments: [value, literal],
      ) except fresh(mut walk, frame, node, role: "matches", sort: BooleanSort)
    },
    NamedPattern { named, inner } => {
      datatype := datatype_at(walk, term: value) or {
        return fresh(mut walk, frame, node, role: "matches", sort: BooleanSort)
      }
      constructor := constructor_of(walk, datatype, named) or {
        return fresh(mut walk, frame, node, role: "matches", sort: BooleanSort)
      }
      is_made := apply(
        terms: mut walk.logic.terms,
        operator: smt_terms.IsConstructor { datatype, constructor },
        arguments: [value],
      ) except walk.yes
      rest := match inner.form {
        RecordPattern { .. } => parts_match(
          mut walk,
          mut frame,
          pattern: inner,
          start,
          value,
          datatype,
          constructor,
        ),
        TuplePattern { .. } => parts_match(
          mut walk,
          mut frame,
          pattern: inner,
          start,
          value,
          datatype,
          constructor,
        ),
        Wildcard => walk.yes,
        _ => match apply(
          terms: mut walk.logic.terms,
          operator: smt_terms.FieldOf { datatype, constructor, field: "0" },
          arguments: [value],
        ) {
          Ok(payload) => matches(
            mut walk,
            mut frame,
            pattern: inner,
            start,
            value: payload,
          ),
          Err(_) => matches(mut walk, mut frame, pattern: inner, start, value),
        },
      }
      both(mut walk, left: is_made, right: rest)
    },
    RecordPattern { .. } => match datatype_at(walk, term: value) {
      Some(datatype) => parts_match(
        mut walk,
        mut frame,
        pattern,
        start,
        value,
        datatype,
        constructor: whole_constructor(),
      ),
      None => fresh(mut walk, frame, node, role: "matches", sort: BooleanSort),
    },
    TuplePattern { .. } => match datatype_at(walk, term: value) {
      Some(datatype) => parts_match(
        mut walk,
        mut frame,
        pattern,
        start,
        value,
        datatype,
        constructor: whole_constructor(),
      ),
      None => fresh(mut walk, frame, node, role: "matches", sort: BooleanSort),
    },
    _ => fresh(mut walk, frame, node, role: "matches", sort: BooleanSort),
  }
}

/// Whether the fields of a constructed value match the parts of a record or a tuple pattern.
fn parts_match(
  mut walk: Walk,
  mut frame: Frame,
  pattern: Pattern,
  start, value: Int,
  datatype, constructor: String,
) -> Int {
  mut condition := walk.yes
  mut next := start
  match pattern.form {
    RecordPattern { fields, .. } => {
      for part in fields {
        field := apply(
          terms: mut walk.logic.terms,
          operator: smt_terms.FieldOf {
            datatype,
            constructor,
            field: f"{part.field.id}",
          },
          arguments: [value],
        ) except fresh(
          mut walk,
          frame,
          node: next,
          role: "field",
          sort: BooleanSort,
        )
        matched := matches(
          mut walk,
          mut frame,
          pattern: part.pattern,
          start: next,
          value: field,
        )
        condition = both(mut walk, left: condition, right: matched)
        if next >= 0 {
          next += size(PatternNode(part.pattern))
        }
      }
    },
    TuplePattern { elements } => {
      mut place := 0
      for element in elements {
        field := apply(
          terms: mut walk.logic.terms,
          operator: smt_terms.FieldOf {
            datatype,
            constructor,
            field: f"{place}",
          },
          arguments: [value],
        ) except fresh(
          mut walk,
          frame,
          node: next,
          role: "field",
          sort: BooleanSort,
        )
        matched := matches(
          mut walk,
          mut frame,
          pattern: element,
          start: next,
          value: field,
        )
        condition = both(mut walk, left: condition, right: matched)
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
fn joined(
  mut walk: Walk,
  frame: Frame,
  condition: Int,
  then, otherwise: Dict[Int, Int],
  node: Int,
) -> Dict[Int, Int] {
  mut result := otherwise
  for entry in then.items() {
    (binder, value) := entry
    match otherwise.get(binder) {
      Some(other) => if other != value {
        mut result.insert(
          key: binder,
          value: chosen(
            mut walk,
            frame,
            condition,
            then: value,
            otherwise: other,
            node,
          ),
        )
      },
      None => mut result.insert(key: binder, value),
    }
  }
  result
}

/// The local a place starts at: `xs` for `xs[i].f`.
fn root_local(_place: Expression) -> Option[Int] {
  match _place.form {
    Local { binder } => binder,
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
fn takes_mutably(walk: Walk, target: Target, parameter: Key) -> Bool {
  match target {
    Static { definition, .. } => match walk.places.get(key_text(definition)) {
      Some(placed) => match signature_of(placed.function) {
        Some(signature) => signature.parameters.any(
          parameter_ -> parameter_.id == Some(parameter.id)
            && parameter_.mode == Mutable,
        ),
        None => true,
      },
      None => true,
    },
    _ => true,
  }
}

/// Adds the locals that the nodes at and below `node` may change: assigned ones, and those passed to a `mut` parameter.
fn changed_locals(walk: Walk, node: Node, mut found: List[Int]) {
  match node {
    StatementNode(statement) => match statement {
      Assign { place, .. } => match root_local(place) {
        Some(binder) => if !found.contains(binder) {
          mut found.push(binder)
        },
        None => (),
      },
      _ => (),
    },
    ExpressionNode(expression) => match expression.form {
      Call { target, arguments } => {
        for argument in arguments {
          if takes_mutably(walk, target, parameter: argument.parameter) {
            match root_local(argument.value) {
              Some(binder) => if !found.contains(binder) {
                mut found.push(binder)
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
  for child in children(node) {
    changed_locals(walk, node: child, mut found)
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
fn loops_or_calls(node: Node, key: String) -> Bool {
  match node {
    StatementNode(statement) => match statement {
      While { .. } => true,
      _ => children(node).any(child -> loops_or_calls(node: child, key)),
    },
    ExpressionNode(expression) => match expression.form {
      Call { target, .. } => match target {
        Static { definition, .. } => key_text(definition) == key
          || children(node).any(child -> loops_or_calls(node: child, key)),
        _ => children(node).any(child -> loops_or_calls(node: child, key)),
      },
      _ => children(node).any(child -> loops_or_calls(node: child, key)),
    },
    _ => children(node).any(child -> loops_or_calls(node: child, key)),
  }
}

/// Adds the functions the nodes at and below `node` call.
fn called(node: Node, mut found: List[String]) {
  match node {
    ExpressionNode(expression) => match expression.form {
      Call { target, .. } => match target {
        Static { definition, .. } => if !found.contains(key_text(definition)) {
          mut found.push(key_text(definition))
        },
        _ => (),
      },
      _ => (),
    },
    _ => (),
  }
  for child in children(node) {
    called(node: child, mut found)
  }
}

/// Whether a function ends with no proof needed: its body has no loop, and it calls only functions that end so, never one that is being asked about (itself, or one that calls back). The first rung of termination (SPEC.md 8.3): a body is read in a proof only once this, or a proof, says it ends.
fn ends_plainly(mut walk: Walk, key: String, mut asking: List[String]) -> Bool {
  match walk.ends_plainly.get(key) {
    Some(known) => return known,
    None => (),
  }
  if asking.contains(key) {
    return false
  }
  placed := walk.places.get(key) or { return true }
  body := match signature_of(placed.function) {
    Some(signature) => signature.body or { return true },
    None => return true,
  }
  mut asking.push(key)
  mut ends := !loops_or_calls(node: ExpressionNode(body), key)
  if ends {
    mut callees: List[String] = []
    called(node: ExpressionNode(body), found: mut callees)
    for callee in callees {
      if ends && !ends_plainly(mut walk, key: callee, mut asking) {
        ends = false
      }
    }
  }
  mut walk.ends_plainly.insert(key, value: ends)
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
fn written_as_equal(walk: Walk, target: Target) -> Bool {
  match target {
    Static { definition, written_as } => {
      in_core := definition.module.package == "core"
      match written_as {
        Some(method) => match entry_of(index: walk.logic.index, key: method) {
          Some(TraitMethodEntry { implemented, name, .. }) => in_core
            && name == "eq"
            && Some(implemented) == walk.logic.keys.eq_trait,
          _ => false,
        },
        None => false,
      }
    },
    _ => false,
  }
}

/// A call's value, with the obligations it carries and the facts it gives.
fn eval_call(
  mut walk: Walk,
  mut frame: Frame,
  expression: Expression,
  start: Int,
  target: Target,
  arguments: List[Argument],
) -> Int {
  node := node_at(expression, start)
  mut next := start
  match target {
    Value { function } => {
      _ := eval(mut walk, mut frame, expression: function, start: next)
      if next >= 0 {
        next += size(ExpressionNode(function))
      }
    },
    _ => (),
  }
  mut values: List[Int] = []
  for argument in arguments {
    mut values.push(
      eval(mut walk, mut frame, expression: argument.value, start: next),
    )
    if next >= 0 {
      next += size(ExpressionNode(argument.value))
    }
  }
  definition := match target {
    Static { definition: called_key, .. } => called_key,
    _ => {
      havoc_arguments(
        mut walk,
        mut frame,
        target,
        arguments,
        node,
        by_contract: false,
      )
      result := unread(mut walk, frame, expression, node, role: "call")
      match expression.type_ {
        Some(declared) => take_type_facts(
          mut walk,
          mut frame,
          type_: declared,
          start: -1,
          value: result,
        ),
        None => (),
      }
      return result
    },
  }
  name := key_text(definition)
  call_role := "call of " + name_of(index: walk.logic.index, key: definition)
  match entry_of(index: walk.logic.index, key: definition) {
    Some(PrimitiveEntry { name: primitive }) => {
      match integer_operator(primitive) {
        Some(found) => {
          (operator, divides) := found
          if values.all(value -> sort_at(walk, term: value) == IntegerSort) {
            if divides && values.len() == 2 {
              zero := integer(terms: mut walk.logic.terms, value: 0)
              nonzero := apply(
                terms: mut walk.logic.terms,
                operator: smt_terms.Distinct,
                arguments: [values[1], zero],
              ) except walk.yes
              oblige(
                mut walk,
                frame,
                kind: DivisorNotZero,
                node,
                goal: nonzero,
                blocked: None,
              )
            }
            result := made(
              mut walk,
              frame,
              operator,
              arguments: values,
              expression,
              node,
            )
            match expression.type_ {
              Some(declared) => oblige_type(
                mut walk,
                frame,
                reader: frame,
                type_: declared,
                start: -1,
                value: result,
                node,
              ),
              None => (),
            }
            return result
          }
        },
        None => (),
      }
      if (primitive == "word_of" || primitive == "value_of")
        && values.len() == 1 {
        match (
          machine_integer_of(walk, expression: arguments[0].value),
          machine_integer_of(walk, expression),
        ) {
          (Some(from), Some(to)) => if (from.width < 64 || from.signed == 1)
            && to.width == 64
            && to.signed == 1 {
            return values[0]
          },
          _ => (),
        }
      }
      if primitive.starts_with("Conversion.")
        && values.len() == 1
        && sort_at(walk, term: values[0]) == IntegerSort {
        match expression.type_ {
          Some(declared) => if sort_of(logic: mut walk.logic, type_: declared)
            == IntegerSort {
            return values[0]
          },
          None => (),
        }
      }
    },
    _ => (),
  }
  if written_as_equal(walk, target)
    && values.len() == 2
    && sort_at(walk, term: values[0]) == sort_at(walk, term: values[1]) {
    return made(
      mut walk,
      frame,
      operator: smt_terms.Equal,
      arguments: values,
      expression,
      node,
    )
  }
  if (Some(definition) == walk.logic.keys.list_len
    || Some(definition) == walk.logic.keys.byte_len)
    && values.len() == 1 {
    match sort_at(walk, term: values[0]) {
      SequenceSort { .. } => return made(
        mut walk,
        frame,
        operator: smt_terms.SequenceLength,
        arguments: values,
        expression,
        node,
      ),
      _ => (),
    }
  }
  if Some(definition) == walk.logic.keys.panic {
    oblige_constant(
      mut walk,
      frame,
      kind: PanicUnreachable,
      node,
      holds_: false,
      blocked: None,
    )
  }
  if Some(definition) == walk.logic.keys.list_push && values.len() == 2 {
    match root_of_argument(arguments, place: 0) {
      Some(binder) => {
        unit := apply(
          terms: mut walk.logic.terms,
          operator: smt_terms.SequenceUnit,
          arguments: [values[1]],
        ) except walk.no
        match apply(
          terms: mut walk.logic.terms,
          operator: smt_terms.SequenceConcat,
          arguments: [values[0], unit],
        ) {
          Ok(longer) => {
            mut frame.env.insert(key: binder, value: longer)
            return walk.yes
          },
          Err(_) => (),
        }
      },
      None => (),
    }
  }
  indexed := match target {
    Static { written_as, .. } => match written_as {
      Some(method) => match entry_of(index: walk.logic.index, key: method) {
        Some(TraitMethodEntry { implemented, name: method_name, .. }) => Some(
          implemented,
        )
          == walk.logic.keys.index_trait
          && method_name == "at",
        _ => false,
      },
      None => false,
    },
    _ => false,
  }
  if (indexed || Some(definition) == walk.logic.keys.list_item)
    && values.len() == 2
    && sort_at(walk, term: values[1]) == IntegerSort {
    match sort_at(walk, term: values[0]) {
      SequenceSort { .. } => {
        zero := integer(terms: mut walk.logic.terms, value: 0)
        length := apply(
          terms: mut walk.logic.terms,
          operator: smt_terms.SequenceLength,
          arguments: [values[0]],
        ) except zero
        low := apply(
          terms: mut walk.logic.terms,
          operator: smt_terms.LessEqual,
          arguments: [zero, values[1]],
        ) except walk.yes
        high := apply(
          terms: mut walk.logic.terms,
          operator: smt_terms.Less,
          arguments: [values[1], length],
        ) except walk.yes
        measured := both(mut walk, left: low, right: high)
        oblige(
          mut walk,
          frame,
          kind: IndexInRange,
          node,
          goal: measured,
          blocked: None,
        )
        result := made(
          mut walk,
          frame,
          operator: smt_terms.SequenceAt,
          arguments: values,
          expression,
          node,
        )
        match expression.type_ {
          Some(declared) => take_type_facts(
            mut walk,
            mut frame,
            type_: declared,
            start: -1,
            value: result,
          ),
          None => (),
        }
        return result
      },
      _ => (),
    }
  }
  placed := walk.places.get(name) or {
    havoc_arguments(
      mut walk,
      mut frame,
      target,
      arguments,
      node,
      by_contract: false,
    )
    result := unread(mut walk, frame, expression, node, role: call_role)
    match expression.type_ {
      Some(declared) => take_type_facts(
        mut walk,
        mut frame,
        type_: declared,
        start: -1,
        value: result,
      ),
      None => (),
    }
    return result
  }
  signature := signature_of(placed.function) or {
    return unread(mut walk, frame, expression, node, role: call_role)
  }
  layout := layout_of(placed)
  stamp := interface_stamp(mut walk, key: name)
  mut callee := frame_for(
    caller: frame,
    module: placed.module,
    name,
    origin: ContractFrame { callee: name },
    stamp,
    at: node,
  )
  mut place := 0
  for parameter in signature.parameters {
    value := match parameter.id {
      Some(id) => {
        mut given: Option[Int] = None
        mut at := 0
        for argument in arguments {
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
        mut callee.env.insert(key: layout.parameters[place], value: term)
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
        Some(term) => oblige_type(
          mut walk,
          frame,
          reader: callee,
          type_: parameter.type_,
          start: layout.parameter_types[place],
          value: term,
          node,
        ),
        None => (),
      }
    }
    place += 1
  }
  place = 0
  for contract in signature.contracts {
    match contract.form {
      Requires { condition } => if place < layout.contracts.len() {
        goal := eval(
          mut walk,
          frame: mut callee,
          expression: condition,
          start: layout.contracts[place],
        )
        oblige(
          mut walk,
          frame: Frame { ...frame, facts: frame.facts + callee.facts },
          kind: CalleeRequires { callee: name },
          node,
          goal,
          blocked: None,
        )
      },
      _ => (),
    }
    place += 1
  }
  if frame.emit {
    match frame.own {
      Some(own) => if key_text(Key { module: own.module, id: own.function.id })
        == name {
        state_decrease(mut walk, frame, own, signature, layout, callee, node)
      },
      None => (),
    }
  }
  by_contract := match signature.body {
    Some(body) => is_primitive(body),
    None => true,
  }
  shown_role := if by_contract {
    "result of " + name_of(index: walk.logic.index, key: definition)
  } else {
    call_role
  }
  mut result := result_unknown(
    mut walk,
    frame,
    expression,
    node,
    role: shown_role,
  )
  pure_callee := match placed.function.form {
    Extern { pure_: pure_extern, .. } => pure_extern,
    _ => by_contract,
  }
  if by_contract
    && pure_callee
    && signature.type_parameters.len() == 0
    && signature.parameters.all(
      parameter -> parameter.mode != Mutable
        && parameter.mode != tree.Capability,
    ) {
    result_sort := sort_at(walk, term: result)
    match applied(
      mut walk,
      callee: name,
      arguments: values,
      result: result_sort,
    ) {
      Some(term) => {
        mut walk.gaps.insert(
          key: term,
          value: f"the {shown_role}, known by its contract alone",
        )
        result = term
      },
      None => (),
    }
  }
  mut asking: List[String] = []
  all_plain := signature.parameters.all(parameter -> parameter.mode != Mutable)
  match signature.body {
    Some(body) => if all_plain
      && !is_primitive(body)
      && frame.depth < 2
      && layout.body >= 0
      && ends_plainly(mut walk, key: name, mut asking) {
      code := if walk.hashing {
        hashes_of(mut walk, module: placed.module, top: placed.top).1
      } else {
        no_hash()
      }
      mut walk.depends.insert(key: "body:" + name, value: code)
      mut inside := frame_for(
        caller: frame,
        module: placed.module,
        name,
        origin: BodyFrame { callee: name },
        stamp: code,
        at: node,
      )
      mut inside.env = callee.env
      mut inside.before = callee.env
      mut inside.own = Some(placed)
      mut inside.emit = false
      last := eval(
        mut walk,
        frame: mut inside,
        expression: body,
        start: layout.body,
      )
      mut value := last
      mut index := inside.returned.len() - 1
      while index >= 0 {
        (condition, returned) := inside.returned[index]
        value = chosen(
          mut walk,
          frame,
          condition,
          then: returned,
          otherwise: value,
          node,
        )
        index -= 1
      }
      if sort_at(walk, term: value) == sort_at(walk, term: result) {
        result = value
      }
      for fact in inside.facts {
        mut frame.facts.push(fact)
      }
    },
    None => (),
  }
  havoc_arguments(mut walk, mut frame, target, arguments, node, by_contract)
  place = 0
  for parameter in signature.parameters {
    if parameter.mode == Mutable && place < layout.parameters.len() {
      match parameter.id {
        Some(id) => {
          mut at := 0
          for argument in arguments {
            if argument.parameter.id == id {
              match root_local(argument.value) {
                Some(binder) => match frame.env.get(binder) {
                  Some(after) => if at < values.len()
                    && sort_at(walk, term: after)
                      == sort_at(walk, term: values[at]) {
                    mut callee.env.insert(
                      key: layout.parameters[place],
                      value: after,
                    )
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
      for claim in type_claims(
        mut walk,
        frame: mut callee,
        type_: declared,
        start: layout.result,
        value: result,
      ) {
        mut callee.facts.push(Fact {
          origin: if claim.2 {
            claim.0
          } else {
            CalleeContract { callee: name }
          },
          stamp,
          term: guarded(mut walk, frame, term: claim.1),
        })
      }
    },
    None => (),
  }
  place = 0
  for contract in signature.contracts {
    match contract.form {
      Ensures { condition } => if place < layout.contracts.len() {
        promised := eval(
          mut walk,
          frame: mut callee,
          expression: condition,
          start: layout.contracts[place],
        )
        if sort_at(walk, term: promised) == BooleanSort {
          mut callee.facts.push(
            Fact {
              origin: CalleeContract { callee: name },
              stamp,
              term: guarded(mut walk, frame, term: promised),
            },
          )
        }
      },
      _ => (),
    }
    place += 1
  }
  for fact in callee.facts {
    mut frame.facts.push(fact)
  }
  result
}

/// A pure callee with no body to read and no type parameter, applied to its arguments: one function of the logic for each callee and sorts, so two calls with equal arguments give equal results (SPEC.md 8.3). None when its sorts can't be declared.
fn applied(
  mut walk: Walk,
  callee: String,
  arguments: List[Int],
  result: Sort,
) -> Option[Int] {
  sorts := [sort_at(walk, term: argument) for argument in arguments]
  function := f"{callee}({join(parts: [smt_terms.sort_text(sort).replace(old_: "|", new: "") for sort in sorts], separator: ",")})"
  if !smt_terms.is_symbol_text(function) {
    return None
  }
  match smt_terms.function_named(terms: walk.logic.terms, name: function) {
    Some(declared) => if declared.result != result {
      return None
    },
    None => match smt_terms.declare_function(
      terms: mut walk.logic.terms,
      declaration: smt_terms.FunctionDeclaration {
        name: function,
        parameters: sorts,
        result,
      },
    ) {
      Ok(_) => (),
      Err(_) => return None,
    },
  }
  match apply(
    terms: mut walk.logic.terms,
    operator: smt_terms.Call { function },
    arguments,
  ) {
    Ok(term) => term,
    Err(_) => None,
  }
}

/// The machine integer type of an expression, when it has one. A word holds a value of a signed type, or of an unsigned one under 64 bits, as itself: `word_of` from such a type to `s64`, and `value_of` to `s64`, are the value.
fn machine_integer_of(
  walk: Walk,
  expression: Expression,
) -> Option[IntegerKind] {
  machine_integer(
    index: walk.logic.index,
    key: head_key(unrefined(expression.type_?))?,
  )
}

/// A term that holds where the frame's guard does.
fn guarded(mut walk: Walk, frame: Frame, term: Int) -> Int {
  if frame.guard == walk.yes {
    term
  } else {
    apply(
      terms: mut walk.logic.terms,
      operator: smt_terms.Implies,
      arguments: [frame.guard, term],
    ) except walk.yes
  }
}

/// The local the argument at `place` starts at.
fn root_of_argument(arguments: List[Argument], place: Int) -> Option[Int] {
  match arguments.get(place) {
    Some(argument) => root_local(argument.value),
    None => None,
  }
}

/// Gives each local passed to a `mut` parameter a value nothing is known of. With `by_contract` the callee has no body to read (an extern, a `?primitive`).
fn havoc_arguments(
  mut walk: Walk,
  mut frame: Frame,
  target: Target,
  arguments: List[Argument],
  node: Int,
  by_contract: Bool,
) {
  mut place := 0
  for argument in arguments {
    if takes_mutably(walk, target, parameter: argument.parameter) {
      match root_local(argument.value) {
        Some(binder) => match frame.env.get(binder) {
          Some(current) => {
            sort := sort_at(walk, term: current)
            after := fresh(
              mut walk,
              frame,
              node,
              role: if by_contract {
                f"result of {place}"
              } else {
                f"after {place}"
              },
              sort,
            )
            mut frame.env.insert(key: binder, value: after)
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
fn state_decrease(
  mut walk: Walk,
  frame: Frame,
  own: Placed,
  signature: Signature,
  layout: Layout,
  callee: Frame,
  node: Int,
) {
  mut reader := callee
  mut place := 0
  for contract in signature.contracts {
    match contract.form {
      Decreases { measures } => match measures.first() {
        Some(measure) => if place < layout.contracts.len()
          && measures.len() == 1 {
          after := eval(
            mut walk,
            frame: mut reader,
            expression: measure,
            start: layout.contracts[place],
          )
          mut start := Frame { ...frame, env: frame.before, emit: false }
          start_value := eval(
            mut walk,
            frame: mut start,
            expression: measure,
            start: layout.contracts[place],
          )
          zero := integer(terms: mut walk.logic.terms, value: 0)
          down := apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.Less,
            arguments: [after, start_value],
          ) except walk.no
          bounded := apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.LessEqual,
            arguments: [zero, start_value],
          ) except walk.no
          measured := both(mut walk, left: down, right: bounded)
          oblige(
            mut walk,
            frame,
            kind: Terminates,
            node,
            goal: measured,
            blocked: None,
          )
          return
        } else {
          oblige_constant(
            mut walk,
            frame,
            kind: Terminates,
            node,
            holds_: false,
            blocked: "a `decreases` of several measures",
          )
          return
        },
        None => (),
      },
      _ => (),
    }
    place += 1
  }
  for parameter in layout.parameters {
    match callee.env.get(parameter) {
      Some(given) => match frame.before.get(parameter) {
        Some(whole) => if is_part_of(walk, part: given, whole) {
          oblige_constant(
            mut walk,
            frame,
            kind: Terminates,
            node,
            holds_: true,
            blocked: None,
          )
          return
        },
        None => (),
      },
      None => (),
    }
  }
  for parameter in layout.parameters {
    match callee.env.get(parameter) {
      Some(given) => match frame.before.get(parameter) {
        Some(whole) => if sort_at(walk, term: whole) == IntegerSort {
          zero := integer(terms: mut walk.logic.terms, value: 0)
          down := apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.Less,
            arguments: [given, whole],
          ) except walk.no
          bounded := apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.LessEqual,
            arguments: [zero, given],
          ) except walk.no
          measured := both(mut walk, left: down, right: bounded)
          mut walk.soft.insert(
            key: walk.stated.len(),
            value: "the measure tried (the first integer parameter) does not go down: write a `decreases`",
          )
          oblige(
            mut walk,
            frame,
            kind: Terminates,
            node,
            goal: measured,
            blocked: None,
          )
          return
        },
        None => (),
      },
      None => (),
    }
  }
  oblige_constant(
    mut walk,
    frame,
    kind: Terminates,
    node,
    holds_: false,
    blocked: "no measure was found: write a `decreases`",
  )
}

/// Whether a term is a field, at any depth, of another: structural recursion on a sum.
fn is_part_of(walk: Walk, part, whole: Int) -> Bool
  decreases part {
  if !smt_terms.has_term(terms: walk.logic.terms, id: part) {
    return false
  }
  match walk.logic.terms.nodes[part].form {
    Apply { operator, arguments } => match operator {
      smt_terms.FieldOf { .. } => match arguments.first() {
        Some(inner) => inner == whole
          || inner < part && is_part_of(walk, part: inner, whole),
        None => false,
      },
      _ => false,
    },
    _ => false,
  }
}

/// The value of an expression that starts at `start` among its definition's nodes (-1 when it is no node), in a frame.
fn eval(
  mut walk: Walk,
  mut frame: Frame,
  expression: Expression,
  start: Int,
) -> Int {
  node := node_at(expression, start)
  match expression.form {
    Integer { value } => match value {
      Small(number) => integer(terms: mut walk.logic.terms, value: number),
      tree.Large(bytes) => {
        mut number := 0
        mut place := bytes.len() - 1
        while place >= 0
          decreases place + 1 {
          number = number * 256 + bytes[place]
          place -= 1
        }
        integer(terms: mut walk.logic.terms, value: number)
      },
    },
    tree.Text { value } => {
      bytes := value.bytes()
      if bytes.len() > 64 {
        return unread(mut walk, frame, expression, node, role: "a long text")
      }
      mut units: List[Int] = []
      for byte in bytes {
        code := integer(terms: mut walk.logic.terms, value: Int(byte))
        mut units.push(
          apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.SequenceUnit,
            arguments: [code],
          ) except walk.no,
        )
      }
      if units.len() == 0 {
        smt_terms.empty_sequence(
          terms: mut walk.logic.terms,
          element: IntegerSort,
        ) except walk.no
      } else if units.len() == 1 {
        units[0]
      } else {
        made(
          mut walk,
          frame,
          operator: smt_terms.SequenceConcat,
          arguments: units,
          expression,
          node,
        )
      }
    },
    Break { .. } => {
      mut frame.guard = walk.no
      walk.yes
    },
    tree.Continue => {
      oblige_constant(
        mut walk,
        frame,
        kind: InvariantAfterPass,
        node,
        holds_: false,
        blocked: "a pass that ends by `continue`",
      )
      mut frame.guard = walk.no
      walk.yes
    },
    Local { binder } => match frame.env.get(binder) {
      Some(term) => term,
      None => {
        made_now := unread(
          mut walk,
          frame,
          expression,
          node: binder,
          role: "local",
        )
        mut frame.env.insert(key: binder, value: made_now)
        made_now
      },
    },
    Global { key } => {
      if Some(key) == walk.logic.keys.true_atom {
        return walk.yes
      }
      if Some(key) == walk.logic.keys.false_atom {
        return walk.no
      }
      sort := match expression.type_ {
        Some(declared) => sort_of(logic: mut walk.logic, type_: declared),
        None => BooleanSort,
      }
      match sort {
        DatatypeSort { name: datatype } => if has_constructor(
          walk,
          datatype,
          constructor: f"{key.id}",
        ) {
          return made(
            mut walk,
            frame,
            operator: smt_terms.Construct {
              datatype,
              constructor: f"{key.id}",
            },
            arguments: [],
            expression,
            node,
          )
        },
        _ => (),
      }
      standing := Standing {
        definition: key_text(key),
        node: 0,
        role: "constant",
      }
      unknown(terms: mut walk.logic.terms, standing, sort) except walk.yes
    },
    It => if frame.subject >= 0 {
      frame.subject
    } else {
      unread(mut walk, frame, expression, node, role: "it")
    },
    Old { value } => {
      mut earlier := Frame { ...frame, env: frame.before, emit: false }
      eval(mut walk, frame: mut earlier, expression: value, start)
    },
    Call { target, arguments } => eval_call(
      mut walk,
      mut frame,
      expression,
      start,
      target,
      arguments,
    ),
    Construct { named, value } => {
      sort := match expression.type_ {
        Some(declared) => sort_of(logic: mut walk.logic, type_: declared),
        None => BooleanSort,
      }
      datatype := match sort {
        DatatypeSort { name } => name,
        _ => {
          _ := eval(mut walk, mut frame, expression: value, start)
          return unread(mut walk, frame, expression, node, role: "value")
        },
      }
      constructor := constructor_of(walk, datatype, named) or {
        _ := eval(mut walk, mut frame, expression: value, start)
        return unread(mut walk, frame, expression, node, role: "value")
      }
      parts := match value.form {
        RecordLiteral { base, fields } => if base is None {
          mut next := start
          mut found: List[Int] = []
          for field in fields {
            mut found.push(
              eval(mut walk, mut frame, expression: field.value, start: next),
            )
            if next >= 0 {
              next += size(ExpressionNode(field.value))
            }
          }
          found
        } else {
          [eval(mut walk, mut frame, expression: value, start)]
        },
        Tuple { elements } => {
          mut next := start
          mut found: List[Int] = []
          for element in elements {
            mut found.push(
              eval(mut walk, mut frame, expression: element, start: next),
            )
            if next >= 0 {
              next += size(ExpressionNode(element))
            }
          }
          found
        },
        _ => [eval(mut walk, mut frame, expression: value, start)],
      }
      made(
        mut walk,
        frame,
        operator: smt_terms.Construct { datatype, constructor },
        arguments: parts,
        expression,
        node,
      )
    },
    Tuple { elements } => {
      if elements.len() == 0 {
        return walk.yes
      }
      mut next := start
      mut parts: List[Int] = []
      for element in elements {
        mut parts.push(
          eval(mut walk, mut frame, expression: element, start: next),
        )
        if next >= 0 {
          next += size(ExpressionNode(element))
        }
      }
      match expression.type_ {
        Some(declared) => match sort_of(
          logic: mut walk.logic,
          type_: declared,
        ) {
          DatatypeSort { name: datatype } => made(
            mut walk,
            frame,
            operator: smt_terms.Construct {
              datatype,
              constructor: whole_constructor(),
            },
            arguments: parts,
            expression,
            node,
          ),
          _ => unread(mut walk, frame, expression, node, role: "value"),
        },
        None => unread(mut walk, frame, expression, node, role: "value"),
      }
    },
    FieldAccess { record, field } => {
      whole := eval(mut walk, mut frame, expression: record, start)
      match datatype_at(walk, term: whole) {
        Some(datatype) => {
          read := if has_constructor(
            walk,
            datatype,
            constructor: whole_constructor(),
          ) {
            made(
              mut walk,
              frame,
              operator: smt_terms.FieldOf {
                datatype,
                constructor: whole_constructor(),
                field: f"{field.id}",
              },
              arguments: [whole],
              expression,
              node,
            )
          } else {
            shared_field(
              mut walk,
              frame,
              datatype,
              field: f"{field.id}",
              whole,
              expression,
              node,
            )
          }
          match expression.type_ {
            Some(declared) => take_type_facts(
              mut walk,
              mut frame,
              type_: declared,
              start: -1,
              value: read,
            ),
            None => (),
          }
          read
        },
        None => unread(mut walk, frame, expression, node, role: "field"),
      }
    },
    TupleElement { tuple, index } => {
      whole := eval(mut walk, mut frame, expression: tuple, start)
      match datatype_at(walk, term: whole) {
        Some(datatype) => {
          read := made(
            mut walk,
            frame,
            operator: smt_terms.FieldOf {
              datatype,
              constructor: whole_constructor(),
              field: f"{index}",
            },
            arguments: [whole],
            expression,
            node,
          )
          match expression.type_ {
            Some(declared) => take_type_facts(
              mut walk,
              mut frame,
              type_: declared,
              start: -1,
              value: read,
            ),
            None => (),
          }
          read
        },
        None => unread(mut walk, frame, expression, node, role: "element"),
      }
    },
    ListLiteral { elements } => {
      mut next := start
      mut units: List[Int] = []
      for element in elements {
        value := eval(mut walk, mut frame, expression: element, start: next)
        mut units.push(
          apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.SequenceUnit,
            arguments: [value],
          ) except walk.no,
        )
        if next >= 0 {
          next += size(ExpressionNode(element))
        }
      }
      if units.len() == 1 {
        units[0]
      } else if units.len() >= 2 {
        made(
          mut walk,
          frame,
          operator: smt_terms.SequenceConcat,
          arguments: units,
          expression,
          node,
        )
      } else {
        match expression.type_ {
          Some(declared) => match sort_of(
            logic: mut walk.logic,
            type_: declared,
          ) {
            SequenceSort { element } => smt_terms.empty_sequence(
              terms: mut walk.logic.terms,
              element,
            ) except unread(mut walk, frame, expression, node, role: "value"),
            _ => unread(mut walk, frame, expression, node, role: "value"),
          },
          None => unread(mut walk, frame, expression, node, role: "value"),
        }
      }
    },
    Block { statements, result } => {
      mut next := start
      for statement in statements {
        run(mut walk, mut frame, statement, start: next)
        if next >= 0 {
          next += size(StatementNode(statement))
        }
      }
      eval(mut walk, mut frame, expression: result, start: next)
    },
    If { condition, then, otherwise } => {
      tested := eval(mut walk, mut frame, expression: condition, start)
      then_start := if start < 0 {
        -1
      } else {
        start + size(ExpressionNode(condition))
      }
      else_start := if start < 0 {
        -1
      } else {
        then_start + size(ExpressionNode(then))
      }
      outer := frame.guard
      env := frame.env
      mut frame.guard = both(mut walk, left: outer, right: tested)
      first := eval(mut walk, mut frame, expression: then, start: then_start)
      then_env := frame.env
      then_guard := frame.guard
      mut frame.env = env
      denied := negation(mut walk, term: tested)
      mut frame.guard = both(mut walk, left: outer, right: denied)
      second := eval(
        mut walk,
        mut frame,
        expression: otherwise,
        start: else_start,
      )
      mut frame.env = joined(
        mut walk,
        frame,
        condition: tested,
        then: then_env,
        otherwise: frame.env,
        node,
      )
      then_whole := both(mut walk, left: outer, right: tested)
      else_whole := both(mut walk, left: outer, right: denied)
      mut frame.guard = if then_guard == then_whole
        && frame.guard == else_whole {
        outer
      } else {
        either(mut walk, left: then_guard, right: frame.guard)
      }
      if sort_at(walk, term: first) == sort_at(walk, term: second) {
        chosen(
          mut walk,
          frame,
          condition: tested,
          then: first,
          otherwise: second,
          node,
        )
      } else if then_guard == walk.no {
        second
      } else if frame.guard == walk.no || else_whole == walk.no {
        first
      } else {
        unread(mut walk, frame, expression, node, role: "value")
      }
    },
    Match { subject, name, arms } => {
      value := eval(mut walk, mut frame, expression: subject, start)
      mut next := if start < 0 {
        -1
      } else {
        start + size(ExpressionNode(subject))
      }
      match name {
        Some(pattern) => {
          _ := matches(mut walk, mut frame, pattern, start: next, value)
          if next >= 0 {
            next += size(PatternNode(pattern))
          }
        },
        None => (),
      }
      outer := frame.guard
      env := frame.env
      mut open := outer
      mut conditions: List[Int] = []
      mut results: List[Int] = []
      mut ends: List[Int] = []
      mut envs: List[Dict[Int, Int]] = []
      for arm in arms {
        mut frame.env = env
        mut frame.guard = open
        mut matched := matches(
          mut walk,
          mut frame,
          pattern: arm.pattern,
          start: next,
          value,
        )
        mut body_start := if next < 0 {
          -1
        } else {
          next + size(PatternNode(arm.pattern))
        }
        match arm.condition {
          Some(condition) => {
            mut frame.guard = both(mut walk, left: open, right: matched)
            held := eval(
              mut walk,
              mut frame,
              expression: condition,
              start: body_start,
            )
            matched = both(mut walk, left: matched, right: held)
            if body_start >= 0 {
              body_start += size(ExpressionNode(condition))
            }
          },
          None => (),
        }
        mut frame.guard = both(mut walk, left: open, right: matched)
        mut results.push(
          eval(mut walk, mut frame, expression: arm.body, start: body_start),
        )
        mut conditions.push(matched)
        mut ends.push(frame.guard)
        mut envs.push(frame.env)
        denied := negation(mut walk, term: matched)
        open = both(mut walk, left: open, right: denied)
        if next >= 0 {
          next += size(ArmNode(arm))
        }
      }
      mut result := -1
      mut merged := env
      mut guard := walk.no
      mut index := arms.len() - 1
      while index >= 0 {
        if result < 0 {
          result = results[index]
          merged = envs[index]
        } else if sort_at(walk, term: results[index])
          == sort_at(walk, term: result) {
          result = chosen(
            mut walk,
            frame,
            condition: conditions[index],
            then: results[index],
            otherwise: result,
            node,
          )
          merged = joined(
            mut walk,
            frame,
            condition: conditions[index],
            then: envs[index],
            otherwise: merged,
            node,
          )
        } else if ends[index] != walk.no {
          result = unread(mut walk, frame, expression, node, role: "value")
          merged = joined(
            mut walk,
            frame,
            condition: conditions[index],
            then: envs[index],
            otherwise: merged,
            node,
          )
        }
        guard = either(mut walk, left: guard, right: ends[index])
        index -= 1
      }
      mut frame.env = merged
      mut frame.guard = if ends.all(end -> end != walk.no) {
        outer
      } else {
        guard
      }
      if result < 0 {
        unread(mut walk, frame, expression, node, role: "value")
      } else {
        result
      }
    },
    Return { value } => {
      returned := eval(mut walk, mut frame, expression: value, start)
      state_ensures(mut walk, mut frame, value: returned, node)
      reached := frame.guard
      mut frame.returned.push((reached, returned))
      mut frame.guard = walk.no
      unread(mut walk, frame, expression, node, role: "never")
    },
    And { left, right } => {
      first := eval(mut walk, mut frame, expression: left, start)
      outer := frame.guard
      mut frame.guard = both(mut walk, left: outer, right: first)
      second := eval(
        mut walk,
        mut frame,
        expression: right,
        start: if start < 0 {
          -1
        } else {
          start + size(ExpressionNode(left))
        },
      )
      mut frame.guard = outer
      both(mut walk, left: first, right: second)
    },
    Or { left, right } => {
      first := eval(mut walk, mut frame, expression: left, start)
      outer := frame.guard
      denied := negation(mut walk, term: first)
      mut frame.guard = both(mut walk, left: outer, right: denied)
      second := eval(
        mut walk,
        mut frame,
        expression: right,
        start: if start < 0 {
          -1
        } else {
          start + size(ExpressionNode(left))
        },
      )
      mut frame.guard = outer
      either(mut walk, left: first, right: second)
    },
    Implies { left, right } => {
      first := eval(mut walk, mut frame, expression: left, start)
      outer := frame.guard
      mut frame.guard = both(mut walk, left: outer, right: first)
      second := eval(
        mut walk,
        mut frame,
        expression: right,
        start: if start < 0 {
          -1
        } else {
          start + size(ExpressionNode(left))
        },
      )
      mut frame.guard = outer
      denied := negation(mut walk, term: first)
      either(mut walk, left: denied, right: second)
    },
    Iff { left, right } => {
      first := eval(mut walk, mut frame, expression: left, start)
      second := eval(
        mut walk,
        mut frame,
        expression: right,
        start: if start < 0 {
          -1
        } else {
          start + size(ExpressionNode(left))
        },
      )
      made(
        mut walk,
        frame,
        operator: smt_terms.Iff,
        arguments: [first, second],
        expression,
        node,
      )
    },
    Not { value } => {
      inner := eval(mut walk, mut frame, expression: value, start)
      if sort_at(walk, term: inner) == BooleanSort {
        negation(mut walk, term: inner)
      } else {
        unread(mut walk, frame, expression, node, role: "value")
      }
    },
    Is { subject, pattern } => {
      value := eval(mut walk, mut frame, expression: subject, start)
      matches(
        mut walk,
        mut frame,
        pattern,
        start: if start < 0 {
          -1
        } else {
          start + size(ExpressionNode(subject))
        },
        value,
      )
    },
    _ => unread(mut walk, frame, expression, node, role: form_name(expression)),
  }
}

/// A field every member of a sum has (SPEC.md 3.4, `with`): the field of the member the value is made by. The unknown of its node when a member lacks the field.
fn shared_field(
  mut walk: Walk,
  frame: Frame,
  datatype, field: String,
  whole: Int,
  expression: Expression,
  node: Int,
) -> Int {
  declaration := datatype_named(terms: walk.logic.terms, name: datatype) or {
    return unread(mut walk, frame, expression, node, role: "field")
  }
  if declaration.constructors.len() == 0
    || !declaration.constructors.all(
      constructor -> constructor.fields.any(declared -> declared.name == field),
    ) {
    return unread(mut walk, frame, expression, node, role: "field")
  }
  mut value := -1
  for constructor in declaration.constructors {
    read := apply(
      terms: mut walk.logic.terms,
      operator: smt_terms.FieldOf {
        datatype,
        constructor: constructor.name,
        field,
      },
      arguments: [whole],
    ) except { return unread(mut walk, frame, expression, node, role: "field") }
    if value < 0 {
      value = read
    } else {
      is_made := apply(
        terms: mut walk.logic.terms,
        operator: smt_terms.IsConstructor {
          datatype,
          constructor: constructor.name,
        },
        arguments: [whole],
      ) except {
        return unread(mut walk, frame, expression, node, role: "field")
      }
      value = chosen(
        mut walk,
        frame,
        condition: is_made,
        then: read,
        otherwise: value,
        node,
      )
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
    RecordLiteral { .. } => "a record written in place",
    tree.Comptime { .. } => "comptime",
    tree.Hole { .. } => "a hole",
    Break { .. } => "break",
    tree.Continue => "continue",
    _ => "a form of types or tasks",
  }
}

/// Runs a statement that starts at `start`.
fn run(mut walk: Walk, mut frame: Frame, statement: Statement, start: Int) {
  node := if start < 0 {
    -1
  } else {
    start + size(StatementNode(statement)) - 1
  }
  match statement {
    Bind { pattern, value } => {
      term := eval(
        mut walk,
        mut frame,
        expression: value,
        start: if start < 0 {
          -1
        } else {
          start + size(PatternNode(pattern))
        },
      )
      _ := matches(mut walk, mut frame, pattern, start, value: term)
      match pattern.type_ {
        Some(declared) => if pattern.form is (Binding { .. }) {
          if value.type_ != Some(declared) {
            oblige_type(
              mut walk,
              frame,
              reader: frame,
              type_: declared,
              start: -1,
              value: term,
              node,
            )
          }
          take_type_facts(
            mut walk,
            mut frame,
            type_: declared,
            start: -1,
            value: term,
          )
        },
        None => (),
      }
    },
    Assign { place, value } => {
      term := eval(
        mut walk,
        mut frame,
        expression: value,
        start: if start < 0 {
          -1
        } else {
          start + size(ExpressionNode(place))
        },
      )
      match place.form {
        Local { binder } => mut frame.env.insert(key: binder, value: term),
        _ => match root_local(place) {
          Some(binder) => match frame.env.get(binder) {
            Some(current) => {
              sort := sort_at(walk, term: current)
              after := fresh(mut walk, frame, node, role: "assigned", sort)
              mut frame.env.insert(key: binder, value: after)
            },
            None => (),
          },
          None => (),
        },
      }
    },
    Assert { condition, proof } => {
      goal := eval(mut walk, mut frame, expression: condition, start)
      oblige(
        mut walk,
        frame,
        kind: Asserted,
        node,
        goal,
        blocked: if proof is Some(_) {
          kernel_reason()
        } else {
          None
        },
      )
      origin := origin_at(frame, node)
      code := frame.code
      take_fact(mut walk, mut frame, origin, stamp: code, term: goal)
    },
    Evaluate { value } => {
      _ := eval(mut walk, mut frame, expression: value, start)
    },
    Debug { .. } => (),
    While { condition, invariants, decreases_: measures, body } => {
      run_loop(
        mut walk,
        mut frame,
        statement,
        start,
        condition: condition,
        invariants,
        measures,
        body,
        head: start,
        node,
        iterated: -1,
        element: None,
      )
    },
    For { pattern, iterable, invariants, decreases_: measures, body, .. } => {
      iterated := eval(
        mut walk,
        mut frame,
        expression: iterable,
        start: if start < 0 {
          -1
        } else {
          start + size(PatternNode(pattern))
        },
      )
      after_head := if start < 0 {
        -1
      } else {
        start + size(PatternNode(pattern)) + size(ExpressionNode(iterable))
      }
      element := match iterable.type_ {
        Some(declared) => if head_key(unrefined(declared))
          == walk.logic.keys.list {
          type_arguments(unrefined(declared)).first()
        } else {
          None
        },
        None => None,
      }
      run_loop(
        mut walk,
        mut frame,
        statement,
        start,
        condition: None,
        invariants,
        measures,
        body,
        head: after_head,
        node,
        iterated,
        element,
      )
    },
    _ => (),
  }
}

/// A loop, known by its invariants (SPEC.md 8.3): each stated on entry; every local the body may change then stands for any pass; the invariants and the condition are taken, the body run, each invariant stated after the pass and the measure stated to go down. After the loop those locals stand for the state it left, where the invariants hold and the condition does not; nothing is known of it when the body breaks out; a body that returns leaves that state reached only when the loop was left.
fn run_loop(
  mut walk: Walk,
  mut frame: Frame,
  statement: Statement,
  start: Int,
  condition: Option[Expression],
  invariants, measures: List[Expression],
  body: Expression,
  head, node, iterated: Int,
  element: Option[Expression],
) {
  mut invariant_start := match condition {
    Some(condition_) => if head < 0 {
      -1
    } else {
      head + size(ExpressionNode(condition_))
    },
    None => head,
  }
  first_invariant := invariant_start
  for stated_invariant in invariants {
    goal := eval(
      mut walk,
      mut frame,
      expression: stated_invariant,
      start: invariant_start,
    )
    oblige(
      mut walk,
      frame,
      kind: InvariantOnEntry,
      node: node_at(expression: stated_invariant, start: invariant_start),
      goal,
      blocked: None,
    )
    if invariant_start >= 0 {
      invariant_start += size(ExpressionNode(stated_invariant))
    }
  }
  mut measure_start := invariant_start
  mut body_start := measure_start
  for measure in measures {
    if body_start >= 0 {
      body_start += size(ExpressionNode(measure))
    }
  }
  mut changed: List[Int] = []
  changed_locals(walk, node: StatementNode(statement), found: mut changed)
  for binder in changed {
    match frame.env.get(binder) {
      Some(current) => {
        sort := sort_at(walk, term: current)
        any_pass := fresh(
          mut walk,
          frame,
          node,
          role: f"in pass {binder}",
          sort,
        )
        mut frame.env.insert(key: binder, value: any_pass)
      },
      None => (),
    }
  }
  match statement {
    For { pattern, .. } => {
      sort := match pattern.type_ {
        Some(declared) => sort_of(logic: mut walk.logic, type_: declared),
        None => BooleanSort,
      }
      item := fresh(mut walk, frame, node, role: "item", sort)
      take_item_facts(mut walk, mut frame, iterated, item, node)
      match pattern.type_ {
        Some(declared) => take_type_facts(
          mut walk,
          mut frame,
          type_: declared,
          start: -1,
          value: item,
        ),
        None => (),
      }
      match element {
        Some(declared) => take_type_facts(
          mut walk,
          mut frame,
          type_: declared,
          start: -1,
          value: item,
        ),
        None => (),
      }
      _ := matches(mut walk, mut frame, pattern, start, value: item)
    },
    _ => (),
  }
  mut at := first_invariant
  for stated_invariant in invariants {
    held := eval(mut walk, mut frame, expression: stated_invariant, start: at)
    origin := origin_at(
      frame,
      node: node_at(expression: stated_invariant, start: at),
    )
    code := frame.code
    take_fact(mut walk, mut frame, origin, stamp: code, term: held)
    if at >= 0 {
      at += size(ExpressionNode(stated_invariant))
    }
  }
  outer := frame.guard
  loop_env := frame.env
  tested := match condition {
    Some(condition_) => eval(
      mut walk,
      mut frame,
      expression: condition_,
      start: head,
    ),
    None => fresh(mut walk, frame, node, role: "more items", sort: BooleanSort),
  }
  mut frame.guard = both(mut walk, left: outer, right: tested)
  before := match measures.first() {
    Some(measure) => Some(
      eval(mut walk, mut frame, expression: measure, start: measure_start),
    ),
    None => None,
  }
  _ := eval(mut walk, mut frame, expression: body, start: body_start)
  at = first_invariant
  for stated_invariant in invariants {
    goal := eval(mut walk, mut frame, expression: stated_invariant, start: at)
    oblige(
      mut walk,
      frame,
      kind: InvariantAfterPass,
      node: node_at(expression: stated_invariant, start: at),
      goal,
      blocked: None,
    )
    if at >= 0 {
      at += size(ExpressionNode(stated_invariant))
    }
  }
  match condition {
    Some(looped) => match before {
      Some(start_value) => match measures.first() {
        Some(measure) => {
          after := eval(
            mut walk,
            mut frame,
            expression: measure,
            start: measure_start,
          )
          zero := integer(terms: mut walk.logic.terms, value: 0)
          down := apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.Less,
            arguments: [after, start_value],
          ) except walk.no
          bounded := apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.LessEqual,
            arguments: [zero, start_value],
          ) except walk.no
          measured := both(mut walk, left: down, right: bounded)
          oblige(
            mut walk,
            frame,
            kind: Terminates,
            node,
            goal: measured,
            blocked: if measures.len() == 1 {
              None
            } else {
              "a `decreases` of several measures"
            },
          )
        },
        None => (),
      },
      None => {
        mut reader := Frame { ...frame, emit: false }
        again := eval(
          mut walk,
          frame: mut reader,
          expression: looped,
          start: head,
        )
        inferred := if continues(ExpressionNode(body)) {
          None
        } else {
          match (
            measure_of(mut walk, condition: tested),
            measure_of(mut walk, condition: again),
          ) {
            (Some(start_value), Some(after)) => Some((start_value, after)),
            _ => None,
          }
        }
        match inferred {
          Some(found) => {
            zero := integer(terms: mut walk.logic.terms, value: 0)
            down := apply(
              terms: mut walk.logic.terms,
              operator: smt_terms.Less,
              arguments: [found.1, found.0],
            ) except walk.no
            bounded := apply(
              terms: mut walk.logic.terms,
              operator: smt_terms.LessEqual,
              arguments: [zero, found.0],
            ) except walk.no
            measured := both(mut walk, left: down, right: bounded)
            mut walk.soft.insert(
              key: walk.stated.len(),
              value: "the measure tried (from the loop's condition) does not go down: write a `decreases`",
            )
            oblige(
              mut walk,
              frame,
              kind: Terminates,
              node,
              goal: measured,
              blocked: None,
            )
          },
          None => oblige_constant(
            mut walk,
            frame,
            kind: Terminates,
            node,
            holds_: false,
            blocked: "a `while` with no `decreases`, and no measure found in its condition",
          ),
        }
      },
    },
    None => (),
  }
  mut frame.env = loop_env
  mut frame.guard = outer
  for binder in changed {
    match frame.env.get(binder) {
      Some(current) => {
        sort := sort_at(walk, term: current)
        after := fresh(
          mut walk,
          frame,
          node,
          role: f"after the loop {binder}",
          sort,
        )
        mut frame.env.insert(key: binder, value: after)
      },
      None => (),
    }
  }
  if returns(ExpressionNode(body)) {
    left := fresh(
      mut walk,
      frame,
      node,
      role: "left the loop",
      sort: BooleanSort,
    )
    mut frame.guard = both(mut walk, left: outer, right: left)
  }
  if breaks(ExpressionNode(body)) {
    return
  }
  at = first_invariant
  for stated_invariant in invariants {
    held := eval(mut walk, mut frame, expression: stated_invariant, start: at)
    origin := origin_at(
      frame,
      node: node_at(expression: stated_invariant, start: at),
    )
    code := frame.code
    take_fact(mut walk, mut frame, origin, stamp: code, term: held)
    if at >= 0 {
      at += size(ExpressionNode(stated_invariant))
    }
  }
  match condition {
    Some(condition_) => {
      again := eval(mut walk, mut frame, expression: condition_, start: head)
      denied := negation(mut walk, term: again)
      origin := origin_at(frame, node)
      code := frame.code
      take_fact(mut walk, mut frame, origin, stamp: code, term: denied)
    },
    None => (),
  }
}

/// What a loop's item is known to be from what the loop goes through (an instance the encoder makes, SPEC.md 8.2): an item of a list is the list's value at some place in range; an item of a range of integers lies in the range.
fn take_item_facts(
  mut walk: Walk,
  mut frame: Frame,
  iterated, item, node: Int,
) {
  if iterated < 0 {
    return
  }
  origin := origin_at(frame, node)
  code := frame.code
  match sort_at(walk, term: iterated) {
    SequenceSort { element } => if element == sort_at(walk, term: item) {
      place := fresh(
        mut walk,
        frame,
        node,
        role: "item place",
        sort: IntegerSort,
      )
      zero := integer(terms: mut walk.logic.terms, value: 0)
      length := apply(
        terms: mut walk.logic.terms,
        operator: smt_terms.SequenceLength,
        arguments: [iterated],
      ) except zero
      low := apply(
        terms: mut walk.logic.terms,
        operator: smt_terms.LessEqual,
        arguments: [zero, place],
      ) except walk.yes
      high := apply(
        terms: mut walk.logic.terms,
        operator: smt_terms.Less,
        arguments: [place, length],
      ) except walk.yes
      at_place := apply(
        terms: mut walk.logic.terms,
        operator: smt_terms.SequenceAt,
        arguments: [iterated, place],
      ) except item
      same := apply(
        terms: mut walk.logic.terms,
        operator: smt_terms.Equal,
        arguments: [item, at_place],
      ) except walk.yes
      take_fact(mut walk, mut frame, origin, stamp: code, term: low)
      take_fact(mut walk, mut frame, origin, stamp: code, term: high)
      take_fact(mut walk, mut frame, origin, stamp: code, term: same)
    },
    DatatypeSort { name: datatype } => {
      inclusive := datatype.starts_with(walk.logic.range_inclusive_name)
      if sort_at(walk, term: item) != IntegerSort
        || !(inclusive || datatype.starts_with(walk.logic.range_name)) {
        return
      }
      declaration := datatype_named(
        terms: walk.logic.terms,
        name: datatype,
      ) or return
      whole := declaration.constructors.first() or return
      if whole.fields.len() != 2 {
        return
      }
      first := apply(
        terms: mut walk.logic.terms,
        operator: smt_terms.FieldOf {
          datatype,
          constructor: whole.name,
          field: whole.fields[0].name,
        },
        arguments: [iterated],
      ) except item
      second := apply(
        terms: mut walk.logic.terms,
        operator: smt_terms.FieldOf {
          datatype,
          constructor: whole.name,
          field: whole.fields[1].name,
        },
        arguments: [iterated],
      ) except item
      low := apply(
        terms: mut walk.logic.terms,
        operator: smt_terms.LessEqual,
        arguments: [first, item],
      ) except walk.yes
      high := apply(
        terms: mut walk.logic.terms,
        operator: if inclusive {
          smt_terms.LessEqual
        } else {
          smt_terms.Less
        },
        arguments: [item, second],
      ) except walk.yes
      take_fact(mut walk, mut frame, origin, stamp: code, term: low)
      take_fact(mut walk, mut frame, origin, stamp: code, term: high)
    },
    _ => (),
  }
}

/// A measure inferred from a loop's condition (SPEC.md 8.3): for `low < high` or `low <= high`, alone or the first such part of an `&&`, how far `low` is from passing `high`. It is at least zero wherever the condition holds.
fn measure_of(mut walk: Walk, condition: Int) -> Option[Int] {
  if !smt_terms.has_term(terms: walk.logic.terms, id: condition) {
    return None
  }
  match walk.logic.terms.nodes[condition].form {
    Apply { operator, arguments } => {
      if operator == smt_terms.And {
        for argument in arguments {
          match measure_of(mut walk, condition: argument) {
            Some(found) => return found,
            None => (),
          }
        }
        return None
      }
      if arguments.len() != 2
        || sort_at(walk, term: arguments[0]) != IntegerSort {
        return None
      }
      if operator == smt_terms.Less {
        Some(
          apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.Subtract,
            arguments: [arguments[1], arguments[0]],
          ) except { return None },
        )
      } else if operator == smt_terms.Greater {
        Some(
          apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.Subtract,
            arguments: [arguments[0], arguments[1]],
          ) except { return None },
        )
      } else if operator == smt_terms.LessEqual {
        gap := apply(
          terms: mut walk.logic.terms,
          operator: smt_terms.Subtract,
          arguments: [arguments[1], arguments[0]],
        ) except { return None }
        one := integer(terms: mut walk.logic.terms, value: 1)
        Some(
          apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.Add,
            arguments: [gap, one],
          ) except { return None },
        )
      } else if operator == smt_terms.GreaterEqual {
        gap := apply(
          terms: mut walk.logic.terms,
          operator: smt_terms.Subtract,
          arguments: [arguments[0], arguments[1]],
        ) except { return None }
        one := integer(terms: mut walk.logic.terms, value: 1)
        Some(
          apply(
            terms: mut walk.logic.terms,
            operator: smt_terms.Add,
            arguments: [gap, one],
          ) except { return None },
        )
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
fn state_ensures(mut walk: Walk, mut frame: Frame, value, node: Int) {
  if !frame.emit {
    return
  }
  own := frame.own or return
  signature := signature_of(own.function) or return
  layout := layout_of(own)
  kept := frame.subject
  mut frame.subject = value
  match signature.result {
    Some(declared) => {
      mut reader := Frame { ...frame, emit: false }
      for claim in type_claims(
        mut walk,
        frame: mut reader,
        type_: declared,
        start: layout.result,
        value,
      ) {
        kind := if claim.2 {
          IntegerInRange
        } else {
          EnsuresAtReturn
        }
        oblige(mut walk, frame, kind, node, goal: claim.1, blocked: None)
      }
    },
    None => (),
  }
  mut place := 0
  for contract in signature.contracts {
    match contract.form {
      Ensures { condition } => if place < layout.contracts.len()
        && !contract.assumed_ {
        mut reader := Frame { ...frame, emit: false }
        goal := eval(
          mut walk,
          frame: mut reader,
          expression: condition,
          start: layout.contracts[place],
        )
        oblige(
          mut walk,
          frame,
          kind: EnsuresAtReturn,
          node,
          goal,
          blocked: None,
        )
      },
      _ => (),
    }
    place += 1
  }
  mut frame.subject = kept
}

/// The obligations of one placed function or law (none for a function whose body is `?primitive`: it is known by its contracts, which nothing checks): the walk's terms and obligations start anew, and hold this definition's alone afterwards. Its parameters are unknowns that meet their types; its `requires` are facts; a law's statement is its goal.
pub fn walk_function(mut walk: Walk, placed: Placed) {
  mut walk.stated = []
  mut walk.gaps = Dict {}
  mut walk.soft = Dict {}
  code := if walk.hashing {
    hashes_of(mut walk, module: placed.module, top: placed.top).1
  } else {
    no_hash()
  }
  mut walk.depends = Dict {}
  mut walk.logic.touched = Dict {}
  mut walk.code = code
  mut walk.stamp = no_hash()
  signature := signature_of(placed.function) or return
  body := signature.body or return
  if is_primitive(body) {
    return
  }
  layout := layout_of(placed)
  name := key_text(Key { module: placed.module, id: placed.function.id })
  mut fresh_terms := empty_terms()
  mut walk.yes = boolean(terms: mut fresh_terms, value: true)
  mut walk.no = boolean(terms: mut fresh_terms, value: false)
  mut walk.logic.terms = fresh_terms
  mut walk.stated = []
  mut walk.gaps = Dict {}
  first := 0
  mut walk.first_of_definition = first
  mut walk.made_unknowns = 0
  mut relied := walk.relied_on
  mut walk.relied_on = []
  mut frame := Frame {
    module: placed.module,
    name,
    prefix: "",
    env: Dict {},
    before: Dict {},
    subject: -1,
    guard: walk.yes,
    facts: [],
    returned: [],
    emit: true,
    origin: OwnFrame,
    stamp: code,
    code,
    own: placed,
    depth: 0,
  }
  mut place := 0
  for parameter in signature.parameters {
    if place < layout.parameters.len() {
      sort := sort_of(
        logic: mut walk.logic,
        type_: own_type(placed, type_: parameter.type_),
      )
      value := fresh(
        mut walk,
        frame,
        node: layout.parameters[place],
        role: "parameter",
        sort,
      )
      mut seen: List[String] = []
      if holds_refined_parts(
        walk,
        node: ExpressionNode(below_top(walk, type_: parameter.type_)),
        mut seen,
      ) {
        mut walk.gaps.insert(
          key: value,
          value: "a parameter with refined or sized parts, known only where the code reads them",
        )
      }
      mut frame.env.insert(key: layout.parameters[place], value)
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
          if parameter.type_.form is tree.SelfType {
            take_type_facts(
              mut walk,
              mut frame,
              type_: own_type(placed, type_: parameter.type_),
              start: -1,
              value,
            )
          } else {
            take_type_facts(
              mut walk,
              mut frame,
              type_: parameter.type_,
              start: layout.parameter_types[place],
              value,
            )
          }
          if frame.facts.len() > count
            && parameter.type_.form is (Refinement { .. }) {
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
        required := eval(
          mut walk,
          frame: mut reader,
          expression: condition,
          start: layout.contracts[place],
        )
        mut frame.facts = reader.facts
        take_fact(
          mut walk,
          mut frame,
          origin: OwnCode {
            node: node_at(expression: condition, start: layout.contracts[place]),
          },
          stamp: code,
          term: required,
        )
        constrained = true
      },
      _ => (),
    }
    place += 1
  }
  if constrained {
    oblige_constant(
      mut walk,
      frame,
      kind: RequiresCanBeMet,
      node: layout.body,
      holds_: false,
      blocked: None,
    )
  }
  value := eval(mut walk, mut frame, expression: body, start: layout.body)
  body_node := node_at(expression: body, start: layout.body)
  match placed.function.form {
    Law { proof, .. } => {
      oblige(
        mut walk,
        frame,
        kind: LawHolds,
        node: body_node,
        goal: value,
        blocked: if proof is Some(_) {
          kernel_reason()
        } else {
          None
        },
      )
    },
    _ => state_ensures(mut walk, mut frame, value, node: body_node),
  }
  mut dependencies: List[String] = []
  if walk.hashing {
    for entry in walk.logic.touched.items() {
      (type_name, type_key) := entry
      match type_definition_of(index: walk.logic.index, key: type_key) {
        Some(definition) => {
          hash := hashes_of(
            mut walk,
            module: type_key.module,
            top: definition,
          ).1
          mut walk.depends.insert(key: "type:" + type_name, value: hash)
        },
        None => (),
      }
    }
    for origin in walk.depends.keys().sorted() {
      mut dependencies.push(f"{origin}={walk.depends.get(origin) or no_hash()}")
    }
  }
  stamp := if walk.hashing {
    interim_stamp(dependencies)
  } else {
    no_hash()
  }
  mut walk.stamp = stamp
  mut restamped: List[Stated] = []
  mut index := 0
  for stated in walk.stated {
    if index >= first {
      mut restamped.push(
        Stated {
          ...stated,
          obligation: Obligation { ...stated.obligation, stamp },
        },
      )
    } else {
      mut restamped.push(stated)
    }
    index += 1
  }
  mut walk.stated = restamped
  for key in walk.relied_on {
    if !relied.contains(key) {
      mut relied.push(key)
    }
  }
  mut walk.relied_on = relied
}

/// The functions and laws of a package's modules that have something to prove, in the order they are stored: a function with a body, an impl's method with one, a law.
pub fn provable(walk: Walk, package: Package) -> List[Placed] {
  mut found: List[Placed] = []
  for item in package.modules {
    for top in item.module.definitions {
      match top.form {
        Function { .. } => match walk.places.get(
          key_text(Key { module: item.path, id: top.id }),
        ) {
          Some(placed) => mut found.push(placed),
          None => (),
        },
        Law { .. } => match walk.places.get(
          key_text(Key { module: item.path, id: top.id }),
        ) {
          Some(placed) => mut found.push(placed),
          None => (),
        },
        Impl { methods, .. } => {
          for method in methods {
            match walk.places.get(
              key_text(Key { module: item.path, id: method.id }),
            ) {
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
pub fn doubt_of(walk: Walk, obligation: Obligation) -> Option[String] {
  mut roots: List[Int] = [obligation.goal]
  for fact in obligation.facts {
    mut roots.push(fact.term)
  }
  marks := smt_terms.reached(terms: walk.logic.terms, roots)
  mut roles: List[String] = []
  for entry in walk.gaps.items() {
    (term, role) := entry
    if term >= 0 && term < marks.len() && marks[term] && !roles.contains(role) {
      mut roles.push(role)
    }
  }
  if roles.len() == 0 {
    None
  } else {
    join(parts: roles.sorted(), separator: "; ")
  }
}
