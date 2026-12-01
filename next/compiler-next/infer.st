//! Types for expressions (SPEC.md 6.4 to 6.11): each written expression, statement, pattern and type becomes its stored node, checked against the type its place expects or inferred from its parts.

use tree
use types
use world
use walk
use tree.{
  Key,
  ModulePath,
  Id,
  Expression,
  Integer,
  Text,
  Local,
  Global,
  SelfType,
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
  Old,
  RecordType,
  TupleType,
  SumType,
  FunctionType,
  Refinement,
  TypeApplication,
  Hole,
  LiteralNumber,
  Small,
  Large,
  Target,
  Static,
  Bound,
  Value,
  Argument,
  Parameter,
  ParameterMode,
  Plain,
  Mutable,
  Capability,
  AtComptime,
  FieldValue,
  Statement,
  Bind,
  Assign,
  While,
  For,
  Assert,
  Debug,
  Evaluate,
  Pattern,
  Wildcard,
  Binding,
  LiteralPattern,
  NamedPattern,
  RecordPattern,
  ListPattern,
  TuplePattern,
  TypeTest,
  Alternatives,
  FieldPattern,
  Arm,
  Field,
  Assume,
  Calc,
  Decide,
  Decimal,
  Dynamic,
  Lemma,
  Mock,
  Simplify,
  Unfold,
  Witness,
}
use written.{
  WrittenSelectArm,
  WrittenRaceArm,
  WrittenExpression,
  WrittenExpressionForm,
  WrittenInteger,
  WrittenDecimal,
  WrittenText,
  WrittenName,
  WrittenSelfType,
  WrittenIt,
  WrittenMember,
  WrittenApply,
  WrittenBracket,
  WrittenOperator,
  WrittenCore,
  WrittenMarked,
  WrittenLambda,
  WrittenRecord,
  WrittenTuple,
  WrittenList,
  WrittenTupleElement,
  WrittenBlock,
  WrittenIf,
  WrittenMatch,
  WrittenReturn,
  WrittenBreak,
  WrittenContinue,
  WrittenAnd,
  WrittenOr,
  WrittenImplies,
  WrittenIff,
  WrittenNot,
  WrittenIs,
  WrittenScope,
  WrittenSpawn,
  WrittenAwait,
  WrittenSelect,
  WrittenRace,
  WrittenArena,
  WrittenFrozen,
  WrittenMock,
  WrittenOld,
  WrittenComptime,
  WrittenRecordType,
  WrittenTupleType,
  WrittenSumType,
  WrittenDeclared,
  WrittenFunctionType,
  WrittenRefinement,
  WrittenHole,
  WrittenArgument,
  ArgumentMark,
  Unmarked,
  MarkedMutable,
  MarkedCapability,
  MarkedMove,
  Operator,
  OperatorNegate,
  CoreItem,
  CoreOk,
  CoreErr,
  CoreSome,
  CoreNone,
  CoreTrue,
  CoreFalse,
  CoreConcat,
  CoreDisplayText,
  CoreDict,
  CoreSet,
  CoreOption,
  CoreList,
  CoreResult,
  WrittenParameter,
  WrittenFieldValue,
  WrittenFieldGiven,
  WrittenFieldSpread,
  WrittenStatement,
  WrittenBind,
  WrittenAssign,
  WrittenWhile,
  WrittenFor,
  WrittenAssert,
  WrittenDebug,
  WrittenEvaluate,
  WrittenSimplify,
  WrittenFact,
  WrittenUnfold,
  WrittenWitness,
  WrittenAssume,
  WrittenLemma,
  WrittenCalc,
  WrittenDecide,
  WrittenPattern,
  WrittenWildcard,
  WrittenBinding,
  WrittenLiteralPattern,
  WrittenNamedPattern,
  WrittenRecordPattern,
  WrittenListPattern,
  WrittenTuplePattern,
  WrittenTypeTest,
  WrittenAlternatives,
  WrittenArm,
  WrittenField,
}
use world.{
  Type,
  TypeNamed,
  TypeRecord,
  TypeTuple,
  TypeSum,
  TypeFunction,
  TypeRefined,
  TypeGeneric,
  TypeVariable,
  RecordField,
  FunctionParameter,
  Entry,
  TypeEntry,
  MemberEntry,
  FunctionEntry,
  TraitEntry,
  ConstantEntry,
  TestEntry,
  LawEntry,
  TupleShape,
  SumShape,
  DistinctShape,
  FieldInfo,
  MemberInfo,
  AtomPayload,
  RecordPayload,
  TuplePayload,
  WrapperPayload,
  ParameterInfo,
  FunctionInfo,
  FreeFunction,
  TraitMethod,
  ImplMethod,
  ImplInfo,
  substitute,
  substitute_all,
  flattened_members,
  declaring_sum,
  fields_of,
  structural_key,
  structural_id,
  no_key,
}
use builtin_keys.{
  OperatorMethod,
  IntegerType,
  integer_type,
  is_number,
  operator_method,
  range_function,
}
use types.{Solver, resolve, settled, has_variable, head, as_sum}
use patterns.{
  Shape,
  ShapeAny,
  ShapeNode,
  ShapeFields,
  ShapeEither,
  ShapeField,
  MemberConstructor,
  TupleConstructor,
  LiteralConstructor,
  ListConstructor,
  uncovered,
  reachable,
}
use state.{
  FrozenName,
  Linear,
  Lent,
  require_no_leading_underscore,
  State,
  LocalBinding,
  Fact,
  PendingLiteral,
  DeferredOperator,
  SettledTarget,
  Obligation,
  report,
  not_built,
  make,
  make_pattern,
  count_node,
  name_node,
  comment,
  variable,
  find_local,
  bind_local,
  narrow,
  end_narrowing,
  leave_scope,
  is_written_name,
  find_global,
  find_module,
  find_in_module,
  show,
  require_snake_case,
  deferred_module,
  deferred_type,
}

/// An elaborated expression and its type.
pub type Typed = { pub expression: Expression, pub type_: Type }

/// The members of a generic sum whose one field is a type parameter, each
/// with the type that field has in `wanted`.
/// A member that wraps one value, and the type of that value.
type Wrapping = { key: Key, inner: Type, through_distinct: Bool }

/// The underlying type of a `distinct` type, with its key.
/// A `distinct` type's key and what it is over.
type Underlying = { key: Key, underlying: Type }

/// A method found for a call: what it is, its type arguments, what the call
/// runs, and the solver after the receiver's type was matched.
type MethodChoice = {
  info: FunctionInfo,
  instantiation: List[Type],
  target: Target,
  solver: Solver,
}

/// A trait a type parameter's bounds give it: one it names, with its type
/// arguments, or one above such a trait.
type BoundTrait = { trait_: Key, arguments: List[Type], direct: Bool }

/// An impl chosen for an operator, a conversion or `Display.text`: the method
/// that runs, its parameters' keys, its result's type, and the solver after
/// the operands were matched.
type ImplChoice = {
  definition: Key,
  parameters: List[Key],
  result: Type,
  solver: Solver,
}

/// Where each parameter's argument comes from: the index of a written
/// argument, or -1 when none is written for it.
type ArgumentPlan = { sources: List[Int], problems: List[PlanProblem] }

type PlanProblem = { position: Int, message: String }

/// A condition with what it tells of variables when it holds and when it
/// doesn't (SPEC.md 6.5).
type Conditioned = {
  expression: Expression,
  when_true: List[Fact],
  when_false: List[Fact],
}

/// A pattern as stored, what it covers, and the type of what it matches.
type PatternResult = { pattern: Pattern, shape: Shape, matched: Type }

/// Ends the inference of what was elaborated since the last call: checks each
/// integer literal left for later against the type found for it, finds the
/// impl of each operator left for later (into `state.targets`), and reports a
/// type that was never found. Gives each slot's type.
pub fn finish_types(mut _state: State) -> List[Type] {
  for pending in _state.literals {
    default_literals(state: mut _state, declared: pending.type_)
    match top(state: _state, declared: pending.type_) {
      TypeNamed { key, .. } => match integer_type(core: _state.core, key) {
        Some(integer) => if !literal_fits(
          integer,
          value: pending.value,
          negative: pending.negative,
        ) {
          message := f"`{literal_text(value: pending.value, negative: pending.negative)}` does not fit `{show(state: _state, declared: pending.type_)}`"
          report(state: mut _state, position: pending.position, message)
        },
        None => (),
      },
      _ => (),
    }
  }
  for slot in _state.slots {
    default_literals(state: mut _state, declared: slot)
  }
  for obligation in _state.obligations {
    if !meets(
      state: _state,
      solver: _state.solver,
      declared: obligation.type_,
      bound: obligation.bound,
      depth: 0,
    ) {
      wanted := match obligation.bound {
        world.TraitBound { trait_: implemented, .. } => _state.world.names.get(
          implemented,
        ) or "?",
        world.RecordBound { type_: declared } => show(state: _state, declared),
      }
      message_2 := f"`{obligation.callee}` needs a type that meets `{wanted}`, and `{show(state: _state, declared: obligation.type_)}` does not"
      report(
        state: mut _state,
        position: obligation.position,
        message: message_2,
      )
    }
  }
  mut _state.obligations = []
  mut _state.literals = []
  mut place := 0
  for deferred in _state.deferred {
    if place >= _state.targets.len() {
      operand := settled(solver: _state.solver, declared: deferred.operand)
      mut found: Option[SettledTarget] = None
      if !has_variable(operand) {
        mut operands: List[Type] = []
        mut count := 0
        while count < deferred.operands {
          mut operands.push(operand)
          count += 1
        }
        choices := impls_taking(
          state: _state,
          method: deferred.method,
          target: operand,
          operands,
        )
        if choices.len() == 1 {
          for choice in choices {
            found = Some(
              SettledTarget {
                definition: choice.definition,
                parameters: choice.parameters,
              },
            )
          }
        } else if choices.len() == 0
          && deferred.method.trait_ == _state.core.equal.trait_ {
          found = Some(
            SettledTarget {
              definition: deferred.method.method,
              parameters: parameter_keys(
                state: _state,
                method: deferred.method.method,
              ),
            },
          )
        } else {
          message_3 := f"no one impl of `{_state.world.names.get(deferred.method.trait_) or "?"}` takes `{show(state: _state, declared: operand)}`"
          report(
            state: mut _state,
            position: deferred.position,
            message: message_3,
          )
        }
      }
      mut _state.targets.push(found)
    }
    place += 1
  }
  mut slots: List[Type] = []
  mut unknown := false
  mut index := 0
  for slot in _state.slots {
    found := settled(solver: _state.solver, declared: slot)
    if index >= _state.slots_checked && has_variable(found) && !unknown {
      unknown = true
      position_2 := _state.slot_positions.get(index) or 0
      report(
        state: mut _state,
        position: position_2,
        message: "write the type here: it could not be inferred",
      )
    }
    mut slots.push(found)
    index += 1
  }
  mut _state.slots_checked = slots.len()
  slots
}

/// Gives each literal's type still to be found inside a type the type a
/// literal has with no expected type: `Int` for an integer, `Real` for a
/// decimal (SPEC.md 6.4).
fn default_literals(mut state: State, declared: Type) {
  match resolve(solver: state.solver, declared) {
    TypeNamed { arguments, .. } => {
      for argument in arguments {
        default_literals(mut state, declared: argument)
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        default_literals(mut state, declared: field.type_)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        default_literals(mut state, declared: element)
      }
    },
    TypeSum { members } => {
      for member in members {
        default_literals(mut state, declared: member)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        default_literals(mut state, declared: parameter.type_)
      }
      default_literals(mut state, declared: result)
    },
    TypeRefined { base, .. } => default_literals(mut state, declared: base),
    TypeGeneric { .. } => (),
    TypeVariable { index } => if state.solver.integer.get(index) or false {
      right := named(state.core.int)
      _ := unify(mut state, left: TypeVariable { index }, right)
    } else if state.solver.decimal.get(index) or false {
      right_2 := named(state.core.real)
      _ := unify(mut state, left: TypeVariable { index }, right: right_2)
    },
  }
}

fn unify(mut state: State, left, right: Type) -> Bool {
  mut trial := state.solver
  if types.unify(
    solver: mut trial,
    world: state.world,
    core: state.core,
    left,
    right,
  ) {
    mut state.solver = trial
    true
  } else {
    false
  }
}

fn named(_key: Key) -> Type {
  TypeNamed { key: _key, arguments: [] }
}

fn top(state: State, declared: Type) -> Type {
  head(solver: state.solver, world: state.world, declared)
}

/// Whether a literal, negated or not, is a value of a machine integer type
/// (SPEC.md 6.4).
pub fn literal_fits(
  integer: IntegerType,
  value: LiteralNumber,
  negative: Bool,
) -> Bool {
  match value {
    Small(number) => if integer.signed {
      if negative {
        number <= two_to(integer.width - 1)
      } else {
        number < two_to(integer.width - 1)
      }
    } else if negative {
      number == 0
    } else {
      number < two_to(integer.width)
    },
    Large(_) => false,
  }
}

fn two_to(_bits: Int) -> Int {
  mut power := 1
  mut count := 0
  while count < _bits {
    power *= 2
    count += 1
  }
  power
}

fn literal_text(value: LiteralNumber, negative: Bool) -> String {
  sign := if negative {
    "-"
  } else {
    ""
  }
  match value {
    Small(number) => f"{sign}{number}",
    Large(_) => f"{sign}(a number of 2^64 or more)",
  }
}

/// Whether a type meets a bound, as far as is known: a type parameter by its
/// own bounds, a type by an impl, and every type but a function for the
/// traits with a structural impl. A type not found yet is taken to meet it.
fn meets(
  state: State,
  solver: Solver,
  declared: Type,
  bound: world.Bound,
  depth: Int,
) -> Bool {
  subject := head(solver, world: state.world, declared)
  match bound {
    world.RecordBound { type_: wanted } => {
      mut trial := solver
      types.fits(
        solver: mut trial,
        world: state.world,
        core: state.core,
        actual: subject,
        expected: wanted,
      )
    },
    world.TraitBound { trait_: implemented, .. } => match subject {
      TypeVariable { .. } => true,
      TypeGeneric { index } => bound_traits(state, index).any(
        through -> through.trait_ == implemented,
      ),
      TypeFunction { .. } => false,
      _ => {
        if implemented == state.core.equal.trait_
          || implemented == state.core.display_text.trait_
          || implemented == state.core.debug_text.trait_
          || implemented == state.core.hash.trait_ {
          return true
        }
        match subject {
          TypeNamed { key, .. } => if trait_chain(state, start: key).any(
            above -> above == implemented,
          ) {
            return true
          },
          _ => (),
        }
        for place in state.world.impls_of.get(implemented) or [] {
          match state.world.impls.get(place) {
            Some(implementation) => {
              mut trial := solver
              instantiation := fresh_in(
                solver: mut trial,
                count: implementation.generics,
              )
              if targets(
                solver: mut trial,
                state,
                receiver: subject,
                target: substitute(
                  declared: implementation.target,
                  arguments: instantiation,
                ),
              )
                && (depth > 2
                  || bounds_met(
                    state,
                    solver: trial,
                    bounds: implementation.bounds,
                    instantiation,
                    depth: depth + 1,
                  )) {
                return true
              }
            },
            None => (),
          }
        }
        false
      },
    },
  }
}

fn fits(mut state: State, actual, expected: Type) -> Bool {
  mut trial := state.solver
  if types.fits(
    solver: mut trial,
    world: state.world,
    core: state.core,
    actual,
    expected,
  ) {
    mut state.solver = trial
    true
  } else {
    if trial.cyclic {
      mut state.solver.cyclic = true
    }
    false
  }
}

/// The traits the type parameter at `index` is known to implement: those its
/// bounds name, and those above them.
fn bound_traits(state: State, index: Int) -> List[BoundTrait] {
  mut found: List[BoundTrait] = []
  match state.generics.get(index) {
    Some(generic) => {
      for bound in generic.bounds {
        match bound {
          world.TraitBound { trait_: implemented, arguments } => {
            for trait_key in trait_chain(state, start: implemented) {
              if !found.any(earlier -> earlier.trait_ == trait_key) {
                mut found.push(BoundTrait {
                  trait_: trait_key,
                  arguments: if trait_key == implemented {
                    arguments
                  } else {
                    []
                  },
                  direct: trait_key == implemented,
                })
              }
            }
          },
          world.RecordBound { .. } => (),
        }
      }
    },
    None => (),
  }
  found
}

/// A trait and the traits above it, the trait first.
fn trait_chain(state: State, start: Key) -> List[Key] {
  mut chain := [start]
  mut place := 0
  while place < chain.len() {
    match chain.get(place) {
      Some(current) => match state.world.traits.get(current) {
        Some(info) => {
          for parent in info.supertraits {
            if !chain.contains(parent) {
              mut chain.push(parent)
            }
          }
        },
        None => (),
      },
      None => (),
    }
    place += 1
  }
  chain
}

fn fresh_in(mut solver: Solver, count: Int) -> List[Type] {
  mut made: List[Type] = []
  mut index := 0
  while index < count {
    mut made.push(types.fresh(mut solver, integer: false))
    index += 1
  }
  made
}

/// Whether a value of type `receiver` is one of the impl's target type,
/// giving the impl's type parameters their types.
fn targets(mut solver: Solver, state: State, receiver, target: Type) -> Bool {
  mut trial := solver
  if types.unify(
    solver: mut trial,
    world: state.world,
    core: state.core,
    left: receiver,
    right: target,
  ) {
    solver = trial
    return true
  }
  wide := as_sum(
    world: state.world,
    declared: head(solver, world: state.world, declared: receiver),
  )
  if types.unify(
    mut solver,
    world: state.world,
    core: state.core,
    left: wide,
    right: target,
  ) {
    true
  } else {
    false
  }
}

/// Whether each type argument meets the bounds of its type parameter.
fn bounds_met(
  state: State,
  solver: Solver,
  bounds: List[List[world.Bound]],
  instantiation: List[Type],
  depth: Int,
) -> Bool {
  mut index := 0
  for of_parameter in bounds {
    match instantiation.get(index) {
      Some(argument) => {
        for bound in of_parameter {
          if !meets(state, solver, declared: argument, bound, depth) {
            return false
          }
        }
      },
      None => (),
    }
    index += 1
  }
  true
}

/// The impls of a trait of core whose target is `target` and whose method
/// takes the operands.
fn impls_taking(
  state: State,
  method: OperatorMethod,
  target: Type,
  operands: List[Type],
) -> List[ImplChoice] {
  mut found: List[ImplChoice] = []
  name := match state.world.functions.get(method.method) {
    Some(info) => info.name,
    None => return found,
  }
  for place in state.world.impls_of.get(method.trait_) or [] {
    match state.world.impls.get(place) {
      Some(implementation) => match method_named(
        methods: implementation.methods,
        name,
      ) {
        Some(own_method) => match state.world.functions.get(own_method) {
          Some(info) => {
            mut solver := state.solver
            instantiation := fresh_in(mut solver, count: info.generics)
            mut taken := targets(
              mut solver,
              state,
              receiver: target,
              target: substitute(
                declared: implementation.target,
                arguments: instantiation,
              ),
            )
              && info.parameters.len() == operands.len()
            mut keys: List[Key] = []
            mut index := 0
            for parameter in info.parameters {
              mut keys.push(parameter.key)
              if taken {
                operand := operands.get(index) or target
                taken = types.fits(
                  mut solver,
                  world: state.world,
                  core: state.core,
                  actual: operand,
                  expected: substitute(
                    declared: parameter.type_,
                    arguments: instantiation,
                  ),
                )
              }
              index += 1
            }
            if !taken
              && info.parameters.len() == operands.len()
              && operands.len() > 1 {
              solver = state.solver
              backwards := fresh_in(mut solver, count: info.generics)
              mut operand_place := operands.len() - 1
              mut fitted := true
              while operand_place >= 0 {
                wanted: Option[Type] = if operand_place == 0 && info.has_self {
                  substitute(
                    declared: implementation.target,
                    arguments: backwards,
                  )
                } else {
                  match info.parameters.get(operand_place) {
                    Some(parameter) => substitute(
                      declared: parameter.type_,
                      arguments: backwards,
                    ),
                    None => None,
                  }
                }
                match wanted {
                  Some(declared_wanted) => if fitted {
                    fitted = types.fits(
                      mut solver,
                      world: state.world,
                      core: state.core,
                      actual: operands.get(operand_place) or target,
                      expected: declared_wanted,
                    )
                  },
                  None => {
                    fitted = false
                  },
                }
                operand_place -= 1
              }
              if fitted
                && bounds_met(
                  state,
                  solver,
                  bounds: implementation.bounds,
                  instantiation: backwards,
                  depth: 0,
                ) {
                mut found.push(
                  ImplChoice {
                    definition: own_method,
                    parameters: keys,
                    result: substitute(
                      declared: info.result,
                      arguments: backwards,
                    ),
                    solver,
                  },
                )
              }
            }
            if taken
              && bounds_met(
                state,
                solver,
                bounds: implementation.bounds,
                instantiation,
                depth: 0,
              ) {
              mut found.push(
                ImplChoice {
                  definition: own_method,
                  parameters: keys,
                  result: substitute(
                    declared: info.result,
                    arguments: instantiation,
                  ),
                  solver,
                },
              )
            }
          },
          None => (),
        },
        None => (),
      },
      None => (),
    }
  }
  found
}

fn method_named(methods: List[world.MethodName], name: String) -> Option[Key] {
  for method in methods {
    if method.name == name {
      return method.key
    }
  }
  None
}

fn parameter_keys(state: State, method: Key) -> List[Key] {
  mut keys: List[Key] = []
  match state.world.functions.get(method) {
    Some(info) => {
      for parameter in info.parameters {
        mut keys.push(parameter.key)
      }
    },
    None => (),
  }
  keys
}

/// Gives `Never` to each type still to be found inside a type: for a place
/// nothing reads, as what a law's `!` would return.
pub fn close_unknowns(mut state: State, declared: Type) {
  match resolve(solver: state.solver, declared) {
    TypeNamed { arguments, .. } => {
      for argument in arguments {
        close_unknowns(mut state, declared: argument)
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        close_unknowns(mut state, declared: field.type_)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        close_unknowns(mut state, declared: element)
      }
    },
    TypeSum { members } => {
      for member in members {
        close_unknowns(mut state, declared: member)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        close_unknowns(mut state, declared: parameter.type_)
      }
      close_unknowns(mut state, declared: result)
    },
    TypeRefined { base, .. } => close_unknowns(mut state, declared: base),
    TypeGeneric { .. } => (),
    TypeVariable { index } => {
      right := never(state)
      _ := unify(mut state, left: TypeVariable { index }, right)
    },
  }
}

fn never(_state: State) -> Type {
  named(_state.core.never)
}

pub fn unit() -> Type {
  TypeTuple { elements: [] }
}

fn boolean(_state: State) -> Type {
  named(_state.core.bool)
}

fn type_of_types(_state: State) -> Type {
  named(_state.core.type_of_types)
}

/// What stands for an expression that was refused: a hole of type `Never`,
/// which fits every place, so one problem is reported once.
fn failed(mut state: State, position: Int) -> Typed {
  declared_value := never(state)
  Typed {
    expression: make(
      mut state,
      position,
      declared: declared_value,
      form: Hole { choices: [] },
    ),
    type_: never(state),
  }
}

/// Reports a problem and gives what stands for the refused expression.
fn refuse(mut state: State, position: Int, message: String) -> Typed {
  report(mut state, position, message)
  failed(mut state, position)
}

fn fresh_types(mut state: State, count: Int) -> List[Type] {
  mut made: List[Type] = []
  mut index := 0
  while index < count {
    mut made.push(variable(mut state))
    index += 1
  }
  made
}

fn is_never(state: State, declared: Type) -> Bool {
  match top(state, declared) {
    TypeNamed { key, .. } => key == state.core.never,
    _ => false,
  }
}

/// Whether a type is a literal's still to be found.
fn is_open_literal(state: State, declared: Type) -> Bool {
  match resolve(solver: state.solver, declared) {
    TypeVariable { index } => (state.solver.integer.get(index) or false)
      || (state.solver.decimal.get(index) or false),
    _ => false,
  }
}

/// A type without its refinement, when it is one: what a binding with no
/// written type takes (SPEC.md 6.4).
fn unrefined_type(state: State, declared: Type) -> Type {
  plain := top(state, declared)
  match resolve(solver: state.solver, declared) {
    TypeRefined { .. } => plain,
    TypeNamed { .. } => if plain == resolve(solver: state.solver, declared) {
      declared
    } else {
      plain
    },
    _ => declared,
  }
}

/// An integer literal: of the type its place expects when that is a machine
/// integer, which it must fit; else of a type found later.
fn literal(
  mut state: State,
  position: Int,
  value: LiteralNumber,
  negative: Bool,
  expected: Option[Type],
) -> Typed {
  mut declared: Option[Type] = None
  match expected {
    Some(wanted) => match top(state, declared: wanted) {
      TypeNamed { key, .. } => match integer_type(core: state.core, key) {
        Some(integer) => {
          if !literal_fits(integer, value, negative) {
            message := f"`{literal_text(value, negative)}` does not fit `{show(state, declared: wanted)}`"
            report(mut state, position, message)
          }
          declared = Some(top(state, declared: wanted))
        },
        None => if key == state.core.int {
          declared = Some(top(state, declared: wanted))
        },
      },
      _ => (),
    },
    None => (),
  }
  given := declared or {
    open := types.fresh(solver: mut state.solver, integer: true)
    mut state.literals.push(
      PendingLiteral { position, type_: open, value, negative },
    )
    open
  }
  Typed {
    expression: make(
      mut state,
      position,
      declared: given,
      form: Integer { value },
    ),
    type_: given,
  }
}

/// The key a written type name refers to, with what it is.
fn type_entry(mut state: State, written: WrittenExpression) -> Option[Entry] {
  match written.form {
    WrittenName { name } => find_global(mut state, name),
    WrittenMember { base, name } => match module_of(mut state, written: base) {
      Some(module) => find_in_module(
        mut state,
        position: written.position,
        module,
        name,
      ),
      None => None,
    },
    WrittenCore { item } => core_entry(state, item),
    _ => None,
  }
}

fn written(position: Int, form: WrittenExpressionForm) -> WrittenExpression {
  WrittenExpression { position, annotation: None, form }
}

/// The module an expression before a `.` names: an import's module name, a
/// module of core, `core.name`, or a module below one of these. None when it
/// is a value. The module is noted as reached, with where it was written.
fn module_of(
  mut state: State,
  written: WrittenExpression,
) -> Option[ModulePath] {
  found := written_module(mut state, written)?
  mut state.module_scope.reached.push((found, written.position))
  found
}

fn written_module(
  mut state: State,
  written: WrittenExpression,
) -> Option[ModulePath] {
  match written.form {
    WrittenName { name } => {
      if find_local(state, name) is Some(_) {
        return None
      }
      find_module(mut state, name)
    },
    WrittenMember { base, name } => {
      match written_module(mut state, written: base) {
        Some(outer) => {
          below := ModulePath {
            package: outer.package,
            path: outer.path + [name],
          }
          return if world.module_or_prefix(
            known: state.world.modules,
            path: below,
          ) {
            below
          } else {
            None
          }
        },
        None => (),
      }
      match base.form {
        WrittenName { name: package } => {
          if find_local(state, name: package) is Some(_) {
            return None
          }
          path := ModulePath { package, path: [name] }
          if world.module_or_prefix(known: state.world.modules, path)
            && (package == "core"
              || package == state.module_scope.path.package) {
            path
          } else {
            None
          }
        },
        _ => None,
      }
    },
    _ => None,
  }
}

fn core_entry(state: State, item: CoreItem) -> Entry {
  match item {
    CoreOk => Entry { key: state.core.ok, public: true, kind: MemberEntry },
    CoreErr => Entry { key: state.core.err, public: true, kind: MemberEntry },
    CoreSome => Entry { key: state.core.some, public: true, kind: MemberEntry },
    CoreNone => Entry { key: state.core.none, public: true, kind: MemberEntry },
    CoreTrue => Entry {
      key: state.core.true_atom,
      public: true,
      kind: MemberEntry,
    },
    CoreFalse => Entry {
      key: state.core.false_atom,
      public: true,
      kind: MemberEntry,
    },
    CoreConcat => Entry {
      key: state.core.concat,
      public: true,
      kind: FunctionEntry,
    },
    CoreDisplayText => Entry {
      key: state.core.display_text.method,
      public: true,
      kind: FunctionEntry,
    },
    CoreDict => Entry {
      key: state.core.dict_function,
      public: true,
      kind: FunctionEntry,
    },
    CoreSet => Entry {
      key: state.core.set_function,
      public: true,
      kind: FunctionEntry,
    },
    CoreOption => Entry {
      key: state.core.option,
      public: true,
      kind: TypeEntry,
    },
    CoreList => Entry { key: state.core.list, public: true, kind: TypeEntry },
    CoreResult => Entry {
      key: state.core.result,
      public: true,
      kind: TypeEntry,
    },
  }
}

fn generics_of(state: State, key: Key) -> Int {
  match state.world.types.get(key) {
    Some(info) => info.generics,
    None => match state.world.members.get(key) {
      Some(member) => member.generics,
      None => 0,
    },
  }
}

/// A written type as the node the stored tree holds, and the type it stands
/// for.
pub fn type_node(mut state: State, written: WrittenExpression) -> Typed {
  position := written.position
  kind := type_of_types(state)
  match written.form {
    WrittenName { name } => {
      mut index := 0
      for generic in state.generics {
        if generic.name == name {
          form: tree.ExpressionForm = if generic.binder >= 0
            && generic.binder < 4294967296 {
            Local { binder: generic.binder }
          } else {
            Hole { choices: [] }
          }
          return Typed {
            expression: make(mut state, position, declared: kind, form),
            type_: TypeGeneric { index },
          }
        }
        index += 1
      }
      named_type(mut state, written, items: [])
    },
    WrittenMember { .. } => named_type(mut state, written, items: []),
    WrittenCore { .. } => named_type(mut state, written, items: []),
    WrittenBracket { base, items } => named_type(
      mut state,
      written: base,
      items,
    ),
    WrittenSelfType => match state.self_type {
      Some(declared) => Typed {
        expression: make(mut state, position, declared: kind, form: SelfType),
        type_: declared,
      },
      None => refuse(
        mut state,
        position,
        message: "`Self` is written only in a trait or an impl",
      ),
    },
    WrittenTupleType { elements } => {
      mut nodes: List[Expression] = []
      mut declared: List[Type] = []
      for element in elements {
        typed := type_node(mut state, written: element)
        mut nodes.push(typed.expression)
        mut declared.push(typed.type_)
      }
      Typed {
        expression: make(
          mut state,
          position,
          declared: kind,
          form: TupleType { elements: nodes },
        ),
        type_: TypeTuple { elements: declared },
      }
    },
    WrittenRecordType { fields, open } => {
      mut ordered := fields
      mut sorted_fields: List[WrittenField] = []
      for field in ordered {
        mut place := 0
        for earlier in sorted_fields {
          if earlier.name.compare(field.name) < 0 {
            place += 1
          }
        }
        mut sorted_fields.insert(index: place, item: field)
      }
      mut nodes: List[Field] = []
      mut declared: List[RecordField] = []
      for field in sorted_fields {
        if declared.any(earlier -> earlier.name == field.name) {
          report(
            mut state,
            position: field.position,
            message: f"the field `{field.name}` is written twice",
          )
        }
        require_snake_case(
          mut state,
          position: field.position,
          what: "a field",
          name: field.name,
        )
        typed := type_node(mut state, written: field.type_)
        if field.default is Some(_) {
          not_built(
            mut state,
            position: field.position,
            what: "a default in a structural record type",
          )
        }
        id := structural_id(field.name)
        remember_structural(
          mut state,
          position: field.position,
          id,
          name: field.name,
        )
        mut nodes.push(
          Field { id, public: true, type_: typed.expression, default: None },
        )
        _ := count_node(mut state)
        mut declared.push(RecordField { name: field.name, type_: typed.type_ })
      }
      Typed {
        expression: make(
          mut state,
          position,
          declared: kind,
          form: RecordType { fields: nodes, open },
        ),
        type_: TypeRecord { fields: declared, open },
      }
    },
    WrittenSumType { members, shared } => {
      if shared.len() > 0 {
        report(
          mut state,
          position,
          message: "shared fields are written only in a type definition",
        )
      }
      mut nodes: List[Expression] = []
      mut declared: List[Type] = []
      for member in members {
        typed := match member.form {
          WrittenDeclared { name, payload, .. } => if payload is Some(_) {
            refuse(
              mut state,
              position: member.position,
              message: f"`{name}` is declared here: a sum declares its members only in a type definition",
            )
          } else {
            type_node(
              mut state,
              written: WrittenExpression {
                position: member.position,
                annotation: None,
                form: WrittenName { name },
              },
            )
          },
          _ => type_node(mut state, written: member),
        }
        match typed.type_ {
          TypeGeneric { .. } => report(
            mut state,
            position: member.position,
            message: "a type parameter in a sum is wrapped: write a member that holds it, `Replace(T)`",
          ),
          _ => (),
        }
        mut nodes.push(typed.expression)
        if !declared.contains(typed.type_) {
          mut declared.push(typed.type_)
        }
      }
      Typed {
        expression: make(
          mut state,
          position,
          declared: kind,
          form: SumType { members: nodes },
        ),
        type_: TypeSum { members: declared },
      }
    },
    WrittenFunctionType { parameters, result } => {
      mut nodes: List[Parameter] = []
      mut declared: List[FunctionParameter] = []
      mut place := 0
      for parameter in parameters {
        name := if parameter.name == "" {
          f"_{place}"
        } else {
          parameter.name
        }
        typed := match parameter.type_ {
          Some(written_type) => type_node(mut state, written: written_type),
          None => refuse(
            mut state,
            position: parameter.position,
            message: "a function type's parameter has a type",
          ),
        }
        id := structural_id(name)
        remember_structural(mut state, position: parameter.position, id, name)
        if parameter.mode == AtComptime {
          not_built(
            mut state,
            position: parameter.position,
            what: "a `comptime` parameter",
          )
        }
        mut nodes.push(
          Parameter {
            id: id,
            type_: typed.expression,
            mode: parameter.mode,
            default: None,
          },
        )
        _ := count_node(mut state)
        mut declared.push(
          FunctionParameter { name, type_: typed.type_, mode: parameter.mode },
        )
        place += 1
      }
      typed_result := type_node(mut state, written: result)
      Typed {
        expression: make(
          mut state,
          position,
          declared: kind,
          form: FunctionType {
            parameters: nodes,
            result: typed_result.expression,
          },
        ),
        type_: TypeFunction { parameters: declared, result: typed_result.type_ },
      }
    },
    WrittenRefinement { base, predicate } => {
      typed := type_node(mut state, written: base)
      if !state.expressions {
        return typed
      }
      saved := state.it_type
      mut state.it_type = Some(typed.type_)
      mark := state.locals.len()
      expected := boolean(state)
      condition := check(mut state, written: predicate, expected)
      leave_scope(mut state, count: mark)
      mut state.it_type = saved
      source := make(
        mut state,
        position,
        declared: kind,
        form: Refinement { base: typed.expression, predicate: condition },
      )
      Typed {
        expression: source,
        type_: TypeRefined { base: typed.type_, source },
      }
    },
    _ => refuse(
      mut state,
      position,
      message: "a type is expected here (type functions and value arguments are not built yet)",
    ),
  }
}

/// A type written by name, with its type arguments.
fn named_type(
  mut state: State,
  written: WrittenExpression,
  items: List[WrittenExpression],
) -> Typed {
  position := written.position
  kind := type_of_types(state)
  entry := type_entry(mut state, written) or {
    match written.form {
      WrittenName { name } => report(
        mut state,
        position,
        message: f"no type `{name}` is in scope",
      ),
      WrittenMember { name, .. } => report(
        mut state,
        position,
        message: f"no type `{name}` is in that module",
      ),
      _ => report(mut state, position, message: "a type is expected here"),
    }
    return failed(mut state, position)
  }
  match entry.kind {
    TypeEntry => (),
    MemberEntry => (),
    TraitEntry => match trait_value_problem(state, key: entry.key) {
      Some(reason) => report(mut state, position, message: reason),
      None => (),
    },
    _ => {
      report(
        mut state,
        position,
        message: "this names a value where a type is expected",
      )
      return failed(mut state, position)
    },
  }
  wanted := match state.world.traits.get(entry.key) {
    Some(trait_info) => if items.len() == 0 {
      0
    } else {
      trait_info.generics - 1
    },
    None => generics_of(state, key: entry.key),
  }
  if items.len() != wanted {
    message := f"`{state.world.names.get(entry.key) or "?"}` takes {wanted} type arguments, and {items.len()} are written"
    report(mut state, position, message)
  }
  generic := make(
    mut state,
    position,
    declared: kind,
    form: Global { key: entry.key },
  )
  if items.len() == 0 {
    return Typed {
      expression: generic,
      type_: TypeNamed { key: entry.key, arguments: [] },
    }
  }
  mut nodes: List[Expression] = []
  mut arguments: List[Type] = []
  for item in items {
    typed := type_node(mut state, written: item)
    mut nodes.push(typed.expression)
    mut arguments.push(typed.type_)
  }
  match state.world.types.get(entry.key) {
    Some(info) => {
      mut place := 0
      for of_parameter in info.bounds {
        match arguments.get(place) {
          Some(argument) => {
            for bound in of_parameter {
              mut state.obligations.push(
                Obligation {
                  position,
                  type_: argument,
                  bound,
                  callee: info.name,
                },
              )
            }
          },
          None => (),
        }
        place += 1
      }
    },
    None => (),
  }
  Typed {
    expression: make(
      mut state,
      position,
      declared: kind,
      form: TypeApplication { generic, arguments: nodes },
    ),
    type_: TypeNamed { key: entry.key, arguments },
  }
}

/// Why a trait can't be used as a type: one of its methods has type
/// parameters of its own, or mentions `Self` other than as its receiver
/// (SPEC.md 6.6). None when it can.
fn trait_value_problem(state: State, key: Key) -> Option[String] {
  info := state.world.traits.get(key)?
  for method in info.methods {
    match state.world.functions.get(method.key) {
      Some(method_info) => {
        if method_info.generics > info.generics {
          return f"`{info.name}` can't be used as a type: its method `{method.name}` has type parameters of its own"
        }
        mut place := 0
        for parameter in method_info.parameters {
          if (place > 0 || !method_info.has_self)
            && mentions_self(parameter.type_) {
            return f"`{info.name}` can't be used as a type: its method `{method.name}` takes a `Self` other than its receiver"
          }
          place += 1
        }
        if mentions_self(method_info.result) {
          return f"`{info.name}` can't be used as a type: its method `{method.name}` gives a `Self`"
        }
      },
      None => (),
    }
  }
  None
}

fn mentions_self(_declared: Type) -> Bool {
  match _declared {
    TypeNamed { arguments, .. } => arguments.any(
      argument -> mentions_self(argument),
    ),
    TypeRecord { fields, .. } => fields.any(
      field -> mentions_self(field.type_),
    ),
    TypeTuple { elements } => elements.any(element -> mentions_self(element)),
    TypeSum { members } => members.any(member -> mentions_self(member)),
    TypeFunction { parameters, result } => parameters.any(
      parameter -> mentions_self(parameter.type_),
    )
      || mentions_self(result),
    TypeRefined { base, .. } => mentions_self(base),
    TypeGeneric { index } => index == 0,
    TypeVariable { .. } => false,
  }
}

/// Records the name a structural field's or a function type's parameter's id
/// stands for.
fn remember_structural(mut state: State, position: Int, id: Id, name: String) {
  match state.names.get(id) {
    Some(known) => if known != name {
      report(
        mut state,
        position,
        message: f"`{name}` and `{known}` get the same structural id: rename one",
      )
    },
    None => mut state.names.insert(key: id, value: name),
  }
}

/// Checks an expression against the type its place expects, putting in the
/// constructor the types decide (SPEC.md 6.4, R2 and R3).
pub fn check(
  mut state: State,
  written: WrittenExpression,
  expected: Type,
) -> Expression {
  typed := infer(mut state, written, expected: expected)
  coerce(mut state, typed, expected, position: written.position)
}

/// The expression and type of a written expression. `expected` is the type
/// its place expects, when one is known: literals, lambdas, lists, records
/// and constructors take it, and the branches of an `if`, a `match` and a
/// block are checked against it. The result is not yet checked against it:
/// `check` does that.
pub fn infer(
  mut state: State,
  written: WrittenExpression,
  expected: Option[Type],
) -> Typed {
  match written.annotation {
    Some(annotation) => {
      declared := annotation_type(mut state, written: annotation)
      typed := infer_form(mut state, written, expected: declared)
      Typed {
        expression: coerce(
          mut state,
          typed,
          expected: declared,
          position: written.position,
        ),
        type_: declared,
      }
    },
    None => infer_form(mut state, written, expected),
  }
}

/// The type a written type stands for, where the stored tree holds no node
/// for it: a binding's or an expression's annotation.
pub fn annotation_type(mut state: State, written: WrittenExpression) -> Type {
  saved_node := state.next_node
  saved_scratch := state.scratch
  mut state.scratch = true
  typed := type_node(mut state, written)
  mut state.scratch = saved_scratch
  mut state.next_node = saved_node
  typed.type_
}

fn infer_form(
  mut state: State,
  written: WrittenExpression,
  expected: Option[Type],
) -> Typed {
  position := written.position
  match written.form {
    WrittenInteger { value } => literal(
      mut state,
      position,
      value,
      negative: false,
      expected,
    ),
    WrittenDecimal { digits, exponent } => {
      mut declared: Option[Type] = None
      match expected {
        Some(wanted) => match top(state, declared: wanted) {
          TypeNamed { key, .. } => if key == state.core.real
            || state.core.floats.contains(key) {
            declared = Some(top(state, declared: wanted))
          },
          _ => (),
        },
        None => (),
      }
      given := declared or types.fresh_decimal(mut state.solver)
      Typed {
        expression: make(
          mut state,
          position,
          declared: given,
          form: Decimal { digits, exponent },
        ),
        type_: given,
      }
    },
    WrittenText { value } => {
      declared := named(state.core.string)
      Typed {
        expression: make(mut state, position, declared, form: Text { value }),
        type_: declared,
      }
    },
    WrittenName { name } => {
      match find_local(state, name) {
        Some(binding) => return local_value(mut state, position, binding),
        None => (),
      }
      if name == "self" && state.self_as_it {
        match state.it_type {
          Some(declared) => return Typed {
            expression: make(
              mut state,
              position,
              declared,
              form: tree.SelfValue,
            ),
            type_: declared,
          },
          None => (),
        }
      }
      mut place := 0
      for result_name in state.result_names {
        if result_name == name {
          match state.it_type {
            Some(whole) => {
              it_node := make(mut state, position, declared: whole, form: It)
              return tuple_element(
                mut state,
                position,
                whole: Typed { expression: it_node, type_: whole },
                index: place,
              )
            },
            None => (),
          }
        }
        place += 1
      }
      match find_global(mut state, name) {
        Some(entry) => global_value(mut state, position, entry, expected),
        None => match bound_law(state, name, only: None) {
          Some(stated) => law_value(mut state, position, stated),
          None => refuse(
            mut state,
            position,
            message: f"no `{name}` is in scope",
          ),
        },
      }
    },
    WrittenSelfType => refuse(
      mut state,
      position,
      message: "`Self` names a type where a value is expected",
    ),
    WrittenIt => match state.it_type {
      Some(declared) => Typed {
        expression: make(mut state, position, declared, form: It),
        type_: declared,
      },
      None => refuse(
        mut state,
        position,
        message: "`it` is written in a refinement, an `ensures` or a `where` arm",
      ),
    },
    WrittenMember { base, name } => member_value(
      mut state,
      position,
      base,
      name,
      expected,
    ),
    WrittenApply { function, arguments } => match lending(
      position,
      function,
      arguments,
    ) {
      Some(lent) => infer(mut state, written: lent, expected),
      None => apply(
        mut state,
        position,
        function,
        arguments,
        call_mark: Unmarked,
        expected,
      ),
    },
    WrittenBracket { base, items } => {
      subject := infer(mut state, written: base, expected: None)
      key := index_key(mut state, position, items)
      method := state.core.index_at
      operator_call(mut state, position, method, operands: [subject, key])
    },
    WrittenOperator { operator, operands } => operation(
      mut state,
      position,
      operator,
      operands,
      expected,
    ),
    WrittenCore { item } => {
      entry_2 := core_entry(state, item)
      global_value(mut state, position, entry: entry_2, expected)
    },
    WrittenMarked { mark, value } => match value.form {
      WrittenApply { function, arguments } => {
        if mark == MarkedMove {
          return moved_value(mut state, position, value, expected)
        }
        apply(
          mut state,
          position: value.position,
          function,
          arguments,
          call_mark: mark,
          expected,
        )
      },
      _ => {
        if mark == MarkedMove {
          return moved_value(mut state, position, value, expected)
        }
        refuse(
          mut state,
          position,
          message: "a `mut` mark stands before a call that changes its receiver, or before an argument",
        )
      },
    },
    WrittenLambda { parameters, body } => lambda(
      mut state,
      position,
      parameters,
      body,
      expected,
    ),
    WrittenRecord { named: record_name, fields } => record(
      mut state,
      position,
      record_name,
      fields,
      expected,
    ),
    WrittenTuple { elements } => {
      wanted := match expected {
        Some(whole) => match top(state, declared: whole) {
          TypeTuple { elements: known } => if known.len() == elements.len() {
            known
          } else {
            []
          },
          _ => [],
        },
        None => [],
      }
      mut nodes: List[Expression] = []
      mut declared: List[Type] = []
      for element in elements {
        match wanted.get(nodes.len()) {
          Some(element_type) => {
            mut nodes.push(
              check(mut state, written: element, expected: element_type),
            )
            mut declared.push(element_type)
          },
          None => {
            typed := infer(mut state, written: element, expected: None)
            mut nodes.push(typed.expression)
            mut declared.push(typed.type_)
          },
        }
      }
      whole := TypeTuple { elements: declared }
      Typed {
        expression: make(
          mut state,
          position,
          declared: whole,
          form: Tuple { elements: nodes },
        ),
        type_: whole,
      }
    },
    WrittenList { elements } => {
      mut element_type: Option[Type] = None
      match expected {
        Some(whole) => match top(state, declared: whole) {
          TypeNamed { key, arguments } => if key == state.core.list {
            element_type = arguments.get(0)
          },
          _ => (),
        },
        None => (),
      }
      mut nodes: List[Expression] = []
      item := match element_type {
        Some(known) => {
          for element in elements {
            mut nodes.push(check(mut state, written: element, expected: known))
          }
          known
        },
        None => {
          mut shared: Option[Type] = None
          for element in elements {
            typed := infer(mut state, written: element, expected: None)
            mut nodes.push(typed.expression)
            shared = match shared {
              Some(earlier) => Some(
                branch_type(
                  mut state,
                  position: element.position,
                  first: earlier,
                  second: typed.type_,
                ),
              ),
              None => Some(typed.type_),
            }
          }
          shared or variable(mut state)
        },
      }
      whole := TypeNamed { key: state.core.list, arguments: [item] }
      Typed {
        expression: make(
          mut state,
          position,
          declared: whole,
          form: ListLiteral { elements: nodes },
        ),
        type_: whole,
      }
    },
    WrittenTupleElement { tuple, index } => {
      whole := infer(mut state, written: tuple, expected: None)
      tuple_element(mut state, position, whole, index)
    },
    WrittenBlock { statements, result } => block(
      mut state,
      position,
      statements,
      result,
      expected,
    ),
    WrittenIf { condition, then, otherwise } => conditional(
      mut state,
      position,
      tested_written: condition,
      then,
      otherwise,
      expected,
    ),
    WrittenMatch { subject, name, arms } => {
      match rest_of_errors(written) {
        Some(rewritten) => {
          mut trial := state
          mut trial.uncovered = []
          _ := matching(
            state: mut trial,
            position,
            subject_written: subject,
            name,
            arms,
            expected,
          )
          if trial.uncovered.contains(position) {
            return match rewritten.form {
              WrittenMatch { subject: new_subject, name: new_name, arms: new_arms } => matching(
                mut state,
                position,
                subject_written: new_subject,
                name: new_name,
                arms: new_arms,
                expected,
              ),
              _ => matching(
                mut state,
                position,
                subject_written: subject,
                name,
                arms,
                expected,
              ),
            }
          }
        },
        None => (),
      }
      matching(
        mut state,
        position,
        subject_written: subject,
        name,
        arms,
        expected,
      )
    },
    WrittenReturn { value } => {
      wanted := state.result or {
        report(
          mut state,
          position,
          message: "`return` is written in a function's body (inside a lambda it is not built yet)",
        )
        never(state)
      }
      if state.arenas >= 2 {
        not_built(
          mut state,
          position,
          what: "a `return` that crosses two arenas at once",
        )
      }
      match value {
        Some(given) => frozen_stays(
          mut state,
          written: given,
          how: "be returned",
        ),
        None => (),
      }
      duties_at_return(mut state, position, value)
      returned := match value {
        Some(given) => check(mut state, written: given, expected: wanted),
        None => {
          empty := Typed {
            expression: make(
              mut state,
              position,
              declared: unit(),
              form: Tuple { elements: [] },
            ),
            type_: unit(),
          }
          coerce(mut state, typed: empty, expected: wanted, position)
        },
      }
      declared_value := never(state)
      Typed {
        expression: make(
          mut state,
          position,
          declared: declared_value,
          form: Return { value: returned },
        ),
        type_: never(state),
      }
    },
    WrittenBreak { loops } => {
      if loops > state.loops {
        report(
          mut state,
          position,
          message: "`break` leaves more loops than enclose it",
        )
      }
      form: tree.ExpressionForm = if loops >= 0 {
        Break { loops }
      } else {
        Continue
      }
      declared_value_2 := never(state)
      Typed {
        expression: make(mut state, position, declared: declared_value_2, form),
        type_: never(state),
      }
    },
    WrittenContinue => {
      if state.loops < 1 {
        report(mut state, position, message: "`continue` is written in a loop")
      }
      declared_value_3 := never(state)
      Typed {
        expression: make(
          mut state,
          position,
          declared: declared_value_3,
          form: Continue,
        ),
        type_: never(state),
      }
    },
    WrittenAnd { .. } => logic(mut state, written),
    WrittenOr { .. } => logic(mut state, written),
    WrittenImplies { .. } => logic(mut state, written),
    WrittenIff { .. } => logic(mut state, written),
    WrittenNot { .. } => logic(mut state, written),
    WrittenIs { .. } => logic(mut state, written),
    WrittenOld { value } => {
      typed := infer(mut state, written: value, expected)
      Typed {
        expression: make(
          mut state,
          position,
          declared: typed.type_,
          form: Old { value: typed.expression },
        ),
        type_: typed.type_,
      }
    },
    WrittenHole { name } => {
      declared := expected or variable(mut state)
      index := state.next_node
      hole := make(mut state, position, declared, form: Hole { choices: [] })
      name_node(mut state, index, name)
      Typed { expression: hole, type_: declared }
    },
    WrittenScope { body } => scope_block(mut state, position, body, expected),
    WrittenSpawn { supervised_: _supervised, stack, on, task } => spawned(
      mut state,
      position,
      is_supervised: _supervised,
      stack,
      on,
      task,
    ),
    WrittenAwait { tasks } => awaited(mut state, position, tasks),
    WrittenSelect { arms } => selected(mut state, position, arms, expected),
    WrittenRace { arms } => raced(mut state, position, arms, expected),
    WrittenArena { body } => arena_block(mut state, position, body, expected),
    WrittenFrozen { value, name, body } => frozen_block(
      mut state,
      position,
      value,
      name,
      body,
      expected,
    ),
    WrittenMock { mocked, behaviour } => {
      if !state.in_test {
        report(mut state, position, message: "`mock` is written in a test")
      }
      typed := type_node(mut state, written: mocked)
      if behaviour == tree.DoesNothing {
        mock_has_zeros(mut state, position, declared: typed.type_)
      }
      if behaviour == tree.Ghost {
        has_ghost := match top(state, declared: typed.type_) {
          TypeNamed { key, .. } => match state.world.traits.get(key) {
            Some(trait_info) => trait_info.models.len() > 0,
            None => false,
          },
          _ => false,
        }
        if !has_ghost {
          message := f"`mock … with Ghost` simulates a trait's ghost state, and `{show(state, declared: typed.type_)}` declares none"
          report(mut state, position, message)
        }
      }
      is_trait := match top(state, declared: typed.type_) {
        TypeNamed { key, .. } => state.world.traits.contains(key),
        _ => false,
      }
      if !is_trait && !is_never(state, declared: typed.type_) {
        message_2 := f"`mock` makes a value of a trait, and `{show(state, declared: typed.type_)}` is none"
        report(mut state, position, message: message_2)
      }
      Typed {
        expression: make(
          mut state,
          position,
          declared: typed.type_,
          form: Mock { mocked: typed.expression, behaviour },
        ),
        type_: typed.type_,
      }
    },
    WrittenComptime { .. } => unbuilt(mut state, position, what: "`comptime`"),
    WrittenRecordType { .. } => refuse(
      mut state,
      position,
      message: "a type is written where a value is expected",
    ),
    WrittenTupleType { .. } => refuse(
      mut state,
      position,
      message: "a type is written where a value is expected",
    ),
    WrittenSumType { .. } => refuse(
      mut state,
      position,
      message: "a type is written where a value is expected",
    ),
    WrittenDeclared { .. } => refuse(
      mut state,
      position,
      message: "a type is written where a value is expected",
    ),
    WrittenFunctionType { .. } => refuse(
      mut state,
      position,
      message: "a type is written where a value is expected",
    ),
    WrittenRefinement { .. } => refuse(
      mut state,
      position,
      message: "a type is written where a value is expected",
    ),
  }
}

/// A use of a local variable.
fn local_value(
  mut state: State,
  position: Int,
  binding: LocalBinding,
) -> Typed {
  if binding.capability && !state.used_capabilities.contains(binding.binder) {
    mut state.used_capabilities.push(binding.binder)
  }
  if binding.capability && binding.depth < state.lambda_depth {
    report(
      mut state,
      position,
      message: f"a lambda can't capture the capability `{binding.name}`: give the lambda a `cap` parameter",
    )
  }
  if binding.task < state.task_depth {
    captured_by_task(mut state, position, binding)
  }
  if binding.capability {
    capability_used(mut state, position, binding)
  }
  used_linear(mut state, position, binding)
  form: tree.ExpressionForm = if binding.binder >= 0
    && binding.binder < 4294967296 {
    Local { binder: binding.binder }
  } else {
    Hole { choices: [] }
  }
  Typed {
    expression: make(mut state, position, declared: binding.type_, form),
    type_: binding.type_,
  }
}

fn tuple_element(
  mut state: State,
  position: Int,
  whole: Typed,
  index: Int,
) -> Typed {
  match tuple_types(state, declared: whole.type_) {
    Some(elements) => match elements.get(index) {
      Some(declared) => Typed {
        expression: make(
          mut state,
          position,
          declared,
          form: TupleElement { tuple: whole.expression, index },
        ),
        type_: declared,
      },
      None => {
        message := f"`{show(state, declared: whole.type_)}` has no element {index}"
        refuse(mut state, position, message)
      },
    },
    None => {
      if is_never(state, declared: whole.type_) {
        return failed(mut state, position)
      }
      message_2 := f"`.{index}` reads a tuple's element, and this is a `{show(state, declared: whole.type_)}`"
      refuse(mut state, position, message: message_2)
    },
  }
}

/// The elements of a tuple type, nominal or not.
fn tuple_types(state: State, declared: Type) -> Option[List[Type]] {
  match top(state, declared) {
    TypeTuple { elements } => elements,
    TypeNamed { key, arguments } => match state.world.types.get(key) {
      Some(info) => match info.shape {
        TupleShape { elements } => substitute_all(
          declared: elements,
          arguments,
        ),
        _ => None,
      },
      None => match state.world.members.get(key) {
        Some(member) => match member.payload {
          TuplePayload { elements } => substitute_all(
            declared: elements,
            arguments,
          ),
          _ => None,
        },
        None => None,
      },
    },
    _ => None,
  }
}

/// A use of a definition as a value: an atom, a constant, a function, or a
/// member's constructor as a function (SPEC.md 6.4).
fn global_value(
  mut state: State,
  position: Int,
  entry: Entry,
  expected: Option[Type],
) -> Typed {
  key := entry.key
  match entry.kind {
    MemberEntry => match state.world.members.get(key) {
      Some(member) => {
        arguments := member_arguments(mut state, member, expected)
        own := TypeNamed { key, arguments }
        declared: Type = match member.payload {
          AtomPayload => own,
          WrapperPayload { inner } => TypeFunction {
            parameters: [
              FunctionParameter {
                name: "_0",
                type_: substitute(declared: inner, arguments),
                mode: Plain,
              },
            ],
            result: own,
          },
          TuplePayload { elements } => {
            mut parameters: List[FunctionParameter] = []
            for element in elements {
              value := FunctionParameter {
                name: f"_{parameters.len()}",
                type_: substitute(declared: element, arguments),
                mode: Plain,
              }
              mut parameters.push(value)
            }
            TypeFunction { parameters, result: own }
          },
          RecordPayload { fields } => {
            mut parameters: List[FunctionParameter] = []
            for field in fields {
              mut parameters.push(
                FunctionParameter {
                  name: field.name,
                  type_: substitute(declared: field.type_, arguments),
                  mode: Plain,
                },
              )
            }
            TypeFunction { parameters, result: own }
          },
        }
        Typed {
          expression: make(mut state, position, declared, form: Global { key }),
          type_: declared,
        }
      },
      None => refuse(mut state, position, message: "this member is not known"),
    },
    FunctionEntry => match state.world.functions.get(key) {
      Some(info) => {
        declared := function_type(
          info,
          arguments: fresh_types(mut state, count: info.generics),
        )
        Typed {
          expression: make(mut state, position, declared, form: Global { key }),
          type_: declared,
        }
      },
      None => refuse(
        mut state,
        position,
        message: "this function is not known",
      ),
    },
    ConstantEntry => match state.world.constants.get(key) {
      Some(info) => Typed {
        expression: make(
          mut state,
          position,
          declared: info.type_,
          form: Global { key },
        ),
        type_: info.type_,
      },
      None => refuse(
        mut state,
        position,
        message: "this constant is not known",
      ),
    },
    TypeEntry => refuse(
      mut state,
      position,
      message: "this names a type where a value is expected (types as values are not built yet)",
    ),
    TraitEntry => refuse(
      mut state,
      position,
      message: "this names a trait where a value is expected",
    ),
    TestEntry => refuse(mut state, position, message: "a test is not a value"),
    LawEntry => match state.world.functions.get(key) {
      Some(info) => {
        declared := function_type(
          info,
          arguments: fresh_types(mut state, count: info.generics),
        )
        Typed {
          expression: make(mut state, position, declared, form: Global { key }),
          type_: declared,
        }
      },
      None => refuse(mut state, position, message: "this law is not known"),
    },
  }
}

/// The type arguments a member's value takes at a place: those of the
/// expected type when that is the member's sum or the member itself, else new
/// variables.
fn member_arguments(
  mut state: State,
  member: MemberInfo,
  expected: Option[Type],
) -> List[Type] {
  match expected {
    Some(wanted) => match top(state, declared: wanted) {
      TypeNamed { key, arguments } => if (key == member.sum
        || key == member.key)
        && arguments.len() == member.generics {
        return arguments
      },
      _ => (),
    },
    None => (),
  }
  fresh_types(mut state, count: member.generics)
}

/// A function's type, its type parameters replaced by `arguments`.
fn function_type(info: FunctionInfo, arguments: List[Type]) -> Type {
  mut parameters: List[FunctionParameter] = []
  for parameter in info.parameters {
    mut parameters.push(
      FunctionParameter {
        name: parameter.name,
        type_: substitute(declared: parameter.type_, arguments),
        mode: parameter.mode,
      },
    )
  }
  TypeFunction {
    parameters,
    result: substitute(declared: info.result, arguments),
  }
}

/// `base.name` as a value: a definition of a module, or a field.
fn member_value(
  mut state: State,
  position: Int,
  base: WrittenExpression,
  name: String,
  expected: Option[Type],
) -> Typed {
  match module_of(mut state, written: base) {
    Some(module) => return match find_in_module(
      mut state,
      position,
      module,
      name,
    ) {
      Some(entry) => global_value(mut state, position, entry, expected),
      None => refuse(
        mut state,
        position,
        message: f"module `{world.module_text(module)}` has no `{name}` to use here",
      ),
    },
    None => (),
  }
  match base.form {
    WrittenName { name: base_name } => if !(find_local(
      state,
      name: base_name,
    ) is Some(_)) {
      match find_global(mut state, name: base_name) {
        Some(entry) => if entry.kind == TypeEntry || entry.kind == TraitEntry {
          match bound_law(state, name, only: entry.key) {
            Some(stated) => return law_value(mut state, position, stated),
            None => (),
          }
          return unbuilt(
            mut state,
            position,
            what: f"`{base_name}.{name}` as a value (key paths and methods as values)",
          )
        },
        None => (),
      }
    },
    _ => (),
  }
  used_before := state.used_capabilities
  subject := infer(mut state, written: base, expected: None)
  match base.form {
    WrittenName { name: base_name } => match find_local(
      state,
      name: base_name,
    ) {
      Some(binding) => {
        is_record := match top(state, declared: binding.type_) {
          TypeRecord { .. } => true,
          _ => false,
        }
        if binding.capability && is_record {
          mut state.used_capabilities = used_before
          mut state.used_fields.push(f"{binding.binder}.{name}")
        }
      },
      None => (),
    },
    _ => (),
  }
  field_access(mut state, position, subject, name)
}

fn unbuilt(mut state: State, position: Int, what: String) -> Typed {
  not_built(mut state, position, what)
  failed(mut state, position)
}

fn field_access(
  mut state: State,
  position: Int,
  subject: Typed,
  name: String,
) -> Typed {
  if is_never(state, declared: subject.type_) {
    return failed(mut state, position)
  }
  whole := match top(state, declared: subject.type_) {
    TypeGeneric { index } => {
      mut bounded := top(state, declared: subject.type_)
      match state.generics.get(index) {
        Some(generic) => {
          for bound in generic.bounds {
            match bound {
              world.RecordBound { type_: declared } => {
                bounded = declared
              },
              world.TraitBound { .. } => (),
            }
          }
        },
        None => (),
      }
      bounded
    },
    other => other,
  }
  match fields_of(world: state.world, declared: whole) {
    Some(fields) => {
      for field in fields {
        if field.name == name {
          if !field.public && field.key.module != state.module_scope.path {
            report(
              mut state,
              position,
              message: f"the field `{name}` is private to module `{world.module_text(field.key.module)}`",
            )
          }
          return Typed {
            expression: make(
              mut state,
              position,
              declared: field.type_,
              form: FieldAccess { record: subject.expression, field: field.key },
            ),
            type_: field.type_,
          }
        }
      }
    },
    None => (),
  }
  match flattened_members(world: state.world, declared: whole) {
    Some(members) => {
      mut shared: Option[FieldInfo] = None
      mut in_all := members.len() > 0
      for member in members {
        mut here: Option[FieldInfo] = None
        for field in fields_of(
          world: state.world,
          declared: top(state, declared: member),
        ) or [] {
          if field.name == name {
            here = Some(field)
          }
        }
        match here {
          Some(field) => match shared {
            Some(first) => if first.key != field.key {
              in_all = false
            },
            None => {
              shared = Some(field)
            },
          },
          None => {
            in_all = false
          },
        }
      }
      match shared {
        Some(field) => if in_all {
          return Typed {
            expression: make(
              mut state,
              position,
              declared: field.type_,
              form: FieldAccess { record: subject.expression, field: field.key },
            ),
            type_: field.type_,
          }
        },
        None => (),
      }
    },
    None => (),
  }
  match distinct_underlying(state, wanted: whole) {
    Some(over) => if name == "value" {
      mut state.names.insert(key: structural_id("value"), value: "value")
      return Typed {
        expression: make(
          mut state,
          position,
          declared: over.underlying,
          form: FieldAccess {
            record: subject.expression,
            field: structural_key("value"),
          },
        ),
        type_: over.underlying,
      }
    },
    None => (),
  }
  if state.in_contract || state.in_test {
    match ghost_of(mut state, declared: subject.type_, name) {
      Some(model) => return Typed {
        expression: make(
          mut state,
          position,
          declared: model.type_,
          form: FieldAccess { record: subject.expression, field: model.key },
        ),
        type_: model.type_,
      },
      None => (),
    }
  } else if ghost_of(mut state, declared: subject.type_, name) is Some(_) {
    return refuse(
      mut state,
      position,
      message: f"`{name}` is ghost state: contracts, laws and tests read it, code does not",
    )
  }
  message := f"`{show(state, declared: subject.type_)}` has no field `{name}`"
  refuse(mut state, position, message)
}

fn distinct_underlying(state: State, wanted: Type) -> Option[Underlying] {
  match wanted {
    TypeNamed { key, arguments } => match state.world.types.get(key) {
      Some(info) => match info.shape {
        DistinctShape { underlying } => Underlying {
          key,
          underlying: substitute(declared: underlying, arguments),
        },
        _ => None,
      },
      None => None,
    },
    _ => None,
  }
}

/// The ghost state named `name` of a trait a type is known to implement, its
/// type as that type has it.
fn ghost_of(
  mut state: State,
  declared: Type,
  name: String,
) -> Option[world.ModelInfo] {
  subject := top(state, declared)
  mut candidates: List[Key] = []
  match subject {
    TypeGeneric { index } => {
      for through in bound_traits(state, index) {
        mut candidates.push(through.trait_)
      }
    },
    _ => {
      for trait_info in state.world.traits.values() {
        if trait_info.models.any(model -> model.name == name)
          && meets(
            state,
            solver: state.solver,
            declared: subject,
            bound: world.TraitBound { trait_: trait_info.key, arguments: [] },
            depth: 0,
          ) {
          mut candidates.push(trait_info.key)
        }
      }
    },
  }
  for trait_key in candidates {
    match state.world.traits.get(trait_key) {
      Some(trait_info) => {
        for model in trait_info.models {
          if model.name == name {
            mut arguments := [subject]
            for extra in fresh_types(
              mut state,
              count: trait_info.generics - 1,
            ) {
              mut arguments.push(extra)
            }
            return world.ModelInfo {
              name,
              key: model.key,
              type_: substitute(declared: model.type_, arguments),
            }
          }
        }
      },
      None => (),
    }
  }
  None
}

/// `f(…, mut xs[i], …)` as the block that lends the element (SPEC.md 6.11):
/// it is taken out into a nameless variable, the call changes that, and it is
/// set back with `Index.set`. None for a call that lends nothing.
fn lending(
  position: Int,
  function: WrittenExpression,
  arguments: List[WrittenArgument],
) -> Option[WrittenExpression] {
  mut place := 0
  for argument in arguments {
    match argument.value.form {
      WrittenBracket { .. } => if argument.mark == MarkedMutable
        && !argument.spread {
        lent := f"0lent{position}"
        result := f"0result{position}"
        name_of := (_text: String) -> WrittenExpression {
          position,
          annotation: None,
          form: WrittenName { name: _text },
        }
        mut changed: List[WrittenArgument] = []
        mut index := 0
        for other in arguments {
          if index == place {
            mut changed.push(WrittenArgument { ...other, value: name_of(lent) })
          } else {
            mut changed.push(other)
          }
          index += 1
        }
        bind := (
          _text: String,
          _mutable: Bool,
          _value: WrittenExpression,
        ) -> WrittenStatement {
          position,
          comments: [],
          form: WrittenBind {
            pattern: WrittenPattern {
              position,
              annotation: None,
              form: WrittenBinding { name: _text, mutable: _mutable },
            },
            value: _value,
          },
        }
        call := WrittenExpression {
          position,
          annotation: None,
          form: WrittenApply { function, arguments: changed },
        }
        back := WrittenStatement {
          position,
          comments: [],
          form: WrittenAssign {
            marked: true,
            place: argument.value,
            value: name_of(lent),
          },
        }
        return WrittenExpression {
          position,
          annotation: None,
          form: WrittenBlock {
            statements: [
              bind(lent, true, argument.value),
              bind(result, false, call),
              back,
            ],
            result: Some(name_of(result)),
          },
        }
      },
      _ => (),
    }
    place += 1
  }
  None
}

/// A written call: what it calls is settled here, by names first and then by
/// the receiver's type (SPEC.md 2.1, 5.3, 6.6).
fn apply(
  mut state: State,
  position: Int,
  function: WrittenExpression,
  arguments: List[WrittenArgument],
  call_mark: ArgumentMark,
  expected: Option[Type],
) -> Typed {
  match function.form {
    WrittenName { name } => {
      match find_local(state, name) {
        Some(binding) => {
          callee := local_value(mut state, position: function.position, binding)
          return call_value(mut state, position, callee, arguments)
        },
        None => (),
      }
      match find_global(mut state, name) {
        Some(entry) => apply_entry(
          mut state,
          position,
          entry,
          arguments,
          call_mark,
          expected,
        ),
        None => match bound_law(state, name, only: None) {
          Some(stated) => apply_entry(
            mut state,
            position,
            entry: Entry { key: stated, public: true, kind: LawEntry },
            arguments,
            call_mark,
            expected,
          ),
          None => method_as_function(
            mut state,
            position,
            name,
            only: None,
            call_mark,
            arguments,
          ),
        },
      }
    },
    WrittenCore { item } => {
      if item == CoreDisplayText {
        return display(mut state, position, arguments)
      }
      entry_2 := core_entry(state, item)
      apply_entry(
        mut state,
        position,
        entry: entry_2,
        arguments,
        call_mark,
        expected,
      )
    },
    WrittenMember { base, name } => {
      match module_of(mut state, written: base) {
        Some(module) => return match find_in_module(
          mut state,
          position,
          module,
          name,
        ) {
          Some(entry) => apply_entry(
            mut state,
            position,
            entry,
            arguments,
            call_mark,
            expected,
          ),
          None => refuse(
            mut state,
            position,
            message: f"module `{world.module_text(module)}` has no `{name}` to use here",
          ),
        },
        None => (),
      }
      match base.form {
        WrittenSelfType => match state.self_type {
          Some(declared) => return static_call(
            mut state,
            position,
            declared,
            name,
            call_mark,
            arguments,
          ),
          None => return refuse(
            mut state,
            position,
            message: "`Self` is written only in a trait or an impl",
          ),
        },
        WrittenName { name: base_name } => if !(find_local(
          state,
          name: base_name,
        ) is Some(_)) {
          match find_global(mut state, name: base_name) {
            Some(entry) => {
              if entry.kind == TraitEntry {
                match bound_law(state, name, only: entry.key) {
                  Some(stated) => return apply_entry(
                    mut state,
                    position,
                    entry: Entry { key: stated, public: true, kind: LawEntry },
                    arguments,
                    call_mark,
                    expected,
                  ),
                  None => (),
                }
                return method_as_function(
                  mut state,
                  position,
                  name,
                  only: entry.key,
                  call_mark,
                  arguments,
                )
              }
              if entry.kind == TypeEntry {
                count := generics_of(state, key: entry.key)
                declared_value := TypeNamed {
                  key: entry.key,
                  arguments: fresh_types(mut state, count),
                }
                return static_call(
                  mut state,
                  position,
                  declared: declared_value,
                  name,
                  call_mark,
                  arguments,
                )
              }
            },
            None => (),
          }
        },
        _ => (),
      }
      receiver := infer(mut state, written: base, expected: None)
      method_call(
        mut state,
        position,
        receiver,
        name,
        only: None,
        call_mark,
        arguments,
      )
    },
    _ => {
      callee := infer(mut state, written: function, expected: None)
      call_value(mut state, position, callee, arguments)
    },
  }
}

/// A call of a function value: its type's parameters are named, or `_0`, `_1`
/// when unnamed.
fn call_value(
  mut state: State,
  position: Int,
  callee: Typed,
  arguments: List[WrittenArgument],
) -> Typed {
  if is_never(state, declared: callee.type_) {
    return failed(mut state, position)
  }
  match top(state, declared: callee.type_) {
    TypeFunction { parameters, result } => {
      mut infos: List[ParameterInfo] = []
      for parameter in parameters {
        mut infos.push(
          ParameterInfo {
            key: structural_key(parameter.name),
            name: parameter.name,
            type_: parameter.type_,
            mode: parameter.mode,
            has_default: false,
          },
        )
      }
      info := FunctionInfo {
        key: no_key(),
        name: "the function",
        public: true,
        generics: 0,
        bounds: [],
        parameters: infos,
        result,
        has_self: false,
        has_body: true,
        home: FreeFunction,
      }
      call_function(
        mut state,
        position,
        info,
        instantiation: [],
        target: Value { function: callee.expression },
        receiver: None,
        call_mark: Unmarked,
        arguments,
      )
    },
    _ => {
      message := f"a `{show(state, declared: callee.type_)}` is called, and it is no function"
      refuse(mut state, position, message)
    },
  }
}

/// A call of a function whose signature is known. `receiver` is the first
/// argument when it was elaborated already (a method's `self`), with
/// `call_mark` the mark written before the call. The arguments are stored by
/// parameter, in parameter order.
fn call_function(
  mut state: State,
  position: Int,
  info: FunctionInfo,
  instantiation: List[Type],
  target: Target,
  receiver: Option[Typed],
  call_mark: ArgumentMark,
  arguments: List[WrittenArgument],
) -> Typed {
  mut values: List[Argument] = []
  mut changed: List[Int] = []
  mut first := 0
  match receiver {
    Some(given) => match info.parameters.get(0) {
      Some(self_parameter) => {
        declared := substitute(
          declared: self_parameter.type_,
          arguments: instantiation,
        )
        mut trial := state.solver
        if !types.fits(
          solver: mut trial,
          world: state.world,
          core: state.core,
          actual: given.type_,
          expected: declared,
        ) {
          wide := as_sum(
            world: state.world,
            declared: top(state, declared: given.type_),
          )
          _ := fits(mut state, actual: wide, expected: declared)
        }
        value := coerce(mut state, typed: given, expected: declared, position)
        if is_capability(state, declared: given.type_) {
          if call_mark == MarkedCapability || call_mark == MarkedMove {
            report(
              mut state,
              position,
              message: "a method called on a capability takes no mark on its receiver",
            )
          }
        } else if self_parameter.mode == Mutable {
          if call_mark != MarkedMutable {
            report(
              mut state,
              position,
              message: f"`{info.name}` changes its receiver: write `mut` before the call",
            )
          } else {
            match value.form {
              Local { binder } => {
                mut is_mutable := false
                for binding in state.locals {
                  if binding.binder == binder && binding.mutable {
                    is_mutable = true
                  }
                }
                if !is_mutable {
                  report(
                    mut state,
                    position,
                    message: "the receiver is not `mut`: this call can't change it",
                  )
                }
                mut changed.push(binder)
              },
              FieldAccess { .. } => (),
              _ => report(
                mut state,
                position,
                message: "a call that changes its receiver is made on a place: a `mut` variable, or a field of one",
              ),
            }
          }
        } else if call_mark != Unmarked {
          report(
            mut state,
            position,
            message: f"`{info.name}` does not change its receiver: write the call with no mark",
          )
        }
        mut values.push(Argument { parameter: self_parameter.key, value })
        first = 1
      },
      None => report(
        mut state,
        position,
        message: f"`{info.name}` takes no receiver",
      ),
    },
    None => if call_mark != Unmarked {
      report(mut state, position, message: "this call has no receiver to mark")
    },
  }
  plan := plan_arguments(parameters: info.parameters, first, arguments)
  for problem in plan.problems {
    report(mut state, position: problem.position, message: problem.message)
  }
  mut index := 0
  mut last_written := -1
  for parameter in info.parameters {
    if index >= first {
      declared := substitute(
        declared: parameter.type_,
        arguments: instantiation,
      )
      source := plan.sources.get(index) or -1
      match arguments.get(source) {
        Some(argument) => {
          if source < last_written {
            report(
              mut state,
              position: argument.position,
              message: f"the arguments are written in the order of the parameters: `{parameter.name}` comes earlier",
            )
          }
          last_written = source
          match check_mark(
            mut state,
            position: argument.position,
            mode: parameter.mode,
            mark: argument.mark,
            value: argument.value,
            name: parameter.name,
          ) {
            Some(binder) => {
              if changed.contains(binder) {
                report(
                  mut state,
                  position: argument.position,
                  message: "two `mut` arguments of one call can't be the same variable",
                )
              }
              mut changed.push(binder)
            },
            None => (),
          }
          mut state.argument_lambda = argument.value.form is WrittenLambda { .. }
          checked := check(
            mut state,
            written: argument.value,
            expected: declared,
          )
          mut state.argument_lambda = false
          if argument.mark == MarkedMove {
            moved(mut state, position: argument.position, value: argument.value)
          }
          given_value := if argument.mark == MarkedMove {
            make(
              mut state,
              position: argument.position,
              declared,
              form: tree.Move { value: checked },
            )
          } else {
            checked
          }
          mut values.push(
            Argument { parameter: parameter.key, value: given_value },
          )
        },
        None => {
          mut spread_value: Option[Expression] = None
          for argument in arguments {
            if argument.spread && spread_value is None {
              match argument.value.form {
                WrittenName { name } => match find_local(state, name) {
                  Some(binding) => {
                    for field in fields_of(
                      world: state.world,
                      declared: top(state, declared: binding.type_),
                    ) or [] {
                      if field.name == parameter.name && spread_value is None {
                        if parameter.mode != Plain {
                          report(
                            mut state,
                            position: argument.position,
                            message: f"`{parameter.name}` is a `mut` or `cap` parameter: a spread can't give it",
                          )
                        }
                        record := local_value(
                          mut state,
                          position: argument.position,
                          binding,
                        )
                        typed_value := Typed {
                          expression: make(
                            mut state,
                            position: argument.position,
                            declared: field.type_,
                            form: FieldAccess {
                              record: record.expression,
                              field: field.key,
                            },
                          ),
                          type_: field.type_,
                        }
                        spread_value = Some(
                          coerce(
                            mut state,
                            typed: typed_value,
                            expected: declared,
                            position: argument.position,
                          ),
                        )
                      }
                    }
                  },
                  None => report(
                    mut state,
                    position: argument.position,
                    message: f"no variable `{name}` is in scope",
                  ),
                },
                _ => not_built(
                  mut state,
                  position: argument.position,
                  what: "a spread of a value that is no variable",
                ),
              }
            }
          }
          match spread_value {
            Some(value) => mut values.push(
              Argument { parameter: parameter.key, value },
            ),
            None => if !parameter.has_default {
              report(
                mut state,
                position,
                message: f"the call gives no `{parameter.name}`",
              )
            },
          }
        },
      }
    }
    index += 1
  }
  for binder in changed {
    mut uses := 0
    for value in values {
      if mentions(expression: value.value, binder) {
        uses += 1
      }
    }
    if uses > 1 {
      report(
        mut state,
        position,
        message: "a `mut` argument can't overlap another argument of the call: bind the other value first",
      )
    }
  }
  mut place := 0
  for of_parameter in info.bounds {
    match instantiation.get(place) {
      Some(argument) => {
        for bound in of_parameter {
          mut state.obligations.push(
            Obligation { position, type_: argument, bound, callee: info.name },
          )
        }
      },
      None => (),
    }
    place += 1
  }
  result := substitute(declared: info.result, arguments: instantiation)
  after_call(mut state, position, info, instantiation, target, receiver, values)
  Typed {
    expression: make(
      mut state,
      position,
      declared: result,
      form: Call { target, arguments: values },
    ),
    type_: result,
  }
}

/// A value at a place that expects `expected`: as it is when its type fits;
/// under the `distinct` type's constructor when it is a value of the
/// underlying type (R3); under the one member of a generic sum whose single
/// field is a type parameter that accepts it (R2, with R3 inside). Else the
/// mismatch is reported.
pub fn coerce(
  mut state: State,
  typed: Typed,
  expected: Type,
  position: Int,
) -> Expression {
  if fits(mut state, actual: typed.type_, expected) {
    return typed.expression
  }
  wanted := top(state, declared: expected)
  match distinct_underlying(state, wanted) {
    Some(over) => if fits(
      mut state,
      actual: typed.type_,
      expected: over.underlying,
    ) {
      return make(
        mut state,
        position,
        declared: wanted,
        form: Construct { named: over.key, value: typed.expression },
      )
    },
    None => (),
  }
  mut accepting: List[Wrapping] = []
  for wrapping in wrapping_members(state, wanted) {
    mut trial := state.solver
    if types.fits(
      solver: mut trial,
      world: state.world,
      core: state.core,
      actual: typed.type_,
      expected: wrapping.inner,
    ) {
      mut accepting.push(wrapping)
    } else {
      match distinct_underlying(
        state,
        wanted: top(state, declared: wrapping.inner),
      ) {
        Some(over) => {
          mut second := state.solver
          if types.fits(
            solver: mut second,
            world: state.world,
            core: state.core,
            actual: typed.type_,
            expected: over.underlying,
          ) {
            mut accepting.push(Wrapping { ...wrapping, through_distinct: true })
          }
        },
        None => (),
      }
    }
  }
  if accepting.len() == 1 {
    for wrapping in accepting {
      mut value := typed.expression
      if wrapping.through_distinct {
        match distinct_underlying(
          state,
          wanted: top(state, declared: wrapping.inner),
        ) {
          Some(over) => {
            _ := fits(mut state, actual: typed.type_, expected: over.underlying)
            value = make(
              mut state,
              position,
              declared: wrapping.inner,
              form: Construct { named: over.key, value },
            )
          },
          None => (),
        }
      } else {
        _ := fits(mut state, actual: typed.type_, expected: wrapping.inner)
      }
      arguments := match wanted {
        TypeNamed { arguments: sum_arguments, .. } => sum_arguments,
        _ => [],
      }
      return make(
        mut state,
        position,
        declared: TypeNamed { key: wrapping.key, arguments },
        form: Construct { named: wrapping.key, value },
      )
    }
  }
  if accepting.len() > 1 {
    message := f"`{show(state, declared: expected)}` is expected and several of its members accept `{show(state, declared: typed.type_)}`: write the constructor"
    report(mut state, position, message)
  } else if state.solver.cyclic {
    mut state.solver.cyclic = false
    message_2 := f"`{show(state, declared: expected)}` is expected, found `{show(state, declared: typed.type_)}`: a type would contain itself"
    report(mut state, position, message: message_2)
  } else {
    message_3 := f"`{show(state, declared: expected)}` is expected, found `{show(state, declared: typed.type_)}`"
    report(mut state, position, message: message_3)
  }
  typed.expression
}

fn wrapping_members(state: State, wanted: Type) -> List[Wrapping] {
  mut found: List[Wrapping] = []
  match wanted {
    TypeNamed { key, arguments } => match state.world.types.get(key) {
      Some(info) => match info.shape {
        SumShape { members } => if info.generics > 0 {
          for member in members {
            match member {
              TypeNamed { key: member_key, .. } => match state.world.members.get(
                member_key,
              ) {
                Some(member_info) => match member_info.payload {
                  WrapperPayload { inner } => match inner {
                    TypeGeneric { .. } => mut found.push(
                      Wrapping {
                        key: member_key,
                        inner: substitute(declared: inner, arguments),
                        through_distinct: false,
                      },
                    ),
                    _ => (),
                  },
                  _ => (),
                },
                None => (),
              },
              _ => (),
            }
          }
        },
        _ => (),
      },
      None => (),
    },
    _ => (),
  }
  found
}

/// Whether a type is a capability's (SPEC.md 6.9): a trait under core's
/// `Capability`, a type that implements one, an `Option` or a `Result` of
/// one, or a structural record holding nothing but capabilities.
pub fn is_capability(state: State, declared: Type) -> Bool {
  match top(state, declared) {
    TypeNamed { key, arguments } => {
      if key == state.core.option || key == state.core.result {
        return arguments.any(
          argument -> is_capability(state, declared: argument),
        )
      }
      if under_capability(state, key) {
        return true
      }
      for implementation in state.world.impls {
        match implementation.trait_ {
          Some(implemented) => if under_capability(state, key: implemented) {
            match implementation.target {
              TypeNamed { key: target_key, .. } => if target_key == key {
                return true
              },
              _ => (),
            }
          },
          None => (),
        }
      }
      false
    },
    TypeRecord { fields, .. } => fields.len() > 0
      && fields.all(field -> is_capability(state, declared: field.type_)),
    _ => false,
  }
}

/// Whether a trait is core's `Capability` or under it.
fn under_capability(state: State, key: Key) -> Bool {
  mut above := [key]
  mut place := 0
  while place < above.len() {
    current := above.get(place) or key
    if current == state.core.capability {
      return true
    }
    match state.world.traits.get(current) {
      Some(info) => {
        for parent in info.supertraits {
          if !above.contains(parent) {
            mut above.push(parent)
          }
        }
      },
      None => (),
    }
    place += 1
  }
  false
}

/// SPEC.md 2.6: which parameter each written argument is for, read from the
/// parameters alone. A named argument goes to its parameter. A bare variable
/// named like a named parameter is a pun for it, unless a `_` parameter with
/// no default is still to fill; any other bare argument fills the next `_`
/// parameter.
fn plan_arguments(
  parameters: List[ParameterInfo],
  first: Int,
  arguments: List[WrittenArgument],
) -> ArgumentPlan {
  mut sources: List[Int] = []
  for _ in parameters {
    mut sources.push(-1)
  }
  mut problems: List[PlanProblem] = []
  mut written_index := 0
  for argument in arguments {
    if !argument.spread {
      mut chosen := -1
      match argument.name {
        Some(name) => {
          mut index := 0
          for parameter in parameters {
            if index >= first && parameter.name == name {
              chosen = index
            }
            index += 1
          }
          if chosen < 0 {
            mut problems.push(
              PlanProblem {
                position: argument.position,
                message: f"no parameter is named `{name}`",
              },
            )
          }
        },
        None => {
          mut pun := -1
          mut required := -1
          mut open := -1
          bare_name := match argument.value.form {
            WrittenName { name } => name,
            _ => "",
          }
          mut index := 0
          for parameter in parameters {
            if index >= first && (sources.get(index) or 0) < 0 {
              if is_positional(parameter.name) {
                if open < 0 {
                  open = index
                }
                if required < 0 && !parameter.has_default {
                  required = index
                }
              } else if parameter.name == bare_name && pun < 0 {
                pun = index
              }
            }
            index += 1
          }
          if pun >= 0 && required < 0 {
            chosen = pun
          } else if open >= 0 {
            chosen = if required >= 0 {
              required
            } else {
              open
            }
          } else {
            mut wanted := ""
            mut scan := 0
            for parameter in parameters {
              if scan >= first && (sources.get(scan) or 0) < 0 && wanted == "" {
                wanted = parameter.name
              }
              scan += 1
            }
            message := if wanted == "" {
              "this argument has no parameter to go to"
            } else {
              f"name this argument: `{wanted}: …`"
            }
            mut problems.push(
              PlanProblem { position: argument.position, message },
            )
          }
        },
      }
      if chosen >= 0 && chosen < sources.len() {
        if (sources.get(chosen) or -1) >= 0 {
          mut problems.push(
            PlanProblem {
              position: argument.position,
              message: "this parameter is given twice",
            },
          )
        } else {
          mut sources[chosen] = written_index
          ()
        }
      }
    }
    written_index += 1
  }
  ArgumentPlan { sources, problems }
}

fn is_positional(_name: String) -> Bool {
  _name.byte_len() > 0 && Int(_name.byte_at(0)) == 95
}

/// Checks the mark written on an argument against its parameter's mode
/// (SPEC.md 6.9, 6.11), and that a `mut` argument is a place of a `mut`
/// variable. Gives that variable's binder.
fn check_mark(
  mut state: State,
  position: Int,
  mode: ParameterMode,
  mark: ArgumentMark,
  value: WrittenExpression,
  name: String,
) -> Option[Int] {
  match mode {
    Mutable => {
      if mark != MarkedMutable {
        report(
          mut state,
          position,
          message: f"`{name}` is a `mut` parameter: write `mut` before this argument",
        )
        return None
      }
      match value.form {
        WrittenBracket { .. } => {
          not_built(
            mut state,
            position,
            what: "lending an element (`mut xs[i]`) to a `mut` parameter",
          )
          return None
        },
        _ => (),
      }
      match place_root(state, written: value) {
        Some(binding) => {
          if !binding.mutable {
            report(
              mut state,
              position,
              message: f"`{binding.name}` is not `mut`: it can't be passed to a `mut` parameter",
            )
          }
          if binding.depth < state.lambda_depth {
            report(
              mut state,
              position,
              message: f"a lambda can't change `{binding.name}`, which it captures",
            )
          }
          binding.binder
        },
        None => {
          report(
            mut state,
            position,
            message: "a `mut` argument is a place: a `mut` variable, or a field of one",
          )
          None
        },
      }
    },
    Capability => {
      if mark != MarkedCapability {
        report(
          mut state,
          position,
          message: f"`{name}` is a `cap` parameter: write `cap` before this argument",
        )
      }
      match place_root(state, written: value) {
        Some(_) => (),
        None => report(
          mut state,
          position,
          message: "a `cap` argument is a capability the function holds: a parameter or a variable",
        ),
      }
      None
    },
    Plain => {
      if mark != Unmarked && mark != MarkedMove {
        report(
          mut state,
          position,
          message: f"`{name}` is neither a `mut` nor a `cap` parameter: write this argument with no mark",
        )
      }
      None
    },
    AtComptime => {
      not_built(mut state, position, what: "a `comptime` parameter")
      None
    },
  }
}

/// The variable a place starts from: `xs` in `xs[i].f`.
fn place_root(
  state: State,
  written: WrittenExpression,
) -> Option[LocalBinding] {
  match written.form {
    WrittenName { name } => find_local(state, name),
    WrittenMember { base, .. } => place_root(state, written: base),
    WrittenBracket { base, .. } => place_root(state, written: base),
    _ => None,
  }
}

/// A record literal: under its type's or member's name a `Construct` of a
/// `RecordLiteral`, with no name a structural record. Fields are written in
/// declared order (a structural record's in name order).
fn record(
  mut state: State,
  position: Int,
  record_name: Option[WrittenExpression],
  fields: List[WrittenFieldValue],
  expected: Option[Type],
) -> Typed {
  mut named_key: Option[Key] = None
  mut own := unit()
  mut declared_fields: List[FieldInfo] = []
  match record_name {
    Some(written_name) => {
      entry := type_entry(mut state, written: written_name) or {
        return refuse(
          mut state,
          position: written_name.position,
          message: "no such record type or member is in scope",
        )
      }
      generics := generics_of(state, key: entry.key)
      mut instantiation: List[Type] = []
      match expected {
        Some(wanted) => match top(state, declared: wanted) {
          TypeNamed { key, arguments } => {
            is_sum := match state.world.members.get(entry.key) {
              Some(member) => member.sum == key,
              None => false,
            }
            if (key == entry.key || is_sum) && arguments.len() == generics {
              instantiation = arguments
            }
          },
          _ => (),
        },
        None => (),
      }
      if instantiation.len() != generics {
        instantiation = fresh_types(mut state, count: generics)
      }
      own = TypeNamed { key: entry.key, arguments: instantiation }
      match fields_of(world: state.world, declared: own) {
        Some(found) => {
          declared_fields = found
        },
        None => {
          message := f"`{show(state, declared: own)}` is not a record"
          return refuse(mut state, position: written_name.position, message)
        },
      }
      named_key = Some(entry.key)
    },
    None => match expected {
      Some(wanted) => match top(state, declared: wanted) {
        TypeRecord { fields: known, open } => if !open {
          own = top(state, declared: wanted)
          for field in known {
            mut declared_fields.push(
              FieldInfo {
                key: structural_key(field.name),
                name: field.name,
                public: true,
                type_: field.type_,
                has_default: false,
              },
            )
          }
        },
        _ => (),
      },
      None => (),
    },
  }
  mut base: Option[Expression] = None
  if named_key is None && declared_fields.len() == 0 {
    match fields.get(0) {
      Some(WrittenFieldSpread { value, .. }) => {
        updated := infer(mut state, written: value, expected: None)
        own = top(state, declared: updated.type_)
        declared_fields = fields_of(world: state.world, declared: own) or []
        match own {
          TypeNamed { key, .. } => {
            named_key = Some(key)
          },
          _ => (),
        }
        if declared_fields.len() == 0 && !is_never(state, declared: own) {
          message_2 := f"`...` updates a record, and this is a `{show(state, declared: own)}`"
          report(mut state, position, message: message_2)
        }
        base = Some(updated.expression)
      },
      _ => (),
    }
  }
  spread_done := base is Some(_)
  structural := named_key is None && declared_fields.len() == 0 && !spread_done
  mut values: List[FieldValue] = []
  mut given: List[String] = []
  mut structural_fields: List[RecordField] = []
  mut last_place := -1
  mut spread_seen := 0
  for field_value in fields {
    match field_value {
      WrittenFieldSpread { position: spread_position, value } => if spread_done
        && given.len() == 0
        && values.len() == 0
        && spread_seen == 0 {
        spread_seen = 1
      } else {
        if structural {
          not_built(
            mut state,
            position: spread_position,
            what: "a spread in a structural record with no type to take",
          )
        }
        if base is Some(_) || values.len() > 0 {
          report(
            mut state,
            position: spread_position,
            message: "`...` comes first in a record, and once",
          )
        }
        base = Some(check(mut state, written: value, expected: own))
      },
      WrittenFieldGiven { position: field_position, name, value } => {
        if given.contains(name) {
          report(
            mut state,
            position: field_position,
            message: f"the field `{name}` is given twice",
          )
        }
        mut given.push(name)
        written_value := value or WrittenExpression {
          position: field_position,
          annotation: None,
          form: WrittenName { name },
        }
        if structural {
          typed := infer(mut state, written: written_value, expected: None)
          for earlier in structural_fields {
            if earlier.name.compare(name) > 0 {
              report(
                mut state,
                position: field_position,
                message: f"a structural record's fields are written in name order: `{name}` comes before `{earlier.name}`",
              )
            }
          }
          mut structural_fields.push(RecordField { name, type_: typed.type_ })
          mut state.names.insert(key: structural_id(name), value: name)
          mut values.push(
            FieldValue { field: structural_key(name), value: typed.expression },
          )
        } else {
          mut place := 0
          mut found := false
          for field in declared_fields {
            if field.name == name {
              found = true
              if place < last_place {
                report(
                  mut state,
                  position: field_position,
                  message: f"fields are written in the order the type declares them: `{name}` comes earlier",
                )
              }
              last_place = place
              if !field.public && field.key.module != state.module_scope.path {
                report(
                  mut state,
                  position: field_position,
                  message: f"the field `{name}` is private to module `{world.module_text(field.key.module)}`",
                )
              }
              mut values.push(
                FieldValue {
                  field: field.key,
                  value: check(
                    mut state,
                    written: written_value,
                    expected: field.type_,
                  ),
                },
              )
            }
            place += 1
          }
          if !found {
            message_3 := f"`{show(state, declared: own)}` has no field `{name}`"
            report(mut state, position: field_position, message: message_3)
            _ := infer(mut state, written: written_value, expected: None)
          }
        }
      },
    }
  }
  if structural {
    own = TypeRecord { fields: structural_fields, open: false }
  } else if base is None {
    for field in declared_fields {
      if !given.contains(field.name) && !field.has_default {
        report(
          mut state,
          position,
          message: f"the record gives no `{field.name}`",
        )
      }
    }
    if named_key is Some(_) {
      for field in declared_fields {
        if !field.public
          && field.key.module != state.module_scope.path
          && !given.contains(field.name) {
          message_4 := f"`{show(state, declared: own)}` has the private field `{field.name}`: only its module builds it"
          report(mut state, position, message: message_4)
        }
      }
    }
  }
  literal_node := make(
    mut state,
    position,
    declared: own,
    form: RecordLiteral { base, fields: values },
  )
  match named_key {
    Some(key) => Typed {
      expression: make(
        mut state,
        position,
        declared: own,
        form: Construct { named: key, value: literal_node },
      ),
      type_: own,
    },
    None => Typed { expression: literal_node, type_: own },
  }
}

/// Whether an expression reads the variable bound at `binder`.
fn mentions(expression: Expression, binder: Int) -> Bool {
  match expression.form {
    Local { binder: used } => used == binder,
    _ => walk.children(walk.ExpressionNode(expression)).any(
      child -> node_mentions(node: child, binder),
    ),
  }
}

fn node_mentions(node: walk.Node, binder: Int) -> Bool {
  match node {
    walk.ExpressionNode(expression) => mentions(expression, binder),
    _ => walk.children(node).any(child -> node_mentions(node: child, binder)),
  }
}

fn apply_entry(
  mut state: State,
  position: Int,
  entry: Entry,
  arguments: List[WrittenArgument],
  call_mark: ArgumentMark,
  expected: Option[Type],
) -> Typed {
  match entry.kind {
    FunctionEntry => match state.world.functions.get(entry.key) {
      Some(info) => {
        instantiation := fresh_types(mut state, count: info.generics)
        call_function(
          mut state,
          position,
          info,
          instantiation,
          target: Static { definition: entry.key, written_as: None },
          receiver: None,
          call_mark,
          arguments,
        )
      },
      None => refuse(
        mut state,
        position,
        message: "this function is not known",
      ),
    },
    MemberEntry => match state.world.members.get(entry.key) {
      Some(member) => construct_member(
        mut state,
        position,
        member,
        arguments,
        expected,
      ),
      None => refuse(mut state, position, message: "this member is not known"),
    },
    TypeEntry => type_call(
      mut state,
      position,
      key: entry.key,
      arguments,
      expected,
    ),
    ConstantEntry => {
      callee := global_value(mut state, position, entry, expected: None)
      call_value(mut state, position, callee, arguments)
    },
    TraitEntry => refuse(
      mut state,
      position,
      message: "a trait is not called: name one of its methods",
    ),
    TestEntry => refuse(mut state, position, message: "a test is not called"),
    LawEntry => match state.world.functions.get(entry.key) {
      Some(info) => {
        instantiation_2 := fresh_types(mut state, count: info.generics)
        call_function(
          mut state,
          position,
          info,
          instantiation: instantiation_2,
          target: Static { definition: entry.key, written_as: None },
          receiver: None,
          call_mark,
          arguments,
        )
      },
      None => refuse(mut state, position, message: "this law is not known"),
    },
  }
}

/// A member built from its contents: `Some(x)`, `Pair(a, b)`.
fn construct_member(
  mut state: State,
  position: Int,
  member: MemberInfo,
  arguments: List[WrittenArgument],
  expected: Option[Type],
) -> Typed {
  instantiation := member_arguments(mut state, member, expected)
  own := TypeNamed { key: member.key, arguments: instantiation }
  for argument in arguments {
    if argument.name is Some(_)
      || argument.spread
      || argument.mark != Unmarked {
      report(
        mut state,
        position: argument.position,
        message: "a constructor's arguments are written bare",
      )
    }
  }
  match member.payload {
    AtomPayload => refuse(
      mut state,
      position,
      message: f"`{member.name}` is an atom: it takes no arguments",
    ),
    RecordPayload { .. } => refuse(
      mut state,
      position,
      message: f"`{member.name}` holds a record: write `{member.name} "
        + "{ … }`",
    ),
    WrapperPayload { inner } => {
      if arguments.len() != 1 {
        return refuse(
          mut state,
          position,
          message: f"`{member.name}` holds one value",
        )
      }
      mut value: Option[Expression] = None
      for argument in arguments {
        value = Some(
          check(
            mut state,
            written: argument.value,
            expected: substitute(declared: inner, arguments: instantiation),
          ),
        )
      }
      match value {
        Some(held) => Typed {
          expression: make(
            mut state,
            position,
            declared: own,
            form: Construct { named: member.key, value: held },
          ),
          type_: own,
        },
        None => failed(mut state, position),
      }
    },
    TuplePayload { elements } => {
      if arguments.len() != elements.len() {
        return refuse(
          mut state,
          position,
          message: f"`{member.name}` holds {elements.len()} values",
        )
      }
      whole := tuple_of(
        mut state,
        position,
        arguments,
        elements: substitute_all(declared: elements, arguments: instantiation),
      )
      Typed {
        expression: make(
          mut state,
          position,
          declared: own,
          form: Construct { named: member.key, value: whole },
        ),
        type_: own,
      }
    },
  }
}

fn tuple_of(
  mut state: State,
  position: Int,
  arguments: List[WrittenArgument],
  elements: List[Type],
) -> Expression {
  mut nodes: List[Expression] = []
  for argument in arguments {
    declared := elements.get(nodes.len()) or unit()
    mut nodes.push(
      check(mut state, written: argument.value, expected: declared),
    )
  }
  make(
    mut state,
    position,
    declared: TypeTuple { elements },
    form: Tuple { elements: nodes },
  )
}

/// A call written with a type's name: a conversion to a machine integer
/// (SPEC.md 12.4), or the constructor of a `distinct` type or of a tuple
/// type.
fn type_call(
  mut state: State,
  position: Int,
  key: Key,
  arguments: List[WrittenArgument],
  expected: Option[Type],
) -> Typed {
  info := state.world.types.get(key) or {
    return refuse(mut state, position, message: "this type is not known")
  }
  instantiation := match expected {
    Some(wanted) => match top(state, declared: wanted) {
      TypeNamed { key: wanted_key, arguments: wanted_arguments } => if wanted_key
        == key {
        wanted_arguments
      } else {
        fresh_types(mut state, count: info.generics)
      },
      _ => fresh_types(mut state, count: info.generics),
    },
    None => fresh_types(mut state, count: info.generics),
  }
  own := TypeNamed { key, arguments: instantiation }
  if is_number(core: state.core, key) {
    if arguments.len() != 1 {
      return refuse(
        mut state,
        position,
        message: "a conversion takes one value",
      )
    }
    mut given: Option[Typed] = None
    for argument in arguments {
      given = Some(infer(mut state, written: argument.value, expected: own))
    }
    value := given or { return failed(mut state, position) }
    mut trial := state.solver
    if types.unify(
      solver: mut trial,
      world: state.world,
      core: state.core,
      left: value.type_,
      right: own,
    ) {
      mut state.solver = trial
      return Typed { expression: value.expression, type_: own }
    }
    choices := impls_taking(
      state,
      method: state.core.convert,
      target: own,
      operands: [value.type_],
    )
    if choices.len() == 1 {
      for choice in choices {
        mut state.solver = choice.solver
        written_as := state.core.convert.method
        return call_of(
          mut state,
          position,
          definition: choice.definition,
          written_as,
          parameters: choice.parameters,
          operands: [value],
          result: choice.result,
        )
      }
    }
    message := f"no conversion gives a `{info.name}` from a `{show(state, declared: value.type_)}`"
    return refuse(mut state, position, message)
  }
  match info.shape {
    DistinctShape { underlying } => {
      if arguments.len() != 1 {
        return refuse(
          mut state,
          position,
          message: f"`{info.name}` holds one value",
        )
      }
      mut value: Option[Expression] = None
      for argument in arguments {
        value = Some(
          check(
            mut state,
            written: argument.value,
            expected: substitute(declared: underlying, arguments: instantiation),
          ),
        )
      }
      match value {
        Some(held) => Typed {
          expression: make(
            mut state,
            position,
            declared: own,
            form: Construct { named: key, value: held },
          ),
          type_: own,
        },
        None => failed(mut state, position),
      }
    },
    TupleShape { elements } => {
      if arguments.len() != elements.len() {
        return refuse(
          mut state,
          position,
          message: f"`{info.name}` holds {elements.len()} values",
        )
      }
      whole := tuple_of(
        mut state,
        position,
        arguments,
        elements: substitute_all(declared: elements, arguments: instantiation),
      )
      Typed {
        expression: make(
          mut state,
          position,
          declared: own,
          form: Construct { named: key, value: whole },
        ),
        type_: own,
      }
    },
    _ => refuse(
      mut state,
      position,
      message: f"`{info.name}` is not built by a call: write its record, or one of its members",
    ),
  }
}

fn call_of(
  mut state: State,
  position: Int,
  definition, written_as: Key,
  parameters: List[Key],
  operands: List[Typed],
  result: Type,
) -> Typed {
  mut arguments: List[Argument] = []
  mut index := 0
  for operand in operands {
    mut arguments.push(
      Argument {
        parameter: parameters.get(index) or no_key(),
        value: operand.expression,
      },
    )
    index += 1
  }
  Typed {
    expression: make(
      mut state,
      position,
      declared: result,
      form: Call {
        target: Static { definition, written_as: written_as },
        arguments,
      },
    ),
    type_: result,
  }
}

/// `name(first, …)` where `name` is a method of the first argument's type
/// (SPEC.md 5.3), or `Trait.name(first, …)`.
fn method_as_function(
  mut state: State,
  position: Int,
  name: String,
  only: Option[Key],
  call_mark: ArgumentMark,
  arguments: List[WrittenArgument],
) -> Typed {
  match arguments.get(0) {
    Some(first) => {
      if first.name is Some(_) || first.spread {
        return refuse(mut state, position, message: f"no `{name}` is in scope")
      }
      receiver := infer(mut state, written: first.value, expected: None)
      if only is None
        && methods_of(
          mut state,
          receiver: receiver.type_,
          name,
          only: None,
        ).len()
          == 0
        && !is_never(state, declared: receiver.type_) {
        message := f"no `{name}` is in scope, and `{show(state, declared: receiver.type_)}` has no method `{name}`"
        return refuse(mut state, position, message)
      }
      mark := if first.mark == Unmarked {
        call_mark
      } else {
        first.mark
      }
      method_call(
        mut state,
        position,
        receiver,
        name,
        only,
        call_mark: mark,
        arguments: arguments.drop(1),
      )
    },
    None => refuse(mut state, position, message: f"no `{name}` is in scope"),
  }
}

/// The methods named `name` a value of type `receiver` has: its type's own,
/// and those of each trait its type implements (of `only`, when given).
fn methods_of(
  mut state: State,
  receiver: Type,
  name: String,
  only: Option[Key],
) -> List[MethodChoice] {
  mut found: List[MethodChoice] = []
  subject := top(state, declared: receiver)
  match subject {
    TypeGeneric { index } => {
      binder := match state.generics.get(index) {
        Some(generic) => generic.binder,
        None => 0,
      }
      for through in bound_traits(state, index) {
        if (only is None || only == Some(through.trait_)) && found.len() == 0 {
          match state.world.traits.get(through.trait_) {
            Some(trait_info) => match method_named(
              methods: trait_info.methods,
              name,
            ) {
              Some(method) => match state.world.functions.get(method) {
                Some(info) => {
                  mut solver := state.solver
                  of_trait := bound_instantiation(
                    mut solver,
                    info: trait_info,
                    subject,
                    through,
                  )
                  instantiation := of_trait
                    + fresh_in(
                      mut solver,
                      count: info.generics - of_trait.len(),
                    )
                  if binder >= 0 && binder < 4294967296 {
                    mut found.push(
                      MethodChoice {
                        info,
                        instantiation,
                        target: Bound { type_parameter: binder, method },
                        solver,
                      },
                    )
                  }
                },
                None => (),
              },
              None => (),
            },
            None => (),
          }
        }
      }
      return found
    },
    TypeNamed { key, arguments } => match state.world.traits.get(key) {
      Some(_) => {
        for trait_key in trait_chain(state, start: key) {
          if found.len() == 0 {
            match state.world.traits.get(trait_key) {
              Some(trait_info) => match method_named(
                methods: trait_info.methods,
                name,
              ) {
                Some(method) => match state.world.functions.get(method) {
                  Some(info) => {
                    mut solver := state.solver
                    of_trait := bound_instantiation(
                      mut solver,
                      info: trait_info,
                      subject,
                      through: BoundTrait {
                        trait_: trait_key,
                        arguments,
                        direct: trait_key == key,
                      },
                    )
                    instantiation := of_trait
                      + fresh_in(
                        mut solver,
                        count: info.generics - of_trait.len(),
                      )
                    mut found.push(
                      MethodChoice {
                        info,
                        instantiation,
                        target: Dynamic { method },
                        solver,
                      },
                    )
                  },
                  None => (),
                },
                None => (),
              },
              None => (),
            }
          }
        }
        return found
      },
      None => (),
    },
    _ => (),
  }
  if only is None {
    for own in state.world.own_methods.get(name) or [] {
      match state.world.impls.get(own.implementation) {
        Some(implementation) => match state.world.functions.get(own.method) {
          Some(info) => {
            mut solver := state.solver
            instantiation := fresh_in(mut solver, count: info.generics)
            if targets(
              mut solver,
              state,
              receiver: subject,
              target: substitute(
                declared: implementation.target,
                arguments: instantiation,
              ),
            )
              && bounds_met(
                state,
                solver,
                bounds: implementation.bounds,
                instantiation,
                depth: 0,
              ) {
              mut found.push(
                MethodChoice {
                  info,
                  instantiation,
                  target: Static { definition: own.method, written_as: None },
                  solver,
                },
              )
            }
          },
          None => (),
        },
        None => (),
      }
    }
  }
  for trait_method in state.world.trait_methods.get(name) or [] {
    if only is None || only == Some(trait_method.trait_) {
      for place in state.world.impls_of.get(trait_method.trait_) or [] {
        match state.world.impls.get(place) {
          Some(implementation) => {
            mut solver := state.solver
            match method_named(methods: implementation.methods, name) {
              Some(own_method) => match state.world.functions.get(own_method) {
                Some(info) => {
                  instantiation := fresh_in(mut solver, count: info.generics)
                  if targets(
                    mut solver,
                    state,
                    receiver: subject,
                    target: substitute(
                      declared: implementation.target,
                      arguments: instantiation,
                    ),
                  )
                    && bounds_met(
                      state,
                      solver,
                      bounds: implementation.bounds,
                      instantiation,
                      depth: 0,
                    ) {
                    mut found.push(
                      MethodChoice {
                        info,
                        instantiation,
                        target: Static {
                          definition: own_method,
                          written_as: trait_method.method,
                        },
                        solver,
                      },
                    )
                  }
                },
                None => (),
              },
              None => match state.world.functions.get(trait_method.method) {
                Some(info) => {
                  impl_arguments := fresh_in(
                    mut solver,
                    count: implementation.generics,
                  )
                  target := substitute(
                    declared: implementation.target,
                    arguments: impl_arguments,
                  )
                  if info.has_body
                    && targets(mut solver, state, receiver: subject, target) {
                    of_trait := trait_arguments(
                      mut solver,
                      state,
                      implementation,
                      target,
                      instantiation: impl_arguments,
                    )
                    instantiation := of_trait
                      + fresh_in(
                        mut solver,
                        count: info.generics - of_trait.len(),
                      )
                    mut found.push(
                      MethodChoice {
                        info,
                        instantiation,
                        target: Static {
                          definition: trait_method.method,
                          written_as: trait_method.method,
                        },
                        solver,
                      },
                    )
                  }
                },
                None => (),
              },
            }
          },
          None => (),
        }
      }
    }
  }
  if found.len() == 0 {
    return structural_methods(state, subject, name, only)
  }
  found
}

/// A trait's type arguments for a type known to implement it: the type as
/// `Self`, then the arguments the bound names, each default, and a variable
/// for any other.
fn bound_instantiation(
  mut solver: Solver,
  info: world.TraitInfo,
  subject: Type,
  through: BoundTrait,
) -> List[Type] {
  mut arguments := [subject]
  if through.direct {
    for argument in through.arguments {
      mut arguments.push(argument)
    }
  }
  mut index := arguments.len()
  while index < info.generics {
    match info.defaults.get(index) {
      Some(Some(default)) => if through.direct {
        value := substitute(declared: default, arguments)
        mut arguments.push(value)
      } else {
        mut arguments.push(types.fresh(mut solver, integer: false))
      },
      _ => mut arguments.push(types.fresh(mut solver, integer: false)),
    }
    index += 1
  }
  arguments
}

/// The type arguments an impl gives its trait after `Self`: those written,
/// then each default.
fn trait_arguments(
  mut solver: Solver,
  state: State,
  implementation: ImplInfo,
  target: Type,
  instantiation: List[Type],
) -> List[Type] {
  mut arguments := [target]
  for written_argument in implementation.arguments {
    mut arguments.push(
      substitute(declared: written_argument, arguments: instantiation),
    )
  }
  match implementation.trait_ {
    Some(trait_key) => match state.world.traits.get(trait_key) {
      Some(info) => {
        mut index := arguments.len()
        while index < info.generics {
          match info.defaults.get(index) {
            Some(Some(default)) => {
              value := substitute(declared: default, arguments)
              mut arguments.push(value)
            },
            _ => mut arguments.push(types.fresh(mut solver, integer: false)),
          }
          index += 1
        }
      },
      None => (),
    },
    None => (),
  }
  arguments
}

/// The methods every type has with no impl written: `Eq.eq`, `Display.text`
/// and `Debug.debug`, each stored as its trait's own method (SPEC.md 6.6).
fn structural_methods(
  state: State,
  subject: Type,
  name: String,
  only: Option[Key],
) -> List[MethodChoice] {
  mut found: List[MethodChoice] = []
  for method in [
    state.core.equal,
    state.core.display_text,
    state.core.debug_text,
    state.core.hash,
  ] {
    if only is None || only == Some(method.trait_) {
      match state.world.functions.get(method.method) {
        Some(info) => if info.name == name {
          mut solver := state.solver
          instantiation := [subject]
            + fresh_in(mut solver, count: info.generics - 1)
          mut found.push(
            MethodChoice {
              info,
              instantiation,
              target: Static {
                definition: method.method,
                written_as: method.method,
              },
              solver,
            },
          )
        },
        None => (),
      }
    }
  }
  found
}

/// A method called on a receiver already elaborated. With no such method, a
/// field holding a function is called.
fn method_call(
  mut state: State,
  position: Int,
  receiver: Typed,
  name: String,
  only: Option[Key],
  call_mark: ArgumentMark,
  arguments: List[WrittenArgument],
) -> Typed {
  if is_never(state, declared: receiver.type_) {
    return failed(mut state, position)
  }
  if is_open_literal(state, declared: receiver.type_) {
    mut taken: List[MethodChoice] = []
    for choice in methods_of(mut state, receiver: receiver.type_, name, only) {
      mut trial := state
      mut trial.solver = choice.solver
      _ := call_function(
        state: mut trial,
        position,
        info: choice.info,
        instantiation: choice.instantiation,
        target: choice.target,
        receiver: receiver,
        call_mark,
        arguments,
      )
      if trial.problems.len() == state.problems.len() && choice.info.has_self {
        mut taken.push(choice)
      }
    }
    if taken.len() > 1 {
      mut plain: List[MethodChoice] = []
      for choice in taken {
        if settled(solver: choice.solver, declared: receiver.type_)
          == named(state.core.int)
          || settled(solver: choice.solver, declared: receiver.type_)
            == named(state.core.real) {
          mut plain.push(choice)
        }
      }
      if plain.len() == 1 {
        taken = plain
      }
    }
    if taken.len() == 1 {
      for choice in taken {
        mut state.solver = choice.solver
        return call_function(
          mut state,
          position,
          info: choice.info,
          instantiation: choice.instantiation,
          target: choice.target,
          receiver: receiver,
          call_mark,
          arguments,
        )
      }
    }
  }
  choices := methods_of(mut state, receiver: receiver.type_, name, only)
  if choices.len() > 1 {
    mut homes: List[String] = []
    for choice in choices {
      match choice.info.home {
        TraitMethod { trait_: implemented } => mut homes.push(
          state.world.names.get(implemented) or "?",
        ),
        ImplMethod { implementation } => {
          mut home := "the type's own"
          for candidate in state.world.impls {
            if candidate.key == implementation {
              match candidate.trait_ {
                Some(trait_key) => {
                  home = state.world.names.get(trait_key) or "?"
                },
                None => (),
              }
            }
          }
          mut homes.push(home)
        },
        FreeFunction => (),
      }
    }
    message := f"`{show(state, declared: receiver.type_)}` has several methods `{name}` ({join(parts: homes, separator: ", ")}): name the trait, `Trait.{name}(…)`"
    return refuse(mut state, position, message)
  }
  for choice in choices {
    mut state.solver = choice.solver
    if !choice.info.has_self {
      return refuse(
        mut state,
        position,
        message: f"`{name}` takes no `self`: it is called on its type, `Type.{name}(…)`",
      )
    }
    return call_function(
      mut state,
      position,
      info: choice.info,
      instantiation: choice.instantiation,
      target: choice.target,
      receiver: receiver,
      call_mark,
      arguments,
    )
  }
  match top(state, declared: receiver.type_) {
    TypeGeneric { .. } => {
      message_2 := f"`{show(state, declared: receiver.type_)}` is a type parameter with no bound that has a method `{name}`"
      return refuse(mut state, position, message: message_2)
    },
    _ => (),
  }
  match fields_of(
    world: state.world,
    declared: top(state, declared: receiver.type_),
  ) {
    Some(fields) => if fields.any(field -> field.name == name) && only is None {
      callee := field_access(mut state, position, subject: receiver, name)
      return call_value(mut state, position, callee, arguments)
    },
    None => (),
  }
  message_3 := f"`{show(state, declared: receiver.type_)}` has no method `{name}`"
  refuse(mut state, position, message: message_3)
}

/// `Display.text(value)`: the type's impl of `Display`, or with none core's
/// structural one, stored as the trait's own method.
fn display(
  mut state: State,
  position: Int,
  arguments: List[WrittenArgument],
) -> Typed {
  method := state.core.display_text
  text := named(state.core.string)
  mut operands: List[Typed] = []
  for argument in arguments {
    mut operands.push(infer(mut state, written: argument.value, expected: None))
  }
  if operands.len() != 1 {
    return refuse(
      mut state,
      position,
      message: "`Display.text` takes one value",
    )
  }
  subject := match operands.get(0) {
    Some(operand) => operand.type_,
    None => unit(),
  }
  match top(state, declared: subject) {
    TypeGeneric { .. } => return operator_call(
      mut state,
      position,
      method,
      operands,
    ),
    _ => (),
  }
  choices := impls_taking(state, method, target: subject, operands: [subject])
  if choices.len() == 1 {
    for choice in choices {
      mut state.solver = choice.solver
      return call_of(
        mut state,
        position,
        definition: choice.definition,
        written_as: method.method,
        parameters: choice.parameters,
        operands,
        result: text,
      )
    }
  }
  parameters_2 := parameter_keys(state, method: method.method)
  call_of(
    mut state,
    position,
    definition: method.method,
    written_as: method.method,
    parameters: parameters_2,
    operands,
    result: text,
  )
}

/// A call of an operator's trait method on operands already elaborated. The
/// impl is the one whose target and parameters take the operands; `==` with
/// no impl is core's structural equality, stored as the trait's own method.
/// When every operand is an integer literal of a type not known yet, the impl
/// is found when the definition is settled.
fn operator_call(
  mut state: State,
  position: Int,
  method: OperatorMethod,
  operands: List[Typed],
) -> Typed {
  mut declared: List[Type] = []
  for operand in operands {
    mut declared.push(operand.type_)
  }
  first := declared.get(0) or unit()
  if declared.any(operand -> is_never(state, declared: operand)) {
    return Typed {
      expression: failed(mut state, position).expression,
      type_: never(state),
    }
  }
  match top(state, declared: first) {
    TypeGeneric { index } => {
      for through in bound_traits(state, index) {
        if through.trait_ == method.trait_ {
          match state.world.traits.get(through.trait_) {
            Some(trait_info) => match state.world.functions.get(method.method) {
              Some(info) => {
                binder := match state.generics.get(index) {
                  Some(generic) => generic.binder,
                  None => 0,
                }
                of_trait := bound_instantiation(
                  solver: mut state.solver,
                  info: trait_info,
                  subject: first,
                  through,
                )
                instantiation := of_trait
                  + fresh_types(
                    mut state,
                    count: info.generics - of_trait.len(),
                  )
                mut arguments: List[Argument] = []
                mut place := 0
                for parameter in info.parameters {
                  match operands.get(place) {
                    Some(operand) => mut arguments.push(
                      Argument {
                        parameter: parameter.key,
                        value: coerce(
                          mut state,
                          typed: operand,
                          expected: substitute(
                            declared: parameter.type_,
                            arguments: instantiation,
                          ),
                          position,
                        ),
                      },
                    ),
                    None => (),
                  }
                  place += 1
                }
                result := substitute(
                  declared: info.result,
                  arguments: instantiation,
                )
                if binder >= 0 && binder < 4294967296 {
                  return Typed {
                    expression: make(
                      mut state,
                      position,
                      declared: result,
                      form: Call {
                        target: Bound {
                          type_parameter: binder,
                          method: method.method,
                        },
                        arguments,
                      },
                    ),
                    type_: result,
                  }
                }
              },
              None => (),
            },
            None => (),
          }
        }
      }
      trait_name := state.world.names.get(method.trait_) or "?"
      message := f"`{show(state, declared: first)}` is a type parameter: this operator needs the bound `{trait_name}` on it"
      return refuse(mut state, position, message)
    },
    _ => (),
  }
  choices := impls_taking(state, method, target: first, operands: declared)
  if choices.len() == 1 {
    for choice in choices {
      mut state.solver = choice.solver
      return call_of(
        mut state,
        position,
        definition: choice.definition,
        written_as: method.method,
        parameters: choice.parameters,
        operands,
        result: choice.result,
      )
    }
  }
  is_comparison := method.trait_ == state.core.equal.trait_
    || method.trait_ == state.core.less.trait_
  if declared.all(operand -> is_open_literal(state, declared: operand)) {
    for other in declared.drop(1) {
      _ := unify(mut state, left: first, right: other)
    }
    number := state.deferred.len() + 1
    mut state.deferred.push(
      DeferredOperator {
        position,
        method,
        operand: first,
        operands: operands.len(),
      },
    )
    result := if is_comparison {
      boolean(state)
    } else {
      first
    }
    mut arguments: List[Argument] = []
    mut place := 1
    for operand in operands {
      mut arguments.push(Argument {
        parameter: Key {
          module: deferred_module(),
          id: if place > 0 && place < 100 {
            place
          } else {
            1
          },
        },
        value: operand.expression,
      })
      place += 1
    }
    id := if number > 0 && number < 4294967296 {
      number
    } else {
      1
    }
    return Typed {
      expression: make(
        mut state,
        position,
        declared: result,
        form: Call {
          target: Static {
            definition: Key { module: deferred_module(), id },
            written_as: method.method,
          },
          arguments,
        },
      ),
      type_: result,
    }
  }
  if choices.len() > 1 {
    mut preferred: List[ImplChoice] = []
    for choice in choices {
      mut plain := true
      for operand in declared {
        if is_open_literal(state, declared: operand) {
          found := settled(solver: choice.solver, declared: operand)
          if found != named(state.core.int) && found != named(state.core.real) {
            plain = false
          }
        }
      }
      if plain {
        mut preferred.push(choice)
      }
    }
    if preferred.len() == 1 {
      for choice in preferred {
        mut state.solver = choice.solver
        return call_of(
          mut state,
          position,
          definition: choice.definition,
          written_as: method.method,
          parameters: choice.parameters,
          operands,
          result: choice.result,
        )
      }
    }
  }
  trait_name := state.world.names.get(method.trait_) or "?"
  if choices.len() > 1 {
    return refuse(
      mut state,
      position,
      message: f"several impls of `{trait_name}` take these operands: write a literal's type, `(3: s64)`",
    )
  }
  if method.trait_ == state.core.equal.trait_ {
    second := declared.get(1) or first
    if is_function(state, declared: first)
      || is_function(state, declared: second) {
      return refuse(mut state, position, message: "functions have no `==`")
    }
    value_2 := state.world
    value_3 := state.core
    if types.joined(
      solver: mut state.solver,
      world: value_2,
      core: value_3,
      left: first,
      right: second,
    ) is None {
      message_2 := f"`==` compares two values of one type, and these are `{show(state, declared: first)}` and `{show(state, declared: second)}`"
      return refuse(mut state, position, message: message_2)
    }
    parameters_2 := parameter_keys(state, method: method.method)
    result_2 := boolean(state)
    return call_of(
      mut state,
      position,
      definition: method.method,
      written_as: method.method,
      parameters: parameters_2,
      operands,
      result: result_2,
    )
  }
  mut shown: List[String] = []
  for operand in declared {
    mut shown.push(f"`{show(state, declared: operand)}`")
  }
  refuse(
    mut state,
    position,
    message: f"no impl of `{trait_name}` takes {join(parts: shown, separator: " and ")}",
  )
}

fn is_function(state: State, declared: Type) -> Bool {
  match top(state, declared) {
    TypeFunction { .. } => true,
    _ => false,
  }
}

/// `Type.name(…)`: a method of a type's own impl or of a trait it implements,
/// called on the type.
fn static_call(
  mut state: State,
  position: Int,
  declared: Type,
  name: String,
  call_mark: ArgumentMark,
  arguments: List[WrittenArgument],
) -> Typed {
  choices := methods_of(mut state, receiver: declared, name, only: None)
  if choices.len() > 1 {
    message := f"`{show(state, declared)}` has several methods `{name}`: name the trait"
    return refuse(mut state, position, message)
  }
  for choice in choices {
    if choice.info.has_self {
      return method_as_function(
        mut state,
        position,
        name,
        only: None,
        call_mark,
        arguments,
      )
    }
    mut state.solver = choice.solver
    return call_function(
      mut state,
      position,
      info: choice.info,
      instantiation: choice.instantiation,
      target: choice.target,
      receiver: None,
      call_mark,
      arguments,
    )
  }
  message_2 := f"`{show(state, declared)}` has no method `{name}`"
  refuse(mut state, position, message: message_2)
}

/// The key of an index: the one item, or a tuple of several.
fn index_key(
  mut state: State,
  position: Int,
  items: List[WrittenExpression],
) -> Typed {
  if items.len() == 1 {
    for item in items {
      return infer(mut state, written: item, expected: None)
    }
  }
  mut nodes: List[Expression] = []
  mut declared: List[Type] = []
  for item in items {
    typed := infer(mut state, written: item, expected: None)
    mut nodes.push(typed.expression)
    mut declared.push(typed.type_)
  }
  whole := TypeTuple { elements: declared }
  Typed {
    expression: make(
      mut state,
      position,
      declared: whole,
      form: Tuple { elements: nodes },
    ),
    type_: whole,
  }
}

/// A written operator: a call of its trait's method, or of core's range
/// function.
fn operation(
  mut state: State,
  position: Int,
  operator: Operator,
  operands: List[WrittenExpression],
  expected: Option[Type],
) -> Typed {
  match range_function(core: state.core, operator) {
    Some(function) => {
      mut arguments: List[WrittenArgument] = []
      for operand in operands {
        mut arguments.push(
          WrittenArgument {
            position: operand.position,
            name: None,
            mark: Unmarked,
            spread: false,
            value: operand,
          },
        )
      }
      return match state.world.functions.get(function) {
        Some(info) => {
          instantiation := fresh_types(mut state, count: info.generics)
          call_function(
            mut state,
            position,
            info,
            instantiation,
            target: Static { definition: function, written_as: None },
            receiver: None,
            call_mark: Unmarked,
            arguments,
          )
        },
        None => refuse(
          mut state,
          position,
          message: "core has no range function",
        ),
      }
    },
    None => (),
  }
  method := operator_method(core: state.core, operator) or {
    return refuse(mut state, position, message: "this operator is not known")
  }
  mut typed: List[Typed] = []
  for operand in operands {
    negated_literal: Option[LiteralNumber] = match operand.form {
      WrittenInteger { value } => if operator == OperatorNegate
        && operand.annotation is None {
        value
      } else {
        None
      },
      _ => None,
    }
    match negated_literal {
      Some(value) => mut typed.push(
        literal(
          mut state,
          position: operand.position,
          value,
          negative: true,
          expected,
        ),
      ),
      None => mut typed.push(
        infer(mut state, written: operand, expected: None),
      ),
    }
  }
  operator_call(mut state, position, method, operands: typed)
}

/// A lambda: its parameters take the expected function type's types where
/// none is written, and its body is checked against that type's result. It
/// may read the variables in scope and never assigns them (SPEC.md 6.9).
fn lambda(
  mut state: State,
  position: Int,
  parameters: List[WrittenParameter],
  body: WrittenExpression,
  expected: Option[Type],
) -> Typed {
  mut wanted: List[FunctionParameter] = []
  mut wanted_result: Option[Type] = None
  match expected {
    Some(whole) => match top(state, declared: whole) {
      TypeFunction { parameters: known, result } => if known.len()
        == parameters.len() {
        wanted = known
        wanted_result = Some(result)
      },
      _ => (),
    },
    None => (),
  }
  mark := state.locals.len()
  saved_result := state.result
  saved_loops := state.loops
  returned := wanted_result or variable(mut state)
  as_argument := state.argument_lambda
  saved_lambda_scopes := state.lambda_scopes
  saved_lambda_spawns := state.lambda_spawns
  outer_depth := state.lambda_depth
  mut state.argument_lambda = false
  mut state.lambda_scopes = state.scopes
  mut state.lambda_spawns = false
  mut state.lambda_depth += 1
  mut state.result = Some(returned)
  mut state.loops = 0
  mut nodes: List[Parameter] = []
  mut declared: List[FunctionParameter] = []
  for parameter in parameters {
    known := wanted.get(nodes.len())
    typed := match parameter.type_ {
      Some(written_type) => {
        given := type_node(mut state, written: written_type)
        match known {
          Some(wanted_parameter) => {
            _ := fits(
              mut state,
              actual: wanted_parameter.type_,
              expected: given.type_,
            )
          },
          None => (),
        }
        given
      },
      None => match known {
        Some(wanted_parameter) => Typed {
          expression: synthesized(
            mut state,
            position: parameter.position,
            declared: wanted_parameter.type_,
          ),
          type_: wanted_parameter.type_,
        },
        None => refuse(
          mut state,
          position: parameter.position,
          message: f"write the type of `{parameter.name}`: nothing here says what this lambda takes",
        ),
      },
    }
    mode := match known {
      Some(wanted_parameter) => {
        if parameter.mode != wanted_parameter.mode && parameter.mode != Plain {
          report(
            mut state,
            position: parameter.position,
            message: "this parameter's mark differs from the expected function type's",
          )
        }
        wanted_parameter.mode
      },
      None => parameter.mode,
    }
    if parameter.default is Some(_) {
      report(
        mut state,
        position: parameter.position,
        message: "a lambda's parameter has no default",
      )
    }
    mut nodes.push(
      Parameter { id: None, type_: typed.expression, mode, default: None },
    )
    index := count_node(mut state)
    bind_local(
      mut state,
      position: parameter.position,
      name: parameter.name,
      binder: index,
      declared: typed.type_,
      mutable: mode == Mutable,
      capability: mode == Capability,
    )
    if is_written_name(parameter.name) {
      name_node(mut state, index, name: parameter.name)
    }
    comment(mut state, index, lines: parameter.comments)
    mut declared.push(
      FunctionParameter { name: parameter.name, type_: typed.type_, mode },
    )
  }
  value := match wanted_result {
    Some(result) => Typed {
      expression: check(mut state, written: body, expected: result),
      type_: result,
    },
    None => {
      given := infer(mut state, written: body, expected: None)
      match resolve(solver: state.solver, declared: returned) {
        TypeVariable { .. } => {
          _ := unify(mut state, left: returned, right: given.type_)
          given
        },
        _ => Typed {
          expression: coerce(
            mut state,
            typed: given,
            expected: returned,
            position: body.position,
          ),
          type_: returned,
        },
      }
    },
  }
  leave_scope(mut state, count: mark)
  mut state.lambda_depth -= 1
  mut state.result = saved_result
  mut state.loops = saved_loops
  spawns_outward := state.lambda_spawns
  if spawns_outward && !as_argument {
    report(
      mut state,
      position,
      message: "a lambda that spawns into the scope around it can't leave that scope: it is written as an argument of a call (bound to a name: not built yet)",
    )
  }
  mut state.lambda_scopes = saved_lambda_scopes
  mut state.lambda_spawns = saved_lambda_spawns
    || spawns_outward && outer_depth > 0 && saved_lambda_scopes == state.scopes
  whole := TypeFunction { parameters: declared, result: value.type_ }
  Typed {
    expression: make(
      mut state,
      position,
      declared: whole,
      form: Lambda { parameters: nodes, body: value.expression },
    ),
    type_: whole,
  }
}

/// Nodes for a type that was not written: an untyped lambda parameter's.
fn synthesized(mut state: State, position: Int, declared: Type) -> Expression {
  kind := type_of_types(state)
  if is_open_literal(state, declared) {
    return deferred_type(mut state, position, kind, declared)
  }
  match settled(solver: state.solver, declared) {
    TypeNamed { key, arguments } => {
      generic := make(mut state, position, declared: kind, form: Global { key })
      if arguments.len() == 0 {
        return generic
      }
      mut nodes: List[Expression] = []
      for argument in arguments {
        mut nodes.push(synthesized(mut state, position, declared: argument))
      }
      make(
        mut state,
        position,
        declared: kind,
        form: TypeApplication { generic, arguments: nodes },
      )
    },
    TypeRecord { fields, open } => {
      mut nodes: List[Field] = []
      for field in fields {
        inner := synthesized(mut state, position, declared: field.type_)
        mut nodes.push(
          Field {
            id: structural_id(field.name),
            public: true,
            type_: inner,
            default: None,
          },
        )
        _ := count_node(mut state)
      }
      make(
        mut state,
        position,
        declared: kind,
        form: RecordType { fields: nodes, open },
      )
    },
    TypeTuple { elements } => {
      mut nodes: List[Expression] = []
      for element in elements {
        mut nodes.push(synthesized(mut state, position, declared: element))
      }
      make(
        mut state,
        position,
        declared: kind,
        form: TupleType { elements: nodes },
      )
    },
    TypeSum { members } => {
      mut nodes: List[Expression] = []
      for member in members {
        mut nodes.push(synthesized(mut state, position, declared: member))
      }
      make(
        mut state,
        position,
        declared: kind,
        form: SumType { members: nodes },
      )
    },
    TypeFunction { parameters, result } => {
      mut nodes: List[Parameter] = []
      for parameter in parameters {
        inner := synthesized(mut state, position, declared: parameter.type_)
        mut nodes.push(
          Parameter {
            id: structural_id(parameter.name),
            type_: inner,
            mode: parameter.mode,
            default: None,
          },
        )
        _ := count_node(mut state)
      }
      inner_result := synthesized(mut state, position, declared: result)
      make(
        mut state,
        position,
        declared: kind,
        form: FunctionType { parameters: nodes, result: inner_result },
      )
    },
    TypeRefined { source, .. } => {
      mut state.next_node += walk.size(walk.ExpressionNode(source))
      source
    },
    TypeGeneric { index } => {
      if state.self_generic && index == 0 {
        return make(mut state, position, declared: kind, form: SelfType)
      }
      binder := match state.generics.get(index) {
        Some(generic) => generic.binder,
        None => 0,
      }
      form: tree.ExpressionForm = if binder >= 0 && binder < 4294967296 {
        Local { binder }
      } else {
        Hole { choices: [] }
      }
      make(mut state, position, declared: kind, form)
    },
    TypeVariable { .. } => {
      report(
        mut state,
        position,
        message: "write this parameter's type: it is not known here",
      )
      make(mut state, position, declared: kind, form: Hole { choices: [] })
    },
  }
}

/// The type of the values a `for` goes through (SPEC.md 12.7): the `T` of the
/// `Iterable[T]` its type implements, or of the `Iterator[T]` or
/// `Iterable[T]` it is.
fn element_type(mut state: State, position: Int, iterable: Type) -> Type {
  subject := top(state, declared: iterable)
  match subject {
    TypeNamed { key, arguments } => {
      if key == state.core.never {
        return never(state)
      }
      if key == state.core.iterable || key == state.core.iterator {
        return arguments.get(0) or never(state)
      }
    },
    _ => (),
  }
  places := (state.world.impls_of.get(state.core.iterable) or [])
    + (state.world.impls_of.get(state.core.iterator) or [])
  for place in places {
    match state.world.impls.get(place) {
      Some(implementation) => {
        mut trial := state.solver
        instantiation := fresh_in(
          solver: mut trial,
          count: implementation.generics,
        )
        if types.unify(
          solver: mut trial,
          world: state.world,
          core: state.core,
          left: subject,
          right: substitute(
            declared: implementation.target,
            arguments: instantiation,
          ),
        ) {
          mut state.solver = trial
          match implementation.arguments.get(0) {
            Some(element) => return substitute(
              declared: element,
              arguments: instantiation,
            ),
            None => (),
          }
        }
      },
      None => (),
    }
  }
  message := f"`for` goes through an `Iterable`, and `{show(state, declared: iterable)}` implements none"
  report(mut state, position, message)
  never(state)
}

/// The type two branches give together.
fn branch_type(mut state: State, position: Int, first, second: Type) -> Type {
  value := state.world
  value_2 := state.core
  types.joined(
    solver: mut state.solver,
    world: value,
    core: value_2,
    left: first,
    right: second,
  ) or {
    message := f"the branches give a `{show(state, declared: first)}` and a `{show(state, declared: second)}`: write the type they share"
    report(mut state, position, message)
    first
  }
}

fn block(
  mut state: State,
  position: Int,
  statements: List[WrittenStatement],
  result: Option[WrittenExpression],
  expected: Option[Type],
) -> Typed {
  mark := state.locals.len()
  mut stored: List[Statement] = []
  for statement in statements {
    mut state.exit_facts = []
    mut stored.push(statement_node(mut state, written: statement))
    is_test := match statement.form {
      WrittenEvaluate { value } => value.form is WrittenIf { .. },
      _ => false,
    }
    if is_test {
      for fact in state.exit_facts {
        narrow(mut state, fact)
      }
    }
    mut state.exit_facts = []
  }
  value := match result {
    Some(result_written) => {
      typed := infer(mut state, written: result_written, expected)
      match expected {
        Some(wanted) => Typed {
          expression: coerce(
            mut state,
            typed,
            expected: wanted,
            position: result_written.position,
          ),
          type_: wanted,
        },
        None => typed,
      }
    },
    None => {
      empty := Typed {
        expression: make(
          mut state,
          position,
          declared: unit(),
          form: Tuple { elements: [] },
        ),
        type_: unit(),
      }
      match expected {
        Some(wanted) => Typed {
          expression: coerce(
            mut state,
            typed: empty,
            expected: wanted,
            position,
          ),
          type_: wanted,
        },
        None => empty,
      }
    },
  }
  duties_met(mut state, mark, position, result)
  leave_scope(mut state, count: mark)
  mut state.exit_facts = []
  Typed {
    expression: make(
      mut state,
      position,
      declared: value.type_,
      form: Block { statements: stored, result: value.expression },
    ),
    type_: value.type_,
  }
}

fn statement_node(mut state: State, written: WrittenStatement) -> Statement {
  position := written.position
  mut statement_name: Option[String] = None
  stored: Statement = match written.form {
    WrittenBind { pattern, value } => {
      size := bind_size(mut state, written: pattern) or {
        report(
          mut state,
          position: pattern.position,
          message: "a binding's pattern can't fail: bind a name, a tuple or a record, or use `match`",
        )
        1
      }
      base := state.next_node
      mut state.next_node = base + size
      mutable := match pattern.form {
        WrittenBinding { mutable: is_mutable, .. } => is_mutable,
        _ => false,
      }
      typed := match pattern.annotation {
        Some(annotation) => {
          declared := annotation_type(mut state, written: annotation)
          Typed {
            expression: check(mut state, written: value, expected: declared),
            type_: declared,
          }
        },
        None => {
          given := infer(mut state, written: value, expected: None)
          default_literals(mut state, declared: given.type_)
          plain := unrefined_type(state, declared: given.type_)
          if mutable {
            Typed {
              expression: given.expression,
              type_: as_sum(
                world: state.world,
                declared: top(state, declared: plain),
              ),
            }
          } else {
            Typed { expression: given.expression, type_: plain }
          }
        },
      }
      declared := if mutable && pattern.annotation is None {
        typed.type_
      } else {
        typed.type_
      }
      owned_copied(mut state, value)
      locals_before := state.locals.len()
      bound := late_pattern(mut state, written: pattern, declared, base, size)
      hold_linear(mut state, locals_before, value)
      Bind { pattern: bound, value: typed.expression }
    },
    WrittenAssign { marked, place, value } => assignment(
      mut state,
      position,
      marked,
      place,
      value,
    ),
    WrittenWhile { condition: condition_written, invariants, decreases_: decreasing, body } => {
      mark := state.locals.len()
      tested := condition(mut state, written: condition_written)
      for fact in tested.when_true {
        narrow(mut state, fact)
      }
      mut stored_invariants: List[Expression] = []
      for invariant_ in invariants {
        expected := boolean(state)
        mut stored_invariants.push(
          check(mut state, written: invariant_, expected),
        )
      }
      mut stored_decreasing: List[Expression] = []
      for measure in decreasing {
        mut stored_decreasing.push(
          infer(mut state, written: measure, expected: None).expression,
        )
      }
      mut state.loops += 1
      looped := infer(mut state, written: body, expected: None)
      mut state.loops -= 1
      require_unit(
        mut state,
        position: body.position,
        typed: looped,
        what: "the loop's body",
      )
      leave_scope(mut state, count: mark)
      While {
        condition: tested.expression,
        invariants: stored_invariants,
        decreases_: stored_decreasing,
        body: looped.expression,
      }
    },
    WrittenFor { pattern, iterable, invariants, decreases_: decreasing, unrolled, body } => {
      if unrolled {
        not_built(mut state, position, what: "`comptime for`")
      }
      mark := state.locals.len()
      size := bind_size(mut state, written: pattern) or {
        report(
          mut state,
          position: pattern.position,
          message: "a loop's pattern can't fail: bind a name, a tuple or a record",
        )
        1
      }
      base := state.next_node
      mut state.next_node = base + size
      source := infer(mut state, written: iterable, expected: None)
      element := match pattern.annotation {
        Some(annotation) => annotation_type(mut state, written: annotation),
        None => element_type(
          mut state,
          position: iterable.position,
          iterable: source.type_,
        ),
      }
      locals_before_pattern := state.locals.len()
      stored_pattern := late_pattern(
        mut state,
        written: pattern,
        declared: element,
        base,
        size,
      )
      each_closed := loop_duty(
        mut state,
        locals_before: locals_before_pattern,
        iterable,
      )
      mut stored_invariants: List[Expression] = []
      for invariant_ in invariants {
        expected_2 := boolean(state)
        mut stored_invariants.push(
          check(mut state, written: invariant_, expected: expected_2),
        )
      }
      mut stored_decreasing: List[Expression] = []
      for measure in decreasing {
        mut stored_decreasing.push(
          infer(mut state, written: measure, expected: None).expression,
        )
      }
      mut state.loops += 1
      looped := infer(mut state, written: body, expected: None)
      mut state.loops -= 1
      require_unit(
        mut state,
        position: body.position,
        typed: looped,
        what: "the loop's body",
      )
      loop_closed(mut state, each: each_closed, iterable, position)
      leave_scope(mut state, count: mark)
      For {
        pattern: stored_pattern,
        iterable: source.expression,
        invariants: stored_invariants,
        decreases_: stored_decreasing,
        unrolled,
        body: looped.expression,
      }
    },
    WrittenAssert { condition: condition_written, proof } => {
      tested := logic(mut state, written: condition_written).expression
      stored_proof := match proof {
        Some(steps) => Some(
          infer(mut state, written: steps, expected: None).expression,
        ),
        None => None,
      }
      Assert { condition: tested, proof: stored_proof }
    },
    WrittenDebug { value } => Debug {
      value: infer(mut state, written: value, expected: None).expression,
    },
    WrittenEvaluate { value } => {
      typed := if value.form is (WrittenHole { .. }) {
        infer(mut state, written: value, expected: unit())
      } else {
        infer(mut state, written: value, expected: None)
      }
      require_unit(
        mut state,
        position: value.position,
        typed,
        what: "this statement",
      )
      Evaluate { value: typed.expression }
    },
    WrittenSimplify { laws, once_ } => {
      mut stored_laws: List[Expression] = []
      for used in laws {
        mut stored_laws.push(
          infer(mut state, written: used, expected: None).expression,
        )
      }
      Simplify { laws: stored_laws, once_ }
    },
    WrittenFact { law_: used } => tree.Fact {
      law_: if used.form is (WrittenHole { .. }) {
        infer(mut state, written: used, expected: unit()).expression
      } else {
        infer(mut state, written: used, expected: None).expression
      },
    },
    WrittenUnfold { functions } => {
      mut keys: List[Key] = []
      for function in functions {
        entry := match function.form {
          WrittenName { name } => find_global(mut state, name),
          _ => None,
        }
        match entry {
          Some(found) => if found.kind == FunctionEntry {
            mut keys.push(found.key)
          } else {
            report(
              mut state,
              position: function.position,
              message: "`unfold` names functions",
            )
          },
          None => report(
            mut state,
            position: function.position,
            message: "`unfold` names a function in scope",
          ),
        }
      }
      Unfold { functions: keys }
    },
    WrittenWitness { value } => Witness {
      value: infer(mut state, written: value, expected: None).expression,
    },
    WrittenAssume { condition: condition_written } => Assume {
      condition: match condition_written {
        Some(given) => logic(mut state, written: given).expression,
        None => None,
      },
    },
    WrittenLemma { name, condition: condition_written, proof } => {
      tested := logic(mut state, written: condition_written).expression
      steps := infer(mut state, written: proof, expected: None).expression
      statement_name = Some(name)
      Lemma { condition: tested, proof: steps }
    },
    WrittenCalc { first, steps } => {
      start := infer(mut state, written: first, expected: None)
      mut stored_steps: List[tree.CalcStep] = []
      for step in steps {
        relation := match operator_method(
          core: state.core,
          operator: step.relation,
        ) {
          Some(method) => method.method,
          None => {
            report(
              mut state,
              position: step.value.position,
              message: "a `calc` step relates by `==`, `<`, `<=`, `>` or `>=`",
            )
            no_key()
          },
        }
        value := check(mut state, written: step.value, expected: start.type_)
        stored_proof := match step.proof {
          Some(by_) => Some(
            infer(mut state, written: by_, expected: None).expression,
          ),
          None => None,
        }
        mut stored_steps.push(
          tree.CalcStep { relation, value, proof: stored_proof },
        )
      }
      Calc { first: start.expression, steps: stored_steps }
    },
    WrittenDecide { procedure } => Decide { procedure },
  }
  index := count_node(mut state)
  comment(mut state, index, lines: written.comments)
  match statement_name {
    Some(name) => {
      name_node(mut state, index, name)
      bind_local(
        mut state,
        position,
        name,
        binder: index,
        declared: unit(),
        mutable: false,
        capability: false,
      )
    },
    None => (),
  }
  stored
}

/// The number of nodes a binding statement's pattern is stored as: None for a
/// pattern that can fail.
fn bind_size(mut state: State, written: WrittenPattern) -> Option[Int] {
  match written.form {
    WrittenWildcard => 1,
    WrittenBinding { .. } => 1,
    WrittenTuplePattern { elements } => {
      mut total := 1
      for element in elements {
        total += bind_size(mut state, written: element)?
      }
      total
    },
    WrittenRecordPattern { named: record_name, fields, .. } => {
      mut total := 1
      match record_name {
        Some(written_name) => match type_entry(
          mut state,
          written: written_name,
        ) {
          Some(entry) => if entry.kind == MemberEntry {
            total = 2
          },
          None => (),
        },
        None => (),
      }
      for field in fields {
        match field.pattern {
          Some(inner) => {
            total += bind_size(mut state, written: inner)?
          },
          None => {
            total += 1
          },
        }
      }
      total
    },
    _ => None,
  }
}

/// A binder's pattern, elaborated after the value it takes its type from, at
/// the node indices that come before that value's.
fn late_pattern(
  mut state: State,
  written: WrittenPattern,
  declared: Type,
  base, size: Int,
) -> Pattern {
  after := state.next_node
  mut state.next_node = base
  found := pattern_node(mut state, written, expected: declared, binds: true)
  if state.next_node != base + size && state.problems.len() == 0 {
    report(
      mut state,
      position: written.position,
      message: "internal: a binding pattern's node count differs from the one reserved for it",
    )
  }
  mut state.next_node = after
  found.pattern
}

/// A pattern matched against a value of type `expected`. A bare name is a
/// constant when it refers to an atom or a constant in scope, and a new
/// variable otherwise; with `binds`, as in a binding statement, it is always
/// a new variable.
fn pattern_node(
  mut state: State,
  written: WrittenPattern,
  expected: Type,
  binds: Bool,
) -> PatternResult {
  position := written.position
  match written.form {
    WrittenWildcard => {
      pattern := make_pattern(
        mut state,
        position,
        declared: expected,
        form: Wildcard,
      ).pattern
      PatternResult { pattern, shape: ShapeAny, matched: expected }
    },
    WrittenBinding { name, mutable } => {
      if !binds && !(find_local(state, name) is Some(_)) {
        match find_global(mut state, name) {
          Some(entry) => {
            is_atom := match state.world.members.get(entry.key) {
              Some(member) => member.payload == AtomPayload,
              None => false,
            }
            if is_atom || entry.kind == ConstantEntry {
              return constant_pattern(
                mut state,
                position,
                value: WrittenExpression {
                  position,
                  annotation: None,
                  form: WrittenName { name },
                },
                expected,
              )
            }
            if entry.kind == MemberEntry || entry.kind == TypeEntry {
              return type_pattern(mut state, position, key: entry.key, expected)
            }
          },
          None => (),
        }
      }
      binding_pattern(mut state, position, name, mutable, expected)
    },
    WrittenLiteralPattern { value } => constant_pattern(
      mut state,
      position,
      value,
      expected,
    ),
    WrittenNamedPattern { named: named_written, arguments } => {
      entry := type_entry(mut state, written: named_written) or {
        return refuse_pattern(
          mut state,
          position,
          expected,
          message: "no such member is in scope",
        )
      }
      match state.world.members.get(entry.key) {
        Some(member) => {
          instantiation := member_arguments(
            mut state,
            member,
            expected: expected,
          )
          own := TypeNamed { key: member.key, arguments: instantiation }
          if !fits(mut state, actual: own, expected) {
            message := f"`{member.name}` is not a member of `{show(state, declared: expected)}`"
            return refuse_named(
              mut state,
              position,
              expected,
              inside: arguments,
              message,
            )
          }
          match member.payload {
            WrapperPayload { inner } => {
              if arguments.len() != 1 {
                return refuse_pattern(
                  mut state,
                  position,
                  expected,
                  message: f"`{member.name}` holds one value",
                )
              }
              mut held: Option[PatternResult] = None
              for argument in arguments {
                held = Some(
                  pattern_node(
                    mut state,
                    written: argument,
                    expected: substitute(
                      declared: inner,
                      arguments: instantiation,
                    ),
                    binds,
                  ),
                )
              }
              match held {
                Some(inner_result) => {
                  pattern := make_pattern(
                    mut state,
                    position,
                    declared: own,
                    form: NamedPattern {
                      named: member.key,
                      inner: inner_result.pattern,
                    },
                  ).pattern
                  PatternResult {
                    pattern,
                    shape: ShapeNode {
                      constructor: MemberConstructor { key: member.key },
                      parts: [inner_result.shape],
                    },
                    matched: own,
                  }
                },
                None => refuse_pattern(
                  mut state,
                  position,
                  expected,
                  message: "a pattern is expected",
                ),
              }
            },
            TuplePayload { elements } => {
              if arguments.len() != elements.len() {
                return refuse_pattern(
                  mut state,
                  position,
                  expected,
                  message: f"`{member.name}` holds {elements.len()} values",
                )
              }
              whole := tuple_pattern(
                mut state,
                position,
                elements: arguments,
                declared: substitute_all(
                  declared: elements,
                  arguments: instantiation,
                ),
                binds,
              )
              pattern := make_pattern(
                mut state,
                position,
                declared: own,
                form: NamedPattern { named: member.key, inner: whole.pattern },
              ).pattern
              PatternResult {
                pattern,
                shape: ShapeNode {
                  constructor: MemberConstructor { key: member.key },
                  parts: [whole.shape],
                },
                matched: own,
              }
            },
            AtomPayload => refuse_pattern(
              mut state,
              position,
              expected,
              message: f"`{member.name}` is an atom: it holds nothing",
            ),
            RecordPayload { .. } => refuse_pattern(
              mut state,
              position,
              expected,
              message: f"`{member.name}` holds a record: write `{member.name} "
                + "{ … }`",
            ),
          }
        },
        None => {
          count := generics_of(state, key: entry.key)
          match tuple_types(
            state,
            declared: TypeNamed {
              key: entry.key,
              arguments: fresh_types(mut state, count),
            },
          ) {
            Some(_) => {
              own := expected
              elements := tuple_types(state, declared: own) or []
              if arguments.len() != elements.len() {
                return refuse_pattern(
                  mut state,
                  position,
                  expected,
                  message: f"this type holds {elements.len()} values",
                )
              }
              whole := tuple_pattern(
                mut state,
                position,
                elements: arguments,
                declared: elements,
                binds,
              )
              pattern := make_pattern(
                mut state,
                position,
                declared: own,
                form: NamedPattern { named: entry.key, inner: whole.pattern },
              ).pattern
              PatternResult { pattern, shape: whole.shape, matched: own }
            },
            None => refuse_pattern(
              mut state,
              position,
              expected,
              message: "this names no member of a sum and no tuple type",
            ),
          }
        },
      }
    },
    WrittenRecordPattern { named: record_name, fields, rest } => {
      mut own := expected
      mut member_key: Option[Key] = None
      match record_name {
        Some(written_name) => {
          entry := type_entry(mut state, written: written_name) or {
            return refuse_pattern(
              mut state,
              position,
              expected,
              message: "no such record type or member is in scope",
            )
          }
          match state.world.members.get(entry.key) {
            Some(member) => {
              own = TypeNamed {
                key: member.key,
                arguments: member_arguments(
                  mut state,
                  member,
                  expected: expected,
                ),
              }
              member_key = Some(member.key)
            },
            None => {
              count_2 := generics_of(state, key: entry.key)
              own = TypeNamed {
                key: entry.key,
                arguments: fresh_types(mut state, count: count_2),
              }
            },
          }
          if !fits(mut state, actual: own, expected) {
            message_2 := f"`{show(state, declared: own)}` is not a `{show(state, declared: expected)}`"
            return refuse_pattern(
              mut state,
              position,
              expected,
              message: message_2,
            )
          }
        },
        None => (),
      }
      declared_fields := fields_of(
        world: state.world,
        declared: top(state, declared: own),
      ) or {
        message_3 := f"`{show(state, declared: own)}` is not a record"
        return refuse_pattern(mut state, position, expected, message: message_3)
      }
      mut stored: List[FieldPattern] = []
      mut shapes: List[ShapeField] = []
      mut given: List[String] = []
      for field_pattern in fields {
        mut found := false
        for field in declared_fields {
          if field.name == field_pattern.name && !found {
            found = true
            inner := match field_pattern.pattern {
              Some(inner_written) => pattern_node(
                mut state,
                written: inner_written,
                expected: field.type_,
                binds,
              ),
              None => binding_pattern(
                mut state,
                position: field_pattern.position,
                name: field_pattern.name,
                mutable: false,
                expected: field.type_,
              ),
            }
            mut stored.push(
              FieldPattern { field: field.key, pattern: inner.pattern },
            )
            mut shapes.push(ShapeField { name: field.name, shape: inner.shape })
            mut given.push(field.name)
          }
        }
        if !found {
          message_4 := f"`{show(state, declared: own)}` has no field `{field_pattern.name}`"
          report(
            mut state,
            position: field_pattern.position,
            message: message_4,
          )
        }
      }
      if !rest && given.len() < declared_fields.len() {
        report(
          mut state,
          position,
          message: "the pattern leaves fields out: write `..` after the last",
        )
      }
      record_pattern := make_pattern(
        mut state,
        position,
        declared: own,
        form: RecordPattern { fields: stored, rest },
      ).pattern
      match member_key {
        Some(key) => {
          pattern := make_pattern(
            mut state,
            position,
            declared: own,
            form: NamedPattern { named: key, inner: record_pattern },
          ).pattern
          PatternResult {
            pattern,
            shape: ShapeNode {
              constructor: MemberConstructor { key },
              parts: [ShapeFields { fields: shapes }],
            },
            matched: own,
          }
        },
        None => PatternResult {
          pattern: record_pattern,
          shape: ShapeFields { fields: shapes },
          matched: own,
        },
      }
    },
    WrittenTuplePattern { elements } => match tuple_types(
      state,
      declared: expected,
    ) {
      Some(declared) => {
        if declared.len() != elements.len() {
          message_5 := f"`{show(state, declared: expected)}` has {declared.len()} elements, and the pattern {elements.len()}"
          return refuse_pattern(
            mut state,
            position,
            expected,
            message: message_5,
          )
        }
        tuple_pattern(mut state, position, elements, declared, binds)
      },
      None => {
        if is_never(state, declared: expected) {
          mut unknown: List[Type] = []
          for _ in elements {
            mut unknown.push(never(state))
          }
          return tuple_pattern(
            mut state,
            position,
            elements,
            declared: unknown,
            binds,
          )
        }
        message_6 := f"a tuple pattern matches a tuple, and this is a `{show(state, declared: expected)}`"
        refuse_pattern(mut state, position, expected, message: message_6)
      },
    },
    WrittenListPattern { elements, rest } => {
      element := match top(state, declared: expected) {
        TypeNamed { key, arguments } => if key == state.core.list {
          arguments.get(0)
        } else {
          None
        },
        _ => None,
      }
      match element {
        Some(declared) => {
          mut stored: List[Pattern] = []
          mut shapes: List[Shape] = []
          for item in elements {
            inner := pattern_node(
              mut state,
              written: item,
              expected: declared,
              binds,
            )
            mut stored.push(inner.pattern)
            mut shapes.push(inner.shape)
          }
          stored_rest := match rest {
            Some(rest_written) => Some(
              pattern_node(
                mut state,
                written: rest_written,
                expected,
                binds: true,
              ).pattern,
            ),
            None => None,
          }
          pattern := make_pattern(
            mut state,
            position,
            declared: expected,
            form: ListPattern { elements: stored, rest: stored_rest },
          ).pattern
          PatternResult {
            pattern,
            shape: ShapeNode {
              constructor: ListConstructor {
                length: elements.len(),
                more: rest is Some(_),
              },
              parts: shapes,
            },
            matched: expected,
          }
        },
        None => {
          message_7 := f"a list pattern matches a list, and this is a `{show(state, declared: expected)}`"
          refuse_pattern(mut state, position, expected, message: message_7)
        },
      }
    },
    WrittenTypeTest { name, tested } => {
      typed := type_node(mut state, written: tested)
      if !fits(mut state, actual: typed.type_, expected) {
        message_8 := f"`{show(state, declared: typed.type_)}` is not among the types of `{show(state, declared: expected)}`"
        report(mut state, position, message: message_8)
      }
      bound := binding_pattern(
        mut state,
        position,
        name,
        mutable: false,
        expected: typed.type_,
      )
      pattern := make_pattern(
        mut state,
        position,
        declared: typed.type_,
        form: TypeTest { tested: typed.expression, binding: bound.pattern },
      ).pattern
      PatternResult {
        pattern,
        shape: shape_of_type(state, declared: typed.type_),
        matched: typed.type_,
      }
    },
    WrittenAlternatives { patterns: alternatives } => {
      mut stored: List[Pattern] = []
      mut shapes: List[Shape] = []
      mut matched: List[Type] = []
      mark := state.locals.len()
      mut first_bound: List[LocalBinding] = []
      mut place := 0
      for alternative in alternatives {
        inner := pattern_node(
          mut state,
          written: alternative,
          expected,
          binds: false,
        )
        mut stored.push(inner.pattern)
        mut shapes.push(inner.shape)
        if !matched.contains(inner.matched) {
          mut matched.push(inner.matched)
        }
        bound := state.locals.drop(mark)
        if place == 0 {
          first_bound = bound
        } else {
          if bound.len() != first_bound.len() {
            report(
              mut state,
              position: alternative.position,
              message: "each alternative binds the same variables",
            )
          }
          for binding in bound {
            mut agreed := false
            for earlier in first_bound {
              if earlier.name == binding.name {
                agreed = true
                if !unify(
                  mut state,
                  left: earlier.type_,
                  right: binding.type_,
                ) {
                  message_9 := f"`{binding.name}` is a `{show(state, declared: earlier.type_)}` in the first alternative and a `{show(state, declared: binding.type_)}` here"
                  report(
                    mut state,
                    position: alternative.position,
                    message: message_9,
                  )
                }
              }
            }
            if !agreed {
              report(
                mut state,
                position: alternative.position,
                message: f"`{binding.name}` is bound here and not by the first alternative",
              )
            }
          }
        }
        leave_scope(mut state, count: mark)
        place += 1
      }
      for binding in first_bound {
        mut state.locals.push(binding)
      }
      whole: Type = if matched.len() == 1 {
        matched.get(0) or expected
      } else if matched.all(
        one -> declaring_sum(
          world: state.world,
          declared: top(state, declared: one),
        ) is Some(_),
      ) {
        TypeSum { members: matched }
      } else {
        expected
      }
      pattern := make_pattern(
        mut state,
        position,
        declared: expected,
        form: Alternatives { patterns: stored },
      ).pattern
      PatternResult {
        pattern,
        shape: ShapeEither { options: shapes },
        matched: whole,
      }
    },
  }
}

/// A pattern that is one value: an atom, a literal, a constant.
fn constant_pattern(
  mut state: State,
  position: Int,
  value: WrittenExpression,
  expected: Type,
) -> PatternResult {
  typed := infer(mut state, written: value, expected: expected)
  mut shape := ShapeNode {
    constructor: LiteralConstructor { text: f"the value at byte {position}" },
    parts: [],
  }
  mut matched := expected
  match typed.expression.form {
    Global { key } => if state.world.members.contains(key) {
      shape = ShapeNode { constructor: MemberConstructor { key }, parts: [] }
      matched = typed.type_
    } else {
      shape = ShapeNode {
        constructor: LiteralConstructor {
          text: state.world.names.get(key) or "?",
        },
        parts: [],
      }
    },
    Integer { value: number } => {
      shape = ShapeNode {
        constructor: LiteralConstructor {
          text: literal_text(value: number, negative: false),
        },
        parts: [],
      }
    },
    Text { value: text } => {
      shape = ShapeNode {
        constructor: LiteralConstructor { text: text.debug() },
        parts: [],
      }
    },
    Call { arguments, .. } => {
      for argument in arguments {
        match argument.value.form {
          Integer { value: number } => {
            shape = ShapeNode {
              constructor: LiteralConstructor {
                text: literal_text(value: number, negative: true),
              },
              parts: [],
            }
          },
          _ => (),
        }
      }
    },
    _ => (),
  }
  stored := coerce_pattern_value(mut state, typed, expected, position)
  pattern := make_pattern(
    mut state,
    position,
    declared: matched,
    form: LiteralPattern { value: stored },
  ).pattern
  PatternResult { pattern, shape, matched }
}

fn coerce_pattern_value(
  mut state: State,
  typed: Typed,
  expected: Type,
  position: Int,
) -> Expression {
  if !fits(mut state, actual: typed.type_, expected) {
    message := f"this pattern is a `{show(state, declared: typed.type_)}`, and it is matched against a `{show(state, declared: expected)}`"
    report(mut state, position, message)
  }
  typed.expression
}

/// A bare name of a type or of a member that holds something: the test that
/// the value is of that type, binding nothing.
fn type_pattern(
  mut state: State,
  position: Int,
  key: Key,
  expected: Type,
) -> PatternResult {
  arguments := match state.world.members.get(key) {
    Some(member) => member_arguments(mut state, member, expected: expected),
    None => {
      count := generics_of(state, key)
      fresh_types(mut state, count)
    },
  }
  tested := TypeNamed { key, arguments }
  if !fits(mut state, actual: tested, expected) {
    message := f"`{show(state, declared: tested)}` is not among the types of `{show(state, declared: expected)}`"
    report(mut state, position, message)
  }
  declared_value := type_of_types(state)
  node := make(
    mut state,
    position,
    declared: declared_value,
    form: Global { key },
  )
  pattern := make_pattern(
    mut state,
    position,
    declared: tested,
    form: TypeTest { tested: node, binding: None },
  ).pattern
  PatternResult {
    pattern,
    shape: shape_of_type(state, declared: tested),
    matched: tested,
  }
}

/// The shape of every value of a type that is a member of a sum, or a sum of
/// such.
fn shape_of_type(state: State, declared: Type) -> Shape {
  match flattened_members(world: state.world, declared: top(state, declared)) {
    Some(members) => {
      mut options: List[Shape] = []
      for member in members {
        mut options.push(shape_of_type(state, declared: member))
      }
      ShapeEither { options }
    },
    None => match top(state, declared) {
      TypeNamed { key, .. } => {
        arity := match state.world.members.get(key) {
          Some(member) => if member.payload == AtomPayload {
            0
          } else {
            1
          },
          None => 0,
        }
        ShapeNode {
          constructor: MemberConstructor { key },
          parts: any_shapes(arity),
        }
      },
      _ => ShapeAny,
    },
  }
}

fn any_shapes(_count: Int) -> List[Shape] {
  mut shapes: List[Shape] = []
  mut index := 0
  while index < _count {
    mut shapes.push(ShapeAny)
    index += 1
  }
  shapes
}

fn binding_pattern(
  mut state: State,
  position: Int,
  name: String,
  mutable: Bool,
  expected: Type,
) -> PatternResult {
  made := make_pattern(
    mut state,
    position,
    declared: expected,
    form: Binding { mutable },
  )
  require_no_leading_underscore(mut state, position, what: "a variable", name)
  bind_local(
    mut state,
    position,
    name,
    binder: made.index,
    declared: expected,
    mutable,
    capability: false,
  )
  if is_written_name(name) {
    name_node(mut state, index: made.index, name)
  }
  PatternResult { pattern: made.pattern, shape: ShapeAny, matched: expected }
}

fn refuse_pattern(
  mut state: State,
  position: Int,
  expected: Type,
  message: String,
) -> PatternResult {
  report(mut state, position, message)
  pattern := make_pattern(
    mut state,
    position,
    declared: expected,
    form: Wildcard,
  ).pattern
  PatternResult { pattern, shape: ShapeAny, matched: expected }
}

/// Reports a named pattern that can't be matched, and still binds the
/// variables of the patterns inside it, so that each is reported once.
fn refuse_named(
  mut state: State,
  position: Int,
  expected: Type,
  inside: List[WrittenPattern],
  message: String,
) -> PatternResult {
  for inner in inside {
    expected_2 := never(state)
    _ := pattern_node(
      mut state,
      written: inner,
      expected: expected_2,
      binds: true,
    )
  }
  refuse_pattern(mut state, position, expected, message)
}

fn tuple_pattern(
  mut state: State,
  position: Int,
  elements: List[WrittenPattern],
  declared: List[Type],
  binds: Bool,
) -> PatternResult {
  mut stored: List[Pattern] = []
  mut shapes: List[Shape] = []
  for element in elements {
    inner := pattern_node(
      mut state,
      written: element,
      expected: declared.get(stored.len()) or unit(),
      binds,
    )
    mut stored.push(inner.pattern)
    mut shapes.push(inner.shape)
  }
  whole := TypeTuple { elements: declared }
  pattern := make_pattern(
    mut state,
    position,
    declared: whole,
    form: TuplePattern { elements: stored },
  ).pattern
  PatternResult {
    pattern,
    shape: ShapeNode { constructor: TupleConstructor, parts: shapes },
    matched: whole,
  }
}

/// An assignment. A whole `mut` variable is assigned with no mark; an element
/// is set by `Index.set`, and a field of a `mut` variable is assigned in
/// place, both written with `mut` (SPEC.md 2.8).
fn assignment(
  mut state: State,
  position: Int,
  marked: Bool,
  place, value: WrittenExpression,
) -> Statement {
  root := place_root(state, written: place)
  match root {
    Some(binding) => {
      if !binding.mutable {
        report(
          mut state,
          position,
          message: f"`{binding.name}` is not `mut`: it can't be assigned",
        )
      }
      if binding.depth < state.lambda_depth {
        report(
          mut state,
          position,
          message: f"a lambda can't assign `{binding.name}`, which it captures",
        )
      }
      stored_outside(mut state, position, binding)
    },
    None => report(
      mut state,
      position,
      message: "an assignment's place starts from a `mut` variable",
    ),
  }
  nested := match place.form {
    WrittenBracket { base, .. } => !(base.form is WrittenName { .. }),
    WrittenMember { base, .. } => has_bracket(base),
    _ => false,
  }
  if nested {
    if !marked {
      report(
        mut state,
        position,
        message: "changing part of a value is marked: write `mut` before the assignment",
      )
    }
    statements := place_statements(position, place, value, depth: 1)
    return Evaluate {
      value: block(
        mut state,
        position,
        statements,
        result: None,
        expected: None,
      ).expression,
    }
  }
  match place.form {
    WrittenName { .. } => {
      if marked {
        report(
          mut state,
          position,
          message: "a whole variable is assigned with no `mut` mark",
        )
      }
      match root {
        Some(binding) => {
          form: tree.ExpressionForm = if binding.binder >= 0
            && binding.binder < 4294967296 {
            Local { binder: binding.binder }
          } else {
            Hole { choices: [] }
          }
          target := make(
            mut state,
            position: place.position,
            declared: binding.original,
            form,
          )
          stored := check(mut state, written: value, expected: binding.original)
          end_narrowing(mut state, binder: binding.binder)
          Assign { place: target, value: stored }
        },
        None => Evaluate {
          value: infer(mut state, written: value, expected: None).expression,
        },
      }
    },
    WrittenBracket { base, items } => {
      if !marked {
        report(
          mut state,
          position,
          message: "changing an element is marked: write `mut` before the assignment",
        )
      }
      subject := infer(mut state, written: base, expected: None)
      key := index_key(mut state, position: place.position, items)
      mut trial := state
      read := operator_call(
        state: mut trial,
        position,
        method: state.core.index_at,
        operands: [subject, key],
      )
      given := if trial.problems.len() == state.problems.len() {
        element := settled(solver: trial.solver, declared: read.type_)
        if has_variable(element) {
          infer(mut state, written: value, expected: None)
        } else {
          Typed {
            expression: check(mut state, written: value, expected: element),
            type_: element,
          }
        }
      } else {
        infer(mut state, written: value, expected: None)
      }
      method := state.core.index_set
      Evaluate {
        value: operator_call(
          mut state,
          position,
          method,
          operands: [subject, key, given],
        ).expression,
      }
    },
    WrittenMember { base, name } => {
      if !marked {
        report(
          mut state,
          position,
          message: "changing a field is marked: write `mut` before the assignment",
        )
      }
      subject := infer(mut state, written: base, expected: None)
      target := field_access(mut state, position: place.position, subject, name)
      Assign {
        place: target.expression,
        value: check(mut state, written: value, expected: target.type_),
      }
    },
    _ => {
      report(
        mut state,
        position,
        message: "this is no place to assign: a variable, a field or an element is",
      )
      Evaluate {
        value: infer(mut state, written: value, expected: None).expression,
      }
    },
  }
}

fn has_bracket(_written: WrittenExpression) -> Bool {
  match _written.form {
    WrittenBracket { .. } => true,
    WrittenMember { base, .. } => has_bracket(base),
    _ => false,
  }
}

/// A nested place assigned from the inside out (SPEC.md 2.8): an element of a
/// place that is no variable is set in a nameless copy of that place, which
/// is then assigned back; a field of an element is the element updated.
fn place_statements(
  position: Int,
  place, value: WrittenExpression,
  depth: Int,
) -> List[WrittenStatement] {
  match place.form {
    WrittenBracket { base, items } => {
      if base.form is (WrittenName { .. }) {
        return [written_assign(position, marked: true, place, value)]
      }
      temporary := f"0place{depth}"
      copy := WrittenStatement {
        position,
        comments: [],
        form: WrittenBind {
          pattern: WrittenPattern {
            position,
            annotation: None,
            form: WrittenBinding { name: temporary, mutable: true },
          },
          value: base,
        },
      }
      inner := written(
        position,
        form: WrittenBracket {
          base: written(position, form: WrittenName { name: temporary }),
          items,
        },
      )
      [copy, written_assign(position, marked: true, place: inner, value)]
        + place_statements(
          position,
          place: base,
          value: written(position, form: WrittenName { name: temporary }),
          depth: depth + 1,
        )
    },
    WrittenMember { base, name } => {
      if !has_bracket(base) {
        return [written_assign(position, marked: true, place, value)]
      }
      updated := written(
        position,
        form: WrittenRecord {
          named: None,
          fields: [
            WrittenFieldSpread { position, value: base },
            WrittenFieldGiven { position, name, value: value },
          ],
        },
      )
      place_statements(position, place: base, value: updated, depth: depth + 1)
    },
    _ => [written_assign(position, marked: false, place, value)],
  }
}

fn written_assign(
  position: Int,
  marked: Bool,
  place, value: WrittenExpression,
) -> WrittenStatement {
  WrittenStatement {
    position,
    comments: [],
    form: WrittenAssign { marked, place, value },
  }
}

/// A condition. The variables its `is` patterns bind stay in scope for the
/// caller to cut back; so do the narrowings an `&&` makes for its right side.
fn condition(mut state: State, written: WrittenExpression) -> Conditioned {
  position := written.position
  truth := boolean(state)
  match written.form {
    WrittenIs { subject, pattern } => {
      typed := infer(mut state, written: subject, expected: None)
      binder := local_binder(state, written: subject)
      found := pattern_node(
        mut state,
        written: pattern,
        expected: typed.type_,
        binds: false,
      )
      expression := make(
        mut state,
        position,
        declared: truth,
        form: Is { subject: typed.expression, pattern: found.pattern },
      )
      mut when_true: List[Fact] = []
      mut when_false: List[Fact] = []
      match binder {
        Some(index) => {
          mut when_true.push(Fact { binder: index, narrowed: found.matched })
          match without(state, whole: typed.type_, matched: found.matched) {
            Some(left) => mut when_false.push(
              Fact { binder: index, narrowed: left },
            ),
            None => (),
          }
        },
        None => (),
      }
      Conditioned { expression, when_true, when_false }
    },
    WrittenNot { value } => {
      mark := state.locals.len()
      inner := condition(mut state, written: value)
      leave_scope(mut state, count: mark)
      Conditioned {
        expression: make(
          mut state,
          position,
          declared: truth,
          form: Not { value: inner.expression },
        ),
        when_true: inner.when_false,
        when_false: inner.when_true,
      }
    },
    WrittenAnd { left, right } => {
      first := condition(mut state, written: left)
      for fact in first.when_true {
        narrow(mut state, fact)
      }
      second := condition(mut state, written: right)
      Conditioned {
        expression: make(
          mut state,
          position,
          declared: truth,
          form: And { left: first.expression, right: second.expression },
        ),
        when_true: first.when_true + second.when_true,
        when_false: [],
      }
    },
    WrittenOr { left, right } => {
      mark := state.locals.len()
      first := condition(mut state, written: left)
      leave_scope(mut state, count: mark)
      for fact in first.when_false {
        narrow(mut state, fact)
      }
      second := condition(mut state, written: right)
      leave_scope(mut state, count: mark)
      Conditioned {
        expression: make(
          mut state,
          position,
          declared: truth,
          form: Or { left: first.expression, right: second.expression },
        ),
        when_true: [],
        when_false: first.when_false + second.when_false,
      }
    },
    WrittenImplies { left, right } => {
      mark := state.locals.len()
      first := condition(mut state, written: left)
      for fact in first.when_true {
        narrow(mut state, fact)
      }
      second := condition(mut state, written: right)
      leave_scope(mut state, count: mark)
      Conditioned {
        expression: make(
          mut state,
          position,
          declared: truth,
          form: Implies { left: first.expression, right: second.expression },
        ),
        when_true: [],
        when_false: [],
      }
    },
    WrittenIff { left, right } => {
      first := logic(mut state, written: left)
      second := logic(mut state, written: right)
      Conditioned {
        expression: make(
          mut state,
          position,
          declared: truth,
          form: Iff { left: first.expression, right: second.expression },
        ),
        when_true: [],
        when_false: [],
      }
    },
    _ => Conditioned {
      expression: check(mut state, written, expected: truth),
      when_true: [],
      when_false: [],
    },
  }
}

fn local_binder(state: State, written: WrittenExpression) -> Option[Int] {
  match written.form {
    WrittenName { name } => match find_local(state, name) {
      Some(binding) => binding.binder,
      None => None,
    },
    _ => None,
  }
}

/// The type a sum has without what a pattern matched: None when nothing is
/// known to be left out.
fn without(state: State, whole, matched: Type) -> Option[Type] {
  members := flattened_members(
    world: state.world,
    declared: top(state, declared: whole),
  )?
  taken := flattened_members(
    world: state.world,
    declared: top(state, declared: matched),
  ) or [top(state, declared: matched)]
  mut taken_keys: List[Key] = []
  for member in taken {
    match top(state, declared: member) {
      TypeNamed { key, .. } => mut taken_keys.push(key),
      _ => return None,
    }
  }
  mut left: List[Type] = []
  for member in members {
    match top(state, declared: member) {
      TypeNamed { key, .. } => if !taken_keys.contains(key) {
        mut left.push(member)
      },
      _ => mut left.push(member),
    }
  }
  if left.len() == members.len() {
    return None
  }
  if left.len() == 1 {
    for member in left {
      return member
    }
  }
  TypeSum { members: left }
}

/// A condition used as a value: what it binds and narrows ends with it.
fn logic(mut state: State, written: WrittenExpression) -> Typed {
  mark := state.locals.len()
  tested := condition(mut state, written)
  leave_scope(mut state, count: mark)
  Typed { expression: tested.expression, type_: boolean(state) }
}

fn require_unit(mut state: State, position: Int, typed: Typed, what: String) {
  is_task := match top(state, declared: typed.type_) {
    TypeNamed { key, .. } => key == state.core.task,
    _ => false,
  }
  if !is_never(state, declared: typed.type_)
    && !is_task
    && !fits(mut state, actual: typed.type_, expected: unit()) {
    message := f"{what} gives a `{show(state, declared: typed.type_)}` that is thrown away: write `_ := …`"
    report(mut state, position, message)
  }
}

fn conditional(
  mut state: State,
  position: Int,
  tested_written, then: WrittenExpression,
  otherwise: Option[WrittenExpression],
  expected: Option[Type],
) -> Typed {
  mark := state.locals.len()
  tested := condition(mut state, written: tested_written)
  for fact in tested.when_true {
    narrow(mut state, fact)
  }
  linear_before := state.linear
  first := infer(mut state, written: then, expected)
  first_value := match expected {
    Some(wanted) => coerce(
      mut state,
      typed: first,
      expected: wanted,
      position: then.position,
    ),
    None => first.expression,
  }
  leave_scope(mut state, count: mark)
  linear_first := state.linear
  mut state.linear = linear_before
  for fact in tested.when_false {
    narrow(mut state, fact)
  }
  second := match otherwise {
    Some(other) => infer(mut state, written: other, expected),
    None => Typed {
      expression: make(
        mut state,
        position,
        declared: unit(),
        form: Tuple { elements: [] },
      ),
      type_: unit(),
    },
  }
  second_value := match expected {
    Some(wanted) => coerce(
      mut state,
      typed: second,
      expected: wanted,
      position,
    ),
    None => second.expression,
  }
  leave_scope(mut state, count: mark)
  declared := expected or branch_type(
    mut state,
    position,
    first: first.type_,
    second: second.type_,
  )
  if expected is None {
    widen(mut state, branch: first_value, declared)
    widen(mut state, branch: second_value, declared)
  }
  first_leaves := is_never(state, declared: first.type_)
  second_leaves := is_never(state, declared: second.type_)
  mut linear_ends: List[List[Linear]] = []
  if !first_leaves {
    mut linear_ends.push(linear_first)
  }
  if !second_leaves {
    mut linear_ends.push(state.linear)
  }
  mut state.linear = merged_linear(before: linear_before, ends: linear_ends)
  mut state.exit_facts = if first_leaves && !second_leaves {
    tested.when_false
  } else if second_leaves && !first_leaves {
    tested.when_true
  } else {
    []
  }
  Typed {
    expression: make(
      mut state,
      position,
      declared,
      form: If {
        condition: tested.expression,
        then: first_value,
        otherwise: second_value,
      },
    ),
    type_: declared,
  }
}

/// `x except { arms }` as the form that leaves the errors its arms don't
/// cover (SPEC.md 2.9): `match x { Ok(v) => Ok(v), Err(e) => match e { P =>
/// Ok(b), …, r => Err(r) } }`. None for any other expression.
fn rest_of_errors(_whole: WrittenExpression) -> Option[WrittenExpression] {
  match _whole.form {
    WrittenMatch { subject, name, arms } => {
      if arms.len() != 2 {
        return None
      }
      first := arms.get(0)?
      second := arms.get(1)?
      caught := match second.pattern {
        Some(pattern) => match pattern.form {
          WrittenNamedPattern { named: constructor, arguments } => match constructor.form {
            WrittenCore { item } => item == CoreErr
              && match arguments.get(0) {
                Some(inner) => match inner.form {
                  WrittenBinding { name: binder, .. } => binder == "0error",
                  _ => false,
                },
                None => false,
              },
            _ => false,
          },
          _ => false,
        },
        None => false,
      }
      if !caught {
        return None
      }
      match second.body.form {
        WrittenMatch { subject: inner_subject, name: inner_name, arms: inner_arms } => {
          match inner_subject.form {
            WrittenName { name: binder } => if binder != "0error" {
              return None
            },
            _ => return None,
          }
          position := _whole.position
          mut wrapped: List[WrittenArm] = []
          for arm in inner_arms {
            mut wrapped.push(
              WrittenArm {
                ...arm,
                body: wrapped_in(value: arm.body, item: CoreOk),
              },
            )
          }
          mut wrapped.push(
            WrittenArm {
              position,
              comments: [],
              pattern: WrittenPattern {
                position,
                annotation: None,
                form: WrittenBinding { name: "0rest", mutable: false },
              },
              condition: None,
              body: wrapped_in(
                value: written(position, form: WrittenName { name: "0rest" }),
                item: CoreErr,
              ),
            },
          )
          inner := written(
            position,
            form: WrittenMatch {
              subject: inner_subject,
              name: inner_name,
              arms: wrapped,
            },
          )
          WrittenExpression {
            position,
            annotation: _whole.annotation,
            form: WrittenMatch {
              subject,
              name,
              arms: [
                WrittenArm {
                  ...first,
                  body: wrapped_in(value: first.body, item: CoreOk),
                },
                WrittenArm { ...second, body: inner },
              ],
            },
          }
        },
        _ => None,
      }
    },
    _ => None,
  }
}

fn wrapped_in(value: WrittenExpression, item: CoreItem) -> WrittenExpression {
  written(
    position: value.position,
    form: WrittenApply {
      function: written(position: value.position, form: WrittenCore { item }),
      arguments: [
        WrittenArgument {
          position: value.position,
          name: None,
          mark: Unmarked,
          spread: false,
          value,
        },
      ],
    },
  )
}

fn matching(
  mut state: State,
  position: Int,
  subject_written: WrittenExpression,
  name: Option[String],
  arms: List[WrittenArm],
  expected: Option[Type],
) -> Typed {
  subject := infer(mut state, written: subject_written, expected: None)
  mark := state.locals.len()
  binder := local_binder(state, written: subject_written)
  stored_name := match name {
    Some(given) => Some(
      binding_pattern(
        mut state,
        position,
        name: given,
        mutable: false,
        expected: subject.type_,
      ).pattern,
    ),
    None => None,
  }
  mut rows: List[Shape] = []
  mut stored: List[Arm] = []
  mut declared := expected
  mut conditions := false
  subject_type := settled(solver: state.solver, declared: subject.type_)
  from_sugar := match arms.get(0) {
    Some(first_arm) => match first_arm.pattern {
      Some(first_pattern) => match first_pattern.form {
        WrittenNamedPattern { arguments, .. } => match arguments.get(0) {
          Some(inner) => match inner.form {
            WrittenBinding { name: first_name, .. } => first_name == "0value",
            _ => false,
          },
          None => false,
        },
        _ => false,
      },
      None => false,
    },
    None => false,
  }
  matched_against := if from_sugar {
    as_sum(world: state.world, declared: top(state, declared: subject.type_))
  } else {
    subject.type_
  }
  mut remaining := subject.type_
  linear_before := state.linear
  mut linear_ends: List[List[Linear]] = []
  for arm in arms {
    mut state.linear = linear_before
    arm_mark := state.locals.len()
    found := match arm.pattern {
      Some(pattern_written) => {
        left := match pattern_written.form {
          WrittenBinding { .. } => remaining,
          _ => matched_against,
        }
        pattern_node(
          mut state,
          written: pattern_written,
          expected: left,
          binds: false,
        )
      },
      None => {
        pattern := make_pattern(
          mut state,
          position: arm.position,
          declared: subject.type_,
          form: Wildcard,
        ).pattern
        PatternResult { pattern, shape: ShapeAny, matched: subject.type_ }
      },
    }
    if !from_sugar
      && !is_never(state, declared: subject.type_)
      && !reachable(
        world_: state.world,
        core: state.core,
        before: rows,
        arm: found.shape,
        subject: subject_type,
      ) {
      report(
        mut state,
        position: arm.position,
        message: "no value reaches this arm: the arms before it match everything it does",
      )
    }
    match binder {
      Some(index) => narrow(
        mut state,
        fact: Fact { binder: index, narrowed: found.matched },
      ),
      None => (),
    }
    stored_condition: Option[Expression] = match arm.condition {
      Some(condition_written) => {
        saved := state.it_type
        if arm.pattern is None {
          mut state.it_type = Some(subject.type_)
        }
        tested := condition(mut state, written: condition_written)
        mut state.it_type = saved
        conditions = true
        tested.expression
      },
      None => {
        mut rows.push(found.shape)
        match without(state, whole: remaining, matched: found.matched) {
          Some(left) => {
            remaining = left
          },
          None => (),
        }
        None
      },
    }
    body := infer(mut state, written: arm.body, expected)
    value := match expected {
      Some(wanted) => coerce(
        mut state,
        typed: body,
        expected: wanted,
        position: arm.body.position,
      ),
      None => {
        declared = match declared {
          Some(earlier) => Some(
            branch_type(
              mut state,
              position: arm.body.position,
              first: earlier,
              second: body.type_,
            ),
          ),
          None => Some(body.type_),
        }
        body.expression
      },
    }
    mut stored.push(
      Arm { pattern: found.pattern, condition: stored_condition, body: value },
    )
    index := count_node(mut state)
    comment(mut state, index, lines: arm.comments)
    leave_scope(mut state, count: arm_mark)
    if !is_never(state, declared: body.type_) {
      mut linear_ends.push(state.linear)
    }
  }
  leave_scope(mut state, count: mark)
  mut state.linear = merged_linear(before: linear_before, ends: linear_ends)
  if !is_never(state, declared: subject.type_) {
    match uncovered(
      world_: state.world,
      core: state.core,
      arms: rows,
      subject: subject_type,
    ) {
      Some(example) => {
        note := if conditions {
          " (an arm with a `where` is left to `verify`, which is not built: it covers nothing here)"
        } else {
          ""
        }
        mut state.uncovered.push(position)
        report(
          mut state,
          position,
          message: f"the match does not cover `{example}`{note}",
        )
      },
      None => (),
    }
  }
  whole := declared or never(state)
  if expected is None {
    for arm in stored {
      widen(mut state, branch: arm.body, declared: whole)
    }
  }
  mut state.exit_facts = []
  Typed {
    expression: make(
      mut state,
      position,
      declared: whole,
      form: Match {
        subject: subject.expression,
        name: stored_name,
        arms: stored,
      },
    ),
    type_: whole,
  }
}

/// Whether a type holds a value of the type with a key: itself, a type argument, a field, an element or a member's contents.
pub fn type_holds(state: State, declared: Type, key: Key) -> Bool {
  mut seen: List[Key] = []
  holds_key(state, declared, key, mut seen)
}

/// `type_holds`, with the named types already looked into: each is looked into once.
fn holds_key(
  state: State,
  declared: Type,
  key: Key,
  mut seen: List[Key],
) -> Bool {
  whole := top(state, declared)
  match whole {
    TypeNamed { key: key_, arguments } => {
      if key_ == key {
        return true
      }
      for argument in arguments {
        if holds_key(state, declared: argument, key, mut seen) {
          return true
        }
      }
      if seen.contains(key_) {
        return false
      }
      mut seen.push(key_)
      for field in fields_of(world: state.world, declared: whole) or [] {
        if holds_key(state, declared: field.type_, key, mut seen) {
          return true
        }
      }
      for element in tuple_types(state, declared: whole) or [] {
        if holds_key(state, declared: element, key, mut seen) {
          return true
        }
      }
      match state.world.members.get(key_) {
        Some(member) => match member.payload {
          WrapperPayload { inner } => holds_key(
            state,
            declared: substitute(declared: inner, arguments),
            key,
            mut seen,
          ),
          _ => false,
        },
        None => {
          for member in flattened_members(
            world: state.world,
            declared: whole,
          ) or [] {
            if holds_key(state, declared: member, key, mut seen) {
              return true
            }
          }
          false
        },
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        if holds_key(state, declared: field.type_, key, mut seen) {
          return true
        }
      }
      false
    },
    TypeTuple { elements } => {
      for element in elements {
        if holds_key(state, declared: element, key, mut seen) {
          return true
        }
      }
      false
    },
    TypeSum { members } => {
      for member in members {
        if holds_key(state, declared: member, key, mut seen) {
          return true
        }
      }
      false
    },
    TypeFunction { .. } => false,
    TypeRefined { base, .. } => holds_key(state, declared: base, key, mut seen),
    TypeGeneric { .. } => false,
    TypeVariable { .. } => false,
  }
}

/// `scope { body }` (SPEC.md 9.1): the body's value, once every task spawned in it has ended. A task's handle can't leave it.
fn scope_block(
  mut state: State,
  position: Int,
  body: WrittenExpression,
  expected: Option[Type],
) -> Typed {
  mut state.scopes += 1
  typed := infer(mut state, written: body, expected)
  value := match expected {
    Some(wanted) => coerce(
      mut state,
      typed,
      expected: wanted,
      position: body.position,
    ),
    None => typed.expression,
  }
  declared := expected or typed.type_
  mut state.scopes -= 1
  mut still_lent: List[Lent] = []
  for entry in state.lent {
    if entry.scopes <= state.scopes {
      mut still_lent.push(entry)
    }
  }
  mut state.lent = still_lent
  if type_holds(state, declared, key: state.core.task) {
    report(
      mut state,
      position,
      message: "a task's handle can't leave its scope: this scope's value holds a `Task`",
    )
  }
  Typed {
    expression: make(
      mut state,
      position,
      declared,
      form: tree.Scope { body: value },
    ),
    type_: declared,
  }
}

/// The body of a task (SPEC.md 9.1): a body of its own, which `return`, `!` and `?` end with a value and no `break` leaves.
fn task_body(mut state: State, task: WrittenExpression) -> Typed {
  saved_result := state.result
  saved_loops := state.loops
  saved_arenas := state.arenas
  returned := variable(mut state)
  saved_around := state.loops_around_task
  mut state.result = Some(returned)
  mut state.loops_around_task = state.loops
  mut state.loops = 0
  mut state.arenas = 0
  mut state.task_depth += 1
  saved_task := state.current_task
  mut state.task_serial += 1
  mut state.current_task = state.task_serial
  given := infer(mut state, written: task, expected: None)
  mut state.current_task = saved_task
  typed := if unify(mut state, left: returned, right: given.type_) {
    given
  } else {
    Typed {
      expression: coerce(
        mut state,
        typed: given,
        expected: returned,
        position: task.position,
      ),
      type_: returned,
    }
  }
  mut state.task_depth -= 1
  mut state.loops_around_task = saved_around
  mut state.result = saved_result
  mut state.loops = saved_loops
  mut state.arenas = saved_arenas
  typed
}

/// A variable a task's body uses from outside it (SPEC.md 9.1, 9.6, 10.4): never a `mut` one, never a task's handle, and a frozen name only when the task ends inside the name's block.
fn captured_by_task(mut state: State, position: Int, binding: LocalBinding) {
  if binding.mutable {
    report(
      mut state,
      position,
      message: f"a task can't capture `{binding.name}`, which is `mut`: bind its value to a name first",
    )
  }
  if type_holds(state, declared: binding.type_, key: state.core.task) {
    report(
      mut state,
      position,
      message: f"a task's handle can't be captured by another task: `{binding.name}` holds a `Task`",
    )
  }
  for name in state.frozen_names {
    if name.binder == binding.binder && name.scopes >= state.scopes {
      report(
        mut state,
        position,
        message: f"`{binding.name}` is frozen: a task that uses it is spawned in a `scope` inside the `frozen` block, so that it ends before the block does",
      )
    }
  }
}

/// `spawn e`, `supervised spawn(stack: s, on: p) e` (SPEC.md 9.1, 9.2): the task's handle, a `Task[T]`, or a `Task[Result[T, Panic]]` for a supervised one.
fn spawned(
  mut state: State,
  position: Int,
  is_supervised: Bool,
  stack, on: Option[WrittenExpression],
  task: WrittenExpression,
) -> Typed {
  if state.scopes == 0 {
    report(
      mut state,
      position,
      message: "`spawn` is written inside a `scope` block of the same function, so that the task ends before the call does",
    )
  }
  if state.lambda_depth > 0 && state.scopes == state.lambda_scopes {
    mut state.lambda_spawns = true
  }
  size_type := named(state.core.int)
  place_type := named(state.core.placement)
  stack_ := match stack {
    Some(size) => Some(check(mut state, written: size, expected: size_type)),
    None => None,
  }
  on_ := match on {
    Some(place) => Some(check(mut state, written: place, expected: place_type)),
    None => None,
  }
  body := task_body(mut state, task)
  result: Type = if is_supervised {
    TypeNamed {
      key: state.core.result,
      arguments: [body.type_, named(state.core.panic_type)],
    }
  } else {
    body.type_
  }
  declared := TypeNamed { key: state.core.task, arguments: [result] }
  Typed {
    expression: make(
      mut state,
      position,
      declared,
      form: tree.Spawn {
        supervised_: is_supervised,
        stack: stack_,
        on: on_,
        task: body.expression,
      },
    ),
    type_: declared,
  }
}

/// What `await` gives for a value of a type: a task's value, and for a tuple or a list of handles the tuple or list of theirs.
fn await_type(state: State, declared: Type) -> Option[Type] {
  match top(state, declared) {
    TypeNamed { key, arguments } => {
      if key == state.core.task {
        return arguments.get(0)
      }
      if key == state.core.list {
        inner := await_type(state, declared: arguments.get(0)?)?
        return TypeNamed { key, arguments: [inner] }
      }
      None
    },
    TypeTuple { elements } => {
      mut values: List[Type] = []
      for element in elements {
        mut values.push(await_type(state, declared: element)?)
      }
      if values.len() == 0 {
        None
      } else {
        TypeTuple { elements: values }
      }
    },
    _ => None,
  }
}

/// `await h` (SPEC.md 9.1).
fn awaited(mut state: State, position: Int, tasks: WrittenExpression) -> Typed {
  typed := infer(mut state, written: tasks, expected: None)
  if is_never(state, declared: typed.type_) {
    return failed(mut state, position)
  }
  shown := show(state, declared: typed.type_)
  declared := await_type(state, declared: typed.type_) or {
    return refuse(
      mut state,
      position,
      message: f"`await` waits for a task, or a tuple or a list of tasks, and this is a `{shown}`",
    )
  }
  Typed {
    expression: make(
      mut state,
      position,
      declared,
      form: tree.Await { tasks: typed.expression },
    ),
    type_: declared,
  }
}

/// The value an arm's body gives, checked against the type expected or joined with the arms before.
fn arm_value(
  mut state: State,
  body: WrittenExpression,
  expected, so_far: Option[Type],
) -> Typed {
  body_ := infer(mut state, written: body, expected)
  match expected {
    Some(wanted) => Typed {
      expression: coerce(
        mut state,
        typed: body_,
        expected: wanted,
        position: body.position,
      ),
      type_: wanted,
    },
    None => match so_far {
      Some(earlier) => Typed {
        expression: body_.expression,
        type_: branch_type(
          mut state,
          position: body.position,
          first: earlier,
          second: body_.type_,
        ),
      },
      None => body_,
    },
  }
}

/// `select { operation as binding => body, … }` (SPEC.md 9.4): a `recv` arm binds the `Option[T]`, a `send` arm must bind its `Result[(), NoReceiver]`, a clock's `after` arm binds nothing.
fn selected(
  mut state: State,
  position: Int,
  arms: List[WrittenSelectArm],
  expected: Option[Type],
) -> Typed {
  mut stored: List[tree.SelectArm] = []
  mut declared := expected
  for arm in arms {
    mark := state.locals.len()
    operation := infer(mut state, written: arm.operation, expected: None)
    is_deadline := match top(state, declared: operation.type_) {
      TypeNamed { key, .. } => key == state.core.deadline,
      _ => false,
    }
    is_send := match top(state, declared: operation.type_) {
      TypeNamed { key, arguments } => key == state.core.result
        && match arguments.get(1) {
          Some(error) => match top(state, declared: error) {
            TypeNamed { key: error_key, .. } => error_key
              == state.core.no_receiver,
            _ => false,
          },
          None => false,
        },
      _ => false,
    }
    is_receive := match top(state, declared: operation.type_) {
      TypeNamed { key, .. } => key == state.core.option,
      _ => false,
    }
    if !is_deadline
      && !is_send
      && !is_receive
      && !is_never(state, declared: operation.type_) {
      shown := show(state, declared: operation.type_)
      report(
        mut state,
        position: arm.position,
        message: f"a `select` arm is a `recv`, a `send` or a clock's `after`, and this gives a `{shown}`",
      )
    }
    if is_deadline && arm.binding is Some(_) {
      report(
        mut state,
        position: arm.position,
        message: "a clock's `after` binds nothing",
      )
    }
    if is_send && arm.binding is None {
      report(
        mut state,
        position: arm.position,
        message: "a `send` arm binds what the send gave: `… as sent => …`",
      )
    }
    binding := match arm.binding {
      Some(pattern) => Some(
        pattern_node(
          mut state,
          written: pattern,
          expected: operation.type_,
          binds: true,
        ).pattern,
      ),
      None => None,
    }
    body := arm_value(mut state, body: arm.body, expected, so_far: declared)
    declared = Some(body.type_)
    mut stored.push(
      tree.SelectArm {
        operation: operation.expression,
        binding,
        body: body.expression,
      },
    )
    _ := count_node(mut state)
    leave_scope(mut state, count: mark)
  }
  whole := declared or never(state)
  Typed {
    expression: make(
      mut state,
      position,
      declared: whole,
      form: tree.Select { arms: stored },
    ),
    type_: whole,
  }
}

/// `race { task as binding => body, … }` (SPEC.md 9.5): each arm's operation runs as a task; a supervised arm binds a `Result[T, Panic]`, a clock's `after` arm binds nothing.
fn raced(
  mut state: State,
  position: Int,
  arms: List[WrittenRaceArm],
  expected: Option[Type],
) -> Typed {
  mut stored: List[tree.RaceArm] = []
  mut declared := expected
  for arm in arms {
    mark := state.locals.len()
    task := task_body(mut state, task: arm.task)
    is_deadline := match top(state, declared: task.type_) {
      TypeNamed { key, .. } => key == state.core.deadline,
      _ => false,
    }
    if is_deadline && arm.binding is Some(_) {
      report(
        mut state,
        position: arm.position,
        message: "a clock's `after` binds nothing",
      )
    }
    bound: Type = if arm.supervised_ {
      TypeNamed {
        key: state.core.result,
        arguments: [task.type_, named(state.core.panic_type)],
      }
    } else {
      task.type_
    }
    binding := match arm.binding {
      Some(pattern) => Some(
        pattern_node(
          mut state,
          written: pattern,
          expected: bound,
          binds: true,
        ).pattern,
      ),
      None => None,
    }
    body := arm_value(mut state, body: arm.body, expected, so_far: declared)
    declared = Some(body.type_)
    mut stored.push(
      tree.RaceArm {
        supervised_: arm.supervised_,
        task: task.expression,
        binding,
        body: body.expression,
      },
    )
    _ := count_node(mut state)
    leave_scope(mut state, count: mark)
  }
  whole := declared or never(state)
  Typed {
    expression: make(
      mut state,
      position,
      declared: whole,
      form: tree.Race { arms: stored },
    ),
    type_: whole,
  }
}

/// `arena { body }` (SPEC.md 10.3): the body's value, which leaves by copy.
fn arena_block(
  mut state: State,
  position: Int,
  body: WrittenExpression,
  expected: Option[Type],
) -> Typed {
  mut state.arenas += 1
  typed := infer(mut state, written: body, expected)
  value := match expected {
    Some(wanted) => coerce(
      mut state,
      typed,
      expected: wanted,
      position: body.position,
    ),
    None => typed.expression,
  }
  declared := expected or typed.type_
  mut state.arenas -= 1
  Typed {
    expression: make(
      mut state,
      position,
      declared,
      form: tree.Arena { body: value },
    ),
    type_: declared,
  }
}

/// Whether an expression may give the value a name holds, or a value that holds it: the name, a part of it, a value built around it, or a block, an `if` or a `match` that gives one.
fn carries(written: WrittenExpression, name: String) -> Bool {
  match written.form {
    WrittenName { name: name_ } => name_ == name,
    WrittenMember { base, .. } => carries(written: base, name),
    WrittenBracket { base, .. } => carries(written: base, name),
    WrittenTupleElement { tuple, .. } => carries(written: tuple, name),
    WrittenTuple { elements } => elements.any(
      element -> carries(written: element, name),
    ),
    WrittenList { elements } => elements.any(
      element -> carries(written: element, name),
    ),
    WrittenRecord { fields, .. } => fields.any(field -> match field {
      WrittenFieldGiven { name: name_, value, .. } => match value {
        Some(given) => carries(written: given, name),
        None => name_ == name,
      },
      WrittenFieldSpread { value, .. } => carries(written: value, name),
    }),
    WrittenApply { function, arguments } => match function.form {
      WrittenCore { .. } => arguments.any(
        argument -> carries(written: argument.value, name),
      ),
      _ => false,
    },
    WrittenMarked { value, .. } => carries(written: value, name),
    WrittenBlock { result, .. } => match result {
      Some(value) => carries(written: value, name),
      None => false,
    },
    WrittenIf { then, otherwise, .. } => carries(written: then, name)
      || match otherwise {
        Some(other) => carries(written: other, name),
        None => false,
      },
    WrittenMatch { arms, .. } => arms.any(
      arm -> carries(written: arm.body, name),
    ),
    _ => false,
  }
}

/// Reports a frozen name that an expression would take out of its block (SPEC.md 10.4).
fn frozen_stays(mut state: State, written: WrittenExpression, how: String) {
  for name in state.frozen_names {
    for binding in state.locals {
      if binding.binder == name.binder
        && !binding.narrowing
        && carries(written, name: binding.name) {
        report(
          mut state,
          position: written.position,
          message: f"`{binding.name}` is frozen: it can't leave its `frozen` block, and here it would {how}",
        )
      }
    }
  }
}

/// `frozen e as name { body }` (SPEC.md 10.4): the body with `name` bound to a frozen copy of `e`'s value, which any task may read and nothing takes out of the block.
fn frozen_block(
  mut state: State,
  position: Int,
  value: WrittenExpression,
  name: String,
  body: WrittenExpression,
  expected: Option[Type],
) -> Typed {
  value_ := infer(mut state, written: value, expected: None)
  if type_holds(state, declared: value_.type_, key: state.core.sender)
    || type_holds(state, declared: value_.type_, key: state.core.receiver)
    || type_holds(state, declared: value_.type_, key: state.core.task) {
    report(
      mut state,
      position: value.position,
      message: "a value that holds a channel's end or a task's handle can't be frozen",
    )
  }
  mark := state.locals.len()
  bound := binding_pattern(
    mut state,
    position,
    name,
    mutable: false,
    expected: value_.type_,
  )
  binder := state.next_node - 1
  mut state.frozen_names.push(FrozenName { binder, scopes: state.scopes })
  typed := infer(mut state, written: body, expected)
  body_ := match expected {
    Some(wanted) => coerce(
      mut state,
      typed,
      expected: wanted,
      position: body.position,
    ),
    None => typed.expression,
  }
  declared := expected or typed.type_
  if carries(written: body, name) {
    report(
      mut state,
      position: body.position,
      message: f"`{name}` is frozen: it can't leave its `frozen` block, and here it would be the block's value",
    )
  }
  leave_scope(mut state, count: mark)
  mut state.frozen_names = state.frozen_names.take(state.frozen_names.len() - 1)
  Typed {
    expression: make(
      mut state,
      position,
      declared,
      form: tree.Frozen {
        value: value_.expression,
        binding: bound.pattern,
        body: body_,
      },
    ),
    type_: declared,
  }
}

/// Whether a value of a type carries the duty to close it (SPEC.md 9.3): it holds a `Sender`, or its type implements `Resource`. A `Reply` carries none.
fn has_duty(state: State, declared: Type) -> Bool {
  subject := top(state, declared)
  match subject {
    TypeNamed { key, .. } => {
      if key == state.core.reply {
        return false
      }
    },
    _ => (),
  }
  if type_holds(state, declared: subject, key: state.core.sender) {
    return true
  }
  match subject {
    TypeNamed { .. } => meets(
      state,
      solver: state.solver,
      declared: subject,
      bound: world.TraitBound {
        trait_: state.core.resource_close.trait_,
        arguments: [],
      },
      depth: 0,
    ),
    _ => false,
  }
}

fn is_owned(state: State, declared: Type) -> Bool {
  match top(state, declared) {
    TypeNamed { key, .. } => key == state.core.owned,
    _ => false,
  }
}

/// Starts following the variables a binding just made that are given up once: those with the duty to close, outside a task's body, and the `Owned` ones.
fn hold_linear(mut state: State, locals_before: Int, value: WrittenExpression) {
  mut place := locals_before
  for binding in state.locals.drop(locals_before) {
    duty := has_duty(state, declared: binding.type_)
      && state.task_depth == 0
      && !is_borrowed(state, value)
    if duty || is_owned(state, declared: binding.type_) {
      mut state.linear.push(
        Linear {
          binder: binding.binder,
          name: binding.name,
          duty,
          gone: None,
          loops: state.loops,
          local: place,
        },
      )
    }
    place += 1
  }
}

/// Whether a binding's value is a variable or a part of one: a second name for a value another name answers for.
fn is_borrowed(state: State, value: WrittenExpression) -> Bool {
  match value.form {
    WrittenName { name } => find_local(state, name) is Some(_),
    WrittenMember { base, .. } => is_borrowed(state, value: base),
    WrittenBracket { base, .. } => is_borrowed(state, value: base),
    _ => false,
  }
}

/// A use of a variable that is followed: refused after its close or its move; a task that captures one with a duty, outside any loop begun since it was bound, takes the duty (SPEC.md 9.3).
fn used_linear(mut state: State, position: Int, binding: LocalBinding) {
  mut changed: List[Linear] = []
  mut problem: Option[String] = None
  for entry in state.linear {
    if entry.binder == binding.binder {
      match entry.gone {
        Some(_) => {
          problem = if entry.duty {
            Some(
              f"`{entry.name}` is used after it was closed or given to a task",
            )
          } else {
            Some(f"`{entry.name}` was moved: it can't be used after its `move`")
          }
          mut changed.push(entry)
        },
        None => {
          if entry.duty
            && binding.task < state.task_depth
            && state.loops_around_task == entry.loops {
            mut changed.push(Linear { ...entry, gone: position })
          } else {
            mut changed.push(entry)
          }
        },
      }
    } else {
      mut changed.push(entry)
    }
  }
  mut state.linear = changed
  match problem {
    Some(message) => report(mut state, position, message),
    None => (),
  }
}

/// Marks a followed variable as given up at a place.
fn give_up(mut state: State, binder, position: Int) {
  mut changed: List[Linear] = []
  for entry in state.linear {
    if entry.binder == binder && entry.gone is None {
      mut changed.push(Linear { ...entry, gone: position })
    } else {
      mut changed.push(entry)
    }
  }
  mut state.linear = changed
}

/// `move x` (SPEC.md 10.7): `x` is an `Owned` variable, and is not used again.
fn moved(mut state: State, position: Int, value: WrittenExpression) {
  match value.form {
    WrittenName { name } => match find_local(state, name) {
      Some(binding) => {
        if is_owned(state, declared: binding.type_) {
          give_up(mut state, binder: binding.binder, position)
        } else {
          shown := show(state, declared: binding.type_)
          report(
            mut state,
            position,
            message: f"`move` gives an `Owned` value away, and `{name}` is a `{shown}`",
          )
        }
      },
      None => (),
    },
    _ => report(
      mut state,
      position,
      message: "`move` is written before a variable",
    ),
  }
}

/// Refuses an `Owned` variable given to a new name with no `move` (SPEC.md 10.7).
fn owned_copied(mut state: State, value: WrittenExpression) {
  match value.form {
    WrittenName { name } => match find_local(state, name) {
      Some(binding) => {
        if is_owned(state, declared: binding.type_) {
          report(
            mut state,
            position: value.position,
            message: f"`{name}` is `Owned`: write `move {name}` to give it away",
          )
        }
      },
      None => (),
    },
    _ => (),
  }
}

/// After a call: a `close` of a followed variable ends its duty, and a message sent on a channel holds no `Sender` (SPEC.md 9.3).
fn after_call(
  mut state: State,
  position: Int,
  info: FunctionInfo,
  instantiation: List[Type],
  target: Target,
  receiver: Option[Typed],
  values: List[Argument],
) {
  closes := match target {
    Static { written_as, .. } => written_as
      == Some(state.core.resource_close.method),
    _ => false,
  }
  if closes {
    match values.get(0) {
      Some(first) => match first.value.form {
        Local { binder } => give_up(mut state, binder, position),
        _ => (),
      },
      None => (),
    }
  }
  stores := match info.parameters.get(0) {
    Some(first_parameter) => first_parameter.mode == Mutable
      && receiver is Some(_),
    None => false,
  }
  if stores {
    match values.get(0) {
      Some(first) => match first.value.form {
        Local { binder } => {
          for binding in state.locals {
            if binding.binder == binder && !binding.narrowing {
              stored_outside(mut state, position, binding)
            }
          }
        },
        _ => (),
      },
      None => (),
    }
    for stored_value in values.drop(1) {
      match stored_value.value.form {
        Local { binder } => give_up(mut state, binder, position),
        _ => (),
      }
    }
  }
  match receiver {
    Some(receiver_) => {
      on_sender := match top(state, declared: receiver_.type_) {
        TypeNamed { key, .. } => key == state.core.sender,
        _ => false,
      }
      own_method := match target {
        Static { written_as, .. } => written_as is None,
        _ => false,
      }
      if on_sender && own_method {
        for parameter in info.parameters.drop(1) {
          sent := substitute(
            declared: parameter.type_,
            arguments: instantiation,
          )
          if type_holds(state, declared: sent, key: state.core.sender) {
            report(
              mut state,
              position,
              message: "a message can't hold a `Sender`: nobody could meet its duty to close (a request that needs an answer carries a `Reply`)",
            )
          }
        }
      }
    },
    None => (),
  }
}

/// What a set of followed variables is after branches that each end somewhere: a duty is met when every branch met it, and an `Owned` value is gone when any branch moved it. With no branch that goes on, it is as before.
fn merged_linear(
  before: List[Linear],
  ends: List[List[Linear]],
) -> List[Linear] {
  if ends.len() == 0 {
    return before
  }
  mut merged: List[Linear] = []
  for entry in before {
    mut gone_in_all := entry.gone
    mut gone_in_any := entry.gone
    mut first := true
    for branch in ends {
      for other in branch {
        if other.binder == entry.binder {
          if other.gone is Some(_) {
            gone_in_any = other.gone
            if first {
              gone_in_all = other.gone
            }
          } else {
            gone_in_all = entry.gone
          }
        }
      }
      first = false
    }
    all_gone := ends.all(
      branch -> branch.any(
        other -> other.binder == entry.binder && other.gone is Some(_),
      ),
    )
    mut merged.push(Linear {
      ...entry,
      gone: if entry.duty {
        if all_gone {
          gone_in_all
        } else {
          entry.gone
        }
      } else {
        gone_in_any
      },
    })
  }
  merged
}

/// At a block's end: each variable bound in it that still has its duty must be the block's value, which hands the duty on (SPEC.md 9.3).
fn duties_met(
  mut state: State,
  mark, position: Int,
  result: Option[WrittenExpression],
) {
  mut kept: List[Linear] = []
  mut open: List[String] = []
  for entry in state.linear {
    if entry.local >= mark {
      handed := match result {
        Some(value) => carries(written: value, name: entry.name),
        None => false,
      }
      if entry.duty && entry.gone is None && !handed {
        mut open.push(entry.name)
      }
    } else {
      mut kept.push(entry)
    }
  }
  mut state.linear = kept
  for name in open {
    report(
      mut state,
      position,
      message: f"`{name}` holds something to close, and a path out of this block neither closes it, nor returns it, nor gives it to a task",
    )
  }
}

/// At a `return`: each variable that still has its duty is in the value returned. A `return` that a `!` or a `?` stands for closes what the block holds.
fn duties_at_return(
  mut state: State,
  position: Int,
  value: Option[WrittenExpression],
) {
  from_sugar := match value {
    Some(value_) => match value_.form {
      WrittenApply { arguments, .. } => arguments.any(argument -> match argument.value.form {
        WrittenName { name } => name == "0error",
        _ => false,
      }),
      WrittenCore { .. } => true,
      _ => false,
    },
    None => false,
  }
  if from_sugar || state.task_depth > 0 {
    return
  }
  mut open: List[String] = []
  for entry in state.linear {
    handed := match value {
      Some(value_) => carries(written: value_, name: entry.name),
      None => false,
    }
    if entry.duty && entry.gone is None && !handed {
      mut open.push(entry.name)
    }
  }
  for name in open {
    report(
      mut state,
      position,
      message: f"`{name}` holds something to close, and this `return` neither closes it nor returns it",
    )
  }
}

/// The law named `name` of a trait: of the one given, or of a trait some type parameter in scope is bound by (SPEC.md 8.4: a generic law follows from its bounds' laws).
fn bound_law(state: State, name: String, only: Option[Key]) -> Option[Key] {
  mut traits: List[Key] = []
  match only {
    Some(key) => mut traits.push(key),
    None => {
      mut index := 0
      for _ in state.generics {
        for through in bound_traits(state, index) {
          mut traits.push(through.trait_)
        }
        index += 1
      }
    },
  }
  for key in traits {
    match state.world.traits.get(key) {
      Some(info) => match method_named(methods: info.laws, name) {
        Some(stated) => return stated,
        None => (),
      },
      None => (),
    }
  }
  None
}

/// Whether a do-nothing mock can give a value of a type (SPEC.md 6.10): `()`, `None`, a number's 0, `false`, an empty text or collection, a record or a tuple of such, and a `Result` whose success has one or whose error has a member with nothing to fill.
fn has_zero(state: State, declared: Type, depth: Int) -> Bool {
  if depth > 6 {
    return false
  }
  match resolve(solver: state.solver, declared) {
    TypeRefined { .. } => return false,
    _ => (),
  }
  whole := top(state, declared)
  match whole {
    TypeTuple { elements } => elements.all(
      element -> has_zero(state, declared: element, depth: depth + 1),
    ),
    TypeRecord { fields, .. } => fields.all(
      field -> has_zero(state, declared: field.type_, depth: depth + 1),
    ),
    TypeNamed { key, arguments } => {
      keys := state.core
      if key == keys.option
        || key == keys.bool
        || key == keys.string
        || key == keys.list
        || key == keys.dict
        || key == keys.set
        || is_number(core: keys, key) {
        return true
      }
      if key == keys.result {
        success: Type = arguments.get(0) or whole
        failure: Type = arguments.get(1) or whole
        return has_zero(state, declared: success, depth: depth + 1)
          || has_empty_member(state, declared: failure)
      }
      match state.world.types.get(key) {
        Some(info) => match info.shape {
          world.RecordShape { fields } => fields.all(
            field -> field.has_default
              || has_zero(
                state,
                declared: substitute(declared: field.type_, arguments),
                depth: depth + 1,
              ),
          ),
          TupleShape { elements } => elements.all(
            element -> has_zero(
              state,
              declared: substitute(declared: element, arguments),
              depth: depth + 1,
            ),
          ),
          _ => false,
        },
        None => false,
      }
    },
    _ => false,
  }
}

/// Whether an error type has a member a do-nothing mock can give: an atom, or the type itself when it is one.
fn has_empty_member(state: State, declared: Type) -> Bool {
  members := flattened_members(
    world: state.world,
    declared: top(state, declared),
  ) or [top(state, declared)]
  members.any(member -> match top(state, declared: member) {
    TypeNamed { key, .. } => match state.world.members.get(key) {
      Some(found) => found.payload == AtomPayload,
      None => false,
    },
    _ => false,
  })
}

/// Refuses a do-nothing mock of a trait one of whose methods gives a type with no zero.
fn mock_has_zeros(mut state: State, position: Int, declared: Type) {
  match top(state, declared) {
    TypeNamed { key, arguments } => match state.world.traits.get(key) {
      Some(info) => {
        mut instantiation := [top(state, declared)]
        for argument in arguments {
          mut instantiation.push(argument)
        }
        mut without: List[String] = []
        for method in info.methods {
          match state.world.functions.get(method.key) {
            Some(method_info) => {
              result := substitute(
                declared: method_info.result,
                arguments: instantiation,
              )
              if !is_never(state, declared: result)
                && !has_zero(state, declared: result, depth: 0) {
                shown := show(state, declared: result)
                mut without.push(f"`{method.name}` gives a `{shown}`")
              }
            },
            None => (),
          }
        }
        for message in without {
          report(
            mut state,
            position,
            message: f"a do-nothing mock has nothing to give here: {message}, which has no zero",
          )
        }
      },
      None => (),
    },
    _ => (),
  }
}

/// A trait's law named as a value in a proof (`simplify by combine_associative`): the law for the type parameter in scope that the trait bounds, when there is one.
fn law_value(mut state: State, position: Int, stated: Key) -> Typed {
  info := state.world.functions.get(stated) or {
    return refuse(mut state, position, message: "this law is not known")
  }
  mut instantiation: List[Type] = []
  mut index := 0
  for _ in state.generics {
    for through in bound_traits(state, index) {
      if instantiation.len() == 0 {
        match state.world.traits.get(through.trait_) {
          Some(trait_info) => if trait_info.laws.any(
            stated_ -> stated_.key == stated,
          ) {
            mut instantiation.push(TypeGeneric { index })
          },
          None => (),
        }
      }
    }
    index += 1
  }
  for extra in fresh_types(
    mut state,
    count: info.generics - instantiation.len(),
  ) {
    mut instantiation.push(extra)
  }
  declared := function_type(info, arguments: instantiation)
  close_unknowns(mut state, declared)
  Typed {
    expression: make(
      mut state,
      position,
      declared,
      form: Global { key: stated },
    ),
    type_: declared,
  }
}

/// SPEC.md 9.16 `handles_stay_in_scope`: a scope's value holds no task's handle, or the scope was refused.
law handles_stay_in_scope(
  state: State,
  position: Int,
  body: WrittenExpression,
  expected: Option[Type],
)
  holds {
    mut after := state
    typed := scope_block(state: mut after, position, body, expected)
    !type_holds(state: after, declared: typed.type_, key: after.core.task)
      || after.problems.len() > state.problems.len()
  }

/// SPEC.md 9.16 `close_duty_met`: past a block's end, no variable bound in it is left with a duty; one that was neither closed, returned nor given to a task was reported.
law close_duty_met(
  state: State,
  mark, position: Int,
  result: Option[WrittenExpression],
)
  holds {
    mut after := state
    duties_met(state: mut after, mark, position, result)
    after.linear.all(entry -> entry.local < mark)
  }

/// Branches that all end elsewhere leave the followed variables as they were.
law no_branch_changes_nothing(before: List[Linear])
  holds merged_linear(before, ends: []) == before

/// SPEC.md 9.16 `no_sender_in_messages`: a type that holds no `Sender` is one a message may have, and `Sender` itself is never one.
law sender_holds_sender(state: State, arguments: List[Type])
  holds type_holds(
    state,
    declared: TypeNamed { key: state.core.sender, arguments },
    key: state.core.sender,
  )

/// `move e` (SPEC.md 10.7, to try): the value given away, stored as a `Move` node; `e` is an `Owned` variable, which nothing uses after.
fn moved_value(
  mut state: State,
  position: Int,
  value: WrittenExpression,
  expected: Option[Type],
) -> Typed {
  typed := infer(mut state, written: value, expected)
  moved(mut state, position, value)
  Typed {
    expression: make(
      mut state,
      position,
      declared: typed.type_,
      form: tree.Move { value: typed.expression },
    ),
    type_: typed.type_,
  }
}

/// For a loop over a variable that holds things to close: starts following the loop's variable, so that a body that closes each is seen (SPEC.md 9.3: `for tx in senders { tx.close() }`). Gives that variable's binder.
fn loop_duty(
  mut state: State,
  locals_before: Int,
  iterable: WrittenExpression,
) -> Option[Int] {
  held := match iterable.form {
    WrittenName { name } => match find_local(state, name) {
      Some(binding) => state.linear.any(
        entry -> entry.binder == binding.binder
          && entry.duty
          && entry.gone is None,
      ),
      None => false,
    },
    _ => false,
  }
  if !held {
    return None
  }
  mut place := locals_before
  for binding in state.locals.drop(locals_before) {
    if has_duty(state, declared: binding.type_) {
      mut state.linear.push(
        Linear {
          binder: binding.binder,
          name: binding.name,
          duty: false,
          gone: None,
          loops: state.loops + 1,
          local: place,
        },
      )
      return binding.binder
    }
    place += 1
  }
  None
}

/// After such a loop: when its body closed each one, the variable looped over has met its duty.
fn loop_closed(
  mut state: State,
  each: Option[Int],
  iterable: WrittenExpression,
  position: Int,
) {
  each_ := each or return
  closed := state.linear.any(
    entry -> entry.binder == each_ && entry.gone is Some(_),
  )
  mut kept: List[Linear] = []
  for entry in state.linear {
    if entry.binder != each_ {
      mut kept.push(entry)
    }
  }
  mut state.linear = kept
  if closed {
    match iterable.form {
      WrittenName { name } => match find_local(state, name) {
        Some(binding) => give_up(mut state, binder: binding.binder, position),
        None => (),
      },
      _ => (),
    }
  }
}

/// A task's handle can't be stored in a value made outside its scope (SPEC.md 9.1): a variable bound outside the innermost `scope` block that holds a `Task` is not changed inside it.
fn stored_outside(mut state: State, position: Int, binding: LocalBinding) {
  if binding.scopes < state.scopes
    && type_holds(state, declared: binding.type_, key: state.core.task) {
    report(
      mut state,
      position,
      message: f"a task's handle can't be stored outside its scope: `{binding.name}` holds a `Task` and was made outside this `scope`",
    )
  }
}

/// Whether a capability changes state of its own (SPEC.md 6.9): one of the methods of its trait, or of a capability trait its type implements, takes `mut self`.
fn changes_own_state(state: State, declared: Type) -> Bool {
  match top(state, declared) {
    TypeNamed { key, arguments } => {
      if key == state.core.option || key == state.core.result {
        return arguments.any(
          argument -> changes_own_state(state, declared: argument),
        )
      }
      mut traits := [key]
      for implementation in state.world.impls {
        match implementation.trait_ {
          Some(implemented) => match implementation.target {
            TypeNamed { key: target_key, .. } => if target_key == key
              && !traits.contains(implemented) {
              mut traits.push(implemented)
            },
            _ => (),
          },
          None => (),
        }
      }
      mut place := 0
      while place < traits.len() {
        current := traits.get(place) or key
        match state.world.traits.get(current) {
          Some(info) => {
            for method in info.methods {
              match state.world.functions.get(method.key) {
                Some(function) => match function.parameters.get(0) {
                  Some(first) => if first.mode == Mutable {
                    return true
                  },
                  None => (),
                },
                None => (),
              }
            }
            for parent in info.supertraits {
              if !traits.contains(parent) {
                mut traits.push(parent)
              }
            }
          },
          None => (),
        }
        place += 1
      }
      false
    },
    TypeRecord { fields, .. } => fields.any(
      field -> changes_own_state(state, declared: field.type_),
    ),
    _ => false,
  }
}

/// A use of a capability (SPEC.md 6.9, capabilities and tasks): one that changes state of its own is lent to the first task of a scope that uses it, and nothing else uses it until that scope ends.
fn capability_used(mut state: State, position: Int, binding: LocalBinding) {
  if !changes_own_state(state, declared: binding.type_) {
    return
  }
  for entry in state.lent {
    if entry.binder == binding.binder {
      if entry.task != state.current_task {
        report(
          mut state,
          position,
          message: f"`{binding.name}` is lent to a task: a capability that changes state of its own is used by one task at a time, here until the task's scope ends (until the task is awaited: not built yet)",
        )
      }
      return
    }
  }
  if binding.task < state.task_depth {
    mut state.lent.push(
      Lent {
        binder: binding.binder,
        task: state.current_task,
        scopes: state.scopes,
      },
    )
  }
}

/// Gives a branch the type of its `if` or `match`, as it has when that type is written: the branch's block, and the branches inside it. A branch that leaves keeps `Never`.
fn widen(mut state: State, branch: Expression, declared: Type) {
  inner := match branch.form {
    Block { result, .. } => [result],
    If { then, otherwise, .. } => [then, otherwise],
    Match { arms, .. } => [arm.body for arm in arms],
    _ => return,
  }
  match branch.type_ {
    Some(placeholder) => match placeholder.form {
      tree.Atom { id } => {
        place := id - 1
        own := state.slots.get(place) or return
        if is_never(state, declared: own) {
          return
        }
        mut state.slots[place] = declared
        ()
      },
      _ => (),
    },
    None => (),
  }
  for each in inner {
    widen(mut state, branch: each, declared)
  }
}
