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
pub type Typed = { pub expression: Expression, pub _type: Type }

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
type BoundTrait = { _trait: Key, arguments: List[Type], direct: Bool }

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
    default_literals(mut _state, pending._type)
    match top(_state, pending._type) {
      TypeNamed { key, .. } => match integer_type(_state.core, key) {
        Some(integer) => if !literal_fits(integer, pending.value, pending.negative) {
          message := f"`{literal_text(pending.value, pending.negative)}` does not fit `{show(_state, pending._type)}`"
          report(
            mut _state,
            pending.position,
            message,
          )
        },
        None => (),
      },
      _ => (),
    }
  }
  for slot in _state.slots {
    default_literals(mut _state, slot)
  }
  for obligation in _state.obligations {
    if !meets(
      _state,
      _state.solver,
      obligation._type,
      obligation.bound,
      0,
    ) {
      wanted := match obligation.bound {
        world.TraitBound { _trait: implemented, .. } => _state.world.names.get(implemented) or "?",
        world.RecordBound { _type: declared } => show(_state, declared),
      }
      message_2 := f"`{obligation.callee}` needs a type that meets `{wanted}`, and `{show(_state, obligation._type)}` does not"
      report(
        mut _state,
        obligation.position,
        message_2,
      )
    }
  }
  mut _state.obligations = []
  mut _state.literals = []
  mut place := 0
  for deferred in _state.deferred {
    if place >= len(_state.targets) {
      operand := settled(_state.solver, deferred.operand)
      mut found: Option[SettledTarget] = None
      if !has_variable(operand) {
        mut operands: List[Type] = []
        mut count := 0
        while count < deferred.operands {
          mut operands.push(operand)
          count += 1
        }
        choices := impls_taking(_state, deferred.method, operand, operands)
        if len(choices) == 1 {
          for choice in choices {
            found = Some(SettledTarget {
              definition: choice.definition,
              parameters: choice.parameters,
            })
          }
        } else if len(choices) == 0
          && deferred.method._trait == _state.core.equal._trait {
          found = Some(SettledTarget {
            definition: deferred.method.method,
            parameters: parameter_keys(_state, deferred.method.method),
          })
        } else {
          message_3 := f"no one impl of `{_state.world.names.get(deferred.method._trait) or "?"}` takes `{show(_state, operand)}`"
          report(
            mut _state,
            deferred.position,
            message_3,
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
    found := settled(_state.solver, slot)
    if index >= _state.slots_checked && has_variable(found) && !unknown {
      unknown = true
      position_2 := get(_state.slot_positions, index) or 0
      report(
        mut _state,
        position_2,
        "write the type here: it could not be inferred",
      )
    }
    mut slots.push(found)
    index += 1
  }
  mut _state.slots_checked = len(slots)
  slots
}

/// Gives each literal's type still to be found inside a type the type a
/// literal has with no expected type: `Int` for an integer, `Real` for a
/// decimal (SPEC.md 6.4).
fn default_literals(mut _state: State, _declared: Type) {
  match resolve(_state.solver, _declared) {
    TypeNamed { arguments, .. } => {
      for argument in arguments {
        default_literals(mut _state, argument)
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        default_literals(mut _state, field._type)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        default_literals(mut _state, element)
      }
    },
    TypeSum { members } => {
      for member in members {
        default_literals(mut _state, member)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        default_literals(mut _state, parameter._type)
      }
      default_literals(mut _state, result)
    },
    TypeRefined { base, .. } => default_literals(mut _state, base),
    TypeGeneric { .. } => (),
    TypeVariable { index } => if get(_state.solver.integer, index) or false {
      right := named(_state.core.int)
      _ := unify(
        mut _state,
        TypeVariable { index },
        right,
      )
    } else if get(_state.solver.decimal, index) or false {
      right_2 := named(_state.core.real)
      _ := unify(
        mut _state,
        TypeVariable { index },
        right_2,
      )
    },
  }
}

fn unify(mut _state: State, _left: Type, _right: Type) -> Bool {
  mut trial := _state.solver
  if types.unify(mut trial, _state.world, _state.core, _left, _right) {
    mut _state.solver = trial
    true
  } else {
    false
  }
}

fn named(_key: Key) -> Type {
  TypeNamed { key: _key, arguments: [] }
}

fn top(_state: State, _declared: Type) -> Type {
  head(_state.solver, _state.world, _declared)
}

/// Whether a literal, negated or not, is a value of a machine integer type
/// (SPEC.md 6.4).
pub fn literal_fits(
  _integer: IntegerType,
  _value: LiteralNumber,
  _negative: Bool,
) -> Bool {
  match _value {
    Small(number) => if _integer.signed {
      if _negative {
        number <= two_to(_integer.width - 1)
      } else {
        number < two_to(_integer.width - 1)
      }
    } else if _negative {
      number == 0
    } else {
      number < two_to(_integer.width)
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

fn literal_text(_value: LiteralNumber, _negative: Bool) -> String {
  sign := if _negative {
    "-"
  } else {
    ""
  }
  match _value {
    Small(number) => f"{sign}{number}",
    Large(_) => f"{sign}(a number of 2^64 or more)",
  }
}

/// Whether a type meets a bound, as far as is known: a type parameter by its
/// own bounds, a type by an impl, and every type but a function for the
/// traits with a structural impl. A type not found yet is taken to meet it.
fn meets(
  _state: State,
  _solver: Solver,
  _declared: Type,
  _bound: world.Bound,
  _depth: Int,
) -> Bool {
  subject := head(_solver, _state.world, _declared)
  match _bound {
    world.RecordBound { _type: wanted } => {
      mut trial := _solver
      types.fits(
        mut trial,
        _state.world,
        _state.core,
        subject,
        wanted,
      )
    },
    world.TraitBound { _trait: implemented, .. } => match subject {
      TypeVariable { .. } => true,
      TypeGeneric { index } => any(
        bound_traits(_state, index),
        through -> through._trait == implemented,
      ),
      TypeFunction { .. } => false,
      _ => {
        if implemented == _state.core.equal._trait
          || implemented == _state.core.display_text._trait
          || implemented == _state.core.debug_text._trait
          || implemented == _state.core.hash._trait {
          return true
        }
        match subject {
          TypeNamed { key, .. } => if any(
            trait_chain(_state, key),
            above -> above == implemented,
          ) {
            return true
          },
          _ => (),
        }
        for place in _state.world.impls_of.get(implemented) or [] {
          match get(_state.world.impls, place) {
            Some(implementation) => {
              mut trial := _solver
              instantiation := fresh_in(mut trial, implementation.generics)
              if targets(
                  mut trial,
                  _state,
                  subject,
                  substitute(implementation.target, instantiation),
                )
                && (_depth > 2
                  || bounds_met(
                    _state,
                    trial,
                    implementation.bounds,
                    instantiation,
                    _depth + 1,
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

fn fits(mut _state: State, _actual: Type, _expected: Type) -> Bool {
  mut trial := _state.solver
  if types.fits(mut trial, _state.world, _state.core, _actual, _expected) {
    mut _state.solver = trial
    true
  } else {
    if trial.cyclic {
      mut _state.solver.cyclic = true
    }
    false
  }
}

/// The traits the type parameter at `index` is known to implement: those its
/// bounds name, and those above them.
fn bound_traits(_state: State, _index: Int) -> List[BoundTrait] {
  mut found: List[BoundTrait] = []
  match get(_state.generics, _index) {
    Some(generic) => {
      for bound in generic.bounds {
        match bound {
          world.TraitBound { _trait: implemented, arguments } => {
            for trait_key in trait_chain(_state, implemented) {
              if !any(
                found,
                earlier -> earlier._trait == trait_key,
              ) {
                mut found.push(
                  BoundTrait {
                    _trait: trait_key,
                    arguments: if trait_key == implemented {
                      arguments
                    } else {
                      []
                    },
                    direct: trait_key == implemented,
                  },
                )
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
fn trait_chain(_state: State, _start: Key) -> List[Key] {
  mut chain: List[Key] = [_start]
  mut place := 0
  while place < len(chain) {
    match get(chain, place) {
      Some(current) => match _state.world.traits.get(current) {
        Some(info) => {
          for parent in info.supertraits {
            if !contains(chain, parent) {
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

fn fresh_in(mut _solver: Solver, _count: Int) -> List[Type] {
  mut made: List[Type] = []
  mut index := 0
  while index < _count {
    mut made.push(types.fresh(mut _solver, false))
    index += 1
  }
  made
}

/// Whether a value of type `receiver` is one of the impl's target type,
/// giving the impl's type parameters their types.
fn targets(
  mut _solver: Solver,
  _state: State,
  _receiver: Type,
  _target: Type,
) -> Bool {
  mut trial := _solver
  if types.unify(mut trial, _state.world, _state.core, _receiver, _target) {
    _solver = trial
    return true
  }
  wide := as_sum(_state.world, head(_solver, _state.world, _receiver))
  if types.unify(mut _solver, _state.world, _state.core, wide, _target) {
    true
  } else {
    false
  }
}

/// Whether each type argument meets the bounds of its type parameter.
fn bounds_met(
  _state: State,
  _solver: Solver,
  _bounds: List[List[world.Bound]],
  _instantiation: List[Type],
  _depth: Int,
) -> Bool {
  mut index := 0
  for of_parameter in _bounds {
    match get(_instantiation, index) {
      Some(argument) => {
        for bound in of_parameter {
          if !meets(_state, _solver, argument, bound, _depth) {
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
  _state: State,
  _method: OperatorMethod,
  _target: Type,
  _operands: List[Type],
) -> List[ImplChoice] {
  mut found: List[ImplChoice] = []
  name := match _state.world.functions.get(_method.method) {
    Some(info) => info.name,
    None => return found,
  }
  for place in _state.world.impls_of.get(_method._trait) or [] {
    match get(_state.world.impls, place) {
      Some(implementation) => match method_named(implementation.methods, name) {
        Some(own_method) => match _state.world.functions.get(own_method) {
          Some(info) => {
            mut solver := _state.solver
            instantiation := fresh_in(mut solver, info.generics)
            mut taken := targets(
                mut solver,
                _state,
                _target,
                substitute(implementation.target, instantiation),
              )
              && len(info.parameters) == len(_operands)
            mut keys: List[Key] = []
            mut index := 0
            for parameter in info.parameters {
              mut keys.push(parameter.key)
              if taken {
                operand := get(_operands, index) or _target
                taken = types.fits(
                  mut solver,
                  _state.world,
                  _state.core,
                  operand,
                  substitute(parameter._type, instantiation),
                )
              }
              index += 1
            }
            if !taken
              && len(info.parameters) == len(_operands)
              && len(_operands) > 1 {
              solver = _state.solver
              backwards := fresh_in(mut solver, info.generics)
              mut operand_place := len(_operands) - 1
              mut fitted := true
              while operand_place >= 0 {
                wanted := if operand_place == 0 && info.has_self {
                  Some(substitute(implementation.target, backwards))
                } else {
                  match get(info.parameters, operand_place) {
                    Some(parameter) => Some(substitute(parameter._type, backwards)),
                    None => None,
                  }
                }
                match wanted {
                  Some(declared_wanted) => if fitted {
                    fitted = types.fits(
                      mut solver,
                      _state.world,
                      _state.core,
                      get(_operands, operand_place) or _target,
                      declared_wanted,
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
                  _state,
                  solver,
                  implementation.bounds,
                  backwards,
                  0,
                ) {
                mut found.push(
                  ImplChoice {
                    definition: own_method,
                    parameters: keys,
                    result: substitute(info.result, backwards),
                    solver,
                  },
                )
              }
            }
            if taken
              && bounds_met(
                _state,
                solver,
                implementation.bounds,
                instantiation,
                0,
              ) {
              mut found.push(
                ImplChoice {
                  definition: own_method,
                  parameters: keys,
                  result: substitute(info.result, instantiation),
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

fn method_named(_methods: List[world.MethodName], _name: String) -> Option[Key] {
  for method in _methods {
    if method.name == _name {
      return method.key
    }
  }
  None
}

fn parameter_keys(_state: State, _method: Key) -> List[Key] {
  mut keys: List[Key] = []
  match _state.world.functions.get(_method) {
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
pub fn close_unknowns(mut _state: State, _declared: Type) {
  match resolve(_state.solver, _declared) {
    TypeNamed { arguments, .. } => {
      for argument in arguments {
        close_unknowns(mut _state, argument)
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        close_unknowns(mut _state, field._type)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        close_unknowns(mut _state, element)
      }
    },
    TypeSum { members } => {
      for member in members {
        close_unknowns(mut _state, member)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        close_unknowns(mut _state, parameter._type)
      }
      close_unknowns(mut _state, result)
    },
    TypeRefined { base, .. } => close_unknowns(mut _state, base),
    TypeGeneric { .. } => (),
    TypeVariable { index } => {
      right := never(_state)
      _ := unify(mut _state, TypeVariable { index }, right)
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
fn failed(mut _state: State, _position: Int) -> Typed {
  declared_value := never(_state)
  Typed {
    expression: make(mut _state, _position, declared_value, Hole { choices: [] }),
    _type: never(_state),
  }
}

/// Reports a problem and gives what stands for the refused expression.
fn refuse(mut _state: State, _position: Int, _message: String) -> Typed {
  report(mut _state, _position, _message)
  failed(mut _state, _position)
}

fn fresh_types(mut _state: State, _count: Int) -> List[Type] {
  mut made: List[Type] = []
  mut index := 0
  while index < _count {
    mut made.push(variable(mut _state))
    index += 1
  }
  made
}

fn is_never(_state: State, _declared: Type) -> Bool {
  match top(_state, _declared) {
    TypeNamed { key, .. } => key == _state.core.never,
    _ => false,
  }
}

/// Whether a type is a literal's still to be found.
fn is_open_literal(_state: State, _declared: Type) -> Bool {
  match resolve(_state.solver, _declared) {
    TypeVariable { index } => (get(_state.solver.integer, index) or false)
      || get(_state.solver.decimal, index) or false,
    _ => false,
  }
}

/// A type without its refinement, when it is one: what a binding with no
/// written type takes (SPEC.md 6.4).
fn unrefined_type(_state: State, _declared: Type) -> Type {
  plain := top(_state, _declared)
  match resolve(_state.solver, _declared) {
    TypeRefined { .. } => plain,
    TypeNamed { .. } => if plain == resolve(_state.solver, _declared) {
      _declared
    } else {
      plain
    },
    _ => _declared,
  }
}

/// An integer literal: of the type its place expects when that is a machine
/// integer, which it must fit; else of a type found later.
fn literal(
  mut _state: State,
  _position: Int,
  _value: LiteralNumber,
  _negative: Bool,
  _expected: Option[Type],
) -> Typed {
  mut declared: Option[Type] = None
  match _expected {
    Some(wanted) => match top(_state, wanted) {
      TypeNamed { key, .. } => match integer_type(_state.core, key) {
        Some(integer) => {
          if !literal_fits(integer, _value, _negative) {
            message := f"`{literal_text(_value, _negative)}` does not fit `{show(_state, wanted)}`"
            report(
              mut _state,
              _position,
              message,
            )
          }
          declared = top(_state, wanted)
        },
        None => if key == _state.core.int {
          declared = top(_state, wanted)
        },
      },
      _ => (),
    },
    None => (),
  }
  given := declared or {
    open := types.fresh(mut _state.solver, true)
    mut _state.literals.push(
      PendingLiteral { position: _position, _type: open, value: _value, negative: _negative },
    )
    open
  }
  Typed {
    expression: make(mut _state, _position, given, Integer { value: _value }),
    _type: given,
  }
}

/// The key a written type name refers to, with what it is.
fn type_entry(mut _state: State, _written: WrittenExpression) -> Option[Entry] {
  match _written.form {
    WrittenName { name } => find_global(mut _state, name),
    WrittenMember { base, name } => match module_of(mut _state, base) {
      Some(module) => find_in_module(mut _state, _written.position, module, name),
      None => None,
    },
    WrittenCore { item } => core_entry(_state, item),
    _ => None,
  }
}

fn written(_position: Int, _form: WrittenExpressionForm) -> WrittenExpression {
  WrittenExpression { position: _position, annotation: None, form: _form }
}

/// The module an expression before a `.` names: an import's module name, a
/// module of core, `core.name`, or a module below one of these. None when it
/// is a value. The module is noted as reached, with where it was written.
fn module_of(
  mut _state: State,
  _written: WrittenExpression,
) -> Option[ModulePath] {
  found := written_module(mut _state, _written)?
  mut _state.module_scope.reached.push((found, _written.position))
  found
}

fn written_module(
  mut _state: State,
  _written: WrittenExpression,
) -> Option[ModulePath] {
  match _written.form {
    WrittenName { name } => {
      if find_local(_state, name) is Some(_) {
        return None
      }
      find_module(mut _state, name)
    },
    WrittenMember { base, name } => {
      match written_module(mut _state, base) {
        Some(outer) => {
          below := ModulePath {
            package: outer.package,
            path: outer.path + [name],
          }
          return if world.module_or_prefix(_state.world.modules, below) {
            below
          } else {
            None
          }
        },
        None => (),
      }
      match base.form {
        WrittenName { name: package } => {
          if find_local(_state, package) is Some(_) {
            return None
          }
          path := ModulePath { package, path: [name] }
          if world.module_or_prefix(_state.world.modules, path)
            && (package == "core"
              || package == _state.module_scope.path.package) {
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

fn core_entry(_state: State, _item: CoreItem) -> Entry {
  match _item {
    CoreOk => Entry { key: _state.core.ok, public: true, kind: MemberEntry },
    CoreErr => Entry { key: _state.core.err, public: true, kind: MemberEntry },
    CoreSome => Entry { key: _state.core.some, public: true, kind: MemberEntry },
    CoreNone => Entry { key: _state.core.none, public: true, kind: MemberEntry },
    CoreTrue => Entry {
      key: _state.core.true_atom,
      public: true,
      kind: MemberEntry,
    },
    CoreFalse => Entry {
      key: _state.core.false_atom,
      public: true,
      kind: MemberEntry,
    },
    CoreConcat => Entry {
      key: _state.core.concat,
      public: true,
      kind: FunctionEntry,
    },
    CoreDisplayText => Entry {
      key: _state.core.display_text.method,
      public: true,
      kind: FunctionEntry,
    },
    CoreDict => Entry {
      key: _state.core.dict_function,
      public: true,
      kind: FunctionEntry,
    },
    CoreSet => Entry {
      key: _state.core.set_function,
      public: true,
      kind: FunctionEntry,
    },
    CoreOption => Entry { key: _state.core.option, public: true, kind: TypeEntry },
    CoreList => Entry { key: _state.core.list, public: true, kind: TypeEntry },
    CoreResult => Entry { key: _state.core.result, public: true, kind: TypeEntry },
  }
}

fn generics_of(_state: State, _key: Key) -> Int {
  match _state.world.types.get(_key) {
    Some(info) => info.generics,
    None => match _state.world.members.get(_key) {
      Some(member) => member.generics,
      None => 0,
    },
  }
}

/// A written type as the node the stored tree holds, and the type it stands
/// for.
pub fn type_node(mut _state: State, _written: WrittenExpression) -> Typed {
  position := _written.position
  kind := type_of_types(_state)
  match _written.form {
    WrittenName { name } => {
      mut index := 0
      for generic in _state.generics {
        if generic.name == name {
          form := if generic.binder >= 0 && generic.binder < 4294967296 {
            Local { binder: generic.binder }
          } else {
            Hole { choices: [] }
          }
          return Typed {
            expression: make(mut _state, position, kind, form),
            _type: TypeGeneric { index },
          }
        }
        index += 1
      }
      named_type(mut _state, _written, [])
    },
    WrittenMember { .. } => named_type(mut _state, _written, []),
    WrittenCore { .. } => named_type(mut _state, _written, []),
    WrittenBracket { base, items } => named_type(mut _state, base, items),
    WrittenSelfType => match _state.self_type {
      Some(declared) => Typed {
        expression: make(mut _state, position, kind, SelfType),
        _type: declared,
      },
      None => refuse(
        mut _state,
        position,
        "`Self` is written only in a trait or an impl",
      ),
    },
    WrittenTupleType { elements } => {
      mut nodes: List[Expression] = []
      mut declared: List[Type] = []
      for element in elements {
        typed := type_node(mut _state, element)
        mut nodes.push(typed.expression)
        mut declared.push(typed._type)
      }
      Typed {
        expression: make(
          mut _state,
          position,
          kind,
          TupleType { elements: nodes },
        ),
        _type: TypeTuple { elements: declared },
      }
    },
    WrittenRecordType { fields, open } => {
      mut ordered := fields
      mut sorted_fields: List[WrittenField] = []
      for field in ordered {
        mut place := 0
        for earlier in sorted_fields {
          if compare(earlier.name, field.name) < 0 {
            place += 1
          }
        }
        mut sorted_fields.insert(place, field)
      }
      mut nodes: List[Field] = []
      mut declared: List[RecordField] = []
      for field in sorted_fields {
        if any(declared, earlier -> earlier.name == field.name) {
          report(
            mut _state,
            field.position,
            f"the field `{field.name}` is written twice",
          )
        }
        require_snake_case(
          mut _state,
          field.position,
          "a field",
          field.name,
        )
        typed := type_node(mut _state, field._type)
        if field.default is Some(_) {
          not_built(
            mut _state,
            field.position,
            "a default in a structural record type",
          )
        }
        id := structural_id(field.name)
        remember_structural(
          mut _state,
          field.position,
          id,
          field.name,
        )
        mut nodes.push(
          Field {
            id,
            public: true,
            _type: typed.expression,
            default: None,
          },
        )
        _ := count_node(mut _state)
        mut declared.push(
          RecordField { name: field.name, _type: typed._type },
        )
      }
      Typed { expression: make(
        mut _state,
        position,
        kind,
        RecordType { fields: nodes, open },
      ), _type: TypeRecord { fields: declared, open } }
    },
    WrittenSumType { members, shared } => {
      if len(shared) > 0 {
        report(
          mut _state,
          position,
          "shared fields are written only in a type definition",
        )
      }
      mut nodes: List[Expression] = []
      mut declared: List[Type] = []
      for member in members {
        typed := match member.form {
          WrittenDeclared { name, payload, .. } => if payload is Some(_) {
            refuse(
              mut _state,
              member.position,
              f"`{name}` is declared here: a sum declares its members only in a type definition",
            )
          } else {
            type_node(mut _state, WrittenExpression {
              position: member.position,
              annotation: None,
              form: WrittenName { name },
            })
          },
          _ => type_node(mut _state, member),
        }
        match typed._type {
          TypeGeneric { .. } => report(
            mut _state,
            member.position,
            "a type parameter in a sum is wrapped: write a member that holds it, `Replace(T)`",
          ),
          _ => (),
        }
        mut nodes.push(typed.expression)
        if !contains(declared, typed._type) {
          mut declared.push(typed._type)
        }
      }
      Typed {
        expression: make(mut _state, position, kind, SumType { members: nodes }),
        _type: TypeSum { members: declared },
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
        typed := match parameter._type {
          Some(written_type) => type_node(mut _state, written_type),
          None => refuse(
            mut _state,
            parameter.position,
            "a function type's parameter has a type",
          ),
        }
        id := structural_id(name)
        remember_structural(mut _state, parameter.position, id, name)
        if parameter.mode == AtComptime {
          not_built(
            mut _state,
            parameter.position,
            "a `comptime` parameter",
          )
        }
        mut nodes.push(
          Parameter {
            id,
            _type: typed.expression,
            mode: parameter.mode,
            default: None,
          },
        )
        _ := count_node(mut _state)
        mut declared.push(
          FunctionParameter {
            name,
            _type: typed._type,
            mode: parameter.mode,
          },
        )
        place += 1
      }
      typed_result := type_node(mut _state, result)
      Typed {
        expression: make(mut _state, position, kind, FunctionType {
          parameters: nodes,
          result: typed_result.expression,
        }),
        _type: TypeFunction {
          parameters: declared,
          result: typed_result._type,
        },
      }
    },
    WrittenRefinement { base, predicate } => {
      typed := type_node(mut _state, base)
      if !_state.expressions {
        return typed
      }
      saved := _state.it_type
      mut _state.it_type = Some(typed._type)
      mark := len(_state.locals)
      expected := boolean(_state)
      condition := check(mut _state, predicate, expected)
      leave_scope(mut _state, mark)
      mut _state.it_type = saved
      source := make(
        mut _state,
        position,
        kind,
        Refinement { base: typed.expression, predicate: condition },
      )
      Typed {
        expression: source,
        _type: TypeRefined { base: typed._type, source },
      }
    },
    _ => refuse(
      mut _state,
      position,
      "a type is expected here (type functions and value arguments are not built yet)",
    ),
  }
}

/// A type written by name, with its type arguments.
fn named_type(
  mut _state: State,
  _written: WrittenExpression,
  _items: List[WrittenExpression],
) -> Typed {
  position := _written.position
  kind := type_of_types(_state)
  entry := type_entry(mut _state, _written) or {
    match _written.form {
      WrittenName { name } => report(mut _state, position, f"no type `{name}` is in scope"),
      WrittenMember { name, .. } => report(
        mut _state,
        position,
        f"no type `{name}` is in that module",
      ),
      _ => report(mut _state, position, "a type is expected here"),
    }
    return failed(mut _state, position)
  }
  match entry.kind {
    TypeEntry => (),
    MemberEntry => (),
    TraitEntry => match trait_value_problem(_state, entry.key) {
      Some(reason) => report(mut _state, position, reason),
      None => (),
    },
    _ => {
      report(
        mut _state,
        position,
        "this names a value where a type is expected",
      )
      return failed(mut _state, position)
    },
  }
  wanted := match _state.world.traits.get(entry.key) {
    Some(trait_info) => if len(_items) == 0 {
      0
    } else {
      trait_info.generics - 1
    },
    None => generics_of(_state, entry.key),
  }
  if len(_items) != wanted {
    message := f"`{_state.world.names.get(entry.key) or "?"}` takes {wanted} type arguments, and {len(_items)} are written"
    report(
      mut _state,
      position,
      message,
    )
  }
  generic := make(mut _state, position, kind, Global { key: entry.key })
  if len(_items) == 0 {
    return Typed {
      expression: generic,
      _type: TypeNamed { key: entry.key, arguments: [] },
    }
  }
  mut nodes: List[Expression] = []
  mut arguments: List[Type] = []
  for item in _items {
    typed := type_node(mut _state, item)
    mut nodes.push(typed.expression)
    mut arguments.push(typed._type)
  }
  match _state.world.types.get(entry.key) {
    Some(info) => {
      mut place := 0
      for of_parameter in info.bounds {
        match get(arguments, place) {
          Some(argument) => {
            for bound in of_parameter {
              mut _state.obligations.push(
                Obligation {
                  position,
                  _type: argument,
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
  Typed { expression: make(
    mut _state,
    position,
    kind,
    TypeApplication { generic, arguments: nodes },
  ), _type: TypeNamed { key: entry.key, arguments } }
}

/// Why a trait can't be used as a type: one of its methods has type
/// parameters of its own, or mentions `Self` other than as its receiver
/// (SPEC.md 6.6). None when it can.
fn trait_value_problem(_state: State, _key: Key) -> Option[String] {
  info := _state.world.traits.get(_key)?
  for method in info.methods {
    match _state.world.functions.get(method.key) {
      Some(method_info) => {
        if method_info.generics > info.generics {
          return f"`{info.name}` can't be used as a type: its method `{method.name}` has type parameters of its own"
        }
        mut place := 0
        for parameter in method_info.parameters {
          if (place > 0 || !method_info.has_self)
            && mentions_self(parameter._type) {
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
    TypeNamed { arguments, .. } => any(arguments, argument -> mentions_self(argument)),
    TypeRecord { fields, .. } => any(fields, field -> mentions_self(field._type)),
    TypeTuple { elements } => any(elements, element -> mentions_self(element)),
    TypeSum { members } => any(members, member -> mentions_self(member)),
    TypeFunction { parameters, result } => any(parameters, parameter -> mentions_self(parameter._type))
      || mentions_self(result),
    TypeRefined { base, .. } => mentions_self(base),
    TypeGeneric { index } => index == 0,
    TypeVariable { .. } => false,
  }
}

/// Records the name a structural field's or a function type's parameter's id
/// stands for.
fn remember_structural(mut _state: State, _position: Int, _id: Id, _name: String) {
  match _state.names.get(_id) {
    Some(known) => if known != _name {
      report(
        mut _state,
        _position,
        f"`{_name}` and `{known}` get the same structural id: rename one",
      )
    },
    None => mut _state.names.insert(_id, _name),
  }
}

/// Checks an expression against the type its place expects, putting in the
/// constructor the types decide (SPEC.md 6.4, R2 and R3).
pub fn check(
  mut _state: State,
  _written: WrittenExpression,
  _expected: Type,
) -> Expression {
  typed := infer(mut _state, _written, _expected)
  coerce(mut _state, typed, _expected, _written.position)
}

/// The expression and type of a written expression. `expected` is the type
/// its place expects, when one is known: literals, lambdas, lists, records
/// and constructors take it, and the branches of an `if`, a `match` and a
/// block are checked against it. The result is not yet checked against it:
/// `check` does that.
pub fn infer(
  mut _state: State,
  _written: WrittenExpression,
  _expected: Option[Type],
) -> Typed {
  match _written.annotation {
    Some(annotation) => {
      declared := annotation_type(mut _state, annotation)
      typed := infer_form(mut _state, _written, declared)
      Typed {
        expression: coerce(mut _state, typed, declared, _written.position),
        _type: declared,
      }
    },
    None => infer_form(mut _state, _written, _expected),
  }
}

/// The type a written type stands for, where the stored tree holds no node
/// for it: a binding's or an expression's annotation.
pub fn annotation_type(mut _state: State, _written: WrittenExpression) -> Type {
  saved_node := _state.next_node
  saved_scratch := _state.scratch
  mut _state.scratch = true
  typed := type_node(mut _state, _written)
  mut _state.scratch = saved_scratch
  mut _state.next_node = saved_node
  typed._type
}

fn infer_form(
  mut _state: State,
  _written: WrittenExpression,
  _expected: Option[Type],
) -> Typed {
  position := _written.position
  match _written.form {
    WrittenInteger { value } => literal(mut _state, position, value, false, _expected),
    WrittenDecimal { digits, exponent } => {
      mut declared: Option[Type] = None
      match _expected {
        Some(wanted) => match top(_state, wanted) {
          TypeNamed { key, .. } => if key == _state.core.real || contains(_state.core.floats, key) {
            declared = Some(top(_state, wanted))
          },
          _ => (),
        },
        None => (),
      }
      given := declared or types.fresh_decimal(mut _state.solver)
      Typed {
        expression: make(
          mut _state,
          position,
          given,
          Decimal { digits, exponent },
        ),
        _type: given,
      }
    },
    WrittenText { value } => {
      declared := named(_state.core.string)
      Typed {
        expression: make(mut _state, position, declared, Text { value }),
        _type: declared,
      }
    },
    WrittenName { name } => {
      match find_local(_state, name) {
        Some(binding) => return local_value(mut _state, position, binding),
        None => (),
      }
      if name == "self" && _state.self_as_it {
        match _state.it_type {
          Some(declared) => return Typed {
            expression: make(mut _state, position, declared, tree.SelfValue),
            _type: declared,
          },
          None => (),
        }
      }
      mut place := 0
      for result_name in _state.result_names {
        if result_name == name {
          match _state.it_type {
            Some(whole) => {
              it_node := make(mut _state, position, whole, It)
              return tuple_element(
                mut _state,
                position,
                Typed { expression: it_node, _type: whole },
                place,
              )
            },
            None => (),
          }
        }
        place += 1
      }
      match find_global(mut _state, name) {
        Some(entry) => global_value(mut _state, position, entry, _expected),
        None => match bound_law(_state, name, None) {
          Some(stated) => law_value(mut _state, position, stated),
          None => refuse(mut _state, position, f"no `{name}` is in scope"),
        },
      }
    },
    WrittenSelfType => refuse(
      mut _state,
      position,
      "`Self` names a type where a value is expected",
    ),
    WrittenIt => match _state.it_type {
      Some(declared) => Typed {
        expression: make(mut _state, position, declared, It),
        _type: declared,
      },
      None => refuse(
        mut _state,
        position,
        "`it` is written in a refinement, an `ensures` or a `where` arm",
      ),
    },
    WrittenMember { base, name } => member_value(mut _state, position, base, name, _expected),
    WrittenApply { function, arguments } => match lending(position, function, arguments) {
      Some(lent) => infer(mut _state, lent, _expected),
      None => apply(
        mut _state,
        position,
        function,
        arguments,
        Unmarked,
        _expected,
      ),
    },
    WrittenBracket { base, items } => {
      subject := infer(mut _state, base, None)
      key := index_key(mut _state, position, items)
      method := _state.core.index_at
      operator_call(
        mut _state,
        position,
        method,
        [subject, key],
      )
    },
    WrittenOperator { operator, operands } => operation(mut _state, position, operator, operands, _expected),
    WrittenCore { item } => {
      entry_2 := core_entry(_state, item)
      global_value(
      mut _state,
      position,
      entry_2,
      _expected,
    )
    },
    WrittenMarked { mark, value } => match value.form {
      WrittenApply { function, arguments } => {
        if mark == MarkedMove {
          return moved_value(mut _state, position, value, _expected)
        }
        apply(
          mut _state,
          value.position,
          function,
          arguments,
          mark,
          _expected,
        )
      },
      _ => {
        if mark == MarkedMove {
          return moved_value(mut _state, position, value, _expected)
        }
        refuse(
          mut _state,
          position,
          "a `mut` mark stands before a call that changes its receiver, or before an argument",
        )
      },
    },
    WrittenLambda { parameters, body } => lambda(mut _state, position, parameters, body, _expected),
    WrittenRecord { named: record_name, fields } => record(mut _state, position, record_name, fields, _expected),
    WrittenTuple { elements } => {
      wanted: List[Type] = match _expected {
        Some(whole) => match top(_state, whole) {
          TypeTuple { elements: known } => if len(known) == len(elements) {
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
        match get(wanted, len(nodes)) {
          Some(element_type) => {
            mut nodes.push(check(mut _state, element, element_type))
            mut declared.push(element_type)
          },
          None => {
            typed := infer(mut _state, element, None)
            mut nodes.push(typed.expression)
            mut declared.push(typed._type)
          },
        }
      }
      whole := TypeTuple { elements: declared }
      Typed {
        expression: make(mut _state, position, whole, Tuple { elements: nodes }),
        _type: whole,
      }
    },
    WrittenList { elements } => {
      mut element_type: Option[Type] = None
      match _expected {
        Some(whole) => match top(_state, whole) {
          TypeNamed { key, arguments } => if key == _state.core.list {
            element_type = get(arguments, 0)
          },
          _ => (),
        },
        None => (),
      }
      mut nodes: List[Expression] = []
      item := match element_type {
        Some(known) => {
          for element in elements {
            mut nodes.push(check(mut _state, element, known))
          }
          known
        },
        None => {
          mut shared: Option[Type] = None
          for element in elements {
            typed := infer(mut _state, element, None)
            mut nodes.push(typed.expression)
            shared = match shared {
              Some(earlier) => branch_type(
                mut _state,
                element.position,
                earlier,
                typed._type,
              ),
              None => typed._type,
            }
          }
          shared or variable(mut _state)
        },
      }
      whole := TypeNamed { key: _state.core.list, arguments: [item] }
      Typed { expression: make(
        mut _state,
        position,
        whole,
        ListLiteral { elements: nodes },
      ), _type: whole }
    },
    WrittenTupleElement { tuple, index } => {
      whole := infer(mut _state, tuple, None)
      tuple_element(mut _state, position, whole, index)
    },
    WrittenBlock { statements, result } => block(mut _state, position, statements, result, _expected),
    WrittenIf { condition, then, otherwise } => conditional(
      mut _state,
      position,
      condition,
      then,
      otherwise,
      _expected,
    ),
    WrittenMatch { subject, name, arms } => {
      match rest_of_errors(_written) {
        Some(rewritten) => {
          mut trial := _state
          mut trial.uncovered = []
          _ := matching(
            mut trial,
            position,
            subject,
            name,
            arms,
            _expected,
          )
          if contains(trial.uncovered, position) {
            return match rewritten.form {
              WrittenMatch { subject: new_subject, name: new_name, arms: new_arms } => matching(
                mut _state,
                position,
                new_subject,
                new_name,
                new_arms,
                _expected,
              ),
              _ => matching(
                mut _state,
                position,
                subject,
                name,
                arms,
                _expected,
              ),
            }
          }
        },
        None => (),
      }
      matching(mut _state, position, subject, name, arms, _expected)
    },
    WrittenReturn { value } => {
      wanted := _state.result or {
        report(
          mut _state,
          position,
          "`return` is written in a function's body (inside a lambda it is not built yet)",
        )
        never(_state)
      }
      if _state.arenas >= 2 {
        not_built(mut _state, position, "a `return` that crosses two arenas at once")
      }
      match value {
        Some(given) => frozen_stays(mut _state, given, "be returned"),
        None => (),
      }
      duties_at_return(mut _state, position, value)
      returned := match value {
        Some(given) => check(mut _state, given, wanted),
        None => {
          empty := Typed {
            expression: make(
              mut _state,
              position,
              unit(),
              Tuple { elements: [] },
            ),
            _type: unit(),
          }
          coerce(mut _state, empty, wanted, position)
        },
      }
      declared_value := never(_state)
      Typed { expression: make(
        mut _state,
        position,
        declared_value,
        Return { value: returned },
      ), _type: never(_state) }
    },
    WrittenBreak { loops } => {
      if loops > _state.loops {
        report(
          mut _state,
          position,
          "`break` leaves more loops than enclose it",
        )
      }
      form := if loops >= 0 {
        Break { loops }
      } else {
        Continue
      }
      declared_value_2 := never(_state)
      Typed {
        expression: make(mut _state, position, declared_value_2, form),
        _type: never(_state),
      }
    },
    WrittenContinue => {
      if _state.loops < 1 {
        report(
          mut _state,
          position,
          "`continue` is written in a loop",
        )
      }
      declared_value_3 := never(_state)
      Typed {
        expression: make(mut _state, position, declared_value_3, Continue),
        _type: never(_state),
      }
    },
    WrittenAnd { .. } => logic(mut _state, _written),
    WrittenOr { .. } => logic(mut _state, _written),
    WrittenImplies { .. } => logic(mut _state, _written),
    WrittenIff { .. } => logic(mut _state, _written),
    WrittenNot { .. } => logic(mut _state, _written),
    WrittenIs { .. } => logic(mut _state, _written),
    WrittenOld { value } => {
      typed := infer(mut _state, value, _expected)
      Typed { expression: make(
        mut _state,
        position,
        typed._type,
        Old { value: typed.expression },
      ), _type: typed._type }
    },
    WrittenHole { name } => {
      declared := _expected or variable(mut _state)
      index := _state.next_node
      hole := make(mut _state, position, declared, Hole { choices: [] })
      name_node(mut _state, index, name)
      Typed { expression: hole, _type: declared }
    },
    WrittenScope { body } => scope_block(mut _state, position, body, _expected),
    WrittenSpawn { _supervised, stack, on, task } => spawned(mut _state, position, _supervised, stack, on, task),
    WrittenAwait { tasks } => awaited(mut _state, position, tasks),
    WrittenSelect { arms } => selected(mut _state, position, arms, _expected),
    WrittenRace { arms } => raced(mut _state, position, arms, _expected),
    WrittenArena { body } => arena_block(mut _state, position, body, _expected),
    WrittenFrozen { value, name, body } => frozen_block(mut _state, position, value, name, body, _expected),
    WrittenMock { mocked, behaviour } => {
      if !_state.in_test {
        report(mut _state, position, "`mock` is written in a test")
      }
      typed := type_node(mut _state, mocked)
      if behaviour == tree.DoesNothing {
        mock_has_zeros(mut _state, position, typed._type)
      }
      if behaviour == tree.Ghost {
        has_ghost := match top(_state, typed._type) {
          TypeNamed { key, .. } => match _state.world.traits.get(key) {
            Some(trait_info) => len(trait_info.models) > 0,
            None => false,
          },
          _ => false,
        }
        if !has_ghost {
          message := f"`mock … with Ghost` simulates a trait's ghost state, and `{show(_state, typed._type)}` declares none"
          report(
            mut _state,
            position,
            message,
          )
        }
      }
      is_trait := match top(_state, typed._type) {
        TypeNamed { key, .. } => _state.world.traits.contains(key),
        _ => false,
      }
      if !is_trait && !is_never(_state, typed._type) {
        message_2 := f"`mock` makes a value of a trait, and `{show(_state, typed._type)}` is none"
        report(
          mut _state,
          position,
          message_2,
        )
      }
      Typed { expression: make(
        mut _state,
        position,
        typed._type,
        Mock { mocked: typed.expression, behaviour },
      ), _type: typed._type }
    },
    WrittenComptime { .. } => unbuilt(mut _state, position, "`comptime`"),
    WrittenRecordType { .. } => refuse(
      mut _state,
      position,
      "a type is written where a value is expected",
    ),
    WrittenTupleType { .. } => refuse(
      mut _state,
      position,
      "a type is written where a value is expected",
    ),
    WrittenSumType { .. } => refuse(
      mut _state,
      position,
      "a type is written where a value is expected",
    ),
    WrittenDeclared { .. } => refuse(
      mut _state,
      position,
      "a type is written where a value is expected",
    ),
    WrittenFunctionType { .. } => refuse(
      mut _state,
      position,
      "a type is written where a value is expected",
    ),
    WrittenRefinement { .. } => refuse(
      mut _state,
      position,
      "a type is written where a value is expected",
    ),
  }
}

/// A use of a local variable.
fn local_value(
  mut _state: State,
  _position: Int,
  _binding: LocalBinding,
) -> Typed {
  if _binding.capability
    && !contains(_state.used_capabilities, _binding.binder) {
    mut _state.used_capabilities.push(_binding.binder)
  }
  if _binding.capability && _binding.depth < _state.lambda_depth {
    report(
      mut _state,
      _position,
      f"a lambda can't capture the capability `{_binding.name}`: give the lambda a `cap` parameter",
    )
  }
  if _binding.task < _state.task_depth {
    captured_by_task(mut _state, _position, _binding)
  }
  if _binding.capability {
    capability_used(mut _state, _position, _binding)
  }
  used_linear(mut _state, _position, _binding)
  form := if _binding.binder >= 0 && _binding.binder < 4294967296 {
    Local { binder: _binding.binder }
  } else {
    Hole { choices: [] }
  }
  Typed {
    expression: make(mut _state, _position, _binding._type, form),
    _type: _binding._type,
  }
}

fn tuple_element(
  mut _state: State,
  _position: Int,
  _whole: Typed,
  _index: Int,
) -> Typed {
  match tuple_types(_state, _whole._type) {
    Some(elements) => match get(elements, _index) {
      Some(declared) => Typed { expression: make(
        mut _state,
        _position,
        declared,
        TupleElement { tuple: _whole.expression, index: _index },
      ), _type: declared },
      None => {
        message := f"`{show(_state, _whole._type)}` has no element {_index}"
        refuse(
        mut _state,
        _position,
        message,
      )
      },
    },
    None => {
      if is_never(_state, _whole._type) {
        return failed(mut _state, _position)
      }
      message_2 := f"`.{_index}` reads a tuple's element, and this is a `{show(_state, _whole._type)}`"
      refuse(
        mut _state,
        _position,
        message_2,
      )
    },
  }
}

/// The elements of a tuple type, nominal or not.
fn tuple_types(_state: State, _declared: Type) -> Option[List[Type]] {
  match top(_state, _declared) {
    TypeTuple { elements } => elements,
    TypeNamed { key, arguments } => match _state.world.types.get(key) {
      Some(info) => match info.shape {
        TupleShape { elements } => substitute_all(elements, arguments),
        _ => None,
      },
      None => match _state.world.members.get(key) {
        Some(member) => match member.payload {
          TuplePayload { elements } => substitute_all(elements, arguments),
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
  mut _state: State,
  _position: Int,
  _entry: Entry,
  _expected: Option[Type],
) -> Typed {
  key := _entry.key
  match _entry.kind {
    MemberEntry => match _state.world.members.get(key) {
      Some(member) => {
        arguments := member_arguments(mut _state, member, _expected)
        own := TypeNamed { key, arguments }
        declared := match member.payload {
          AtomPayload => own,
          WrapperPayload { inner } => TypeFunction { parameters: [FunctionParameter {
            name: "_0",
            _type: substitute(inner, arguments),
            mode: Plain,
          }], result: own },
          TuplePayload { elements } => {
            mut parameters: List[FunctionParameter] = []
            for element in elements {
              value := FunctionParameter {
                  name: f"_{len(parameters)}",
                  _type: substitute(element, arguments),
                  mode: Plain,
                }
              mut parameters.push(
                value,
              )
            }
            TypeFunction { parameters, result: own }
          },
          RecordPayload { fields } => {
            mut parameters: List[FunctionParameter] = []
            for field in fields {
              mut parameters.push(
                FunctionParameter {
                  name: field.name,
                  _type: substitute(field._type, arguments),
                  mode: Plain,
                },
              )
            }
            TypeFunction { parameters, result: own }
          },
        }
        Typed {
          expression: make(mut _state, _position, declared, Global { key }),
          _type: declared,
        }
      },
      None => refuse(mut _state, _position, "this member is not known"),
    },
    FunctionEntry => match _state.world.functions.get(key) {
      Some(info) => {
        declared := function_type(info, fresh_types(mut _state, info.generics))
        Typed {
          expression: make(mut _state, _position, declared, Global { key }),
          _type: declared,
        }
      },
      None => refuse(mut _state, _position, "this function is not known"),
    },
    ConstantEntry => match _state.world.constants.get(key) {
      Some(info) => Typed {
        expression: make(mut _state, _position, info._type, Global { key }),
        _type: info._type,
      },
      None => refuse(mut _state, _position, "this constant is not known"),
    },
    TypeEntry => refuse(
      mut _state,
      _position,
      "this names a type where a value is expected (types as values are not built yet)",
    ),
    TraitEntry => refuse(
      mut _state,
      _position,
      "this names a trait where a value is expected",
    ),
    TestEntry => refuse(mut _state, _position, "a test is not a value"),
    LawEntry => match _state.world.functions.get(key) {
      Some(info) => {
        declared := function_type(info, fresh_types(mut _state, info.generics))
        Typed {
          expression: make(mut _state, _position, declared, Global { key }),
          _type: declared,
        }
      },
      None => refuse(mut _state, _position, "this law is not known"),
    },
  }
}

/// The type arguments a member's value takes at a place: those of the
/// expected type when that is the member's sum or the member itself, else new
/// variables.
fn member_arguments(
  mut _state: State,
  _member: MemberInfo,
  _expected: Option[Type],
) -> List[Type] {
  match _expected {
    Some(wanted) => match top(_state, wanted) {
      TypeNamed { key, arguments } => if (key == _member.sum || key == _member.key)
        && len(arguments) == _member.generics {
        return arguments
      },
      _ => (),
    },
    None => (),
  }
  fresh_types(mut _state, _member.generics)
}

/// A function's type, its type parameters replaced by `arguments`.
fn function_type(_info: FunctionInfo, _arguments: List[Type]) -> Type {
  mut parameters: List[FunctionParameter] = []
  for parameter in _info.parameters {
    mut parameters.push(
      FunctionParameter {
        name: parameter.name,
        _type: substitute(parameter._type, _arguments),
        mode: parameter.mode,
      },
    )
  }
  TypeFunction {
    parameters,
    result: substitute(_info.result, _arguments),
  }
}

/// `base.name` as a value: a definition of a module, or a field.
fn member_value(
  mut _state: State,
  _position: Int,
  _base: WrittenExpression,
  _name: String,
  _expected: Option[Type],
) -> Typed {
  match module_of(mut _state, _base) {
    Some(module) => return match find_in_module(mut _state, _position, module, _name) {
      Some(entry) => global_value(mut _state, _position, entry, _expected),
      None => refuse(
        mut _state,
        _position,
        f"module `{world.module_text(module)}` has no `{_name}` to use here",
      ),
    },
    None => (),
  }
  match _base.form {
    WrittenName { name: base_name } => if !(find_local(_state, base_name) is Some(_)) {
      match find_global(mut _state, base_name) {
        Some(entry) => if entry.kind == TypeEntry || entry.kind == TraitEntry {
          match bound_law(_state, _name, Some(entry.key)) {
            Some(stated) => return law_value(mut _state, _position, stated),
            None => (),
          }
          return unbuilt(
            mut _state,
            _position,
            f"`{base_name}.{_name}` as a value (key paths and methods as values)",
          )
        },
        None => (),
      }
    },
    _ => (),
  }
  used_before := _state.used_capabilities
  subject := infer(mut _state, _base, None)
  match _base.form {
    WrittenName { name: base_name } => match find_local(_state, base_name) {
      Some(binding) => {
        is_record := match top(_state, binding._type) {
          TypeRecord { .. } => true,
          _ => false,
        }
        if binding.capability && is_record {
          mut _state.used_capabilities = used_before
          mut _state.used_fields.push(f"{binding.binder}.{_name}")
        }
      },
      None => (),
    },
    _ => (),
  }
  field_access(mut _state, _position, subject, _name)
}

fn unbuilt(mut _state: State, _position: Int, _what: String) -> Typed {
  not_built(mut _state, _position, _what)
  failed(mut _state, _position)
}

fn field_access(
  mut _state: State,
  _position: Int,
  _subject: Typed,
  _name: String,
) -> Typed {
  if is_never(_state, _subject._type) {
    return failed(mut _state, _position)
  }
  whole := match top(_state, _subject._type) {
    TypeGeneric { index } => {
      mut bounded: Type = top(_state, _subject._type)
      match get(_state.generics, index) {
        Some(generic) => {
          for bound in generic.bounds {
            match bound {
              world.RecordBound { _type: declared } => {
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
  match fields_of(_state.world, whole) {
    Some(fields) => {
      for field in fields {
        if field.name == _name {
          if !field.public
            && field.key.module != _state.module_scope.path {
            report(
              mut _state,
              _position,
              f"the field `{_name}` is private to module `{world.module_text(field.key.module)}`",
            )
          }
          return Typed {
            expression: make(mut _state, _position, field._type, FieldAccess {
              record: _subject.expression,
              field: field.key,
            }),
            _type: field._type,
          }
        }
      }
    },
    None => (),
  }
  match flattened_members(_state.world, whole) {
    Some(members) => {
      mut shared: Option[FieldInfo] = None
      mut in_all := len(members) > 0
      for member in members {
        mut here: Option[FieldInfo] = None
        for field in fields_of(_state.world, top(_state, member)) or [] {
          if field.name == _name {
            here = field
          }
        }
        match here {
          Some(field) => match shared {
            Some(first) => if first.key != field.key {
              in_all = false
            },
            None => {
              shared = field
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
            expression: make(mut _state, _position, field._type, FieldAccess {
              record: _subject.expression,
              field: field.key,
            }),
            _type: field._type,
          }
        },
        None => (),
      }
    },
    None => (),
  }
  match distinct_underlying(_state, whole) {
    Some(over) => if _name == "value" {
      mut _state.names.insert(structural_id("value"), "value")
      return Typed {
        expression: make(mut _state, _position, over.underlying, FieldAccess {
          record: _subject.expression,
          field: structural_key("value"),
        }),
        _type: over.underlying,
      }
    },
    None => (),
  }
  if _state.in_contract || _state.in_test {
    match ghost_of(mut _state, _subject._type, _name) {
      Some(model) => return Typed { expression: make(
        mut _state,
        _position,
        model._type,
        FieldAccess { record: _subject.expression, field: model.key },
      ), _type: model._type },
      None => (),
    }
  } else if ghost_of(mut _state, _subject._type, _name) is Some(_) {
    return refuse(
      mut _state,
      _position,
      f"`{_name}` is ghost state: contracts, laws and tests read it, code does not",
    )
  }
  message := f"`{show(_state, _subject._type)}` has no field `{_name}`"
  refuse(
    mut _state,
    _position,
    message,
  )
}

fn distinct_underlying(_state: State, _wanted: Type) -> Option[Underlying] {
  match _wanted {
    TypeNamed { key, arguments } => match _state.world.types.get(key) {
      Some(info) => match info.shape {
        DistinctShape { underlying } => Underlying {
          key,
          underlying: substitute(underlying, arguments),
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
  mut _state: State,
  _declared: Type,
  _name: String,
) -> Option[world.ModelInfo] {
  subject := top(_state, _declared)
  mut candidates: List[Key] = []
  match subject {
    TypeGeneric { index } => {
      for through in bound_traits(_state, index) {
        mut candidates.push(through._trait)
      }
    },
    _ => {
      for trait_info in values(_state.world.traits) {
        if any(trait_info.models, model -> model.name == _name)
          && meets(_state, _state.solver, subject, world.TraitBound {
            _trait: trait_info.key,
            arguments: [],
          }, 0) {
          mut candidates.push(trait_info.key)
        }
      }
    },
  }
  for trait_key in candidates {
    match _state.world.traits.get(trait_key) {
      Some(trait_info) => {
        for model in trait_info.models {
          if model.name == _name {
            mut arguments: List[Type] = [subject]
            for extra in fresh_types(mut _state, trait_info.generics - 1) {
              mut arguments.push(extra)
            }
            return world.ModelInfo {
              name: _name,
              key: model.key,
              _type: substitute(model._type, arguments),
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
  _position: Int,
  _function: WrittenExpression,
  _arguments: List[WrittenArgument],
) -> Option[WrittenExpression] {
  mut place := 0
  for argument in _arguments {
    match argument.value.form {
      WrittenBracket { .. } => if argument.mark == MarkedMutable && !argument.spread {
        lent := f"0lent{_position}"
        result := f"0result{_position}"
        name_of := (_text: String) -> WrittenExpression {
          position: _position,
          annotation: None,
          form: WrittenName { name: _text },
        }
        mut changed: List[WrittenArgument] = []
        mut index := 0
        for other in _arguments {
          if index == place {
            mut changed.push(
              WrittenArgument { ...other, value: name_of(lent) },
            )
          } else {
            mut changed.push(other)
          }
          index += 1
        }
        bind := (_text: String, _mutable: Bool, _value: WrittenExpression) ->
          WrittenStatement {
            position: _position,
            comments: [],
            form: WrittenBind { pattern: WrittenPattern {
              position: _position,
              annotation: None,
              form: WrittenBinding { name: _text, mutable: _mutable },
            }, value: _value },
          }
        call := WrittenExpression {
          position: _position,
          annotation: None,
          form: WrittenApply { function: _function, arguments: changed },
        }
        back := WrittenStatement {
          position: _position,
          comments: [],
          form: WrittenAssign {
            marked: true,
            place: argument.value,
            value: name_of(lent),
          },
        }
        return WrittenExpression {
          position: _position,
          annotation: None,
          form: WrittenBlock { statements: [
            bind(lent, true, argument.value),
            bind(result, false, call),
            back,
          ], result: name_of(result) },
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
  mut _state: State,
  _position: Int,
  _function: WrittenExpression,
  _arguments: List[WrittenArgument],
  _call_mark: ArgumentMark,
  _expected: Option[Type],
) -> Typed {
  match _function.form {
    WrittenName { name } => {
      match find_local(_state, name) {
        Some(binding) => {
          callee := local_value(mut _state, _function.position, binding)
          return call_value(mut _state, _position, callee, _arguments)
        },
        None => (),
      }
      match find_global(mut _state, name) {
        Some(entry) => apply_entry(
          mut _state,
          _position,
          entry,
          _arguments,
          _call_mark,
          _expected,
        ),
        None => match bound_law(_state, name, None) {
          Some(stated) => apply_entry(mut _state, _position, Entry { key: stated, public: true, kind: LawEntry }, _arguments, _call_mark, _expected),
          None => method_as_function(
            mut _state,
            _position,
            name,
            None,
            _call_mark,
            _arguments,
          ),
        },
      }
    },
    WrittenCore { item } => {
      if item == CoreDisplayText {
        return display(mut _state, _position, _arguments)
      }
      entry_2 := core_entry(_state, item)
      apply_entry(
        mut _state,
        _position,
        entry_2,
        _arguments,
        _call_mark,
        _expected,
      )
    },
    WrittenMember { base, name } => {
      match module_of(mut _state, base) {
        Some(module) => return match find_in_module(mut _state, _position, module, name) {
          Some(entry) => apply_entry(
            mut _state,
            _position,
            entry,
            _arguments,
            _call_mark,
            _expected,
          ),
          None => refuse(
            mut _state,
            _position,
            f"module `{world.module_text(module)}` has no `{name}` to use here",
          ),
        },
        None => (),
      }
      match base.form {
        WrittenSelfType => match _state.self_type {
          Some(declared) => return static_call(
            mut _state,
            _position,
            declared,
            name,
            _call_mark,
            _arguments,
          ),
          None => return refuse(
            mut _state,
            _position,
            "`Self` is written only in a trait or an impl",
          ),
        },
        WrittenName { name: base_name } => if !(find_local(_state, base_name) is Some(_)) {
          match find_global(mut _state, base_name) {
            Some(entry) => {
              if entry.kind == TraitEntry {
                match bound_law(_state, name, Some(entry.key)) {
                  Some(stated) => return apply_entry(mut _state, _position, Entry { key: stated, public: true, kind: LawEntry }, _arguments, _call_mark, _expected),
                  None => (),
                }
                return method_as_function(
                  mut _state,
                  _position,
                  name,
                  entry.key,
                  _call_mark,
                  _arguments,
                )
              }
              if entry.kind == TypeEntry {
                count := generics_of(_state, entry.key)
                declared_value := TypeNamed {
                    key: entry.key,
                    arguments: fresh_types(
                      mut _state,
                      count,
                    ),
                  }
                return static_call(
                  mut _state,
                  _position,
                  declared_value,
                  name,
                  _call_mark,
                  _arguments,
                )
              }
            },
            None => (),
          }
        },
        _ => (),
      }
      receiver := infer(mut _state, base, None)
      method_call(
        mut _state,
        _position,
        receiver,
        name,
        None,
        _call_mark,
        _arguments,
      )
    },
    _ => {
      callee := infer(mut _state, _function, None)
      call_value(mut _state, _position, callee, _arguments)
    },
  }
}

/// A call of a function value: its type's parameters are named, or `_0`, `_1`
/// when unnamed.
fn call_value(
  mut _state: State,
  _position: Int,
  _callee: Typed,
  _arguments: List[WrittenArgument],
) -> Typed {
  if is_never(_state, _callee._type) {
    return failed(mut _state, _position)
  }
  match top(_state, _callee._type) {
    TypeFunction { parameters, result } => {
      mut infos: List[ParameterInfo] = []
      for parameter in parameters {
        mut infos.push(
          ParameterInfo {
            key: structural_key(parameter.name),
            name: parameter.name,
            _type: parameter._type,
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
        mut _state,
        _position,
        info,
        [],
        Value { function: _callee.expression },
        None,
        Unmarked,
        _arguments,
      )
    },
    _ => {
      message := f"a `{show(_state, _callee._type)}` is called, and it is no function"
      refuse(
      mut _state,
      _position,
      message,
    )
    },
  }
}

/// A call of a function whose signature is known. `receiver` is the first
/// argument when it was elaborated already (a method's `self`), with
/// `call_mark` the mark written before the call. The arguments are stored by
/// parameter, in parameter order.
fn call_function(
  mut _state: State,
  _position: Int,
  _info: FunctionInfo,
  _instantiation: List[Type],
  _target: Target,
  _receiver: Option[Typed],
  _call_mark: ArgumentMark,
  _arguments: List[WrittenArgument],
) -> Typed {
  mut values: List[Argument] = []
  mut changed: List[Int] = []
  mut first := 0
  match _receiver {
    Some(given) => match get(_info.parameters, 0) {
      Some(self_parameter) => {
        declared := substitute(self_parameter._type, _instantiation)
        mut trial := _state.solver
        if !types.fits(
          mut trial,
          _state.world,
          _state.core,
          given._type,
          declared,
        ) {
          wide := as_sum(_state.world, top(_state, given._type))
          _ := fits(mut _state, wide, declared)
        }
        value := coerce(mut _state, given, declared, _position)
        if is_capability(_state, given._type) {
          if _call_mark == MarkedCapability || _call_mark == MarkedMove {
            report(
              mut _state,
              _position,
              "a method called on a capability takes no mark on its receiver",
            )
          }
        } else if self_parameter.mode == Mutable {
          if _call_mark != MarkedMutable {
            report(
              mut _state,
              _position,
              f"`{_info.name}` changes its receiver: write `mut` before the call",
            )
          } else {
            match value.form {
              Local { binder } => {
                mut is_mutable := false
                for binding in _state.locals {
                  if binding.binder == binder && binding.mutable {
                    is_mutable = true
                  }
                }
                if !is_mutable {
                  report(
                    mut _state,
                    _position,
                    "the receiver is not `mut`: this call can't change it",
                  )
                }
                mut changed.push(binder)
              },
              FieldAccess { .. } => (),
              _ => report(
                mut _state,
                _position,
                "a call that changes its receiver is made on a place: a `mut` variable, or a field of one",
              ),
            }
          }
        } else if _call_mark != Unmarked {
          report(
            mut _state,
            _position,
            f"`{_info.name}` does not change its receiver: write the call with no mark",
          )
        }
        mut values.push(
          Argument { parameter: self_parameter.key, value },
        )
        first = 1
      },
      None => report(
        mut _state,
        _position,
        f"`{_info.name}` takes no receiver",
      ),
    },
    None => if _call_mark != Unmarked {
      report(
        mut _state,
        _position,
        "this call has no receiver to mark",
      )
    },
  }
  plan := plan_arguments(_info.parameters, first, _arguments)
  for problem in plan.problems {
    report(mut _state, problem.position, problem.message)
  }
  mut index := 0
  mut last_written := -1
  for parameter in _info.parameters {
    if index >= first {
      declared := substitute(parameter._type, _instantiation)
      source := get(plan.sources, index) or -1
      match get(_arguments, source) {
        Some(argument) => {
          if source < last_written {
            report(
              mut _state,
              argument.position,
              f"the arguments are written in the order of the parameters: `{parameter.name}` comes earlier",
            )
          }
          last_written = source
          match check_mark(
            mut _state,
            argument.position,
            parameter.mode,
            argument.mark,
            argument.value,
            parameter.name,
          ) {
            Some(binder) => {
              if contains(changed, binder) {
                report(
                  mut _state,
                  argument.position,
                  "two `mut` arguments of one call can't be the same variable",
                )
              }
              mut changed.push(binder)
            },
            None => (),
          }
          mut _state.argument_lambda = argument.value.form is (WrittenLambda { .. })
          checked := check(mut _state, argument.value, declared)
          mut _state.argument_lambda = false
          if argument.mark == MarkedMove {
            moved(mut _state, argument.position, argument.value)
          }
          given_value := if argument.mark == MarkedMove {
            make(mut _state, argument.position, declared, tree.Move { value: checked })
          } else {
            checked
          }
          mut values.push(Argument { parameter: parameter.key, value: given_value })
        },
        None => {
          mut spread_value: Option[Expression] = None
          for argument in _arguments {
            if argument.spread && spread_value is None {
              match argument.value.form {
                WrittenName { name } => match find_local(_state, name) {
                  Some(binding) => {
                    for field in fields_of(
                      _state.world,
                      top(_state, binding._type),
                    ) or [] {
                      if field.name == parameter.name
                        && spread_value is None {
                        if parameter.mode != Plain {
                          report(
                            mut _state,
                            argument.position,
                            f"`{parameter.name}` is a `mut` or `cap` parameter: a spread can't give it",
                          )
                        }
                        record := local_value(
                          mut _state,
                          argument.position,
                          binding,
                        )
                        typed_value := Typed { expression: make(
                            mut _state,
                            argument.position,
                            field._type,
                            FieldAccess {
                              record: record.expression,
                              field: field.key,
                            },
                          ), _type: field._type }
                        spread_value = coerce(
                          mut _state,
                          typed_value,
                          declared,
                          argument.position,
                        )
                      }
                    }
                  },
                  None => report(
                    mut _state,
                    argument.position,
                    f"no variable `{name}` is in scope",
                  ),
                },
                _ => not_built(
                  mut _state,
                  argument.position,
                  "a spread of a value that is no variable",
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
                mut _state,
                _position,
                f"the call gives no `{parameter.name}`",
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
      if mentions(value.value, binder) {
        uses += 1
      }
    }
    if uses > 1 {
      report(
        mut _state,
        _position,
        "a `mut` argument can't overlap another argument of the call: bind the other value first",
      )
    }
  }
  mut place := 0
  for of_parameter in _info.bounds {
    match get(_instantiation, place) {
      Some(argument) => {
        for bound in of_parameter {
          mut _state.obligations.push(
            Obligation {
              position: _position,
              _type: argument,
              bound,
              callee: _info.name,
            },
          )
        }
      },
      None => (),
    }
    place += 1
  }
  result := substitute(_info.result, _instantiation)
  after_call(mut _state, _position, _info, _instantiation, _target, _receiver, values)
  Typed { expression: make(
    mut _state,
    _position,
    result,
    Call { target: _target, arguments: values },
  ), _type: result }
}

/// A value at a place that expects `expected`: as it is when its type fits;
/// under the `distinct` type's constructor when it is a value of the
/// underlying type (R3); under the one member of a generic sum whose single
/// field is a type parameter that accepts it (R2, with R3 inside). Else the
/// mismatch is reported.
pub fn coerce(
  mut _state: State,
  _typed: Typed,
  _expected: Type,
  _position: Int,
) -> Expression {
  if fits(mut _state, _typed._type, _expected) {
    return _typed.expression
  }
  wanted := top(_state, _expected)
  match distinct_underlying(_state, wanted) {
    Some(over) => if fits(mut _state, _typed._type, over.underlying) {
      return make(
        mut _state,
        _position,
        wanted,
        Construct { named: over.key, value: _typed.expression },
      )
    },
    None => (),
  }
  mut accepting: List[Wrapping] = []
  for wrapping in wrapping_members(_state, wanted) {
    mut trial := _state.solver
    if types.fits(
      mut trial,
      _state.world,
      _state.core,
      _typed._type,
      wrapping.inner,
    ) {
      mut accepting.push(wrapping)
    } else {
      match distinct_underlying(_state, top(_state, wrapping.inner)) {
        Some(over) => {
          mut second := _state.solver
          if types.fits(
            mut second,
            _state.world,
            _state.core,
            _typed._type,
            over.underlying,
          ) {
            mut accepting.push(
              Wrapping { ...wrapping, through_distinct: true },
            )
          }
        },
        None => (),
      }
    }
  }
  if len(accepting) == 1 {
    for wrapping in accepting {
      mut value := _typed.expression
      if wrapping.through_distinct {
        match distinct_underlying(_state, top(_state, wrapping.inner)) {
          Some(over) => {
            _ := fits(mut _state, _typed._type, over.underlying)
            value = make(
              mut _state,
              _position,
              wrapping.inner,
              Construct { named: over.key, value },
            )
          },
          None => (),
        }
      } else {
        _ := fits(mut _state, _typed._type, wrapping.inner)
      }
      arguments := match wanted {
        TypeNamed { arguments: sum_arguments, .. } => sum_arguments,
        _ => [],
      }
      return make(
        mut _state,
        _position,
        TypeNamed { key: wrapping.key, arguments },
        Construct { named: wrapping.key, value },
      )
    }
  }
  if len(accepting) > 1 {
    message := f"`{show(_state, _expected)}` is expected and several of its members accept `{show(_state, _typed._type)}`: write the constructor"
    report(
      mut _state,
      _position,
      message,
    )
  } else if _state.solver.cyclic {
    mut _state.solver.cyclic = false
    message_2 := f"`{show(_state, _expected)}` is expected, found `{show(_state, _typed._type)}`: a type would contain itself"
    report(
      mut _state,
      _position,
      message_2,
    )
  } else {
    message_3 := f"`{show(_state, _expected)}` is expected, found `{show(_state, _typed._type)}`"
    report(
      mut _state,
      _position,
      message_3,
    )
  }
  _typed.expression
}

fn wrapping_members(_state: State, _wanted: Type) -> List[Wrapping] {
  mut found: List[Wrapping] = []
  match _wanted {
    TypeNamed { key, arguments } => match _state.world.types.get(key) {
      Some(info) => match info.shape {
        SumShape { members } => if info.generics > 0 {
          for member in members {
            match member {
              TypeNamed { key: member_key, .. } => match _state.world.members.get(member_key) {
                Some(member_info) => match member_info.payload {
                  WrapperPayload { inner } => match inner {
                    TypeGeneric { .. } => mut found.push(
                      Wrapping {
                        key: member_key,
                        inner: substitute(inner, arguments),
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
pub fn is_capability(_state: State, _declared: Type) -> Bool {
  match top(_state, _declared) {
    TypeNamed { key, arguments } => {
      if key == _state.core.option || key == _state.core.result {
        return any(arguments, argument -> is_capability(_state, argument))
      }
      if under_capability(_state, key) {
        return true
      }
      for implementation in _state.world.impls {
        match implementation._trait {
          Some(implemented) => if under_capability(_state, implemented) {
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
    TypeRecord { fields, .. } => len(fields) > 0
      && all(fields, field -> is_capability(_state, field._type)),
    _ => false,
  }
}

/// Whether a trait is core's `Capability` or under it.
fn under_capability(_state: State, _key: Key) -> Bool {
  mut above: List[Key] = [_key]
  mut place := 0
  while place < len(above) {
    current := get(above, place) or _key
    if current == _state.core.capability {
      return true
    }
    match _state.world.traits.get(current) {
      Some(info) => {
        for parent in info.supertraits {
          if !contains(above, parent) {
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
  _parameters: List[ParameterInfo],
  _first: Int,
  _arguments: List[WrittenArgument],
) -> ArgumentPlan {
  mut sources: List[Int] = []
  for _ in _parameters {
    mut sources.push(-1)
  }
  mut problems: List[PlanProblem] = []
  mut written_index := 0
  for argument in _arguments {
    if !argument.spread {
      mut chosen := -1
      match argument.name {
        Some(name) => {
          mut index := 0
          for parameter in _parameters {
            if index >= _first && parameter.name == name {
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
          for parameter in _parameters {
            if index >= _first && (get(sources, index) or 0) < 0 {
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
            for parameter in _parameters {
              if scan >= _first
                && (get(sources, scan) or 0) < 0
                && wanted == "" {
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
      if chosen >= 0 && chosen < len(sources) {
        if (get(sources, chosen) or -1) >= 0 {
          mut problems.push(
            PlanProblem {
              position: argument.position,
              message: "this parameter is given twice",
            },
          )
        } else {
          mut sources[chosen] = written_index
        }
      }
    }
    written_index += 1
  }
  ArgumentPlan { sources, problems }
}

fn is_positional(_name: String) -> Bool {
  byte_len(_name) > 0 && Int(byte_at(_name, 0)) == 95
}

/// Checks the mark written on an argument against its parameter's mode
/// (SPEC.md 6.9, 6.11), and that a `mut` argument is a place of a `mut`
/// variable. Gives that variable's binder.
fn check_mark(
  mut _state: State,
  _position: Int,
  _mode: ParameterMode,
  _mark: ArgumentMark,
  _value: WrittenExpression,
  _name: String,
) -> Option[Int] {
  match _mode {
    Mutable => {
      if _mark != MarkedMutable {
        report(
          mut _state,
          _position,
          f"`{_name}` is a `mut` parameter: write `mut` before this argument",
        )
        return None
      }
      match _value.form {
        WrittenBracket { .. } => {
          not_built(
            mut _state,
            _position,
            "lending an element (`mut xs[i]`) to a `mut` parameter",
          )
          return None
        },
        _ => (),
      }
      match place_root(_state, _value) {
        Some(binding) => {
          if !binding.mutable {
            report(
              mut _state,
              _position,
              f"`{binding.name}` is not `mut`: it can't be passed to a `mut` parameter",
            )
          }
          if binding.depth < _state.lambda_depth {
            report(
              mut _state,
              _position,
              f"a lambda can't change `{binding.name}`, which it captures",
            )
          }
          binding.binder
        },
        None => {
          report(
            mut _state,
            _position,
            "a `mut` argument is a place: a `mut` variable, or a field of one",
          )
          None
        },
      }
    },
    Capability => {
      if _mark != MarkedCapability {
        report(
          mut _state,
          _position,
          f"`{_name}` is a `cap` parameter: write `cap` before this argument",
        )
      }
      match place_root(_state, _value) {
        Some(_) => (),
        None => report(
          mut _state,
          _position,
          "a `cap` argument is a capability the function holds: a parameter or a variable",
        ),
      }
      None
    },
    Plain => {
      if _mark != Unmarked && _mark != MarkedMove {
        report(
          mut _state,
          _position,
          f"`{_name}` is neither a `mut` nor a `cap` parameter: write this argument with no mark",
        )
      }
      None
    },
    AtComptime => {
      not_built(mut _state, _position, "a `comptime` parameter")
      None
    },
  }
}

/// The variable a place starts from: `xs` in `xs[i].f`.
fn place_root(
  _state: State,
  _written: WrittenExpression,
) -> Option[LocalBinding] {
  match _written.form {
    WrittenName { name } => find_local(_state, name),
    WrittenMember { base, .. } => place_root(_state, base),
    WrittenBracket { base, .. } => place_root(_state, base),
    _ => None,
  }
}

/// A record literal: under its type's or member's name a `Construct` of a
/// `RecordLiteral`, with no name a structural record. Fields are written in
/// declared order (a structural record's in name order).
fn record(
  mut _state: State,
  _position: Int,
  _record_name: Option[WrittenExpression],
  _fields: List[WrittenFieldValue],
  _expected: Option[Type],
) -> Typed {
  mut named_key: Option[Key] = None
  mut own: Type = unit()
  mut declared_fields: List[FieldInfo] = []
  match _record_name {
    Some(written_name) => {
      entry := type_entry(mut _state, written_name) or {
        return refuse(
          mut _state,
          written_name.position,
          "no such record type or member is in scope",
        )
      }
      generics := generics_of(_state, entry.key)
      mut instantiation: List[Type] = []
      match _expected {
        Some(wanted) => match top(_state, wanted) {
          TypeNamed { key, arguments } => {
            is_sum := match _state.world.members.get(entry.key) {
              Some(member) => member.sum == key,
              None => false,
            }
            if (key == entry.key || is_sum)
              && len(arguments) == generics {
              instantiation = arguments
            }
          },
          _ => (),
        },
        None => (),
      }
      if len(instantiation) != generics {
        instantiation = fresh_types(mut _state, generics)
      }
      own = TypeNamed { key: entry.key, arguments: instantiation }
      match fields_of(_state.world, own) {
        Some(found) => {
          declared_fields = found
        },
        None => {
          message := f"`{show(_state, own)}` is not a record"
          return refuse(
          mut _state,
          written_name.position,
          message,
        )
        },
      }
      named_key = entry.key
    },
    None => match _expected {
      Some(wanted) => match top(_state, wanted) {
        TypeRecord { fields: known, open } => if !open {
          own = top(_state, wanted)
          for field in known {
            mut declared_fields.push(
              FieldInfo {
                key: structural_key(field.name),
                name: field.name,
                public: true,
                _type: field._type,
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
  if named_key is None && len(declared_fields) == 0 {
    match get(_fields, 0) {
      Some(WrittenFieldSpread { value, .. }) => {
        updated := infer(mut _state, value, None)
        own = top(_state, updated._type)
        declared_fields = fields_of(_state.world, own) or []
        match own {
          TypeNamed { key, .. } => {
            named_key = key
          },
          _ => (),
        }
        if len(declared_fields) == 0 && !is_never(_state, own) {
          message_2 := f"`...` updates a record, and this is a `{show(_state, own)}`"
          report(
            mut _state,
            _position,
            message_2,
          )
        }
        base = updated.expression
      },
      _ => (),
    }
  }
  spread_done := base is Some(_)
  structural := named_key is None && len(declared_fields) == 0 && !spread_done
  mut values: List[FieldValue] = []
  mut given: List[String] = []
  mut structural_fields: List[RecordField] = []
  mut last_place := -1
  mut spread_seen := 0
  for field_value in _fields {
    match field_value {
      WrittenFieldSpread { position: spread_position, value } => if spread_done
        && len(given) == 0
        && len(values) == 0
        && spread_seen == 0 {
        spread_seen = 1
      } else {
        if structural {
          not_built(
            mut _state,
            spread_position,
            "a spread in a structural record with no type to take",
          )
        }
        if base is Some(_) || len(values) > 0 {
          report(
            mut _state,
            spread_position,
            "`...` comes first in a record, and once",
          )
        }
        base = check(mut _state, value, own)
      },
      WrittenFieldGiven { position: field_position, name, value } => {
        if contains(given, name) {
          report(
            mut _state,
            field_position,
            f"the field `{name}` is given twice",
          )
        }
        mut given.push(name)
        written_value := value or {
          WrittenExpression {
            position: field_position,
            annotation: None,
            form: WrittenName { name },
          }
        }
        if structural {
          typed := infer(mut _state, written_value, None)
          for earlier in structural_fields {
            if compare(earlier.name, name) > 0 {
              report(
                mut _state,
                field_position,
                f"a structural record's fields are written in name order: `{name}` comes before `{earlier.name}`",
              )
            }
          }
          mut structural_fields.push(
            RecordField { name, _type: typed._type },
          )
          mut _state.names.insert(structural_id(name), name)
          mut values.push(
            FieldValue {
              field: structural_key(name),
              value: typed.expression,
            },
          )
        } else {
          mut place := 0
          mut found := false
          for field in declared_fields {
            if field.name == name {
              found = true
              if place < last_place {
                report(
                  mut _state,
                  field_position,
                  f"fields are written in the order the type declares them: `{name}` comes earlier",
                )
              }
              last_place = place
              if !field.public
                && field.key.module != _state.module_scope.path {
                report(
                  mut _state,
                  field_position,
                  f"the field `{name}` is private to module `{world.module_text(field.key.module)}`",
                )
              }
              mut values.push(
                FieldValue {
                  field: field.key,
                  value: check(mut _state, written_value, field._type),
                },
              )
            }
            place += 1
          }
          if !found {
            message_3 := f"`{show(_state, own)}` has no field `{name}`"
            report(
              mut _state,
              field_position,
              message_3,
            )
            _ := infer(mut _state, written_value, None)
          }
        }
      },
    }
  }
  if structural {
    own = TypeRecord { fields: structural_fields, open: false }
  } else if base is None {
    for field in declared_fields {
      if !contains(given, field.name) && !field.has_default {
        report(
          mut _state,
          _position,
          f"the record gives no `{field.name}`",
        )
      }
    }
    if named_key is Some(_) {
      for field in declared_fields {
        if !field.public
          && field.key.module != _state.module_scope.path
          && !contains(given, field.name) {
          message_4 := f"`{show(_state, own)}` has the private field `{field.name}`: only its module builds it"
          report(
            mut _state,
            _position,
            message_4,
          )
        }
      }
    }
  }
  literal_node := make(
    mut _state,
    _position,
    own,
    RecordLiteral { base, fields: values },
  )
  match named_key {
    Some(key) => Typed { expression: make(
      mut _state,
      _position,
      own,
      Construct { named: key, value: literal_node },
    ), _type: own },
    None => Typed { expression: literal_node, _type: own },
  }
}

/// Whether an expression reads the variable bound at `binder`.
fn mentions(_expression: Expression, _binder: Int) -> Bool {
  match _expression.form {
    Local { binder: used } => used == _binder,
    _ => any(
      walk.children(walk.ExpressionNode(_expression)),
      child -> node_mentions(child, _binder),
    ),
  }
}

fn node_mentions(_node: walk.Node, _binder: Int) -> Bool {
  match _node {
    walk.ExpressionNode(expression) => mentions(expression, _binder),
    _ => any(walk.children(_node), child -> node_mentions(child, _binder)),
  }
}

fn apply_entry(
  mut _state: State,
  _position: Int,
  _entry: Entry,
  _arguments: List[WrittenArgument],
  _call_mark: ArgumentMark,
  _expected: Option[Type],
) -> Typed {
  match _entry.kind {
    FunctionEntry => match _state.world.functions.get(_entry.key) {
      Some(info) => {
        instantiation := fresh_types(mut _state, info.generics)
        call_function(
        mut _state,
        _position,
        info,
        instantiation,
        Static { definition: _entry.key, written_as: None },
        None,
        _call_mark,
        _arguments,
      )
      },
      None => refuse(mut _state, _position, "this function is not known"),
    },
    MemberEntry => match _state.world.members.get(_entry.key) {
      Some(member) => construct_member(
        mut _state,
        _position,
        member,
        _arguments,
        _expected,
      ),
      None => refuse(mut _state, _position, "this member is not known"),
    },
    TypeEntry => type_call(mut _state, _position, _entry.key, _arguments, _expected),
    ConstantEntry => {
      callee := global_value(mut _state, _position, _entry, None)
      call_value(mut _state, _position, callee, _arguments)
    },
    TraitEntry => refuse(
      mut _state,
      _position,
      "a trait is not called: name one of its methods",
    ),
    TestEntry => refuse(mut _state, _position, "a test is not called"),
    LawEntry => match _state.world.functions.get(_entry.key) {
      Some(info) => {
        instantiation_2 := fresh_types(mut _state, info.generics)
        call_function(
        mut _state,
        _position,
        info,
        instantiation_2,
        Static { definition: _entry.key, written_as: None },
        None,
        _call_mark,
        _arguments,
      )
      },
      None => refuse(mut _state, _position, "this law is not known"),
    },
  }
}

/// A member built from its contents: `Some(x)`, `Pair(a, b)`.
fn construct_member(
  mut _state: State,
  _position: Int,
  _member: MemberInfo,
  _arguments: List[WrittenArgument],
  _expected: Option[Type],
) -> Typed {
  instantiation := member_arguments(mut _state, _member, _expected)
  own := TypeNamed { key: _member.key, arguments: instantiation }
  for argument in _arguments {
    if argument.name is Some(_)
      || argument.spread
      || argument.mark != Unmarked {
      report(
        mut _state,
        argument.position,
        "a constructor's arguments are written bare",
      )
    }
  }
  match _member.payload {
    AtomPayload => refuse(
      mut _state,
      _position,
      f"`{_member.name}` is an atom: it takes no arguments",
    ),
    RecordPayload { .. } => refuse(
      mut _state,
      _position,
      f"`{_member.name}` holds a record: write `{_member.name} "
        + "{ … }`",
    ),
    WrapperPayload { inner } => {
      if len(_arguments) != 1 {
        return refuse(
          mut _state,
          _position,
          f"`{_member.name}` holds one value",
        )
      }
      mut value: Option[Expression] = None
      for argument in _arguments {
        value = check(
          mut _state,
          argument.value,
          substitute(inner, instantiation),
        )
      }
      match value {
        Some(held) => Typed { expression: make(
          mut _state,
          _position,
          own,
          Construct { named: _member.key, value: held },
        ), _type: own },
        None => failed(mut _state, _position),
      }
    },
    TuplePayload { elements } => {
      if len(_arguments) != len(elements) {
        return refuse(
          mut _state,
          _position,
          f"`{_member.name}` holds {len(elements)} values",
        )
      }
      whole := tuple_of(
        mut _state,
        _position,
        _arguments,
        substitute_all(elements, instantiation),
      )
      Typed { expression: make(
        mut _state,
        _position,
        own,
        Construct { named: _member.key, value: whole },
      ), _type: own }
    },
  }
}

fn tuple_of(
  mut _state: State,
  _position: Int,
  _arguments: List[WrittenArgument],
  _elements: List[Type],
) -> Expression {
  mut nodes: List[Expression] = []
  for argument in _arguments {
    declared := get(_elements, len(nodes)) or unit()
    mut nodes.push(check(mut _state, argument.value, declared))
  }
  make(
    mut _state,
    _position,
    TypeTuple { elements: _elements },
    Tuple { elements: nodes },
  )
}

/// A call written with a type's name: a conversion to a machine integer
/// (SPEC.md 12.4), or the constructor of a `distinct` type or of a tuple
/// type.
fn type_call(
  mut _state: State,
  _position: Int,
  _key: Key,
  _arguments: List[WrittenArgument],
  _expected: Option[Type],
) -> Typed {
  info := _state.world.types.get(_key) or {
    return refuse(mut _state, _position, "this type is not known")
  }
  instantiation: List[Type] = match _expected {
    Some(wanted) => match top(_state, wanted) {
      TypeNamed { key: wanted_key, arguments: wanted_arguments } => if wanted_key == _key {
        wanted_arguments
      } else {
        fresh_types(mut _state, info.generics)
      },
      _ => fresh_types(mut _state, info.generics),
    },
    None => fresh_types(mut _state, info.generics),
  }
  own := TypeNamed { key: _key, arguments: instantiation }
  if is_number(_state.core, _key) {
    if len(_arguments) != 1 {
      return refuse(mut _state, _position, "a conversion takes one value")
    }
    mut given: Option[Typed] = None
    for argument in _arguments {
      given = infer(mut _state, argument.value, own)
    }
    value := given or { return failed(mut _state, _position) }
    mut trial := _state.solver
    if types.unify(
      mut trial,
      _state.world,
      _state.core,
      value._type,
      own,
    ) {
      mut _state.solver = trial
      return Typed { expression: value.expression, _type: own }
    }
    choices := impls_taking(_state, _state.core.convert, own, [value._type])
    if len(choices) == 1 {
      for choice in choices {
        mut _state.solver = choice.solver
        written_as := _state.core.convert.method
        return call_of(
          mut _state,
          _position,
          choice.definition,
          written_as,
          choice.parameters,
          [value],
          choice.result,
        )
      }
    }
    message := f"no conversion gives a `{info.name}` from a `{show(_state, value._type)}`"
    return refuse(
      mut _state,
      _position,
      message,
    )
  }
  match info.shape {
    DistinctShape { underlying } => {
      if len(_arguments) != 1 {
        return refuse(
          mut _state,
          _position,
          f"`{info.name}` holds one value",
        )
      }
      mut value: Option[Expression] = None
      for argument in _arguments {
        value = Some(check(
          mut _state,
          argument.value,
          substitute(underlying, instantiation),
        ))
      }
      match value {
        Some(held) => Typed { expression: make(
          mut _state,
          _position,
          own,
          Construct { named: _key, value: held },
        ), _type: own },
        None => failed(mut _state, _position),
      }
    },
    TupleShape { elements } => {
      if len(_arguments) != len(elements) {
        return refuse(
          mut _state,
          _position,
          f"`{info.name}` holds {len(elements)} values",
        )
      }
      whole := tuple_of(
        mut _state,
        _position,
        _arguments,
        substitute_all(elements, instantiation),
      )
      Typed { expression: make(
        mut _state,
        _position,
        own,
        Construct { named: _key, value: whole },
      ), _type: own }
    },
    _ => refuse(
      mut _state,
      _position,
      f"`{info.name}` is not built by a call: write its record, or one of its members",
    ),
  }
}

fn call_of(
  mut _state: State,
  _position: Int,
  _definition: Key,
  _written_as: Key,
  _parameters: List[Key],
  _operands: List[Typed],
  _result: Type,
) -> Typed {
  mut arguments: List[Argument] = []
  mut index := 0
  for operand in _operands {
    mut arguments.push(
      Argument {
        parameter: get(_parameters, index) or no_key(),
        value: operand.expression,
      },
    )
    index += 1
  }
  Typed { expression: make(
    mut _state,
    _position,
    _result,
    Call { target: Static { definition: _definition, written_as: _written_as }, arguments },
  ), _type: _result }
}

/// `name(first, …)` where `name` is a method of the first argument's type
/// (SPEC.md 5.3), or `Trait.name(first, …)`.
fn method_as_function(
  mut _state: State,
  _position: Int,
  _name: String,
  _only: Option[Key],
  _call_mark: ArgumentMark,
  _arguments: List[WrittenArgument],
) -> Typed {
  match get(_arguments, 0) {
    Some(first) => {
      if first.name is Some(_) || first.spread {
        return refuse(mut _state, _position, f"no `{_name}` is in scope")
      }
      receiver := infer(mut _state, first.value, None)
      if _only is None
        && len(methods_of(mut _state, receiver._type, _name, None)) == 0
        && !is_never(_state, receiver._type) {
        message := f"no `{_name}` is in scope, and `{show(_state, receiver._type)}` has no method `{_name}`"
        return refuse(
          mut _state,
          _position,
          message,
        )
      }
      mark := if first.mark == Unmarked {
        _call_mark
      } else {
        first.mark
      }
      method_call(
        mut _state,
        _position,
        receiver,
        _name,
        _only,
        mark,
        drop(_arguments, 1),
      )
    },
    None => refuse(mut _state, _position, f"no `{_name}` is in scope"),
  }
}

/// The methods named `name` a value of type `receiver` has: its type's own,
/// and those of each trait its type implements (of `only`, when given).
fn methods_of(
  mut _state: State,
  _receiver: Type,
  _name: String,
  _only: Option[Key],
) -> List[MethodChoice] {
  mut found: List[MethodChoice] = []
  subject := top(_state, _receiver)
  match subject {
    TypeGeneric { index } => {
      binder := match get(_state.generics, index) {
        Some(generic) => generic.binder,
        None => 0,
      }
      for through in bound_traits(_state, index) {
        if (_only is None || _only == Some(through._trait))
          && len(found) == 0 {
          match _state.world.traits.get(through._trait) {
            Some(trait_info) => match method_named(trait_info.methods, _name) {
              Some(method) => match _state.world.functions.get(method) {
                Some(info) => {
                  mut solver := _state.solver
                  of_trait := bound_instantiation(
                    mut solver,
                    trait_info,
                    subject,
                    through,
                  )
                  instantiation := of_trait
                    + fresh_in(
                      mut solver,
                      info.generics - len(of_trait),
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
    TypeNamed { key, arguments } => match _state.world.traits.get(key) {
      Some(_) => {
        for trait_key in trait_chain(_state, key) {
          if len(found) == 0 {
            match _state.world.traits.get(trait_key) {
              Some(trait_info) => match method_named(trait_info.methods, _name) {
                Some(method) => match _state.world.functions.get(method) {
                  Some(info) => {
                    mut solver := _state.solver
                    of_trait := bound_instantiation(
                      mut solver,
                      trait_info,
                      subject,
                      BoundTrait {
                        _trait: trait_key,
                        arguments,
                        direct: trait_key == key,
                      },
                    )
                    instantiation := of_trait
                      + fresh_in(
                        mut solver,
                        info.generics - len(of_trait),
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
  if _only is None {
    for own in _state.world.own_methods.get(_name) or [] {
      match get(_state.world.impls, own.implementation) {
        Some(implementation) => match _state.world.functions.get(own.method) {
          Some(info) => {
            mut solver := _state.solver
            instantiation := fresh_in(mut solver, info.generics)
            if targets(
                mut solver,
                _state,
                subject,
                substitute(implementation.target, instantiation),
              )
              && bounds_met(
                _state,
                solver,
                implementation.bounds,
                instantiation,
                0,
              ) {
              mut found.push(
                MethodChoice {
                  info,
                  instantiation,
                  target: Static {
                    definition: own.method,
                    written_as: None,
                  },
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
  for trait_method in _state.world.trait_methods.get(_name) or [] {
    if _only is None || _only == Some(trait_method._trait) {
      for place in _state.world.impls_of.get(trait_method._trait) or [] {
        match get(_state.world.impls, place) {
          Some(implementation) => {
            mut solver := _state.solver
            match method_named(implementation.methods, _name) {
              Some(own_method) => match _state.world.functions.get(own_method) {
                Some(info) => {
                  instantiation := fresh_in(mut solver, info.generics)
                  if targets(
                      mut solver,
                      _state,
                      subject,
                      substitute(
                        implementation.target,
                        instantiation,
                      ),
                    )
                    && bounds_met(
                      _state,
                      solver,
                      implementation.bounds,
                      instantiation,
                      0,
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
              None => match _state.world.functions.get(trait_method.method) {
                Some(info) => {
                  impl_arguments := fresh_in(mut solver, implementation.generics)
                  target := substitute(implementation.target, impl_arguments)
                  if info.has_body
                    && targets(mut solver, _state, subject, target) {
                    of_trait := trait_arguments(
                      mut solver,
                      _state,
                      implementation,
                      target,
                      impl_arguments,
                    )
                    instantiation := of_trait
                      + fresh_in(
                        mut solver,
                        info.generics - len(of_trait),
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
  if len(found) == 0 {
    return structural_methods(_state, subject, _name, _only)
  }
  found
}

/// A trait's type arguments for a type known to implement it: the type as
/// `Self`, then the arguments the bound names, each default, and a variable
/// for any other.
fn bound_instantiation(
  mut _solver: Solver,
  _info: world.TraitInfo,
  _subject: Type,
  _through: BoundTrait,
) -> List[Type] {
  mut arguments: List[Type] = [_subject]
  if _through.direct {
    for argument in _through.arguments {
      mut arguments.push(argument)
    }
  }
  mut index := len(arguments)
  while index < _info.generics {
    match get(_info.defaults, index) {
      Some(Some(default)) => if _through.direct {
        value := substitute(default, arguments)
        mut arguments.push(value)
      } else {
        mut arguments.push(types.fresh(mut _solver, false))
      },
      _ => mut arguments.push(types.fresh(mut _solver, false)),
    }
    index += 1
  }
  arguments
}

/// The type arguments an impl gives its trait after `Self`: those written,
/// then each default.
fn trait_arguments(
  mut _solver: Solver,
  _state: State,
  _implementation: ImplInfo,
  _target: Type,
  _instantiation: List[Type],
) -> List[Type] {
  mut arguments: List[Type] = [_target]
  for written_argument in _implementation.arguments {
    mut arguments.push(substitute(written_argument, _instantiation))
  }
  match _implementation._trait {
    Some(trait_key) => match _state.world.traits.get(trait_key) {
      Some(info) => {
        mut index := len(arguments)
        while index < info.generics {
          match get(info.defaults, index) {
            Some(Some(default)) => {
              value := substitute(default, arguments)
              mut arguments.push(value)
            },
            _ => mut arguments.push(types.fresh(mut _solver, false)),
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
  _state: State,
  _subject: Type,
  _name: String,
  _only: Option[Key],
) -> List[MethodChoice] {
  mut found: List[MethodChoice] = []
  for method in [
    _state.core.equal,
    _state.core.display_text,
    _state.core.debug_text,
    _state.core.hash,
  ] {
    if _only is None || _only == Some(method._trait) {
      match _state.world.functions.get(method.method) {
        Some(info) => if info.name == _name {
          mut solver := _state.solver
          instantiation := [_subject] + fresh_in(mut solver, info.generics - 1)
          mut found.push(
            MethodChoice { info, instantiation, target: Static {
              definition: method.method,
              written_as: method.method,
            }, solver },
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
  mut _state: State,
  _position: Int,
  _receiver: Typed,
  _name: String,
  _only: Option[Key],
  _call_mark: ArgumentMark,
  _arguments: List[WrittenArgument],
) -> Typed {
  if is_never(_state, _receiver._type) {
    return failed(mut _state, _position)
  }
  if is_open_literal(_state, _receiver._type) {
    mut taken: List[MethodChoice] = []
    for choice in methods_of(mut _state, _receiver._type, _name, _only) {
      mut trial := _state
      mut trial.solver = choice.solver
      _ := call_function(
        mut trial,
        _position,
        choice.info,
        choice.instantiation,
        choice.target,
        _receiver,
        _call_mark,
        _arguments,
      )
      if len(trial.problems) == len(_state.problems)
        && choice.info.has_self {
        mut taken.push(choice)
      }
    }
    if len(taken) > 1 {
      mut plain: List[MethodChoice] = []
      for choice in taken {
        if settled(choice.solver, _receiver._type) == named(_state.core.int)
          || settled(choice.solver, _receiver._type) == named(_state.core.real) {
          mut plain.push(choice)
        }
      }
      if len(plain) == 1 {
        taken = plain
      }
    }
    if len(taken) == 1 {
      for choice in taken {
        mut _state.solver = choice.solver
        return call_function(
          mut _state,
          _position,
          choice.info,
          choice.instantiation,
          choice.target,
          _receiver,
          _call_mark,
          _arguments,
        )
      }
    }
  }
  choices := methods_of(mut _state, _receiver._type, _name, _only)
  if len(choices) > 1 {
    mut homes: List[String] = []
    for choice in choices {
      match choice.info.home {
        TraitMethod { _trait: implemented } => mut homes.push(_state.world.names.get(implemented) or "?"),
        ImplMethod { implementation } => {
          mut home := "the type's own"
          for candidate in _state.world.impls {
            if candidate.key == implementation {
              match candidate._trait {
                Some(trait_key) => {
                  home = _state.world.names.get(trait_key) or "?"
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
    message := f"`{show(_state, _receiver._type)}` has several methods `{_name}` ({join(homes, ", ")}): name the trait, `Trait.{_name}(…)`"
    return refuse(
      mut _state,
      _position,
      message,
    )
  }
  for choice in choices {
    mut _state.solver = choice.solver
    if !choice.info.has_self {
      return refuse(
        mut _state,
        _position,
        f"`{_name}` takes no `self`: it is called on its type, `Type.{_name}(…)`",
      )
    }
    return call_function(
      mut _state,
      _position,
      choice.info,
      choice.instantiation,
      choice.target,
      _receiver,
      _call_mark,
      _arguments,
    )
  }
  match top(_state, _receiver._type) {
    TypeGeneric { .. } => {
      message_2 := f"`{show(_state, _receiver._type)}` is a type parameter with no bound that has a method `{_name}`"
      return refuse(
      mut _state,
      _position,
      message_2,
    )
    },
    _ => (),
  }
  match fields_of(_state.world, top(_state, _receiver._type)) {
    Some(fields) => if any(fields, field -> field.name == _name) && _only is None {
      callee := field_access(mut _state, _position, _receiver, _name)
      return call_value(mut _state, _position, callee, _arguments)
    },
    None => (),
  }
  message_3 := f"`{show(_state, _receiver._type)}` has no method `{_name}`"
  refuse(
    mut _state,
    _position,
    message_3,
  )
}

/// `Display.text(value)`: the type's impl of `Display`, or with none core's
/// structural one, stored as the trait's own method.
fn display(
  mut _state: State,
  _position: Int,
  _arguments: List[WrittenArgument],
) -> Typed {
  method := _state.core.display_text
  text := named(_state.core.string)
  mut operands: List[Typed] = []
  for argument in _arguments {
    mut operands.push(infer(mut _state, argument.value, None))
  }
  if len(operands) != 1 {
    return refuse(mut _state, _position, "`Display.text` takes one value")
  }
  subject := match get(operands, 0) {
    Some(operand) => operand._type,
    None => unit(),
  }
  match top(_state, subject) {
    TypeGeneric { .. } => return operator_call(mut _state, _position, method, operands),
    _ => (),
  }
  choices := impls_taking(_state, method, subject, [subject])
  if len(choices) == 1 {
    for choice in choices {
      mut _state.solver = choice.solver
      return call_of(
        mut _state,
        _position,
        choice.definition,
        method.method,
        choice.parameters,
        operands,
        text,
      )
    }
  }
  parameters_2 := parameter_keys(_state, method.method)
  call_of(
    mut _state,
    _position,
    method.method,
    method.method,
    parameters_2,
    operands,
    text,
  )
}

/// A call of an operator's trait method on operands already elaborated. The
/// impl is the one whose target and parameters take the operands; `==` with
/// no impl is core's structural equality, stored as the trait's own method.
/// When every operand is an integer literal of a type not known yet, the impl
/// is found when the definition is settled.
fn operator_call(
  mut _state: State,
  _position: Int,
  _method: OperatorMethod,
  _operands: List[Typed],
) -> Typed {
  mut declared: List[Type] = []
  for operand in _operands {
    mut declared.push(operand._type)
  }
  first := get(declared, 0) or unit()
  if any(declared, operand -> is_never(_state, operand)) {
    return Typed {
      expression: failed(mut _state, _position).expression,
      _type: never(_state),
    }
  }
  match top(_state, first) {
    TypeGeneric { index } => {
      for through in bound_traits(_state, index) {
        if through._trait == _method._trait {
          match _state.world.traits.get(through._trait) {
            Some(trait_info) => match _state.world.functions.get(_method.method) {
              Some(info) => {
                binder := match get(_state.generics, index) {
                  Some(generic) => generic.binder,
                  None => 0,
                }
                of_trait := bound_instantiation(
                  mut _state.solver,
                  trait_info,
                  first,
                  through,
                )
                instantiation := of_trait
                  + fresh_types(
                    mut _state,
                    info.generics - len(of_trait),
                  )
                mut arguments: List[Argument] = []
                mut place := 0
                for parameter in info.parameters {
                  match get(_operands, place) {
                    Some(operand) => mut arguments.push(
                      Argument {
                        parameter: parameter.key,
                        value: coerce(mut _state, operand, substitute(
                          parameter._type,
                          instantiation,
                        ), _position),
                      },
                    ),
                    None => (),
                  }
                  place += 1
                }
                result := substitute(info.result, instantiation)
                if binder >= 0 && binder < 4294967296 {
                  return Typed { expression: make(
                    mut _state,
                    _position,
                    result,
                    Call { target: Bound {
                      type_parameter: binder,
                      method: _method.method,
                    }, arguments },
                  ), _type: result }
                }
              },
              None => (),
            },
            None => (),
          }
        }
      }
      trait_name := _state.world.names.get(_method._trait) or "?"
      message := f"`{show(_state, first)}` is a type parameter: this operator needs the bound `{trait_name}` on it"
      return refuse(
        mut _state,
        _position,
        message,
      )
    },
    _ => (),
  }
  choices := impls_taking(_state, _method, first, declared)
  if len(choices) == 1 {
    for choice in choices {
      mut _state.solver = choice.solver
      return call_of(
        mut _state,
        _position,
        choice.definition,
        _method.method,
        choice.parameters,
        _operands,
        choice.result,
      )
    }
  }
  is_comparison := _method._trait == _state.core.equal._trait
    || _method._trait == _state.core.less._trait
  if all(declared, operand -> is_open_literal(_state, operand)) {
    for other in drop(declared, 1) {
      _ := unify(mut _state, first, other)
    }
    number := len(_state.deferred) + 1
    mut _state.deferred.push(
      DeferredOperator {
        position: _position,
        method: _method,
        operand: first,
        operands: len(_operands),
      },
    )
    result := if is_comparison {
      boolean(_state)
    } else {
      first
    }
    mut arguments: List[Argument] = []
    mut place := 1
    for operand in _operands {
      mut arguments.push(
        Argument { parameter: Key {
          module: deferred_module(),
          id: if place > 0 && place < 100 {
            place
          } else {
            1
          },
        }, value: operand.expression },
      )
      place += 1
    }
    id := if number > 0 && number < 4294967296 {
      number
    } else {
      1
    }
    return Typed {
      expression: make(mut _state, _position, result, Call { target: Static {
        definition: Key { module: deferred_module(), id },
        written_as: _method.method,
      }, arguments }),
      _type: result,
    }
  }
  if len(choices) > 1 {
    mut preferred: List[ImplChoice] = []
    for choice in choices {
      mut plain := true
      for operand in declared {
        if is_open_literal(_state, operand) {
          found := settled(choice.solver, operand)
          if found != named(_state.core.int)
            && found != named(_state.core.real) {
            plain = false
          }
        }
      }
      if plain {
        mut preferred.push(choice)
      }
    }
    if len(preferred) == 1 {
      for choice in preferred {
        mut _state.solver = choice.solver
        return call_of(
          mut _state,
          _position,
          choice.definition,
          _method.method,
          choice.parameters,
          _operands,
          choice.result,
        )
      }
    }
  }
  trait_name := _state.world.names.get(_method._trait) or "?"
  if len(choices) > 1 {
    return refuse(
      mut _state,
      _position,
      f"several impls of `{trait_name}` take these operands: write a literal's type, `(3: s64)`",
    )
  }
  if _method._trait == _state.core.equal._trait {
    second := get(declared, 1) or first
    if is_function(_state, first) || is_function(_state, second) {
      return refuse(mut _state, _position, "functions have no `==`")
    }
    value_2 := _state.world
    value_3 := _state.core
    if types.joined(
      mut _state.solver,
      value_2,
      value_3,
      first,
      second,
    ) is None {
      message_2 := f"`==` compares two values of one type, and these are `{show(_state, first)}` and `{show(_state, second)}`"
      return refuse(
        mut _state,
        _position,
        message_2,
      )
    }
    parameters_2 := parameter_keys(_state, _method.method)
    result_2 := boolean(_state)
    return call_of(
      mut _state,
      _position,
      _method.method,
      _method.method,
      parameters_2,
      _operands,
      result_2,
    )
  }
  mut shown: List[String] = []
  for operand in declared {
    mut shown.push(f"`{show(_state, operand)}`")
  }
  refuse(
    mut _state,
    _position,
    f"no impl of `{trait_name}` takes {join(shown, " and ")}",
  )
}

fn is_function(_state: State, _declared: Type) -> Bool {
  match top(_state, _declared) {
    TypeFunction { .. } => true,
    _ => false,
  }
}

/// `Type.name(…)`: a method of a type's own impl or of a trait it implements,
/// called on the type.
fn static_call(
  mut _state: State,
  _position: Int,
  _declared: Type,
  _name: String,
  _call_mark: ArgumentMark,
  _arguments: List[WrittenArgument],
) -> Typed {
  choices := methods_of(mut _state, _declared, _name, None)
  if len(choices) > 1 {
    message := f"`{show(_state, _declared)}` has several methods `{_name}`: name the trait"
    return refuse(
      mut _state,
      _position,
      message,
    )
  }
  for choice in choices {
    if choice.info.has_self {
      return method_as_function(
        mut _state,
        _position,
        _name,
        None,
        _call_mark,
        _arguments,
      )
    }
    mut _state.solver = choice.solver
    return call_function(
      mut _state,
      _position,
      choice.info,
      choice.instantiation,
      choice.target,
      None,
      _call_mark,
      _arguments,
    )
  }
  message_2 := f"`{show(_state, _declared)}` has no method `{_name}`"
  refuse(
    mut _state,
    _position,
    message_2,
  )
}

/// The key of an index: the one item, or a tuple of several.
fn index_key(
  mut _state: State,
  _position: Int,
  _items: List[WrittenExpression],
) -> Typed {
  if len(_items) == 1 {
    for item in _items {
      return infer(mut _state, item, None)
    }
  }
  mut nodes: List[Expression] = []
  mut declared: List[Type] = []
  for item in _items {
    typed := infer(mut _state, item, None)
    mut nodes.push(typed.expression)
    mut declared.push(typed._type)
  }
  whole := TypeTuple { elements: declared }
  Typed {
    expression: make(mut _state, _position, whole, Tuple { elements: nodes }),
    _type: whole,
  }
}

/// A written operator: a call of its trait's method, or of core's range
/// function.
fn operation(
  mut _state: State,
  _position: Int,
  _operator: Operator,
  _operands: List[WrittenExpression],
  _expected: Option[Type],
) -> Typed {
  match range_function(_state.core, _operator) {
    Some(function) => {
      mut arguments: List[WrittenArgument] = []
      for operand in _operands {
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
      return match _state.world.functions.get(function) {
        Some(info) => {
          instantiation := fresh_types(mut _state, info.generics)
          call_function(
          mut _state,
          _position,
          info,
          instantiation,
          Static { definition: function, written_as: None },
          None,
          Unmarked,
          arguments,
        )
        },
        None => refuse(mut _state, _position, "core has no range function"),
      }
    },
    None => (),
  }
  method := operator_method(_state.core, _operator) or {
    return refuse(mut _state, _position, "this operator is not known")
  }
  mut typed: List[Typed] = []
  for operand in _operands {
    negated_literal: Option[LiteralNumber] = match operand.form {
      WrittenInteger { value } => if _operator == OperatorNegate && operand.annotation is None {
        value
      } else {
        None
      },
      _ => None,
    }
    match negated_literal {
      Some(value) => mut typed.push(
        literal(mut _state, operand.position, value, true, _expected),
      ),
      None => mut typed.push(infer(mut _state, operand, None)),
    }
  }
  operator_call(mut _state, _position, method, typed)
}

/// A lambda: its parameters take the expected function type's types where
/// none is written, and its body is checked against that type's result. It
/// may read the variables in scope and never assigns them (SPEC.md 6.9).
fn lambda(
  mut _state: State,
  _position: Int,
  _parameters: List[WrittenParameter],
  _body: WrittenExpression,
  _expected: Option[Type],
) -> Typed {
  mut wanted: List[FunctionParameter] = []
  mut wanted_result: Option[Type] = None
  match _expected {
    Some(whole) => match top(_state, whole) {
      TypeFunction { parameters: known, result } => if len(known) == len(_parameters) {
        wanted = known
        wanted_result = result
      },
      _ => (),
    },
    None => (),
  }
  mark := len(_state.locals)
  saved_result := _state.result
  saved_loops := _state.loops
  returned := wanted_result or variable(mut _state)
  as_argument := _state.argument_lambda
  saved_lambda_scopes := _state.lambda_scopes
  saved_lambda_spawns := _state.lambda_spawns
  outer_depth := _state.lambda_depth
  mut _state.argument_lambda = false
  mut _state.lambda_scopes = _state.scopes
  mut _state.lambda_spawns = false
  mut _state.lambda_depth += 1
  mut _state.result = Some(returned)
  mut _state.loops = 0
  mut nodes: List[Parameter] = []
  mut declared: List[FunctionParameter] = []
  for parameter in _parameters {
    known := get(wanted, len(nodes))
    typed := match parameter._type {
      Some(written_type) => {
        given := type_node(mut _state, written_type)
        match known {
          Some(wanted_parameter) => {
            _ := fits(
              mut _state,
              wanted_parameter._type,
              given._type,
            )
          },
          None => (),
        }
        given
      },
      None => match known {
        Some(wanted_parameter) => Typed { expression: synthesized(
          mut _state,
          parameter.position,
          wanted_parameter._type,
        ), _type: wanted_parameter._type },
        None => refuse(
          mut _state,
          parameter.position,
          f"write the type of `{parameter.name}`: nothing here says what this lambda takes",
        ),
      },
    }
    mode := match known {
      Some(wanted_parameter) => {
        if parameter.mode != wanted_parameter.mode
          && parameter.mode != Plain {
          report(
            mut _state,
            parameter.position,
            "this parameter's mark differs from the expected function type's",
          )
        }
        wanted_parameter.mode
      },
      None => parameter.mode,
    }
    if parameter.default is Some(_) {
      report(
        mut _state,
        parameter.position,
        "a lambda's parameter has no default",
      )
    }
    mut nodes.push(
      Parameter {
        id: None,
        _type: typed.expression,
        mode,
        default: None,
      },
    )
    index := count_node(mut _state)
    bind_local(
      mut _state,
      parameter.position,
      parameter.name,
      index,
      typed._type,
      mode == Mutable,
      mode == Capability,
    )
    if is_written_name(parameter.name) {
      name_node(mut _state, index, parameter.name)
    }
    comment(mut _state, index, parameter.comments)
    mut declared.push(
      FunctionParameter {
        name: parameter.name,
        _type: typed._type,
        mode,
      },
    )
  }
  value := match wanted_result {
    Some(result) => Typed {
      expression: check(mut _state, _body, result),
      _type: result,
    },
    None => {
      given := infer(mut _state, _body, None)
      match resolve(_state.solver, returned) {
        TypeVariable { .. } => {
          _ := unify(mut _state, returned, given._type)
          given
        },
        _ => Typed {
          expression: coerce(mut _state, given, returned, _body.position),
          _type: returned,
        },
      }
    },
  }
  leave_scope(mut _state, mark)
  mut _state.lambda_depth -= 1
  mut _state.result = saved_result
  mut _state.loops = saved_loops
  spawns_outward := _state.lambda_spawns
  if spawns_outward && !as_argument {
    report(
      mut _state,
      _position,
      "a lambda that spawns into the scope around it can't leave that scope: it is written as an argument of a call (bound to a name: not built yet)",
    )
  }
  mut _state.lambda_scopes = saved_lambda_scopes
  mut _state.lambda_spawns = saved_lambda_spawns
    || (spawns_outward && outer_depth > 0 && saved_lambda_scopes == _state.scopes)
  whole := TypeFunction { parameters: declared, result: value._type }
  Typed { expression: make(
    mut _state,
    _position,
    whole,
    Lambda { parameters: nodes, body: value.expression },
  ), _type: whole }
}

/// Nodes for a type that was not written: an untyped lambda parameter's.
fn synthesized(mut _state: State, _position: Int, _declared: Type) -> Expression {
  kind := type_of_types(_state)
  if is_open_literal(_state, _declared) {
    return deferred_type(mut _state, _position, kind, _declared)
  }
  match settled(_state.solver, _declared) {
    TypeNamed { key, arguments } => {
      generic := make(mut _state, _position, kind, Global { key })
      if len(arguments) == 0 {
        return generic
      }
      mut nodes: List[Expression] = []
      for argument in arguments {
        mut nodes.push(synthesized(mut _state, _position, argument))
      }
      make(
        mut _state,
        _position,
        kind,
        TypeApplication { generic, arguments: nodes },
      )
    },
    TypeRecord { fields, open } => {
      mut nodes: List[Field] = []
      for field in fields {
        inner := synthesized(mut _state, _position, field._type)
        mut nodes.push(
          Field {
            id: structural_id(field.name),
            public: true,
            _type: inner,
            default: None,
          },
        )
        _ := count_node(mut _state)
      }
      make(
        mut _state,
        _position,
        kind,
        RecordType { fields: nodes, open },
      )
    },
    TypeTuple { elements } => {
      mut nodes: List[Expression] = []
      for element in elements {
        mut nodes.push(synthesized(mut _state, _position, element))
      }
      make(mut _state, _position, kind, TupleType { elements: nodes })
    },
    TypeSum { members } => {
      mut nodes: List[Expression] = []
      for member in members {
        mut nodes.push(synthesized(mut _state, _position, member))
      }
      make(mut _state, _position, kind, SumType { members: nodes })
    },
    TypeFunction { parameters, result } => {
      mut nodes: List[Parameter] = []
      for parameter in parameters {
        inner := synthesized(mut _state, _position, parameter._type)
        mut nodes.push(
          Parameter {
            id: structural_id(parameter.name),
            _type: inner,
            mode: parameter.mode,
            default: None,
          },
        )
        _ := count_node(mut _state)
      }
      inner_result := synthesized(mut _state, _position, result)
      make(
        mut _state,
        _position,
        kind,
        FunctionType { parameters: nodes, result: inner_result },
      )
    },
    TypeRefined { source, .. } => {
      mut _state.next_node += walk.size(walk.ExpressionNode(source))
      source
    },
    TypeGeneric { index } => {
      if _state.self_generic && index == 0 {
        return make(mut _state, _position, kind, SelfType)
      }
      binder := match get(_state.generics, index) {
        Some(generic) => generic.binder,
        None => 0,
      }
      form := if binder >= 0 && binder < 4294967296 {
        Local { binder }
      } else {
        Hole { choices: [] }
      }
      make(mut _state, _position, kind, form)
    },
    TypeVariable { .. } => {
      report(
        mut _state,
        _position,
        "write this parameter's type: it is not known here",
      )
      make(mut _state, _position, kind, Hole { choices: [] })
    },
  }
}

/// The type of the values a `for` goes through (SPEC.md 12.7): the `T` of the
/// `Iterable[T]` its type implements, or of the `Iterator[T]` or
/// `Iterable[T]` it is.
fn element_type(mut _state: State, _position: Int, _iterable: Type) -> Type {
  subject := top(_state, _iterable)
  match subject {
    TypeNamed { key, arguments } => {
      if key == _state.core.never {
        return never(_state)
      }
      if key == _state.core.iterable || key == _state.core.iterator {
        return get(arguments, 0) or never(_state)
      }
    },
    _ => (),
  }
  places := (_state.world.impls_of.get(_state.core.iterable) or []) + (_state.world.impls_of.get(_state.core.iterator) or [])
  for place in places {
    match get(_state.world.impls, place) {
      Some(implementation) => {
        mut trial := _state.solver
        instantiation := fresh_in(mut trial, implementation.generics)
        if types.unify(
          mut trial,
          _state.world,
          _state.core,
          subject,
          substitute(implementation.target, instantiation),
        ) {
          mut _state.solver = trial
          match get(implementation.arguments, 0) {
            Some(element) => return substitute(element, instantiation),
            None => (),
          }
        }
      },
      None => (),
    }
  }
  message := f"`for` goes through an `Iterable`, and `{show(_state, _iterable)}` implements none"
  report(
    mut _state,
    _position,
    message,
  )
  never(_state)
}

/// The type two branches give together.
fn branch_type(
  mut _state: State,
  _position: Int,
  _first: Type,
  _second: Type,
) -> Type {
  value := _state.world
  value_2 := _state.core
  types.joined(
    mut _state.solver,
    value,
    value_2,
    _first,
    _second,
  ) or {
    message := f"the branches give a `{show(_state, _first)}` and a `{show(_state, _second)}`: write the type they share"
    report(
      mut _state,
      _position,
      message,
    )
    _first
  }
}

fn block(
  mut _state: State,
  _position: Int,
  _statements: List[WrittenStatement],
  _result: Option[WrittenExpression],
  _expected: Option[Type],
) -> Typed {
  mark := len(_state.locals)
  mut stored: List[Statement] = []
  for statement in _statements {
    mut _state.exit_facts = []
    mut stored.push(statement_node(mut _state, statement))
    is_test := match statement.form {
      WrittenEvaluate { value } => value.form is (WrittenIf { .. }),
      _ => false,
    }
    if is_test {
      for fact in _state.exit_facts {
        narrow(mut _state, fact)
      }
    }
    mut _state.exit_facts = []
  }
  value := match _result {
    Some(result_written) => {
      typed := infer(mut _state, result_written, _expected)
      match _expected {
        Some(wanted) => Typed {
          expression: coerce(mut _state, typed, wanted, result_written.position),
          _type: wanted,
        },
        None => typed,
      }
    },
    None => {
      empty := Typed {
        expression: make(mut _state, _position, unit(), Tuple { elements: [] }),
        _type: unit(),
      }
      match _expected {
        Some(wanted) => Typed {
          expression: coerce(mut _state, empty, wanted, _position),
          _type: wanted,
        },
        None => empty,
      }
    },
  }
  duties_met(mut _state, mark, _position, _result)
  leave_scope(mut _state, mark)
  mut _state.exit_facts = []
  Typed { expression: make(
    mut _state,
    _position,
    value._type,
    Block { statements: stored, result: value.expression },
  ), _type: value._type }
}

fn statement_node(mut _state: State, _written: WrittenStatement) -> Statement {
  position := _written.position
  mut statement_name: Option[String] = None
  stored: Statement = match _written.form {
    WrittenBind { pattern, value } => {
      size := bind_size(mut _state, pattern) or {
        report(
          mut _state,
          pattern.position,
          "a binding's pattern can't fail: bind a name, a tuple or a record, or use `match`",
        )
        1
      }
      base := _state.next_node
      mut _state.next_node = base + size
      mutable := match pattern.form {
        WrittenBinding { mutable: is_mutable, .. } => is_mutable,
        _ => false,
      }
      typed := match pattern.annotation {
        Some(annotation) => {
          declared := annotation_type(mut _state, annotation)
          Typed {
            expression: check(mut _state, value, declared),
            _type: declared,
          }
        },
        None => {
          given := infer(mut _state, value, None)
          default_literals(mut _state, given._type)
          plain := unrefined_type(_state, given._type)
          if mutable {
            Typed {
              expression: given.expression,
              _type: as_sum(_state.world, top(_state, plain)),
            }
          } else {
            Typed { expression: given.expression, _type: plain }
          }
        },
      }
      declared := if mutable && pattern.annotation is None {
        typed._type
      } else {
        typed._type
      }
      owned_copied(mut _state, value)
      locals_before := len(_state.locals)
      bound := late_pattern(mut _state, pattern, declared, base, size)
      hold_linear(mut _state, locals_before, value)
      Bind { pattern: bound, value: typed.expression }
    },
    WrittenAssign { marked, place, value } => assignment(mut _state, position, marked, place, value),
    WrittenWhile { condition: condition_written, invariants, _decreases: decreasing, body } => {
      mark := len(_state.locals)
      tested := condition(mut _state, condition_written)
      for fact in tested.when_true {
        narrow(mut _state, fact)
      }
      mut stored_invariants: List[Expression] = []
      for invariant_ in invariants {
        expected := boolean(_state)
        mut stored_invariants.push(
          check(mut _state, invariant_, expected),
        )
      }
      mut stored_decreasing: List[Expression] = []
      for measure in decreasing {
        mut stored_decreasing.push(
          infer(mut _state, measure, None).expression,
        )
      }
      mut _state.loops += 1
      looped := infer(mut _state, body, None)
      mut _state.loops -= 1
      require_unit(
        mut _state,
        body.position,
        looped,
        "the loop's body",
      )
      leave_scope(mut _state, mark)
      While {
        condition: tested.expression,
        invariants: stored_invariants,
        _decreases: stored_decreasing,
        body: looped.expression,
      }
    },
    WrittenFor { pattern, iterable, invariants, _decreases: decreasing, unrolled, body } => {
      if unrolled {
        not_built(mut _state, position, "`comptime for`")
      }
      mark := len(_state.locals)
      size := bind_size(mut _state, pattern) or {
        report(
          mut _state,
          pattern.position,
          "a loop's pattern can't fail: bind a name, a tuple or a record",
        )
        1
      }
      base := _state.next_node
      mut _state.next_node = base + size
      source := infer(mut _state, iterable, None)
      element := match pattern.annotation {
        Some(annotation) => annotation_type(mut _state, annotation),
        None => element_type(mut _state, iterable.position, source._type),
      }
      locals_before_pattern := len(_state.locals)
      stored_pattern := late_pattern(mut _state, pattern, element, base, size)
      each_closed := loop_duty(mut _state, locals_before_pattern, iterable)
      mut stored_invariants: List[Expression] = []
      for invariant_ in invariants {
        expected_2 := boolean(_state)
        mut stored_invariants.push(
          check(mut _state, invariant_, expected_2),
        )
      }
      mut stored_decreasing: List[Expression] = []
      for measure in decreasing {
        mut stored_decreasing.push(
          infer(mut _state, measure, None).expression,
        )
      }
      mut _state.loops += 1
      looped := infer(mut _state, body, None)
      mut _state.loops -= 1
      require_unit(
        mut _state,
        body.position,
        looped,
        "the loop's body",
      )
      loop_closed(mut _state, each_closed, iterable, position)
      leave_scope(mut _state, mark)
      For {
        pattern: stored_pattern,
        iterable: source.expression,
        invariants: stored_invariants,
        _decreases: stored_decreasing,
        unrolled,
        body: looped.expression,
      }
    },
    WrittenAssert { condition: condition_written, proof } => {
      tested := logic(mut _state, condition_written).expression
      stored_proof := match proof {
        Some(steps) => Some(infer(mut _state, steps, None).expression),
        None => None,
      }
      Assert { condition: tested, proof: stored_proof }
    },
    WrittenDebug { value } => Debug { value: infer(mut _state, value, None).expression },
    WrittenEvaluate { value } => {
      typed := if value.form is (WrittenHole { .. }) {
        infer(mut _state, value, unit())
      } else {
        infer(mut _state, value, None)
      }
      require_unit(
        mut _state,
        value.position,
        typed,
        "this statement",
      )
      Evaluate { value: typed.expression }
    },
    WrittenSimplify { laws, _once: once_ } => {
      mut stored_laws: List[Expression] = []
      for used in laws {
        mut stored_laws.push(infer(mut _state, used, None).expression)
      }
      Simplify { laws: stored_laws, _once: once_ }
    },
    WrittenFact { _law: used } => tree.Fact { _law: if used.form is (WrittenHole { .. }) {
      infer(mut _state, used, unit()).expression
    } else {
      infer(mut _state, used, None).expression
    } },
    WrittenUnfold { functions } => {
      mut keys: List[Key] = []
      for function in functions {
        entry := match function.form {
          WrittenName { name } => find_global(mut _state, name),
          _ => None,
        }
        match entry {
          Some(found) => if found.kind == FunctionEntry {
            mut keys.push(found.key)
          } else {
            report(
              mut _state,
              function.position,
              "`unfold` names functions",
            )
          },
          None => report(
            mut _state,
            function.position,
            "`unfold` names a function in scope",
          ),
        }
      }
      Unfold { functions: keys }
    },
    WrittenWitness { value } => Witness { value: infer(mut _state, value, None).expression },
    WrittenAssume { condition: condition_written } => Assume {
      condition: match condition_written {
        Some(given) => Some(logic(mut _state, given).expression),
        None => None,
      },
    },
    WrittenLemma { name, condition: condition_written, proof } => {
      tested := logic(mut _state, condition_written).expression
      steps := infer(mut _state, proof, None).expression
      statement_name = name
      Lemma { condition: tested, proof: steps }
    },
    WrittenCalc { first, steps } => {
      start := infer(mut _state, first, None)
      mut stored_steps: List[tree.CalcStep] = []
      for step in steps {
        relation := match operator_method(_state.core, step.relation) {
          Some(method) => method.method,
          None => {
            report(
              mut _state,
              step.value.position,
              "a `calc` step relates by `==`, `<`, `<=`, `>` or `>=`",
            )
            no_key()
          },
        }
        value := check(mut _state, step.value, start._type)
        stored_proof := match step.proof {
          Some(by_) => Some(infer(mut _state, by_, None).expression),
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
  index := count_node(mut _state)
  comment(mut _state, index, _written.comments)
  match statement_name {
    Some(name) => {
      name_node(mut _state, index, name)
      bind_local(
        mut _state,
        position,
        name,
        index,
        unit(),
        false,
        false,
      )
    },
    None => (),
  }
  stored
}

/// The number of nodes a binding statement's pattern is stored as: None for a
/// pattern that can fail.
fn bind_size(mut _state: State, _written: WrittenPattern) -> Option[Int] {
  match _written.form {
    WrittenWildcard => 1,
    WrittenBinding { .. } => 1,
    WrittenTuplePattern { elements } => {
      mut total := 1
      for element in elements {
        total += bind_size(mut _state, element)?
      }
      total
    },
    WrittenRecordPattern { named: record_name, fields, .. } => {
      mut total := 1
      match record_name {
        Some(written_name) => match type_entry(mut _state, written_name) {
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
            total += bind_size(mut _state, inner)?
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
  mut _state: State,
  _written: WrittenPattern,
  _declared: Type,
  _base: Int,
  _size: Int,
) -> Pattern {
  after := _state.next_node
  mut _state.next_node = _base
  found := pattern_node(mut _state, _written, _declared, true)
  if _state.next_node != _base + _size && len(_state.problems) == 0 {
    report(
      mut _state,
      _written.position,
      "internal: a binding pattern's node count differs from the one reserved for it",
    )
  }
  mut _state.next_node = after
  found.pattern
}

/// A pattern matched against a value of type `expected`. A bare name is a
/// constant when it refers to an atom or a constant in scope, and a new
/// variable otherwise; with `binds`, as in a binding statement, it is always
/// a new variable.
fn pattern_node(
  mut _state: State,
  _written: WrittenPattern,
  _expected: Type,
  _binds: Bool,
) -> PatternResult {
  position := _written.position
  match _written.form {
    WrittenWildcard => {
      pattern := make_pattern(mut _state, position, _expected, Wildcard).pattern
      PatternResult { pattern, shape: ShapeAny, matched: _expected }
    },
    WrittenBinding { name, mutable } => {
      if !_binds && !(find_local(_state, name) is Some(_)) {
        match find_global(mut _state, name) {
          Some(entry) => {
            is_atom := match _state.world.members.get(entry.key) {
              Some(member) => member.payload == AtomPayload,
              None => false,
            }
            if is_atom || entry.kind == ConstantEntry {
              return constant_pattern(
                mut _state,
                position,
                WrittenExpression {
                  position,
                  annotation: None,
                  form: WrittenName { name },
                },
                _expected,
              )
            }
            if entry.kind == MemberEntry || entry.kind == TypeEntry {
              return type_pattern(mut _state, position, entry.key, _expected)
            }
          },
          None => (),
        }
      }
      binding_pattern(mut _state, position, name, mutable, _expected)
    },
    WrittenLiteralPattern { value } => constant_pattern(mut _state, position, value, _expected),
    WrittenNamedPattern { named: named_written, arguments } => {
      entry := type_entry(mut _state, named_written) or {
        return refuse_pattern(
          mut _state,
          position,
          _expected,
          "no such member is in scope",
        )
      }
      match _state.world.members.get(entry.key) {
        Some(member) => {
          instantiation := member_arguments(mut _state, member, _expected)
          own := TypeNamed { key: member.key, arguments: instantiation }
          if !fits(mut _state, own, _expected) {
            message := f"`{member.name}` is not a member of `{show(_state, _expected)}`"
            return refuse_named(
              mut _state,
              position,
              _expected,
              arguments,
              message,
            )
          }
          match member.payload {
            WrapperPayload { inner } => {
              if len(arguments) != 1 {
                return refuse_pattern(
                  mut _state,
                  position,
                  _expected,
                  f"`{member.name}` holds one value",
                )
              }
              mut held: Option[PatternResult] = None
              for argument in arguments {
                held = pattern_node(
                  mut _state,
                  argument,
                  substitute(inner, instantiation),
                  _binds,
                )
              }
              match held {
                Some(inner_result) => {
                  pattern := make_pattern(
                    mut _state,
                    position,
                    own,
                    NamedPattern {
                      named: member.key,
                      inner: inner_result.pattern,
                    },
                  ).pattern
                  PatternResult { pattern, shape: ShapeNode {
                    constructor: MemberConstructor { key: member.key },
                    parts: [inner_result.shape],
                  }, matched: own }
                },
                None => refuse_pattern(
                  mut _state,
                  position,
                  _expected,
                  "a pattern is expected",
                ),
              }
            },
            TuplePayload { elements } => {
              if len(arguments) != len(elements) {
                return refuse_pattern(
                  mut _state,
                  position,
                  _expected,
                  f"`{member.name}` holds {len(elements)} values",
                )
              }
              whole := tuple_pattern(
                mut _state,
                position,
                arguments,
                substitute_all(elements, instantiation),
                _binds,
              )
              pattern := make_pattern(mut _state, position, own, NamedPattern {
                named: member.key,
                inner: whole.pattern,
              }).pattern
              PatternResult { pattern, shape: ShapeNode {
                constructor: MemberConstructor { key: member.key },
                parts: [whole.shape],
              }, matched: own }
            },
            AtomPayload => refuse_pattern(
              mut _state,
              position,
              _expected,
              f"`{member.name}` is an atom: it holds nothing",
            ),
            RecordPayload { .. } => refuse_pattern(
              mut _state,
              position,
              _expected,
              f"`{member.name}` holds a record: write `{member.name} "
                + "{ … }`",
            ),
          }
        },
        None => {
          count := generics_of(_state, entry.key)
          match tuple_types(_state, TypeNamed {
          key: entry.key,
          arguments: fresh_types(mut _state, count),
        }) {
          Some(_) => {
            own := _expected
            elements := tuple_types(_state, own) or []
            if len(arguments) != len(elements) {
              return refuse_pattern(
                mut _state,
                position,
                _expected,
                f"this type holds {len(elements)} values",
              )
            }
            whole := tuple_pattern(
              mut _state,
              position,
              arguments,
              elements,
              _binds,
            )
            pattern := make_pattern(
              mut _state,
              position,
              own,
              NamedPattern {
                named: entry.key,
                inner: whole.pattern,
              },
            ).pattern
            PatternResult {
              pattern,
              shape: whole.shape,
              matched: own,
            }
          },
          None => refuse_pattern(
            mut _state,
            position,
            _expected,
            "this names no member of a sum and no tuple type",
          ),
        }
        },
      }
    },
    WrittenRecordPattern { named: record_name, fields, rest } => {
      mut own := _expected
      mut member_key: Option[Key] = None
      match record_name {
        Some(written_name) => {
          entry := type_entry(mut _state, written_name) or {
            return refuse_pattern(
              mut _state,
              position,
              _expected,
              "no such record type or member is in scope",
            )
          }
          match _state.world.members.get(entry.key) {
            Some(member) => {
              own = TypeNamed {
                key: member.key,
                arguments: member_arguments(mut _state, member, _expected),
              }
              member_key = member.key
            },
            None => {
              count_2 := generics_of(_state, entry.key)
              own = TypeNamed {
                key: entry.key,
                arguments: fresh_types(
                  mut _state,
                  count_2,
                ),
              }
            },
          }
          if !fits(mut _state, own, _expected) {
            message_2 := f"`{show(_state, own)}` is not a `{show(_state, _expected)}`"
            return refuse_pattern(
              mut _state,
              position,
              _expected,
              message_2,
            )
          }
        },
        None => (),
      }
      declared_fields := fields_of(_state.world, top(_state, own)) or {
        message_3 := f"`{show(_state, own)}` is not a record"
        return refuse_pattern(
          mut _state,
          position,
          _expected,
          message_3,
        )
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
                mut _state,
                inner_written,
                field._type,
                _binds,
              ),
              None => binding_pattern(
                mut _state,
                field_pattern.position,
                field_pattern.name,
                false,
                field._type,
              ),
            }
            mut stored.push(
              FieldPattern {
                field: field.key,
                pattern: inner.pattern,
              },
            )
            mut shapes.push(
              ShapeField { name: field.name, shape: inner.shape },
            )
            mut given.push(field.name)
          }
        }
        if !found {
          message_4 := f"`{show(_state, own)}` has no field `{field_pattern.name}`"
          report(
            mut _state,
            field_pattern.position,
            message_4,
          )
        }
      }
      if !rest && len(given) < len(declared_fields) {
        report(
          mut _state,
          position,
          "the pattern leaves fields out: write `..` after the last",
        )
      }
      record_pattern := make_pattern(
        mut _state,
        position,
        own,
        RecordPattern { fields: stored, rest },
      ).pattern
      match member_key {
        Some(key) => {
          pattern := make_pattern(
            mut _state,
            position,
            own,
            NamedPattern { named: key, inner: record_pattern },
          ).pattern
          PatternResult { pattern, shape: ShapeNode {
            constructor: MemberConstructor { key },
            parts: [ShapeFields { fields: shapes }],
          }, matched: own }
        },
        None => PatternResult {
          pattern: record_pattern,
          shape: ShapeFields { fields: shapes },
          matched: own,
        },
      }
    },
    WrittenTuplePattern { elements } => match tuple_types(_state, _expected) {
      Some(declared) => {
        if len(declared) != len(elements) {
          message_5 := f"`{show(_state, _expected)}` has {len(declared)} elements, and the pattern {len(elements)}"
          return refuse_pattern(
            mut _state,
            position,
            _expected,
            message_5,
          )
        }
        tuple_pattern(
          mut _state,
          position,
          elements,
          declared,
          _binds,
        )
      },
      None => {
        if is_never(_state, _expected) {
          mut unknown: List[Type] = []
          for _ in elements {
            mut unknown.push(never(_state))
          }
          return tuple_pattern(
            mut _state,
            position,
            elements,
            unknown,
            _binds,
          )
        }
        message_6 := f"a tuple pattern matches a tuple, and this is a `{show(_state, _expected)}`"
        refuse_pattern(
          mut _state,
          position,
          _expected,
          message_6,
        )
      },
    },
    WrittenListPattern { elements, rest } => {
      element := match top(_state, _expected) {
        TypeNamed { key, arguments } => if key == _state.core.list {
          get(arguments, 0)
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
            inner := pattern_node(mut _state, item, declared, _binds)
            mut stored.push(inner.pattern)
            mut shapes.push(inner.shape)
          }
          stored_rest := match rest {
            Some(rest_written) => Some(
              pattern_node(mut _state, rest_written, _expected, true).pattern,
            ),
            None => None,
          }
          pattern := make_pattern(
            mut _state,
            position,
            _expected,
            ListPattern { elements: stored, rest: stored_rest },
          ).pattern
          PatternResult {
            pattern,
            shape: ShapeNode { constructor: ListConstructor {
              length: len(elements),
              more: rest is Some(_),
            }, parts: shapes },
            matched: _expected,
          }
        },
        None => {
          message_7 := f"a list pattern matches a list, and this is a `{show(_state, _expected)}`"
          refuse_pattern(
          mut _state,
          position,
          _expected,
          message_7,
        )
        },
      }
    },
    WrittenTypeTest { name, tested } => {
      typed := type_node(mut _state, tested)
      if !fits(mut _state, typed._type, _expected) {
        message_8 := f"`{show(_state, typed._type)}` is not among the types of `{show(_state, _expected)}`"
        report(
          mut _state,
          position,
          message_8,
        )
      }
      bound := binding_pattern(
        mut _state,
        position,
        name,
        false,
        typed._type,
      )
      pattern := make_pattern(
        mut _state,
        position,
        typed._type,
        TypeTest {
          tested: typed.expression,
          binding: bound.pattern,
        },
      ).pattern
      PatternResult {
        pattern,
        shape: shape_of_type(_state, typed._type),
        matched: typed._type,
      }
    },
    WrittenAlternatives { patterns: alternatives } => {
      mut stored: List[Pattern] = []
      mut shapes: List[Shape] = []
      mut matched: List[Type] = []
      mark := len(_state.locals)
      mut first_bound: List[LocalBinding] = []
      mut place := 0
      for alternative in alternatives {
        inner := pattern_node(mut _state, alternative, _expected, false)
        mut stored.push(inner.pattern)
        mut shapes.push(inner.shape)
        if !contains(matched, inner.matched) {
          mut matched.push(inner.matched)
        }
        bound := drop(_state.locals, mark)
        if place == 0 {
          first_bound = bound
        } else {
          if len(bound) != len(first_bound) {
            report(
              mut _state,
              alternative.position,
              "each alternative binds the same variables",
            )
          }
          for binding in bound {
            mut agreed := false
            for earlier in first_bound {
              if earlier.name == binding.name {
                agreed = true
                if !unify(mut _state, earlier._type, binding._type) {
                  message_9 := f"`{binding.name}` is a `{show(_state, earlier._type)}` in the first alternative and a `{show(_state, binding._type)}` here"
                  report(
                    mut _state,
                    alternative.position,
                    message_9,
                  )
                }
              }
            }
            if !agreed {
              report(
                mut _state,
                alternative.position,
                f"`{binding.name}` is bound here and not by the first alternative",
              )
            }
          }
        }
        leave_scope(mut _state, mark)
        place += 1
      }
      for binding in first_bound {
        mut _state.locals.push(binding)
      }
      whole := if len(matched) == 1 {
        get(matched, 0) or _expected
      } else if all(
        matched,
        one -> declaring_sum(_state.world, top(_state, one)) is Some(_),
      ) {
        TypeSum { members: matched }
      } else {
        _expected
      }
      pattern := make_pattern(
        mut _state,
        position,
        _expected,
        Alternatives { patterns: stored },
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
  mut _state: State,
  _position: Int,
  _value: WrittenExpression,
  _expected: Type,
) -> PatternResult {
  typed := infer(mut _state, _value, _expected)
  mut shape: Shape = ShapeNode {
    constructor: LiteralConstructor { text: f"the value at byte {_position}" },
    parts: [],
  }
  mut matched := _expected
  match typed.expression.form {
    Global { key } => if _state.world.members.contains(key) {
      shape = ShapeNode {
        constructor: MemberConstructor { key },
        parts: [],
      }
      matched = typed._type
    } else {
      shape = ShapeNode {
        constructor: LiteralConstructor {
          text: _state.world.names.get(key) or "?",
        },
        parts: [],
      }
    },
    Integer { value: number } => {
      shape = ShapeNode {
        constructor: LiteralConstructor { text: literal_text(number, false) },
        parts: [],
      }
    },
    Text { value: text } => {
      shape = ShapeNode {
        constructor: LiteralConstructor { text: debug(text) },
        parts: [],
      }
    },
    Call { arguments, .. } => {
      for argument in arguments {
        match argument.value.form {
          Integer { value: number } => {
            shape = ShapeNode {
              constructor: LiteralConstructor {
                text: literal_text(number, true),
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
  stored := coerce_pattern_value(mut _state, typed, _expected, _position)
  pattern := make_pattern(
    mut _state,
    _position,
    matched,
    LiteralPattern { value: stored },
  ).pattern
  PatternResult { pattern, shape, matched }
}

fn coerce_pattern_value(
  mut _state: State,
  _typed: Typed,
  _expected: Type,
  _position: Int,
) -> Expression {
  if !fits(mut _state, _typed._type, _expected) {
    message := f"this pattern is a `{show(_state, _typed._type)}`, and it is matched against a `{show(_state, _expected)}`"
    report(
      mut _state,
      _position,
      message,
    )
  }
  _typed.expression
}

/// A bare name of a type or of a member that holds something: the test that
/// the value is of that type, binding nothing.
fn type_pattern(
  mut _state: State,
  _position: Int,
  _key: Key,
  _expected: Type,
) -> PatternResult {
  arguments := match _state.world.members.get(_key) {
    Some(member) => member_arguments(mut _state, member, _expected),
    None => {
      count := generics_of(_state, _key)
      fresh_types(mut _state, count)
    },
  }
  tested := TypeNamed { key: _key, arguments }
  if !fits(mut _state, tested, _expected) {
    message := f"`{show(_state, tested)}` is not among the types of `{show(_state, _expected)}`"
    report(
      mut _state,
      _position,
      message,
    )
  }
  declared_value := type_of_types(_state)
  node := make(mut _state, _position, declared_value, Global { key: _key })
  pattern := make_pattern(
    mut _state,
    _position,
    tested,
    TypeTest { tested: node, binding: None },
  ).pattern
  PatternResult {
    pattern,
    shape: shape_of_type(_state, tested),
    matched: tested,
  }
}

/// The shape of every value of a type that is a member of a sum, or a sum of
/// such.
fn shape_of_type(_state: State, _declared: Type) -> Shape {
  match flattened_members(_state.world, top(_state, _declared)) {
    Some(members) => {
      mut options: List[Shape] = []
      for member in members {
        mut options.push(shape_of_type(_state, member))
      }
      ShapeEither { options }
    },
    None => match top(_state, _declared) {
      TypeNamed { key, .. } => {
        arity := match _state.world.members.get(key) {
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
  mut _state: State,
  _position: Int,
  _name: String,
  _mutable: Bool,
  _expected: Type,
) -> PatternResult {
  made := make_pattern(mut _state, _position, _expected, Binding { mutable: _mutable })
  require_no_leading_underscore(mut _state, _position, "a variable", _name)
  bind_local(
    mut _state,
    _position,
    _name,
    made.index,
    _expected,
    _mutable,
    false,
  )
  if is_written_name(_name) {
    name_node(mut _state, made.index, _name)
  }
  PatternResult {
    pattern: made.pattern,
    shape: ShapeAny,
    matched: _expected,
  }
}

fn refuse_pattern(
  mut _state: State,
  _position: Int,
  _expected: Type,
  _message: String,
) -> PatternResult {
  report(mut _state, _position, _message)
  pattern := make_pattern(mut _state, _position, _expected, Wildcard).pattern
  PatternResult { pattern, shape: ShapeAny, matched: _expected }
}

/// Reports a named pattern that can't be matched, and still binds the
/// variables of the patterns inside it, so that each is reported once.
fn refuse_named(
  mut _state: State,
  _position: Int,
  _expected: Type,
  _inside: List[WrittenPattern],
  _message: String,
) -> PatternResult {
  for inner in _inside {
    expected_2 := never(_state)
    _ := pattern_node(mut _state, inner, expected_2, true)
  }
  refuse_pattern(mut _state, _position, _expected, _message)
}

fn tuple_pattern(
  mut _state: State,
  _position: Int,
  _elements: List[WrittenPattern],
  _declared: List[Type],
  _binds: Bool,
) -> PatternResult {
  mut stored: List[Pattern] = []
  mut shapes: List[Shape] = []
  for element in _elements {
    inner := pattern_node(
      mut _state,
      element,
      get(_declared, len(stored)) or unit(),
      _binds,
    )
    mut stored.push(inner.pattern)
    mut shapes.push(inner.shape)
  }
  whole := TypeTuple { elements: _declared }
  pattern := make_pattern(
    mut _state,
    _position,
    whole,
    TuplePattern { elements: stored },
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
  mut _state: State,
  _position: Int,
  _marked: Bool,
  _place: WrittenExpression,
  _value: WrittenExpression,
) -> Statement {
  root := place_root(_state, _place)
  match root {
    Some(binding) => {
      if !binding.mutable {
        report(
          mut _state,
          _position,
          f"`{binding.name}` is not `mut`: it can't be assigned",
        )
      }
      if binding.depth < _state.lambda_depth {
        report(
          mut _state,
          _position,
          f"a lambda can't assign `{binding.name}`, which it captures",
        )
      }
      stored_outside(mut _state, _position, binding)
    },
    None => report(
      mut _state,
      _position,
      "an assignment's place starts from a `mut` variable",
    ),
  }
  nested := match _place.form {
    WrittenBracket { base, .. } => !(base.form is (WrittenName { .. })),
    WrittenMember { base, .. } => has_bracket(base),
    _ => false,
  }
  if nested {
    if !_marked {
      report(
        mut _state,
        _position,
        "changing part of a value is marked: write `mut` before the assignment",
      )
    }
    statements := place_statements(_position, _place, _value, 1)
    return Evaluate {
      value: block(mut _state, _position, statements, None, None).expression,
    }
  }
  match _place.form {
    WrittenName { .. } => {
      if _marked {
        report(
          mut _state,
          _position,
          "a whole variable is assigned with no `mut` mark",
        )
      }
      match root {
        Some(binding) => {
          form := if binding.binder >= 0 && binding.binder < 4294967296 {
            Local { binder: binding.binder }
          } else {
            Hole { choices: [] }
          }
          target := make(mut _state, _place.position, binding.original, form)
          stored := check(mut _state, _value, binding.original)
          end_narrowing(mut _state, binding.binder)
          Assign { place: target, value: stored }
        },
        None => Evaluate { value: infer(mut _state, _value, None).expression },
      }
    },
    WrittenBracket { base, items } => {
      if !_marked {
        report(
          mut _state,
          _position,
          "changing an element is marked: write `mut` before the assignment",
        )
      }
      subject := infer(mut _state, base, None)
      key := index_key(mut _state, _place.position, items)
      mut trial := _state
      read := operator_call(
        mut trial,
        _position,
        _state.core.index_at,
        [subject, key],
      )
      given := if len(trial.problems) == len(_state.problems) {
        element := settled(trial.solver, read._type)
        if has_variable(element) {
          infer(mut _state, _value, None)
        } else {
          Typed {
            expression: check(mut _state, _value, element),
            _type: element,
          }
        }
      } else {
        infer(mut _state, _value, None)
      }
      method := _state.core.index_set
      Evaluate { value: operator_call(
        mut _state,
        _position,
        method,
        [subject, key, given],
      ).expression }
    },
    WrittenMember { base, name } => {
      if !_marked {
        report(
          mut _state,
          _position,
          "changing a field is marked: write `mut` before the assignment",
        )
      }
      subject := infer(mut _state, base, None)
      target := field_access(mut _state, _place.position, subject, name)
      Assign {
        place: target.expression,
        value: check(mut _state, _value, target._type),
      }
    },
    _ => {
      report(
        mut _state,
        _position,
        "this is no place to assign: a variable, a field or an element is",
      )
      Evaluate { value: infer(mut _state, _value, None).expression }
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
  _position: Int,
  _place: WrittenExpression,
  _value: WrittenExpression,
  _depth: Int,
) -> List[WrittenStatement] {
  match _place.form {
    WrittenBracket { base, items } => {
      if base.form is (WrittenName { .. }) {
        return [written_assign(_position, true, _place, _value)]
      }
      temporary := f"0place{_depth}"
      copy := WrittenStatement {
        position: _position,
        comments: [],
        form: WrittenBind { pattern: WrittenPattern {
          position: _position,
          annotation: None,
          form: WrittenBinding { name: temporary, mutable: true },
        }, value: base },
      }
      inner := written(_position, WrittenBracket {
        base: written(_position, WrittenName { name: temporary }),
        items,
      })
      [copy, written_assign(_position, true, inner, _value)]
        + place_statements(
          _position,
          base,
          written(_position, WrittenName { name: temporary }),
          _depth + 1,
        )
    },
    WrittenMember { base, name } => {
      if !has_bracket(base) {
        return [written_assign(_position, true, _place, _value)]
      }
      updated := written(_position, WrittenRecord { named: None, fields: [
        WrittenFieldSpread { position: _position, value: base },
        WrittenFieldGiven { position: _position, name, value: _value },
      ] })
      place_statements(_position, base, updated, _depth + 1)
    },
    _ => [written_assign(_position, false, _place, _value)],
  }
}

fn written_assign(
  _position: Int,
  _marked: Bool,
  _place: WrittenExpression,
  _value: WrittenExpression,
) -> WrittenStatement {
  WrittenStatement {
    position: _position,
    comments: [],
    form: WrittenAssign { marked: _marked, place: _place, value: _value },
  }
}

/// A condition. The variables its `is` patterns bind stay in scope for the
/// caller to cut back; so do the narrowings an `&&` makes for its right side.
fn condition(mut _state: State, _written: WrittenExpression) -> Conditioned {
  position := _written.position
  truth := boolean(_state)
  match _written.form {
    WrittenIs { subject, pattern } => {
      typed := infer(mut _state, subject, None)
      binder := local_binder(_state, subject)
      found := pattern_node(mut _state, pattern, typed._type, false)
      expression := make(
        mut _state,
        position,
        truth,
        Is { subject: typed.expression, pattern: found.pattern },
      )
      mut when_true: List[Fact] = []
      mut when_false: List[Fact] = []
      match binder {
        Some(index) => {
          mut when_true.push(
            Fact { binder: index, narrowed: found.matched },
          )
          match without(_state, typed._type, found.matched) {
            Some(left) => mut when_false.push(Fact { binder: index, narrowed: left }),
            None => (),
          }
        },
        None => (),
      }
      Conditioned { expression, when_true, when_false }
    },
    WrittenNot { value } => {
      mark := len(_state.locals)
      inner := condition(mut _state, value)
      leave_scope(mut _state, mark)
      Conditioned { expression: make(
        mut _state,
        position,
        truth,
        Not { value: inner.expression },
      ), when_true: inner.when_false, when_false: inner.when_true }
    },
    WrittenAnd { left, right } => {
      first := condition(mut _state, left)
      for fact in first.when_true {
        narrow(mut _state, fact)
      }
      second := condition(mut _state, right)
      Conditioned { expression: make(
        mut _state,
        position,
        truth,
        And { left: first.expression, right: second.expression },
      ), when_true: first.when_true + second.when_true, when_false: [] }
    },
    WrittenOr { left, right } => {
      mark := len(_state.locals)
      first := condition(mut _state, left)
      leave_scope(mut _state, mark)
      for fact in first.when_false {
        narrow(mut _state, fact)
      }
      second := condition(mut _state, right)
      leave_scope(mut _state, mark)
      Conditioned { expression: make(
        mut _state,
        position,
        truth,
        Or { left: first.expression, right: second.expression },
      ), when_true: [], when_false: first.when_false + second.when_false }
    },
    WrittenImplies { left, right } => {
      mark := len(_state.locals)
      first := condition(mut _state, left)
      for fact in first.when_true {
        narrow(mut _state, fact)
      }
      second := condition(mut _state, right)
      leave_scope(mut _state, mark)
      Conditioned { expression: make(
        mut _state,
        position,
        truth,
        Implies { left: first.expression, right: second.expression },
      ), when_true: [], when_false: [] }
    },
    WrittenIff { left, right } => {
      first := logic(mut _state, left)
      second := logic(mut _state, right)
      Conditioned { expression: make(
        mut _state,
        position,
        truth,
        Iff { left: first.expression, right: second.expression },
      ), when_true: [], when_false: [] }
    },
    _ => Conditioned {
      expression: check(mut _state, _written, truth),
      when_true: [],
      when_false: [],
    },
  }
}

fn local_binder(_state: State, _written: WrittenExpression) -> Option[Int] {
  match _written.form {
    WrittenName { name } => match find_local(_state, name) {
      Some(binding) => binding.binder,
      None => None,
    },
    _ => None,
  }
}

/// The type a sum has without what a pattern matched: None when nothing is
/// known to be left out.
fn without(_state: State, _whole: Type, _matched: Type) -> Option[Type] {
  members := flattened_members(_state.world, top(_state, _whole))?
  taken: List[Type] = flattened_members(_state.world, top(_state, _matched)) or {
    [top(_state, _matched)]
  }
  mut taken_keys: List[Key] = []
  for member in taken {
    match top(_state, member) {
      TypeNamed { key, .. } => mut taken_keys.push(key),
      _ => return None,
    }
  }
  mut left: List[Type] = []
  for member in members {
    match top(_state, member) {
      TypeNamed { key, .. } => if !contains(taken_keys, key) {
        mut left.push(member)
      },
      _ => mut left.push(member),
    }
  }
  if len(left) == len(members) {
    return None
  }
  if len(left) == 1 {
    for member in left {
      return member
    }
  }
  TypeSum { members: left }
}

/// A condition used as a value: what it binds and narrows ends with it.
fn logic(mut _state: State, _written: WrittenExpression) -> Typed {
  mark := len(_state.locals)
  tested := condition(mut _state, _written)
  leave_scope(mut _state, mark)
  Typed { expression: tested.expression, _type: boolean(_state) }
}

fn require_unit(mut _state: State, _position: Int, _typed: Typed, _what: String) {
  is_task := match top(_state, _typed._type) {
    TypeNamed { key, .. } => key == _state.core.task,
    _ => false,
  }
  if !is_never(_state, _typed._type)
    && !is_task
    && !fits(mut _state, _typed._type, unit()) {
    message := f"{_what} gives a `{show(_state, _typed._type)}` that is thrown away: write `_ := …`"
    report(
      mut _state,
      _position,
      message,
    )
  }
}

fn conditional(
  mut _state: State,
  _position: Int,
  _tested_written: WrittenExpression,
  _then: WrittenExpression,
  _otherwise: Option[WrittenExpression],
  _expected: Option[Type],
) -> Typed {
  mark := len(_state.locals)
  tested := condition(mut _state, _tested_written)
  for fact in tested.when_true {
    narrow(mut _state, fact)
  }
  linear_before := _state.linear
  first := infer(mut _state, _then, _expected)
  first_value := match _expected {
    Some(wanted) => coerce(mut _state, first, wanted, _then.position),
    None => first.expression,
  }
  leave_scope(mut _state, mark)
  linear_first := _state.linear
  mut _state.linear = linear_before
  for fact in tested.when_false {
    narrow(mut _state, fact)
  }
  second := match _otherwise {
    Some(other) => infer(mut _state, other, _expected),
    None => Typed {
      expression: make(mut _state, _position, unit(), Tuple { elements: [] }),
      _type: unit(),
    },
  }
  second_value := match _expected {
    Some(wanted) => coerce(mut _state, second, wanted, _position),
    None => second.expression,
  }
  leave_scope(mut _state, mark)
  declared := _expected or {
    branch_type(
      mut _state,
      _position,
      first._type,
      second._type,
    )
  }
  if _expected is None {
    widen(mut _state, first_value, declared)
    widen(mut _state, second_value, declared)
  }
  first_leaves := is_never(_state, first._type)
  second_leaves := is_never(_state, second._type)
  mut linear_ends: List[List[Linear]] = []
  if !first_leaves {
    mut linear_ends.push(linear_first)
  }
  if !second_leaves {
    mut linear_ends.push(_state.linear)
  }
  mut _state.linear = merged_linear(linear_before, linear_ends)
  mut _state.exit_facts = if first_leaves && !second_leaves {
    tested.when_false
  } else if second_leaves && !first_leaves {
    tested.when_true
  } else {
    []
  }
  Typed { expression: make(mut _state, _position, declared, If {
    condition: tested.expression,
    then: first_value,
    otherwise: second_value,
  }), _type: declared }
}

/// `x except { arms }` as the form that leaves the errors its arms don't
/// cover (SPEC.md 2.9): `match x { Ok(v) => Ok(v), Err(e) => match e { P =>
/// Ok(b), …, r => Err(r) } }`. None for any other expression.
fn rest_of_errors(_whole: WrittenExpression) -> Option[WrittenExpression] {
  match _whole.form {
    WrittenMatch { subject, name, arms } => {
      if len(arms) != 2 {
        return None
      }
      first := get(arms, 0)?
      second := get(arms, 1)?
      caught := match second.pattern {
        Some(pattern) => match pattern.form {
          WrittenNamedPattern { named: constructor, arguments } => match constructor.form {
            WrittenCore { item } => item == CoreErr
              && match get(arguments, 0) {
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
                body: wrapped_in(arm.body, CoreOk),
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
                written(position, WrittenName { name: "0rest" }),
                CoreErr,
              ),
            },
          )
          inner := written(position, WrittenMatch {
            subject: inner_subject,
            name: inner_name,
            arms: wrapped,
          })
          WrittenExpression {
            position,
            annotation: _whole.annotation,
            form: WrittenMatch { subject, name, arms: [WrittenArm {
              ...first,
              body: wrapped_in(first.body, CoreOk),
            }, WrittenArm { ...second, body: inner }] },
          }
        },
        _ => None,
      }
    },
    _ => None,
  }
}

fn wrapped_in(_value: WrittenExpression, _item: CoreItem) -> WrittenExpression {
  written(_value.position, WrittenApply {
    function: written(_value.position, WrittenCore { item: _item }),
    arguments: [WrittenArgument {
      position: _value.position,
      name: None,
      mark: Unmarked,
      spread: false,
      value: _value,
    }],
  })
}

fn matching(
  mut _state: State,
  _position: Int,
  _subject_written: WrittenExpression,
  _name: Option[String],
  _arms: List[WrittenArm],
  _expected: Option[Type],
) -> Typed {
  subject := infer(mut _state, _subject_written, None)
  mark := len(_state.locals)
  binder := local_binder(_state, _subject_written)
  stored_name := match _name {
    Some(given) => Some(binding_pattern(
      mut _state,
      _position,
      given,
      false,
      subject._type,
    ).pattern),
    None => None,
  }
  mut rows: List[Shape] = []
  mut stored: List[Arm] = []
  mut declared: Option[Type] = _expected
  mut conditions := false
  subject_type := settled(_state.solver, subject._type)
  from_sugar := match get(_arms, 0) {
    Some(first_arm) => match first_arm.pattern {
      Some(first_pattern) => match first_pattern.form {
        WrittenNamedPattern { arguments, .. } => match get(arguments, 0) {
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
    as_sum(_state.world, top(_state, subject._type))
  } else {
    subject._type
  }
  mut remaining := subject._type
  linear_before := _state.linear
  mut linear_ends: List[List[Linear]] = []
  for arm in _arms {
    mut _state.linear = linear_before
    arm_mark := len(_state.locals)
    found := match arm.pattern {
      Some(pattern_written) => {
        left := match pattern_written.form {
          WrittenBinding { .. } => remaining,
          _ => matched_against,
        }
        pattern_node(mut _state, pattern_written, left, false)
      },
      None => {
        pattern := make_pattern(
          mut _state,
          arm.position,
          subject._type,
          Wildcard,
        ).pattern
        PatternResult {
          pattern,
          shape: ShapeAny,
          matched: subject._type,
        }
      },
    }
    if !from_sugar
      && !is_never(_state, subject._type)
      && !reachable(
        _state.world,
        _state.core,
        rows,
        found.shape,
        subject_type,
      ) {
      report(
        mut _state,
        arm.position,
        "no value reaches this arm: the arms before it match everything it does",
      )
    }
    match binder {
      Some(index) => narrow(
        mut _state,
        Fact { binder: index, narrowed: found.matched },
      ),
      None => (),
    }
    stored_condition := match arm.condition {
      Some(condition_written) => {
        saved := _state.it_type
        if arm.pattern is None {
          mut _state.it_type = Some(subject._type)
        }
        tested := condition(mut _state, condition_written)
        mut _state.it_type = saved
        conditions = true
        Some(tested.expression)
      },
      None => {
        mut rows.push(found.shape)
        match without(_state, remaining, found.matched) {
          Some(left) => {
            remaining = left
          },
          None => (),
        }
        None
      },
    }
    body := infer(mut _state, arm.body, _expected)
    value := match _expected {
      Some(wanted) => coerce(mut _state, body, wanted, arm.body.position),
      None => {
        declared = match declared {
          Some(earlier) => branch_type(
            mut _state,
            arm.body.position,
            earlier,
            body._type,
          ),
          None => body._type,
        }
        body.expression
      },
    }
    mut stored.push(
      Arm {
        pattern: found.pattern,
        condition: stored_condition,
        body: value,
      },
    )
    index := count_node(mut _state)
    comment(mut _state, index, arm.comments)
    leave_scope(mut _state, arm_mark)
    if !is_never(_state, body._type) {
      mut linear_ends.push(_state.linear)
    }
  }
  leave_scope(mut _state, mark)
  mut _state.linear = merged_linear(linear_before, linear_ends)
  if !is_never(_state, subject._type) {
    match uncovered(_state.world, _state.core, rows, subject_type) {
      Some(example) => {
        note := if conditions {
          " (an arm with a `where` is left to `verify`, which is not built: it covers nothing here)"
        } else {
          ""
        }
        mut _state.uncovered.push(_position)
        report(
          mut _state,
          _position,
          f"the match does not cover `{example}`{note}",
        )
      },
      None => (),
    }
  }
  whole := declared or never(_state)
  if _expected is None {
    for arm in stored {
      widen(mut _state, arm.body, whole)
    }
  }
  mut _state.exit_facts = []
  Typed { expression: make(mut _state, _position, whole, Match {
    subject: subject.expression,
    name: stored_name,
    arms: stored,
  }), _type: whole }
}


/// Whether a type holds a value of the type with a key: itself, a type argument, a field, an element or a member's contents.
pub fn type_holds(_state: State, _declared: Type, _key: Key) -> Bool {
  mut seen: List[Key] = []
  holds_key(_state, _declared, _key, mut seen)
}

/// `type_holds`, with the named types already looked into: each is looked into once.
fn holds_key(_state: State, _declared: Type, _key: Key, mut _seen: List[Key]) -> Bool {
  whole := top(_state, _declared)
  match whole {
    TypeNamed { key, arguments } => {
      if key == _key {
        return true
      }
      for argument in arguments {
        if holds_key(_state, argument, _key, mut _seen) {
          return true
        }
      }
      if contains(_seen, key) {
        return false
      }
      mut _seen.push(key)
      for field in fields_of(_state.world, whole) or [] {
        if holds_key(_state, field._type, _key, mut _seen) {
          return true
        }
      }
      for element in tuple_types(_state, whole) or [] {
        if holds_key(_state, element, _key, mut _seen) {
          return true
        }
      }
      match _state.world.members.get(key) {
        Some(member) => match member.payload {
          WrapperPayload { inner } => holds_key(_state, substitute(inner, arguments), _key, mut _seen),
          _ => false,
        },
        None => {
          for member in flattened_members(_state.world, whole) or [] {
            if holds_key(_state, member, _key, mut _seen) {
              return true
            }
          }
          false
        },
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        if holds_key(_state, field._type, _key, mut _seen) {
          return true
        }
      }
      false
    },
    TypeTuple { elements } => {
      for element in elements {
        if holds_key(_state, element, _key, mut _seen) {
          return true
        }
      }
      false
    },
    TypeSum { members } => {
      for member in members {
        if holds_key(_state, member, _key, mut _seen) {
          return true
        }
      }
      false
    },
    TypeFunction { .. } => false,
    TypeRefined { base, .. } => holds_key(_state, base, _key, mut _seen),
    TypeGeneric { .. } => false,
    TypeVariable { .. } => false,
  }
}

/// `scope { body }` (SPEC.md 9.1): the body's value, once every task spawned in it has ended. A task's handle can't leave it.
fn scope_block(mut _state: State, _position: Int, _body: WrittenExpression, _expected: Option[Type]) -> Typed {
  mut _state.scopes += 1
  typed := infer(mut _state, _body, _expected)
  value := match _expected {
    Some(wanted) => coerce(mut _state, typed, wanted, _body.position),
    None => typed.expression,
  }
  declared := _expected or typed._type
  mut _state.scopes -= 1
  mut still_lent: List[Lent] = []
  for entry in _state.lent {
    if entry.scopes <= _state.scopes {
      mut still_lent.push(entry)
    }
  }
  mut _state.lent = still_lent
  if type_holds(_state, declared, _state.core.task) {
    report(mut _state, _position, "a task's handle can't leave its scope: this scope's value holds a `Task`")
  }
  Typed { expression: make(mut _state, _position, declared, tree.Scope { body: value }), _type: declared }
}

/// The body of a task (SPEC.md 9.1): a body of its own, which `return`, `!` and `?` end with a value and no `break` leaves.
fn task_body(mut _state: State, _task: WrittenExpression) -> Typed {
  saved_result := _state.result
  saved_loops := _state.loops
  saved_arenas := _state.arenas
  returned := variable(mut _state)
  saved_around := _state.loops_around_task
  mut _state.result = Some(returned)
  mut _state.loops_around_task = _state.loops
  mut _state.loops = 0
  mut _state.arenas = 0
  mut _state.task_depth += 1
  saved_task := _state.current_task
  mut _state.task_serial += 1
  mut _state.current_task = _state.task_serial
  given := infer(mut _state, _task, None)
  mut _state.current_task = saved_task
  typed := if unify(mut _state, returned, given._type) {
    given
  } else {
    Typed { expression: coerce(mut _state, given, returned, _task.position), _type: returned }
  }
  mut _state.task_depth -= 1
  mut _state.loops_around_task = saved_around
  mut _state.result = saved_result
  mut _state.loops = saved_loops
  mut _state.arenas = saved_arenas
  typed
}

/// A variable a task's body uses from outside it (SPEC.md 9.1, 9.6, 10.4): never a `mut` one, never a task's handle, and a frozen name only when the task ends inside the name's block.
fn captured_by_task(mut _state: State, _position: Int, _binding: LocalBinding) {
  if _binding.mutable {
    report(mut _state, _position, f"a task can't capture `{_binding.name}`, which is `mut`: bind its value to a name first")
  }
  if type_holds(_state, _binding._type, _state.core.task) {
    report(mut _state, _position, f"a task's handle can't be captured by another task: `{_binding.name}` holds a `Task`")
  }
  for name in _state.frozen_names {
    if name.binder == _binding.binder && name.scopes >= _state.scopes {
      report(mut _state, _position, f"`{_binding.name}` is frozen: a task that uses it is spawned in a `scope` inside the `frozen` block, so that it ends before the block does")
    }
  }
}

/// `spawn e`, `supervised spawn(stack: s, on: p) e` (SPEC.md 9.1, 9.2): the task's handle, a `Task[T]`, or a `Task[Result[T, Panic]]` for a supervised one.
fn spawned(mut _state: State, _position: Int, _is_supervised: Bool, _stack: Option[WrittenExpression], _on: Option[WrittenExpression], _task: WrittenExpression) -> Typed {
  if _state.scopes == 0 {
    report(mut _state, _position, "`spawn` is written inside a `scope` block of the same function, so that the task ends before the call does")
  }
  if _state.lambda_depth > 0 && _state.scopes == _state.lambda_scopes {
    mut _state.lambda_spawns = true
  }
  size_type := named(_state.core.int)
  place_type := named(_state.core.placement)
  stack := match _stack {
    Some(size) => Some(check(mut _state, size, size_type)),
    None => None,
  }
  on := match _on {
    Some(place) => Some(check(mut _state, place, place_type)),
    None => None,
  }
  body := task_body(mut _state, _task)
  result := if _is_supervised {
    TypeNamed { key: _state.core.result, arguments: [body._type, named(_state.core.panic_type)] }
  } else {
    body._type
  }
  declared := TypeNamed { key: _state.core.task, arguments: [result] }
  Typed {
    expression: make(mut _state, _position, declared, tree.Spawn { _supervised: _is_supervised, stack, on, task: body.expression }),
    _type: declared,
  }
}

/// What `await` gives for a value of a type: a task's value, and for a tuple or a list of handles the tuple or list of theirs.
fn await_type(_state: State, _declared: Type) -> Option[Type] {
  match top(_state, _declared) {
    TypeNamed { key, arguments } => {
      if key == _state.core.task {
        return get(arguments, 0)
      }
      if key == _state.core.list {
        inner := await_type(_state, get(arguments, 0)?)?
        return Some(TypeNamed { key, arguments: [inner] })
      }
      None
    },
    TypeTuple { elements } => {
      mut values: List[Type] = []
      for element in elements {
        mut values.push(await_type(_state, element)?)
      }
      if len(values) == 0 {
        None
      } else {
        Some(TypeTuple { elements: values })
      }
    },
    _ => None,
  }
}

/// `await h` (SPEC.md 9.1).
fn awaited(mut _state: State, _position: Int, _tasks: WrittenExpression) -> Typed {
  typed := infer(mut _state, _tasks, None)
  if is_never(_state, typed._type) {
    return failed(mut _state, _position)
  }
  shown := show(_state, typed._type)
  declared := await_type(_state, typed._type) or {
    return refuse(mut _state, _position, f"`await` waits for a task, or a tuple or a list of tasks, and this is a `{shown}`")
  }
  Typed { expression: make(mut _state, _position, declared, tree.Await { tasks: typed.expression }), _type: declared }
}

/// The value an arm's body gives, checked against the type expected or joined with the arms before.
fn arm_value(mut _state: State, _body: WrittenExpression, _expected: Option[Type], _so_far: Option[Type]) -> Typed {
  body := infer(mut _state, _body, _expected)
  match _expected {
    Some(wanted) => Typed { expression: coerce(mut _state, body, wanted, _body.position), _type: wanted },
    None => match _so_far {
      Some(earlier) => Typed { expression: body.expression, _type: branch_type(mut _state, _body.position, earlier, body._type) },
      None => body,
    },
  }
}

/// `select { operation as binding => body, … }` (SPEC.md 9.4): a `recv` arm binds the `Option[T]`, a `send` arm must bind its `Result[(), NoReceiver]`, a clock's `after` arm binds nothing.
fn selected(mut _state: State, _position: Int, _arms: List[WrittenSelectArm], _expected: Option[Type]) -> Typed {
  mut stored: List[tree.SelectArm] = []
  mut declared: Option[Type] = _expected
  for arm in _arms {
    mark := len(_state.locals)
    operation := infer(mut _state, arm.operation, None)
    is_deadline := match top(_state, operation._type) {
      TypeNamed { key, .. } => key == _state.core.deadline,
      _ => false,
    }
    is_send := match top(_state, operation._type) {
      TypeNamed { key, arguments } => key == _state.core.result && match get(arguments, 1) {
        Some(error) => match top(_state, error) {
          TypeNamed { key: error_key, .. } => error_key == _state.core.no_receiver,
          _ => false,
        },
        None => false,
      },
      _ => false,
    }
    is_receive := match top(_state, operation._type) {
      TypeNamed { key, .. } => key == _state.core.option,
      _ => false,
    }
    if !is_deadline && !is_send && !is_receive && !is_never(_state, operation._type) {
      shown := show(_state, operation._type)
      report(mut _state, arm.position, f"a `select` arm is a `recv`, a `send` or a clock's `after`, and this gives a `{shown}`")
    }
    if is_deadline && arm.binding is Some(_) {
      report(mut _state, arm.position, "a clock's `after` binds nothing")
    }
    if is_send && arm.binding is None {
      report(mut _state, arm.position, "a `send` arm binds what the send gave: `… as sent => …`")
    }
    binding := match arm.binding {
      Some(pattern) => Some(pattern_node(mut _state, pattern, operation._type, true).pattern),
      None => None,
    }
    body := arm_value(mut _state, arm.body, _expected, declared)
    declared = Some(body._type)
    mut stored.push(tree.SelectArm { operation: operation.expression, binding, body: body.expression })
    _ := count_node(mut _state)
    leave_scope(mut _state, mark)
  }
  whole := declared or never(_state)
  Typed { expression: make(mut _state, _position, whole, tree.Select { arms: stored }), _type: whole }
}

/// `race { task as binding => body, … }` (SPEC.md 9.5): each arm's operation runs as a task; a supervised arm binds a `Result[T, Panic]`, a clock's `after` arm binds nothing.
fn raced(mut _state: State, _position: Int, _arms: List[WrittenRaceArm], _expected: Option[Type]) -> Typed {
  mut stored: List[tree.RaceArm] = []
  mut declared: Option[Type] = _expected
  for arm in _arms {
    mark := len(_state.locals)
    task := task_body(mut _state, arm.task)
    is_deadline := match top(_state, task._type) {
      TypeNamed { key, .. } => key == _state.core.deadline,
      _ => false,
    }
    if is_deadline && arm.binding is Some(_) {
      report(mut _state, arm.position, "a clock's `after` binds nothing")
    }
    bound := if arm._supervised {
      TypeNamed { key: _state.core.result, arguments: [task._type, named(_state.core.panic_type)] }
    } else {
      task._type
    }
    binding := match arm.binding {
      Some(pattern) => Some(pattern_node(mut _state, pattern, bound, true).pattern),
      None => None,
    }
    body := arm_value(mut _state, arm.body, _expected, declared)
    declared = Some(body._type)
    mut stored.push(tree.RaceArm { _supervised: arm._supervised, task: task.expression, binding, body: body.expression })
    _ := count_node(mut _state)
    leave_scope(mut _state, mark)
  }
  whole := declared or never(_state)
  Typed { expression: make(mut _state, _position, whole, tree.Race { arms: stored }), _type: whole }
}

/// `arena { body }` (SPEC.md 10.3): the body's value, which leaves by copy.
fn arena_block(mut _state: State, _position: Int, _body: WrittenExpression, _expected: Option[Type]) -> Typed {
  mut _state.arenas += 1
  typed := infer(mut _state, _body, _expected)
  value := match _expected {
    Some(wanted) => coerce(mut _state, typed, wanted, _body.position),
    None => typed.expression,
  }
  declared := _expected or typed._type
  mut _state.arenas -= 1
  Typed { expression: make(mut _state, _position, declared, tree.Arena { body: value }), _type: declared }
}

/// Whether an expression may give the value a name holds, or a value that holds it: the name, a part of it, a value built around it, or a block, an `if` or a `match` that gives one.
fn carries(_written: WrittenExpression, _name: String) -> Bool {
  match _written.form {
    WrittenName { name } => name == _name,
    WrittenMember { base, .. } => carries(base, _name),
    WrittenBracket { base, .. } => carries(base, _name),
    WrittenTupleElement { tuple, .. } => carries(tuple, _name),
    WrittenTuple { elements } => any(elements, element -> carries(element, _name)),
    WrittenList { elements } => any(elements, element -> carries(element, _name)),
    WrittenRecord { fields, .. } => any(fields, field -> match field {
      WrittenFieldGiven { name, value, .. } => match value {
        Some(given) => carries(given, _name),
        None => name == _name,
      },
      WrittenFieldSpread { value, .. } => carries(value, _name),
    }),
    WrittenApply { function, arguments } => match function.form {
      WrittenCore { .. } => any(arguments, argument -> carries(argument.value, _name)),
      _ => false,
    },
    WrittenMarked { value, .. } => carries(value, _name),
    WrittenBlock { result, .. } => match result {
      Some(value) => carries(value, _name),
      None => false,
    },
    WrittenIf { then, otherwise, .. } => carries(then, _name) || match otherwise {
      Some(other) => carries(other, _name),
      None => false,
    },
    WrittenMatch { arms, .. } => any(arms, arm -> carries(arm.body, _name)),
    _ => false,
  }
}

/// Reports a frozen name that an expression would take out of its block (SPEC.md 10.4).
fn frozen_stays(mut _state: State, _written: WrittenExpression, _how: String) {
  for name in _state.frozen_names {
    for binding in _state.locals {
      if binding.binder == name.binder && !binding.narrowing && carries(_written, binding.name) {
        report(mut _state, _written.position, f"`{binding.name}` is frozen: it can't leave its `frozen` block, and here it would {_how}")
      }
    }
  }
}

/// `frozen e as name { body }` (SPEC.md 10.4): the body with `name` bound to a frozen copy of `e`'s value, which any task may read and nothing takes out of the block.
fn frozen_block(mut _state: State, _position: Int, _value: WrittenExpression, _name: String, _body: WrittenExpression, _expected: Option[Type]) -> Typed {
  value := infer(mut _state, _value, None)
  if type_holds(_state, value._type, _state.core.sender) || type_holds(_state, value._type, _state.core.receiver) || type_holds(_state, value._type, _state.core.task) {
    report(mut _state, _value.position, "a value that holds a channel's end or a task's handle can't be frozen")
  }
  mark := len(_state.locals)
  bound := binding_pattern(mut _state, _position, _name, false, value._type)
  binder := _state.next_node - 1
  mut _state.frozen_names.push(FrozenName { binder, scopes: _state.scopes })
  typed := infer(mut _state, _body, _expected)
  body := match _expected {
    Some(wanted) => coerce(mut _state, typed, wanted, _body.position),
    None => typed.expression,
  }
  declared := _expected or typed._type
  if carries(_body, _name) {
    report(mut _state, _body.position, f"`{_name}` is frozen: it can't leave its `frozen` block, and here it would be the block's value")
  }
  leave_scope(mut _state, mark)
  mut _state.frozen_names = take(_state.frozen_names, len(_state.frozen_names) - 1)
  Typed { expression: make(mut _state, _position, declared, tree.Frozen { value: value.expression, binding: bound.pattern, body }), _type: declared }
}


/// Whether a value of a type carries the duty to close it (SPEC.md 9.3): it holds a `Sender`, or its type implements `Resource`. A `Reply` carries none.
fn has_duty(_state: State, _declared: Type) -> Bool {
  subject := top(_state, _declared)
  match subject {
    TypeNamed { key, .. } => {
      if key == _state.core.reply {
        return false
      }
    },
    _ => (),
  }
  if type_holds(_state, subject, _state.core.sender) {
    return true
  }
  match subject {
    TypeNamed { .. } => meets(_state, _state.solver, subject, world.TraitBound { _trait: _state.core.resource_close._trait, arguments: [] }, 0),
    _ => false,
  }
}

fn is_owned(_state: State, _declared: Type) -> Bool {
  match top(_state, _declared) {
    TypeNamed { key, .. } => key == _state.core.owned,
    _ => false,
  }
}

/// Starts following the variables a binding just made that are given up once: those with the duty to close, outside a task's body, and the `Owned` ones.
fn hold_linear(mut _state: State, _locals_before: Int, _value: WrittenExpression) {
  mut place := _locals_before
  for binding in drop(_state.locals, _locals_before) {
    duty := has_duty(_state, binding._type) && _state.task_depth == 0 && !is_borrowed(_state, _value)
    if duty || is_owned(_state, binding._type) {
      mut _state.linear.push(Linear { binder: binding.binder, name: binding.name, duty, gone: None, loops: _state.loops, local: place })
    }
    place += 1
  }
}

/// Whether a binding's value is a variable or a part of one: a second name for a value another name answers for.
fn is_borrowed(_state: State, _value: WrittenExpression) -> Bool {
  match _value.form {
    WrittenName { name } => find_local(_state, name) is Some(_),
    WrittenMember { base, .. } => is_borrowed(_state, base),
    WrittenBracket { base, .. } => is_borrowed(_state, base),
    _ => false,
  }
}

/// A use of a variable that is followed: refused after its close or its move; a task that captures one with a duty, outside any loop begun since it was bound, takes the duty (SPEC.md 9.3).
fn used_linear(mut _state: State, _position: Int, _binding: LocalBinding) {
  mut changed: List[Linear] = []
  mut problem: Option[String] = None
  for entry in _state.linear {
    if entry.binder == _binding.binder {
      match entry.gone {
        Some(_) => {
          problem = if entry.duty {
            Some(f"`{entry.name}` is used after it was closed or given to a task")
          } else {
            Some(f"`{entry.name}` was moved: it can't be used after its `move`")
          }
          mut changed.push(entry)
        },
        None => {
          if entry.duty && _binding.task < _state.task_depth && _state.loops_around_task == entry.loops {
            mut changed.push(Linear { ...entry, gone: Some(_position) })
          } else {
            mut changed.push(entry)
          }
        },
      }
    } else {
      mut changed.push(entry)
    }
  }
  mut _state.linear = changed
  match problem {
    Some(message) => report(mut _state, _position, message),
    None => (),
  }
}

/// Marks a followed variable as given up at a place.
fn give_up(mut _state: State, _binder: Int, _position: Int) {
  mut changed: List[Linear] = []
  for entry in _state.linear {
    if entry.binder == _binder && entry.gone is None {
      mut changed.push(Linear { ...entry, gone: Some(_position) })
    } else {
      mut changed.push(entry)
    }
  }
  mut _state.linear = changed
}

/// `move x` (SPEC.md 10.7): `x` is an `Owned` variable, and is not used again.
fn moved(mut _state: State, _position: Int, _value: WrittenExpression) {
  match _value.form {
    WrittenName { name } => match find_local(_state, name) {
      Some(binding) => {
        if is_owned(_state, binding._type) {
          give_up(mut _state, binding.binder, _position)
        } else {
          shown := show(_state, binding._type)
          report(mut _state, _position, f"`move` gives an `Owned` value away, and `{name}` is a `{shown}`")
        }
      },
      None => (),
    },
    _ => report(mut _state, _position, "`move` is written before a variable"),
  }
}

/// Refuses an `Owned` variable given to a new name with no `move` (SPEC.md 10.7).
fn owned_copied(mut _state: State, _value: WrittenExpression) {
  match _value.form {
    WrittenName { name } => match find_local(_state, name) {
      Some(binding) => {
        if is_owned(_state, binding._type) {
          report(mut _state, _value.position, f"`{name}` is `Owned`: write `move {name}` to give it away")
        }
      },
      None => (),
    },
    _ => (),
  }
}

/// After a call: a `close` of a followed variable ends its duty, and a message sent on a channel holds no `Sender` (SPEC.md 9.3).
fn after_call(mut _state: State, _position: Int, _info: FunctionInfo, _instantiation: List[Type], _target: Target, _receiver: Option[Typed], _values: List[Argument]) {
  closes := match _target {
    Static { written_as, .. } => written_as == Some(_state.core.resource_close.method),
    _ => false,
  }
  if closes {
    match get(_values, 0) {
      Some(first) => match first.value.form {
        Local { binder } => give_up(mut _state, binder, _position),
        _ => (),
      },
      None => (),
    }
  }
  stores := match get(_info.parameters, 0) {
    Some(first_parameter) => first_parameter.mode == Mutable && _receiver is Some(_),
    None => false,
  }
  if stores {
    match get(_values, 0) {
      Some(first) => match first.value.form {
        Local { binder } => {
          for binding in _state.locals {
            if binding.binder == binder && !binding.narrowing {
              stored_outside(mut _state, _position, binding)
            }
          }
        },
        _ => (),
      },
      None => (),
    }
    for stored_value in drop(_values, 1) {
      match stored_value.value.form {
        Local { binder } => give_up(mut _state, binder, _position),
        _ => (),
      }
    }
  }
  match _receiver {
    Some(receiver) => {
      on_sender := match top(_state, receiver._type) {
        TypeNamed { key, .. } => key == _state.core.sender,
        _ => false,
      }
      own_method := match _target {
        Static { written_as, .. } => written_as is None,
        _ => false,
      }
      if on_sender && own_method {
        for parameter in drop(_info.parameters, 1) {
          sent := substitute(parameter._type, _instantiation)
          if type_holds(_state, sent, _state.core.sender) {
            report(mut _state, _position, "a message can't hold a `Sender`: nobody could meet its duty to close (a request that needs an answer carries a `Reply`)")
          }
        }
      }
    },
    None => (),
  }
}

/// What a set of followed variables is after branches that each end somewhere: a duty is met when every branch met it, and an `Owned` value is gone when any branch moved it. With no branch that goes on, it is as before.
fn merged_linear(_before: List[Linear], _ends: List[List[Linear]]) -> List[Linear] {
  if len(_ends) == 0 {
    return _before
  }
  mut merged: List[Linear] = []
  for entry in _before {
    mut gone_in_all: Option[Int] = entry.gone
    mut gone_in_any: Option[Int] = entry.gone
    mut first := true
    for branch in _ends {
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
    all_gone := all(_ends, branch -> any(branch, other -> other.binder == entry.binder && other.gone is Some(_)))
    mut merged.push(Linear { ...entry, gone: if entry.duty { if all_gone { gone_in_all } else { entry.gone } } else { gone_in_any } })
  }
  merged
}

/// At a block's end: each variable bound in it that still has its duty must be the block's value, which hands the duty on (SPEC.md 9.3).
fn duties_met(mut _state: State, _mark: Int, _position: Int, _result: Option[WrittenExpression]) {
  mut kept: List[Linear] = []
  mut open: List[String] = []
  for entry in _state.linear {
    if entry.local >= _mark {
      handed := match _result {
        Some(value) => carries(value, entry.name),
        None => false,
      }
      if entry.duty && entry.gone is None && !handed {
        mut open.push(entry.name)
      }
    } else {
      mut kept.push(entry)
    }
  }
  mut _state.linear = kept
  for name in open {
    report(mut _state, _position, f"`{name}` holds something to close, and a path out of this block neither closes it, nor returns it, nor gives it to a task")
  }
}

/// At a `return`: each variable that still has its duty is in the value returned. A `return` that a `!` or a `?` stands for closes what the block holds.
fn duties_at_return(mut _state: State, _position: Int, _value: Option[WrittenExpression]) {
  from_sugar := match _value {
    Some(value) => match value.form {
      WrittenApply { arguments, .. } => any(arguments, argument -> match argument.value.form {
        WrittenName { name } => name == "0error",
        _ => false,
      }),
      WrittenCore { .. } => true,
      _ => false,
    },
    None => false,
  }
  if from_sugar || _state.task_depth > 0 {
    return
  }
  mut open: List[String] = []
  for entry in _state.linear {
    handed := match _value {
      Some(value) => carries(value, entry.name),
      None => false,
    }
    if entry.duty && entry.gone is None && !handed {
      mut open.push(entry.name)
    }
  }
  for name in open {
    report(mut _state, _position, f"`{name}` holds something to close, and this `return` neither closes it nor returns it")
  }
}


/// The law named `name` of a trait: of the one given, or of a trait some type parameter in scope is bound by (SPEC.md 8.4: a generic law follows from its bounds' laws).
fn bound_law(_state: State, _name: String, _only: Option[Key]) -> Option[Key] {
  mut traits: List[Key] = []
  match _only {
    Some(key) => mut traits.push(key),
    None => {
      mut index := 0
      for _ in _state.generics {
        for through in bound_traits(_state, index) {
          mut traits.push(through._trait)
        }
        index += 1
      }
    },
  }
  for key in traits {
    match _state.world.traits.get(key) {
      Some(info) => match method_named(info.laws, _name) {
        Some(stated) => return Some(stated),
        None => (),
      },
      None => (),
    }
  }
  None
}

/// Whether a do-nothing mock can give a value of a type (SPEC.md 6.10): `()`, `None`, a number's 0, `false`, an empty text or collection, a record or a tuple of such, and a `Result` whose success has one or whose error has a member with nothing to fill.
fn has_zero(_state: State, _declared: Type, _depth: Int) -> Bool {
  if _depth > 6 {
    return false
  }
  match resolve(_state.solver, _declared) {
    TypeRefined { .. } => return false,
    _ => (),
  }
  whole := top(_state, _declared)
  match whole {
    TypeTuple { elements } => all(elements, element -> has_zero(_state, element, _depth + 1)),
    TypeRecord { fields, .. } => all(fields, field -> has_zero(_state, field._type, _depth + 1)),
    TypeNamed { key, arguments } => {
      keys := _state.core
      if key == keys.option || key == keys.bool || key == keys.string || key == keys.list || key == keys.dict || key == keys.set || is_number(keys, key) {
        return true
      }
      if key == keys.result {
        success := get(arguments, 0) or whole
        failure := get(arguments, 1) or whole
        return has_zero(_state, success, _depth + 1) || has_empty_member(_state, failure)
      }
      match _state.world.types.get(key) {
        Some(info) => match info.shape {
          world.RecordShape { fields } => all(fields, field -> field.has_default || has_zero(_state, substitute(field._type, arguments), _depth + 1)),
          world.TupleShape { elements } => all(elements, element -> has_zero(_state, substitute(element, arguments), _depth + 1)),
          _ => false,
        },
        None => false,
      }
    },
    _ => false,
  }
}

/// Whether an error type has a member a do-nothing mock can give: an atom, or the type itself when it is one.
fn has_empty_member(_state: State, _declared: Type) -> Bool {
  members := flattened_members(_state.world, top(_state, _declared)) or [top(_state, _declared)]
  any(members, member -> match top(_state, member) {
    TypeNamed { key, .. } => match _state.world.members.get(key) {
      Some(found) => found.payload == AtomPayload,
      None => false,
    },
    _ => false,
  })
}

/// Refuses a do-nothing mock of a trait one of whose methods gives a type with no zero.
fn mock_has_zeros(mut _state: State, _position: Int, _declared: Type) {
  match top(_state, _declared) {
    TypeNamed { key, arguments } => match _state.world.traits.get(key) {
      Some(info) => {
        mut instantiation: List[Type] = [top(_state, _declared)]
        for argument in arguments {
          mut instantiation.push(argument)
        }
        mut without: List[String] = []
        for method in info.methods {
          match _state.world.functions.get(method.key) {
            Some(method_info) => {
              result := substitute(method_info.result, instantiation)
              if !is_never(_state, result) && !has_zero(_state, result, 0) {
                shown := show(_state, result)
                mut without.push(f"`{method.name}` gives a `{shown}`")
              }
            },
            None => (),
          }
        }
        for message in without {
          report(mut _state, _position, f"a do-nothing mock has nothing to give here: {message}, which has no zero")
        }
      },
      None => (),
    },
    _ => (),
  }
}


/// A trait's law named as a value in a proof (`simplify by combine_associative`): the law for the type parameter in scope that the trait bounds, when there is one.
fn law_value(mut _state: State, _position: Int, _stated: Key) -> Typed {
  info := _state.world.functions.get(_stated) or {
    return refuse(mut _state, _position, "this law is not known")
  }
  mut instantiation: List[Type] = []
  mut index := 0
  for _ in _state.generics {
    for through in bound_traits(_state, index) {
      if len(instantiation) == 0 {
        match _state.world.traits.get(through._trait) {
          Some(trait_info) => if any(trait_info.laws, stated -> stated.key == _stated) {
            mut instantiation.push(TypeGeneric { index })
          },
          None => (),
        }
      }
    }
    index += 1
  }
  for extra in fresh_types(mut _state, info.generics - len(instantiation)) {
    mut instantiation.push(extra)
  }
  declared := function_type(info, instantiation)
  close_unknowns(mut _state, declared)
  Typed { expression: make(mut _state, _position, declared, Global { key: _stated }), _type: declared }
}

/// SPEC.md 9.16 `handles_stay_in_scope`: a scope's value holds no task's handle, or the scope was refused.
law handles_stay_in_scope(state: State, position: Int, body: WrittenExpression, expected: Option[Type])
  holds {
    mut after := state
    typed := scope_block(mut after, position, body, expected)
    !type_holds(after, typed._type, after.core.task) || len(after.problems) > len(state.problems)
  }

/// SPEC.md 9.16 `close_duty_met`: past a block's end, no variable bound in it is left with a duty; one that was neither closed, returned nor given to a task was reported.
law close_duty_met(state: State, mark: Int, position: Int, result: Option[WrittenExpression])
  holds {
    mut after := state
    duties_met(mut after, mark, position, result)
    all(after.linear, entry -> entry.local < mark)
  }

/// Branches that all end elsewhere leave the followed variables as they were.
law no_branch_changes_nothing(before: List[Linear])
  holds merged_linear(before, []) == before

/// SPEC.md 9.16 `no_sender_in_messages`: a type that holds no `Sender` is one a message may have, and `Sender` itself is never one.
law sender_holds_sender(state: State, arguments: List[Type])
  holds type_holds(state, TypeNamed { key: state.core.sender, arguments }, state.core.sender)

/// `move e` (SPEC.md 10.7, to try): the value given away, stored as a `Move` node; `e` is an `Owned` variable, which nothing uses after.
fn moved_value(mut _state: State, _position: Int, _value: WrittenExpression, _expected: Option[Type]) -> Typed {
  typed := infer(mut _state, _value, _expected)
  moved(mut _state, _position, _value)
  Typed { expression: make(mut _state, _position, typed._type, tree.Move { value: typed.expression }), _type: typed._type }
}


/// For a loop over a variable that holds things to close: starts following the loop's variable, so that a body that closes each is seen (SPEC.md 9.3: `for tx in senders { tx.close() }`). Gives that variable's binder.
fn loop_duty(mut _state: State, _locals_before: Int, _iterable: WrittenExpression) -> Option[Int] {
  held := match _iterable.form {
    WrittenName { name } => match find_local(_state, name) {
      Some(binding) => any(_state.linear, entry -> entry.binder == binding.binder && entry.duty && entry.gone is None),
      None => false,
    },
    _ => false,
  }
  if !held {
    return None
  }
  mut place := _locals_before
  for binding in drop(_state.locals, _locals_before) {
    if has_duty(_state, binding._type) {
      mut _state.linear.push(Linear { binder: binding.binder, name: binding.name, duty: false, gone: None, loops: _state.loops + 1, local: place })
      return Some(binding.binder)
    }
    place += 1
  }
  None
}

/// After such a loop: when its body closed each one, the variable looped over has met its duty.
fn loop_closed(mut _state: State, _each: Option[Int], _iterable: WrittenExpression, _position: Int) {
  each := _each or {
    return
  }
  closed := any(_state.linear, entry -> entry.binder == each && entry.gone is Some(_))
  mut kept: List[Linear] = []
  for entry in _state.linear {
    if entry.binder != each {
      mut kept.push(entry)
    }
  }
  mut _state.linear = kept
  if closed {
    match _iterable.form {
      WrittenName { name } => match find_local(_state, name) {
        Some(binding) => give_up(mut _state, binding.binder, _position),
        None => (),
      },
      _ => (),
    }
  }
}


/// A task's handle can't be stored in a value made outside its scope (SPEC.md 9.1): a variable bound outside the innermost `scope` block that holds a `Task` is not changed inside it.
fn stored_outside(mut _state: State, _position: Int, _binding: LocalBinding) {
  if _binding.scopes < _state.scopes && type_holds(_state, _binding._type, _state.core.task) {
    report(
      mut _state,
      _position,
      f"a task's handle can't be stored outside its scope: `{_binding.name}` holds a `Task` and was made outside this `scope`",
    )
  }
}


/// Whether a capability changes state of its own (SPEC.md 6.9): one of the methods of its trait, or of a capability trait its type implements, takes `mut self`.
fn changes_own_state(_state: State, _declared: Type) -> Bool {
  match top(_state, _declared) {
    TypeNamed { key, arguments } => {
      if key == _state.core.option || key == _state.core.result {
        return any(arguments, argument -> changes_own_state(_state, argument))
      }
      mut traits: List[Key] = [key]
      for implementation in _state.world.impls {
        match implementation._trait {
          Some(implemented) => match implementation.target {
            TypeNamed { key: target_key, .. } => if target_key == key && !contains(traits, implemented) {
              mut traits.push(implemented)
            },
            _ => (),
          },
          None => (),
        }
      }
      mut place := 0
      while place < len(traits) {
        current := get(traits, place) or key
        match _state.world.traits.get(current) {
          Some(info) => {
            for method in info.methods {
              match _state.world.functions.get(method.key) {
                Some(function) => match get(function.parameters, 0) {
                  Some(first) => if first.mode == Mutable {
                    return true
                  },
                  None => (),
                },
                None => (),
              }
            }
            for parent in info.supertraits {
              if !contains(traits, parent) {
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
    TypeRecord { fields, .. } => any(fields, field -> changes_own_state(_state, field._type)),
    _ => false,
  }
}

/// A use of a capability (SPEC.md 6.9, capabilities and tasks): one that changes state of its own is lent to the first task of a scope that uses it, and nothing else uses it until that scope ends.
fn capability_used(mut _state: State, _position: Int, _binding: LocalBinding) {
  if !changes_own_state(_state, _binding._type) {
    return
  }
  for entry in _state.lent {
    if entry.binder == _binding.binder {
      if entry.task != _state.current_task {
        report(
          mut _state,
          _position,
          f"`{_binding.name}` is lent to a task: a capability that changes state of its own is used by one task at a time, here until the task's scope ends (until the task is awaited: not built yet)",
        )
      }
      return
    }
  }
  if _binding.task < _state.task_depth {
    mut _state.lent.push(Lent { binder: _binding.binder, task: _state.current_task, scopes: _state.scopes })
  }
}


/// Gives a branch the type of its `if` or `match`, as it has when that type is written: the branch's block, and the branches inside it. A branch that leaves keeps `Never`.
fn widen(mut _state: State, _branch: Expression, _declared: Type) {
  inner := match _branch.form {
    Block { result, .. } => [result],
    If { then, otherwise, .. } => [then, otherwise],
    Match { arms, .. } => map(arms, arm -> arm.body),
    _ => return,
  }
  match _branch._type {
    Some(placeholder) => match placeholder.form {
      tree.Atom { id } => {
        place := id - 1
        own := get(_state.slots, place) or return
        if is_never(_state, own) {
          return
        }
        mut _state.slots[place] = _declared
      },
      _ => (),
    },
    None => (),
  }
  for each in inner {
    widen(mut _state, each, _declared)
  }
}
