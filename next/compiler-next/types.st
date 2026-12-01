//! Type equality, subtyping and unification (SPEC.md 6.2, 6.4), and the stored expression of a type.

use tree
use tree.{
  Key,
  Expression,
  ExpressionForm,
  Global,
  Local,
  SelfType,
  RecordType,
  TupleType,
  SumType,
  FunctionType,
  TypeApplication,
  Hole,
  Field,
  Parameter,
  Plain,
  Mutable,
  Capability,
  AtComptime,
}
use world.{
  World,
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
  unrefined,
  flattened_members,
  declaring_sum,
  fields_of,
  structural_id,
  substitute,
}
use builtin_keys.{CoreKeys, integer_type}

/// What unification has found: the type of each variable that has one, and
/// which variables stand for an integer literal's type.
pub type Solver = {
  pub bindings: List[Option[Type]],
  pub integer: List[Bool],
  pub decimal: List[Bool],
  pub cyclic: Bool,
}

pub fn empty_solver() -> Solver {
  Solver { bindings: [], integer: [], decimal: [], cyclic: false }
}

/// A new type variable for a decimal literal's type: it can only become a
/// float type or `Real`.
pub fn fresh_decimal(mut _solver: Solver) -> Type {
  index := _solver.bindings.len()
  mut _solver.bindings.push(None)
  mut _solver.integer.push(false)
  mut _solver.decimal.push(true)
  TypeVariable { index }
}

/// The type both types fit, when one fits the other or both are members of
/// one sum: what the branches of an `if` or a `match` give together.
pub fn joined(
  mut solver: Solver,
  world: World,
  core: CoreKeys,
  left, right: Type,
) -> Option[Type] {
  if is_never(solver, world, core, declared: left) {
    return right
  }
  if is_never(solver, world, core, declared: right) {
    return left
  }
  mut trial := solver
  if fits(solver: mut trial, world, core, actual: right, expected: left) {
    solver = trial
    return left
  }
  trial = solver
  if fits(solver: mut trial, world, core, actual: left, expected: right) {
    solver = trial
    return right
  }
  wide := as_sum(world, declared: head(solver, world, declared: left))
  trial = solver
  if fits(solver: mut trial, world, core, actual: left, expected: wide)
    && fits(solver: mut trial, world, core, actual: right, expected: wide) {
    solver = trial
    return wide
  }
  None
}

fn is_never(
  solver: Solver,
  world: World,
  core: CoreKeys,
  declared: Type,
) -> Bool {
  match head(solver, world, declared) {
    TypeNamed { key, .. } => key == core.never,
    _ => false,
  }
}

/// A type as subtyping and unification compare it: its head variable resolved
/// and its refinements left out.
pub fn head(solver: Solver, world: World, declared: Type) -> Type {
  resolved := resolve(solver, declared)
  match resolved {
    TypeRefined { base, .. } => head(solver, world, declared: base),
    TypeNamed { .. } => {
      plain := unrefined(world, declared: resolved)
      if plain == resolved {
        resolved
      } else {
        head(solver, world, declared: plain)
      }
    },
    _ => resolved,
  }
}

/// `type` with a variable at its head replaced by what it was unified with,
/// as far as that is known.
pub fn resolve(solver: Solver, declared: Type) -> Type {
  match declared {
    TypeVariable { index } => match solver.bindings.get(index) {
      Some(Some(bound)) => resolve(solver, declared: bound),
      _ => declared,
    },
    _ => declared,
  }
}

/// Subtyping (SPEC.md 6.2), giving variables their types on the way: whether
/// a value of `actual` can stand where `expected` is asked. Refinements are
/// left out on both sides: only the base types are compared. Type arguments
/// must be equal (variance is not built).
pub fn fits(
  mut solver: Solver,
  world: World,
  core: CoreKeys,
  actual, expected: Type,
) -> Bool {
  given := head(solver, world, declared: actual)
  wanted := head(solver, world, declared: expected)
  match given {
    TypeVariable { index } => return bind(
      mut solver,
      core,
      index,
      bound: wanted,
    ),
    _ => (),
  }
  match given {
    TypeNamed { key, .. } => if key == core.never {
      return true
    },
    _ => (),
  }
  match wanted {
    TypeVariable { index } => return bind(
      mut solver,
      core,
      index,
      bound: widened(world, core, declared: given),
    ),
    _ => (),
  }
  match flattened_members(world, declared: wanted) {
    Some(wanted_members) => {
      match given {
        TypeNamed { key, arguments } => match wanted {
          TypeNamed { key: wanted_key, arguments: wanted_arguments } => if key
            == wanted_key {
            return fits_arguments(
              mut solver,
              world,
              core,
              key,
              given: arguments,
              wanted: wanted_arguments,
            )
          },
          _ => (),
        },
        _ => (),
      }
      match flattened_members(world, declared: given) {
        Some(given_members) => {
          for member in given_members {
            if !fits_a_member(
              mut solver,
              world,
              core,
              given: member,
              members: wanted_members,
            ) {
              return false
            }
          }
          true
        },
        None => fits_a_member(
          mut solver,
          world,
          core,
          given,
          members: wanted_members,
        ),
      }
    },
    None => fits_plain(mut solver, world, core, given, wanted),
  }
}

/// Gives the variable `index` the type `bound`: refused when the variable is
/// inside it, when an integer literal's variable would become a type that is
/// neither a machine integer nor `Int`, or a decimal literal's one that is
/// neither a float nor `Real`.
fn bind(mut solver: Solver, core: CoreKeys, index: Int, bound: Type) -> Bool {
  is_integer := solver.integer.get(index) or false
  is_decimal := solver.decimal.get(index) or false
  match bound {
    TypeVariable { index: other } => {
      if other == index {
        return true
      }
      if other >= 0
        && other < solver.integer.len()
        && other < solver.decimal.len() {
        other_integer := solver.integer.get(other) or false
        other_decimal := solver.decimal.get(other) or false
        if is_integer && other_decimal || is_decimal && other_integer {
          return false
        }
        if is_integer {
          mut solver.integer[other] = true
          ()
        }
        if is_decimal {
          mut solver.decimal[other] = true
          ()
        }
      }
    },
    _ => {
      if occurs(solver, index, declared: bound) {
        mut solver.cyclic = true
        return false
      }
      if is_integer || is_decimal {
        match bound {
          TypeNamed { key, .. } => {
            if is_integer
              && integer_type(core, key) is None
              && key != core.int {
              return false
            }
            if is_decimal && key != core.real && !core.floats.contains(key) {
              return false
            }
          },
          _ => return false,
        }
      }
    },
  }
  if index >= 0 && index < solver.bindings.len() {
    mut solver.bindings[index] = Some(bound)
    true
  } else {
    false
  }
}

/// The occurs check: whether the variable `index` is inside `type`.
pub fn occurs(solver: Solver, index: Int, declared: Type) -> Bool {
  match resolve(solver, declared) {
    TypeNamed { arguments, .. } => arguments.any(
      argument -> occurs(solver, index, declared: argument),
    ),
    TypeRecord { fields, .. } => fields.any(
      field -> occurs(solver, index, declared: field.type_),
    ),
    TypeTuple { elements } => elements.any(
      element -> occurs(solver, index, declared: element),
    ),
    TypeSum { members } => members.any(
      member -> occurs(solver, index, declared: member),
    ),
    TypeFunction { parameters, result } => parameters.any(
      parameter -> occurs(solver, index, declared: parameter.type_),
    )
      || occurs(solver, index, declared: result),
    TypeRefined { base, .. } => occurs(solver, index, declared: base),
    TypeGeneric { .. } => false,
    TypeVariable { index: other } => other == index,
  }
}

/// What a type variable is given when a value of a type meets it: a member of
/// `Bool`, `Option` or `Result` as its sum, so that later values of the other
/// members fit; any other type as it is.
pub fn widened(world: World, core: CoreKeys, declared: Type) -> Type {
  match declaring_sum(world, declared) {
    Some(TypeNamed { key, arguments }) => if key == core.bool
      || key == core.option
      || key == core.result {
      TypeNamed { key, arguments }
    } else {
      declared
    },
    _ => declared,
  }
}

/// The type arguments of one generic type, compared by the variance of each
/// parameter (SPEC.md 6.2 rule 6): a subtype for a covariant one, a supertype
/// for a contravariant one, the same type for an invariant one.
fn fits_arguments(
  mut solver: Solver,
  world: World,
  core: CoreKeys,
  key: Key,
  given, wanted: List[Type],
) -> Bool {
  if given.len() != wanted.len() {
    return false
  }
  variances := variances_of(world, key)
  mut index := 0
  for item in given {
    other := wanted.get(index) or item
    held := match variances.get(index) or tree.Invariant {
      tree.Covariant => fits(
        mut solver,
        world,
        core,
        actual: item,
        expected: other,
      ),
      tree.Contravariant => fits(
        mut solver,
        world,
        core,
        actual: other,
        expected: item,
      ),
      tree.Invariant => unify(
        mut solver,
        world,
        core,
        left: item,
        right: other,
      ),
    }
    if !held {
      return false
    }
    index += 1
  }
  true
}

/// The variance of each type parameter of a type, or of the sum a member was
/// declared in.
fn variances_of(world: World, key: Key) -> List[tree.Variance] {
  match world.types.get(key) {
    Some(info) => info.variances,
    None => match world.members.get(key) {
      Some(member) => match world.types.get(member.sum) {
        Some(info) => info.variances,
        None => [],
      },
      None => [],
    },
  }
}

/// Makes two types equal by giving variables their types; false, with nothing
/// to rely on in `solver`, when they can't be. Two sums are equal when each
/// holds the other's members.
pub fn unify(
  mut solver: Solver,
  world: World,
  core: CoreKeys,
  left, right: Type,
) -> Bool {
  first := head(solver, world, declared: left)
  second := head(solver, world, declared: right)
  match first {
    TypeVariable { index } => return bind(
      mut solver,
      core,
      index,
      bound: second,
    ),
    _ => (),
  }
  match second {
    TypeVariable { index } => return bind(
      mut solver,
      core,
      index,
      bound: first,
    ),
    _ => (),
  }
  match first {
    TypeNamed { key, arguments } => match second {
      TypeNamed { key: other_key, arguments: other_arguments } => {
        if key == other_key {
          return unify_all(
            mut solver,
            world,
            core,
            left: arguments,
            right: other_arguments,
          )
        }
        if is_sum(world, declared: first) && is_sum(world, declared: second) {
          return fits(mut solver, world, core, actual: first, expected: second)
            && fits(mut solver, world, core, actual: second, expected: first)
        }
        false
      },
      TypeSum { .. } => is_sum(world, declared: first)
        && fits(mut solver, world, core, actual: first, expected: second)
        && fits(mut solver, world, core, actual: second, expected: first),
      _ => false,
    },
    TypeSum { .. } => is_sum(world, declared: second)
      && fits(mut solver, world, core, actual: first, expected: second)
      && fits(mut solver, world, core, actual: second, expected: first),
    TypeTuple { elements } => match second {
      TypeTuple { elements: other_elements } => unify_all(
        mut solver,
        world,
        core,
        left: elements,
        right: other_elements,
      ),
      _ => false,
    },
    TypeRecord { fields, open } => match second {
      TypeRecord { fields: other_fields, open: other_open } => {
        if open != other_open || fields.len() != other_fields.len() {
          return false
        }
        mut index := 0
        for field in fields {
          other := other_fields.get(index) or field
          if field.name != other.name
            || !unify(
              mut solver,
              world,
              core,
              left: field.type_,
              right: other.type_,
            ) {
            return false
          }
          index += 1
        }
        true
      },
      _ => false,
    },
    TypeFunction { parameters, result } => match second {
      TypeFunction { parameters: other_parameters, result: other_result } => {
        if parameters.len() != other_parameters.len() {
          return false
        }
        mut index := 0
        for parameter in parameters {
          other := other_parameters.get(index) or parameter
          if parameter.mode != other.mode
            || !unify(
              mut solver,
              world,
              core,
              left: parameter.type_,
              right: other.type_,
            ) {
            return false
          }
          index += 1
        }
        unify(mut solver, world, core, left: result, right: other_result)
      },
      _ => false,
    },
    TypeGeneric { index } => match second {
      TypeGeneric { index: other } => index == other,
      _ => false,
    },
    TypeRefined { .. } => false,
    TypeVariable { .. } => false,
  }
}

fn unify_all(
  mut solver: Solver,
  world: World,
  core: CoreKeys,
  left, right: List[Type],
) -> Bool {
  if left.len() != right.len() {
    return false
  }
  mut index := 0
  for item in left {
    other := right.get(index) or item
    if !unify(mut solver, world, core, left: item, right: other) {
      return false
    }
    index += 1
  }
  true
}

fn is_sum(world: World, declared: Type) -> Bool {
  flattened_members(world, declared) is Some(_)
}

fn fits_a_member(
  mut solver: Solver,
  world: World,
  core: CoreKeys,
  given: Type,
  members: List[Type],
) -> Bool {
  for member in members {
    mut trial := solver
    wanted := head(solver: trial, world, declared: member)
    if fits_plain(solver: mut trial, world, core, given, wanted) {
      solver = trial
      return true
    }
  }
  false
}

fn fits_plain(
  mut solver: Solver,
  world: World,
  core: CoreKeys,
  given, wanted: Type,
) -> Bool {
  match wanted {
    TypeVariable { index } => return bind(
      mut solver,
      core,
      index,
      bound: widened(world, core, declared: given),
    ),
    _ => (),
  }
  match given {
    TypeVariable { index } => bind(mut solver, core, index, bound: wanted),
    TypeNamed { key, arguments } => match wanted {
      TypeNamed { key: wanted_key, arguments: wanted_arguments } => {
        if key == wanted_key {
          return fits_arguments(
            mut solver,
            world,
            core,
            key,
            given: arguments,
            wanted: wanted_arguments,
          )
        }
        world.traits.contains(wanted_key)
          && implements(
            mut solver,
            world,
            core,
            given,
            wanted: wanted_key,
            wanted_arguments,
          )
      },
      TypeRecord { fields, open } => open
        && has_fields(mut solver, world, core, given, fields),
      _ => false,
    },
    TypeTuple { elements } => match wanted {
      TypeTuple { elements: wanted_elements } => {
        if elements.len() != wanted_elements.len() {
          return false
        }
        mut index := 0
        for element in elements {
          other := wanted_elements.get(index) or element
          if !fits(mut solver, world, core, actual: element, expected: other) {
            return false
          }
          index += 1
        }
        true
      },
      _ => false,
    },
    TypeRecord { .. } => match wanted {
      TypeRecord { fields, open } => if open {
        has_fields(mut solver, world, core, given, fields)
      } else {
        unify(mut solver, world, core, left: given, right: wanted)
      },
      _ => false,
    },
    TypeFunction { parameters, result } => match wanted {
      TypeFunction { parameters: wanted_parameters, result: wanted_result } => {
        if parameters.len() != wanted_parameters.len() {
          return false
        }
        mut index := 0
        for parameter in parameters {
          other := wanted_parameters.get(index) or parameter
          if parameter.mode != other.mode {
            return false
          }
          if parameter.mode == Mutable {
            if !unify(
              mut solver,
              world,
              core,
              left: parameter.type_,
              right: other.type_,
            ) {
              return false
            }
          } else if !fits(
            mut solver,
            world,
            core,
            actual: other.type_,
            expected: parameter.type_,
          ) {
            return false
          }
          index += 1
        }
        fits(mut solver, world, core, actual: result, expected: wanted_result)
      },
      _ => false,
    },
    TypeGeneric { index } => match wanted {
      TypeGeneric { index: other } => index == other,
      _ => false,
    },
    TypeSum { .. } => false,
    TypeRefined { .. } => false,
  }
}

/// Whether a type implements a trait, by an impl or by being a value of a
/// trait below it (SPEC.md 6.2 rule 8).
pub fn implements(
  mut solver: Solver,
  world: World,
  core: CoreKeys,
  given: Type,
  wanted: Key,
  wanted_arguments: List[Type],
) -> Bool {
  match given {
    TypeNamed { key, .. } => {
      mut above := [key]
      mut place := 0
      while place < above.len() {
        match world.traits.get(above.get(place) or key) {
          Some(info) => {
            for parent in info.supertraits {
              if parent == wanted {
                return true
              }
              if !above.contains(parent) {
                mut above.push(parent)
              }
            }
          },
          None => (),
        }
        place += 1
      }
    },
    _ => (),
  }
  for place in world.impls_of.get(wanted) or [] {
    match world.impls.get(place) {
      Some(implementation) => {
        mut trial := solver
        mut instantiation: List[Type] = []
        mut count := 0
        while count < implementation.generics {
          mut instantiation.push(fresh(solver: mut trial, integer: false))
          count += 1
        }
        if unify(
          solver: mut trial,
          world,
          core,
          left: given,
          right: substitute(
            declared: implementation.target,
            arguments: instantiation,
          ),
        )
          && same_arguments(
            solver: mut trial,
            world,
            core,
            given: implementation.arguments,
            instantiation,
            wanted: wanted_arguments,
          ) {
          solver = trial
          return true
        }
        mut wide := solver
        mut wide_instantiation: List[Type] = []
        count = 0
        while count < implementation.generics {
          mut wide_instantiation.push(fresh(solver: mut wide, integer: false))
          count += 1
        }
        if unify(
          solver: mut wide,
          world,
          core,
          left: as_sum(world, declared: given),
          right: substitute(
            declared: implementation.target,
            arguments: wide_instantiation,
          ),
        )
          && same_arguments(
            solver: mut wide,
            world,
            core,
            given: implementation.arguments,
            instantiation: wide_instantiation,
            wanted: wanted_arguments,
          ) {
          solver = wide
          return true
        }
      },
      None => (),
    }
  }
  false
}

/// A new type variable. An `integer` one can only become a machine integer
/// type.
pub fn fresh(mut solver: Solver, integer: Bool) -> Type {
  index := solver.bindings.len()
  mut solver.bindings.push(None)
  mut solver.integer.push(integer)
  mut solver.decimal.push(false)
  TypeVariable { index }
}

/// Whether the type arguments an impl gives its trait are those wanted, as
/// far as both are written.
fn same_arguments(
  mut solver: Solver,
  world: World,
  core: CoreKeys,
  given, instantiation, wanted: List[Type],
) -> Bool {
  mut place := 0
  for argument in given {
    match wanted.get(place) {
      Some(other) => if !unify(
        mut solver,
        world,
        core,
        left: substitute(declared: argument, arguments: instantiation),
        right: other,
      ) {
        return false
      },
      None => (),
    }
    place += 1
  }
  true
}

/// A member type as the sum that declares it, any other type as it is.
pub fn as_sum(world: World, declared: Type) -> Type {
  declaring_sum(world, declared) or declared
}

/// Whether a record type has each of `fields`, of a type that fits.
fn has_fields(
  mut solver: Solver,
  world: World,
  core: CoreKeys,
  given: Type,
  fields: List[RecordField],
) -> Bool {
  match fields_of(world, declared: given) {
    Some(present) => {
      for field in fields {
        mut found := false
        for candidate in present {
          if candidate.name == field.name {
            if !fits(
              mut solver,
              world,
              core,
              actual: candidate.type_,
              expected: field.type_,
            ) {
              return false
            }
            found = true
          }
        }
        if !found {
          return false
        }
      }
      true
    },
    None => false,
  }
}

/// SPEC.md 6.12 `subtype_reflexive`.
law fits_reflexive(solver: Solver, world: World, core: CoreKeys, declared: Type)
  requires !has_variable(declared)
  holds fits_without_change(
    solver,
    world,
    core,
    actual: declared,
    expected: declared,
  )

/// Whether a settled type still holds a variable.
pub fn has_variable(_declared: Type) -> Bool {
  match _declared {
    TypeNamed { arguments, .. } => arguments.any(
      argument -> has_variable(argument),
    ),
    TypeRecord { fields, .. } => fields.any(field -> has_variable(field.type_)),
    TypeTuple { elements } => elements.any(element -> has_variable(element)),
    TypeSum { members } => members.any(member -> has_variable(member)),
    TypeFunction { parameters, result } => parameters.any(
      parameter -> has_variable(parameter.type_),
    )
      || has_variable(result),
    TypeRefined { base, .. } => has_variable(base),
    TypeGeneric { .. } => false,
    TypeVariable { .. } => true,
  }
}

/// `fits`, for types with no variables to give.
pub fn fits_without_change(
  solver: Solver,
  world: World,
  core: CoreKeys,
  actual, expected: Type,
) -> Bool {
  mut trial := solver
  fits(solver: mut trial, world, core, actual, expected)
}

/// SPEC.md 6.12 `subtype_transitive`.
law fits_transitive(
  solver: Solver,
  world: World,
  core: CoreKeys,
  low, middle, high: Type,
)
  requires !has_variable(low)
    && !has_variable(middle)
    && !has_variable(high)
    && fits_without_change(solver, world, core, actual: low, expected: middle)
    && fits_without_change(solver, world, core, actual: middle, expected: high)
  holds fits_without_change(solver, world, core, actual: low, expected: high)

/// A unifier unifies: after `unify` says yes, the two types settle to the
/// same type (sums apart, which are equal as sets of members).
law unifier_unifies(
  solver: Solver,
  world: World,
  core: CoreKeys,
  left, right: Type,
)
  requires unified(solver, world, core, left, right) is Some(_)
    && !(flattened_members(world, declared: left) is Some(_))
  holds settled_after(solver, world, core, left, right, shown: left)
    == settled_after(solver, world, core, left, right, shown: right)

/// The solver after unifying two types, when they unify.
pub fn unified(
  solver: Solver,
  world: World,
  core: CoreKeys,
  left, right: Type,
) -> Option[Solver] {
  mut trial := solver
  if unify(solver: mut trial, world, core, left, right) {
    trial
  } else {
    None
  }
}

fn settled_after(
  solver: Solver,
  world: World,
  core: CoreKeys,
  left, right, shown: Type,
) -> Type {
  match unified(solver, world, core, left, right) {
    Some(after) => settled(solver: after, declared: shown),
    None => shown,
  }
}

/// `type` with every variable replaced by what it was unified with.
pub fn settled(solver: Solver, declared: Type) -> Type {
  match resolve(solver, declared) {
    TypeNamed { key, arguments } => TypeNamed {
      key,
      arguments: settled_all(solver, items: arguments),
    },
    TypeRecord { fields, open } => {
      mut changed: List[RecordField] = []
      for field in fields {
        mut changed.push(
          RecordField {
            name: field.name,
            type_: settled(solver, declared: field.type_),
          },
        )
      }
      TypeRecord { fields: changed, open }
    },
    TypeTuple { elements } => TypeTuple {
      elements: settled_all(solver, items: elements),
    },
    TypeSum { members } => TypeSum {
      members: settled_all(solver, items: members),
    },
    TypeFunction { parameters, result } => {
      mut changed: List[FunctionParameter] = []
      for parameter in parameters {
        mut changed.push(
          FunctionParameter {
            name: parameter.name,
            type_: settled(solver, declared: parameter.type_),
            mode: parameter.mode,
          },
        )
      }
      TypeFunction {
        parameters: changed,
        result: settled(solver, declared: result),
      }
    },
    TypeRefined { base, source } => TypeRefined {
      base: settled(solver, declared: base),
      source,
    },
    TypeGeneric { index } => TypeGeneric { index },
    TypeVariable { index } => TypeVariable { index },
  }
}

fn settled_all(solver: Solver, items: List[Type]) -> List[Type] {
  mut changed: List[Type] = []
  for item in items {
    mut changed.push(settled(solver, declared: item))
  }
  changed
}

/// The occurs check: a variable never unifies with a type that holds it.
law occurs_check(
  solver: Solver,
  world: World,
  core: CoreKeys,
  index: Int,
  declared: Type,
)
  requires resolve(solver, declared: variable(index)) == variable(index)
    && occurs(solver, index, declared)
    && head(solver, world, declared) != variable(index)
  holds unified(
    solver,
    world,
    core,
    left: variable(index),
    right: declared,
  ) is None

/// The type variable numbered `index`.
pub fn variable(_index: Int) -> Type {
  TypeVariable { index: _index }
}

/// The expression naming core's `Type`: the one expression with no type.
pub fn type_of_types(_core: CoreKeys) -> Expression {
  Expression { type_: None, form: Global { key: _core.type_of_types } }
}

fn as_type(core: CoreKeys, form: ExpressionForm) -> Expression {
  match form {
    Global { key } => {
      if key == core.type_of_types {
        return type_of_types(core)
      }
      Expression { type_: type_of_types(core), form }
    },
    _ => Expression { type_: type_of_types(core), form },
  }
}

/// The stored expression of a settled type. `binders` gives the node index of
/// each type parameter of the definition the expression is for;
/// `self_generic` says that the first one is a trait's `Self`. A variable
/// left in the type gives a hole: `has_variable` tells first.
pub fn type_expression(
  core: CoreKeys,
  binders: List[Int],
  self_generic: Bool,
  declared: Type,
) -> Expression {
  match declared {
    TypeNamed { key, arguments } => {
      named := as_type(core, form: Global { key })
      if arguments.len() == 0 {
        named
      } else {
        as_type(
          core,
          form: TypeApplication {
            generic: named,
            arguments: type_expressions(
              core,
              binders,
              self_generic,
              items: arguments,
            ),
          },
        )
      }
    },
    TypeRecord { fields, open } => {
      mut stored: List[Field] = []
      for field in fields {
        mut stored.push(
          Field {
            id: structural_id(field.name),
            public: true,
            type_: type_expression(
              core,
              binders,
              self_generic,
              declared: field.type_,
            ),
            default: None,
          },
        )
      }
      as_type(core, form: RecordType { fields: stored, open })
    },
    TypeTuple { elements } => as_type(
      core,
      form: TupleType {
        elements: type_expressions(core, binders, self_generic, items: elements),
      },
    ),
    TypeSum { members } => as_type(
      core,
      form: SumType {
        members: type_expressions(core, binders, self_generic, items: members),
      },
    ),
    TypeFunction { parameters, result } => {
      mut stored: List[Parameter] = []
      for parameter in parameters {
        mut stored.push(
          Parameter {
            id: structural_id(parameter.name),
            type_: type_expression(
              core,
              binders,
              self_generic,
              declared: parameter.type_,
            ),
            mode: parameter.mode,
            default: None,
          },
        )
      }
      as_type(
        core,
        form: FunctionType {
          parameters: stored,
          result: type_expression(core, binders, self_generic, declared: result),
        },
      )
    },
    TypeRefined { source, .. } => source,
    TypeGeneric { index } => if self_generic && index == 0 {
      as_type(core, form: SelfType)
    } else {
      match binders.get(index) {
        Some(binder) => if binder >= 0 && binder < 4294967296 {
          as_type(core, form: Local { binder })
        } else {
          as_type(core, form: Hole { choices: [] })
        },
        None => as_type(core, form: Hole { choices: [] }),
      }
    },
    TypeVariable { .. } => as_type(core, form: Hole { choices: [] }),
  }
}

fn type_expressions(
  core: CoreKeys,
  binders: List[Int],
  self_generic: Bool,
  items: List[Type],
) -> List[Expression] {
  mut stored: List[Expression] = []
  for item in items {
    mut stored.push(
      type_expression(core, binders, self_generic, declared: item),
    )
  }
  stored
}

/// A type as an error message writes it. `generics` names the type parameters
/// in scope.
pub fn type_text(
  world: World,
  generics: List[String],
  declared: Type,
) -> String {
  match declared {
    TypeNamed { key, arguments } => {
      name := world.names.get(key) or "?"
      if arguments.len() == 0 {
        name
      } else {
        f"{name}[{types_text(world, generics, items: arguments)}]"
      }
    },
    TypeRecord { fields, open } => {
      mut parts: List[String] = []
      for field in fields {
        mut parts.push(
          f"{field.name}: {type_text(world, generics, declared: field.type_)}",
        )
      }
      if open {
        mut parts.push("..")
      }
      "{ " + join(parts, separator: ", ") + " }"
    },
    TypeTuple { elements } => f"({types_text(world, generics, items: elements)})",
    TypeSum { members } => {
      mut parts: List[String] = []
      for member in members {
        mut parts.push(type_text(world, generics, declared: member))
      }
      join(parts, separator: " | ")
    },
    TypeFunction { parameters, result } => {
      mut parts: List[String] = []
      for parameter in parameters {
        mark := match parameter.mode {
          Plain => "",
          Mutable => "mut ",
          Capability => "cap ",
          AtComptime => "comptime ",
        }
        mut parts.push(
          f"{mark}{parameter.name}: {type_text(world, generics, declared: parameter.type_)}",
        )
      }
      f"({join(parts, separator: ", ")}) -> {type_text(world, generics, declared: result)}"
    },
    TypeRefined { base, .. } => f"{type_text(world, generics, declared: base)} where …",
    TypeGeneric { index } => generics.get(index) or "Self",
    TypeVariable { .. } => "_",
  }
}

fn types_text(
  world: World,
  generics: List[String],
  items: List[Type],
) -> String {
  mut parts: List[String] = []
  for item in items {
    mut parts.push(type_text(world, generics, declared: item))
  }
  join(parts, separator: ", ")
}
