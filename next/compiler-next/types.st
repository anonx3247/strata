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
  index := len(_solver.bindings)
  mut _solver.bindings.push(None)
  mut _solver.integer.push(false)
  mut _solver.decimal.push(true)
  TypeVariable { index }
}

/// The type both types fit, when one fits the other or both are members of
/// one sum: what the branches of an `if` or a `match` give together.
pub fn joined(
  mut _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _left: Type,
  _right: Type,
) -> Option[Type] {
  if is_never(_solver, _world, _core, _left) {
    return _right
  }
  if is_never(_solver, _world, _core, _right) {
    return _left
  }
  mut trial := _solver
  if fits(mut trial, _world, _core, _right, _left) {
    _solver = trial
    return _left
  }
  trial = _solver
  if fits(mut trial, _world, _core, _left, _right) {
    _solver = trial
    return _right
  }
  wide := as_sum(_world, head(_solver, _world, _left))
  trial = _solver
  if fits(mut trial, _world, _core, _left, wide)
    && fits(mut trial, _world, _core, _right, wide) {
    _solver = trial
    return wide
  }
  None
}

fn is_never(
  _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _declared: Type,
) -> Bool {
  match head(_solver, _world, _declared) {
    TypeNamed { key, .. } => key == _core.never,
    _ => false,
  }
}

/// A type as subtyping and unification compare it: its head variable resolved
/// and its refinements left out.
pub fn head(_solver: Solver, _world: World, _declared: Type) -> Type {
  resolved := resolve(_solver, _declared)
  match resolved {
    TypeRefined { base, .. } => head(_solver, _world, base),
    TypeNamed { .. } => {
      plain := unrefined(_world, resolved)
      if plain == resolved {
        resolved
      } else {
        head(_solver, _world, plain)
      }
    },
    _ => resolved,
  }
}

/// `type` with a variable at its head replaced by what it was unified with,
/// as far as that is known.
pub fn resolve(_solver: Solver, _declared: Type) -> Type {
  match _declared {
    TypeVariable { index } => match get(_solver.bindings, index) {
      Some(Some(bound)) => resolve(_solver, bound),
      _ => _declared,
    },
    _ => _declared,
  }
}

/// Subtyping (SPEC.md 6.2), giving variables their types on the way: whether
/// a value of `actual` can stand where `expected` is asked. Refinements are
/// left out on both sides: only the base types are compared. Type arguments
/// must be equal (variance is not built).
pub fn fits(
  mut _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _actual: Type,
  _expected: Type,
) -> Bool {
  given := head(_solver, _world, _actual)
  wanted := head(_solver, _world, _expected)
  match given {
    TypeVariable { index } => return bind(mut _solver, _core, index, wanted),
    _ => (),
  }
  match given {
    TypeNamed { key, .. } => if key == _core.never {
      return true
    },
    _ => (),
  }
  match wanted {
    TypeVariable { index } => return bind(mut _solver, _core, index, widened(_world, _core, given)),
    _ => (),
  }
  match flattened_members(_world, wanted) {
    Some(wanted_members) => {
      match given {
        TypeNamed { key, arguments } => match wanted {
          TypeNamed { key: wanted_key, arguments: wanted_arguments } => if key == wanted_key {
            return fits_arguments(
              mut _solver,
              _world,
              _core,
              key,
              arguments,
              wanted_arguments,
            )
          },
          _ => (),
        },
        _ => (),
      }
      match flattened_members(_world, given) {
        Some(given_members) => {
          for member in given_members {
            if !fits_a_member(
              mut _solver,
              _world,
              _core,
              member,
              wanted_members,
            ) {
              return false
            }
          }
          true
        },
        None => fits_a_member(
          mut _solver,
          _world,
          _core,
          given,
          wanted_members,
        ),
      }
    },
    None => fits_plain(mut _solver, _world, _core, given, wanted),
  }
}

/// Gives the variable `index` the type `bound`: refused when the variable is
/// inside it, when an integer literal's variable would become a type that is
/// neither a machine integer nor `Int`, or a decimal literal's one that is
/// neither a float nor `Real`.
fn bind(mut _solver: Solver, _core: CoreKeys, _index: Int, _bound: Type) -> Bool {
  is_integer := get(_solver.integer, _index) or false
  is_decimal := get(_solver.decimal, _index) or false
  match _bound {
    TypeVariable { index: other } => {
      if other == _index {
        return true
      }
      if other >= 0
        && other < len(_solver.integer)
        && other < len(_solver.decimal) {
        other_integer := get(_solver.integer, other) or false
        other_decimal := get(_solver.decimal, other) or false
        if is_integer && other_decimal || is_decimal && other_integer {
          return false
        }
        if is_integer {
          mut _solver.integer[other] = true
        }
        if is_decimal {
          mut _solver.decimal[other] = true
        }
      }
    },
    _ => {
      if occurs(_solver, _index, _bound) {
        mut _solver.cyclic = true
        return false
      }
      if is_integer || is_decimal {
        match _bound {
          TypeNamed { key, .. } => {
            if is_integer
              && integer_type(_core, key) is None
              && key != _core.int {
              return false
            }
            if is_decimal
              && key != _core.real
              && !contains(_core.floats, key) {
              return false
            }
          },
          _ => return false,
        }
      }
    },
  }
  if _index >= 0 && _index < len(_solver.bindings) {
    mut _solver.bindings[_index] = _bound
    true
  } else {
    false
  }
}

/// The occurs check: whether the variable `index` is inside `type`.
pub fn occurs(_solver: Solver, _index: Int, _declared: Type) -> Bool {
  match resolve(_solver, _declared) {
    TypeNamed { arguments, .. } => any(arguments, argument -> occurs(_solver, _index, argument)),
    TypeRecord { fields, .. } => any(fields, field -> occurs(_solver, _index, field._type)),
    TypeTuple { elements } => any(elements, element -> occurs(_solver, _index, element)),
    TypeSum { members } => any(members, member -> occurs(_solver, _index, member)),
    TypeFunction { parameters, result } => any(
        parameters,
        parameter -> occurs(_solver, _index, parameter._type),
      )
      || occurs(_solver, _index, result),
    TypeRefined { base, .. } => occurs(_solver, _index, base),
    TypeGeneric { .. } => false,
    TypeVariable { index: other } => other == _index,
  }
}

/// What a type variable is given when a value of a type meets it: a member of
/// `Bool`, `Option` or `Result` as its sum, so that later values of the other
/// members fit; any other type as it is.
pub fn widened(_world: World, _core: CoreKeys, _declared: Type) -> Type {
  match declaring_sum(_world, _declared) {
    Some(TypeNamed { key, arguments }) => if key == _core.bool || key == _core.option || key == _core.result {
      TypeNamed { key, arguments }
    } else {
      _declared
    },
    _ => _declared,
  }
}

/// The type arguments of one generic type, compared by the variance of each
/// parameter (SPEC.md 6.2 rule 6): a subtype for a covariant one, a supertype
/// for a contravariant one, the same type for an invariant one.
fn fits_arguments(
  mut _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _key: Key,
  _given: List[Type],
  _wanted: List[Type],
) -> Bool {
  if len(_given) != len(_wanted) {
    return false
  }
  variances := variances_of(_world, _key)
  mut index := 0
  for item in _given {
    other := get(_wanted, index) or item
    held := match get(variances, index) or tree.Invariant {
      tree.Covariant => fits(mut _solver, _world, _core, item, other),
      tree.Contravariant => fits(mut _solver, _world, _core, other, item),
      tree.Invariant => unify(mut _solver, _world, _core, item, other),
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
fn variances_of(_world: World, _key: Key) -> List[tree.Variance] {
  match _world.types.get(_key) {
    Some(info) => info.variances,
    None => match _world.members.get(_key) {
      Some(member) => match _world.types.get(member.sum) {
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
  mut _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _left: Type,
  _right: Type,
) -> Bool {
  first := head(_solver, _world, _left)
  second := head(_solver, _world, _right)
  match first {
    TypeVariable { index } => return bind(mut _solver, _core, index, second),
    _ => (),
  }
  match second {
    TypeVariable { index } => return bind(mut _solver, _core, index, first),
    _ => (),
  }
  match first {
    TypeNamed { key, arguments } => match second {
      TypeNamed { key: other_key, arguments: other_arguments } => {
        if key == other_key {
          return unify_all(
            mut _solver,
            _world,
            _core,
            arguments,
            other_arguments,
          )
        }
        if is_sum(_world, first) && is_sum(_world, second) {
          return fits(mut _solver, _world, _core, first, second)
            && fits(mut _solver, _world, _core, second, first)
        }
        false
      },
      TypeSum { .. } => is_sum(_world, first)
        && fits(mut _solver, _world, _core, first, second)
        && fits(mut _solver, _world, _core, second, first),
      _ => false,
    },
    TypeSum { .. } => is_sum(_world, second)
      && fits(mut _solver, _world, _core, first, second)
      && fits(mut _solver, _world, _core, second, first),
    TypeTuple { elements } => match second {
      TypeTuple { elements: other_elements } => unify_all(mut _solver, _world, _core, elements, other_elements),
      _ => false,
    },
    TypeRecord { fields, open } => match second {
      TypeRecord { fields: other_fields, open: other_open } => {
        if open != other_open || len(fields) != len(other_fields) {
          return false
        }
        mut index := 0
        for field in fields {
          other := get(other_fields, index) or field
          if field.name != other.name
            || !unify(
              mut _solver,
              _world,
              _core,
              field._type,
              other._type,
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
        if len(parameters) != len(other_parameters) {
          return false
        }
        mut index := 0
        for parameter in parameters {
          other := get(other_parameters, index) or parameter
          if parameter.mode != other.mode
            || !unify(
              mut _solver,
              _world,
              _core,
              parameter._type,
              other._type,
            ) {
            return false
          }
          index += 1
        }
        unify(mut _solver, _world, _core, result, other_result)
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
  mut _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _left: List[Type],
  _right: List[Type],
) -> Bool {
  if len(_left) != len(_right) {
    return false
  }
  mut index := 0
  for item in _left {
    other := get(_right, index) or item
    if !unify(mut _solver, _world, _core, item, other) {
      return false
    }
    index += 1
  }
  true
}

fn is_sum(_world: World, _declared: Type) -> Bool {
  flattened_members(_world, _declared) is Some(_)
}

fn fits_a_member(
  mut _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _given: Type,
  _members: List[Type],
) -> Bool {
  for member in _members {
    mut trial := _solver
    wanted := head(trial, _world, member)
    if fits_plain(
      mut trial,
      _world,
      _core,
      _given,
      wanted,
    ) {
      _solver = trial
      return true
    }
  }
  false
}

fn fits_plain(
  mut _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _given: Type,
  _wanted: Type,
) -> Bool {
  match _wanted {
    TypeVariable { index } => return bind(mut _solver, _core, index, widened(_world, _core, _given)),
    _ => (),
  }
  match _given {
    TypeVariable { index } => bind(mut _solver, _core, index, _wanted),
    TypeNamed { key, arguments } => match _wanted {
      TypeNamed { key: wanted_key, arguments: wanted_arguments } => {
        if key == wanted_key {
          return fits_arguments(
            mut _solver,
            _world,
            _core,
            key,
            arguments,
            wanted_arguments,
          )
        }
        _world.traits.contains(wanted_key)
          && implements(
            mut _solver,
            _world,
            _core,
            _given,
            wanted_key,
            wanted_arguments,
          )
      },
      TypeRecord { fields, open } => open && has_fields(mut _solver, _world, _core, _given, fields),
      _ => false,
    },
    TypeTuple { elements } => match _wanted {
      TypeTuple { elements: wanted_elements } => {
        if len(elements) != len(wanted_elements) {
          return false
        }
        mut index := 0
        for element in elements {
          other := get(wanted_elements, index) or element
          if !fits(mut _solver, _world, _core, element, other) {
            return false
          }
          index += 1
        }
        true
      },
      _ => false,
    },
    TypeRecord { .. } => match _wanted {
      TypeRecord { fields, open } => if open {
        has_fields(mut _solver, _world, _core, _given, fields)
      } else {
        unify(mut _solver, _world, _core, _given, _wanted)
      },
      _ => false,
    },
    TypeFunction { parameters, result } => match _wanted {
      TypeFunction { parameters: wanted_parameters, result: wanted_result } => {
        if len(parameters) != len(wanted_parameters) {
          return false
        }
        mut index := 0
        for parameter in parameters {
          other := get(wanted_parameters, index) or parameter
          if parameter.mode != other.mode {
            return false
          }
          if parameter.mode == Mutable {
            if !unify(
              mut _solver,
              _world,
              _core,
              parameter._type,
              other._type,
            ) {
              return false
            }
          } else if !fits(
            mut _solver,
            _world,
            _core,
            other._type,
            parameter._type,
          ) {
            return false
          }
          index += 1
        }
        fits(mut _solver, _world, _core, result, wanted_result)
      },
      _ => false,
    },
    TypeGeneric { index } => match _wanted {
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
  mut _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _given: Type,
  _wanted: Key,
  _wanted_arguments: List[Type],
) -> Bool {
  match _given {
    TypeNamed { key, .. } => {
      mut above: List[Key] = [key]
      mut place := 0
      while place < len(above) {
        match _world.traits.get(get(above, place) or key) {
          Some(info) => {
            for parent in info.supertraits {
              if parent == _wanted {
                return true
              }
              if !contains(above, parent) {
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
  for place in _world.impls_of.get(_wanted) or [] {
    match get(_world.impls, place) {
      Some(implementation) => {
        mut trial := _solver
        mut instantiation: List[Type] = []
        mut count := 0
        while count < implementation.generics {
          mut instantiation.push(fresh(mut trial, false))
          count += 1
        }
        if unify(
            mut trial,
            _world,
            _core,
            _given,
            substitute(implementation.target, instantiation),
          )
          && same_arguments(
            mut trial,
            _world,
            _core,
            implementation.arguments,
            instantiation,
            _wanted_arguments,
          ) {
          _solver = trial
          return true
        }
        mut wide := _solver
        mut wide_instantiation: List[Type] = []
        count = 0
        while count < implementation.generics {
          mut wide_instantiation.push(fresh(mut wide, false))
          count += 1
        }
        if unify(
            mut wide,
            _world,
            _core,
            as_sum(_world, _given),
            substitute(implementation.target, wide_instantiation),
          )
          && same_arguments(
            mut wide,
            _world,
            _core,
            implementation.arguments,
            wide_instantiation,
            _wanted_arguments,
          ) {
          _solver = wide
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
pub fn fresh(mut _solver: Solver, _integer: Bool) -> Type {
  index := len(_solver.bindings)
  mut _solver.bindings.push(None)
  mut _solver.integer.push(_integer)
  mut _solver.decimal.push(false)
  TypeVariable { index }
}

/// Whether the type arguments an impl gives its trait are those wanted, as
/// far as both are written.
fn same_arguments(
  mut _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _given: List[Type],
  _instantiation: List[Type],
  _wanted: List[Type],
) -> Bool {
  mut place := 0
  for argument in _given {
    match get(_wanted, place) {
      Some(other) => if !unify(
        mut _solver,
        _world,
        _core,
        substitute(argument, _instantiation),
        other,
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
pub fn as_sum(_world: World, _declared: Type) -> Type {
  declaring_sum(_world, _declared) or _declared
}

/// Whether a record type has each of `fields`, of a type that fits.
fn has_fields(
  mut _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _given: Type,
  _fields: List[RecordField],
) -> Bool {
  match fields_of(_world, _given) {
    Some(present) => {
      for field in _fields {
        mut found := false
        for candidate in present {
          if candidate.name == field.name {
            if !fits(
              mut _solver,
              _world,
              _core,
              candidate._type,
              field._type,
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
law fits_reflexive(
  _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _declared: Type,
)
  requires !has_variable(_declared)
  holds fits_without_change(_solver, _world, _core, _declared, _declared)

/// Whether a settled type still holds a variable.
pub fn has_variable(_declared: Type) -> Bool {
  match _declared {
    TypeNamed { arguments, .. } => any(arguments, argument -> has_variable(argument)),
    TypeRecord { fields, .. } => any(fields, field -> has_variable(field._type)),
    TypeTuple { elements } => any(elements, element -> has_variable(element)),
    TypeSum { members } => any(members, member -> has_variable(member)),
    TypeFunction { parameters, result } => any(parameters, parameter -> has_variable(parameter._type))
      || has_variable(result),
    TypeRefined { base, .. } => has_variable(base),
    TypeGeneric { .. } => false,
    TypeVariable { .. } => true,
  }
}

/// `fits`, for types with no variables to give.
pub fn fits_without_change(
  _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _actual: Type,
  _expected: Type,
) -> Bool {
  mut trial := _solver
  fits(mut trial, _world, _core, _actual, _expected)
}

/// SPEC.md 6.12 `subtype_transitive`.
law fits_transitive(
  _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _low: Type,
  _middle: Type,
  _high: Type,
)
  requires !has_variable(_low)
    && !has_variable(_middle)
    && !has_variable(_high)
    && fits_without_change(_solver, _world, _core, _low, _middle)
    && fits_without_change(_solver, _world, _core, _middle, _high)
  holds fits_without_change(_solver, _world, _core, _low, _high)

/// A unifier unifies: after `unify` says yes, the two types settle to the
/// same type (sums apart, which are equal as sets of members).
law unifier_unifies(
  _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _left: Type,
  _right: Type,
)
  requires unified(_solver, _world, _core, _left, _right) is Some(_)
    && !(flattened_members(_world, _left) is Some(_))
  holds settled_after(_solver, _world, _core, _left, _right, _left) == settled_after(_solver, _world, _core, _left, _right, _right)

/// The solver after unifying two types, when they unify.
pub fn unified(
  _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _left: Type,
  _right: Type,
) -> Option[Solver] {
  mut trial := _solver
  if unify(mut trial, _world, _core, _left, _right) {
    trial
  } else {
    None
  }
}

fn settled_after(
  _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _left: Type,
  _right: Type,
  _shown: Type,
) -> Type {
  match unified(_solver, _world, _core, _left, _right) {
    Some(after) => settled(after, _shown),
    None => _shown,
  }
}

/// `type` with every variable replaced by what it was unified with.
pub fn settled(_solver: Solver, _declared: Type) -> Type {
  match resolve(_solver, _declared) {
    TypeNamed { key, arguments } => TypeNamed { key, arguments: settled_all(_solver, arguments) },
    TypeRecord { fields, open } => {
      mut changed: List[RecordField] = []
      for field in fields {
        mut changed.push(
          RecordField {
            name: field.name,
            _type: settled(_solver, field._type),
          },
        )
      }
      TypeRecord { fields: changed, open }
    },
    TypeTuple { elements } => TypeTuple { elements: settled_all(_solver, elements) },
    TypeSum { members } => TypeSum { members: settled_all(_solver, members) },
    TypeFunction { parameters, result } => {
      mut changed: List[FunctionParameter] = []
      for parameter in parameters {
        mut changed.push(
          FunctionParameter {
            name: parameter.name,
            _type: settled(_solver, parameter._type),
            mode: parameter.mode,
          },
        )
      }
      TypeFunction {
        parameters: changed,
        result: settled(_solver, result),
      }
    },
    TypeRefined { base, source } => TypeRefined { base: settled(_solver, base), source },
    TypeGeneric { index } => TypeGeneric { index },
    TypeVariable { index } => TypeVariable { index },
  }
}

fn settled_all(_solver: Solver, _items: List[Type]) -> List[Type] {
  mut changed: List[Type] = []
  for item in _items {
    mut changed.push(settled(_solver, item))
  }
  changed
}

/// The occurs check: a variable never unifies with a type that holds it.
law occurs_check(
  _solver: Solver,
  _world: World,
  _core: CoreKeys,
  _index: Int,
  _declared: Type,
)
  requires resolve(_solver, variable(_index)) == variable(_index)
    && occurs(_solver, _index, _declared)
    && head(_solver, _world, _declared) != variable(_index)
  holds unified(_solver, _world, _core, variable(_index), _declared) is None

/// The type variable numbered `index`.
pub fn variable(_index: Int) -> Type {
  TypeVariable { index: _index }
}

/// The expression naming core's `Type`: the one expression with no type.
pub fn type_of_types(_core: CoreKeys) -> Expression {
  Expression {
    _type: None,
    form: Global { key: _core.type_of_types },
  }
}

fn as_type(_core: CoreKeys, _form: ExpressionForm) -> Expression {
  match _form {
    Global { key } => {
      if key == _core.type_of_types {
        return type_of_types(_core)
      }
      Expression { _type: type_of_types(_core), form: _form }
    },
    _ => Expression { _type: type_of_types(_core), form: _form },
  }
}

/// The stored expression of a settled type. `binders` gives the node index of
/// each type parameter of the definition the expression is for;
/// `self_generic` says that the first one is a trait's `Self`. A variable
/// left in the type gives a hole: `has_variable` tells first.
pub fn type_expression(
  _core: CoreKeys,
  _binders: List[Int],
  _self_generic: Bool,
  _declared: Type,
) -> Expression {
  match _declared {
    TypeNamed { key, arguments } => {
      named := as_type(_core, Global { key })
      if len(arguments) == 0 {
        named
      } else {
        as_type(_core, TypeApplication {
          generic: named,
          arguments: type_expressions(_core, _binders, _self_generic, arguments),
        })
      }
    },
    TypeRecord { fields, open } => {
      mut stored: List[Field] = []
      for field in fields {
        mut stored.push(
          Field {
            id: structural_id(field.name),
            public: true,
            _type: type_expression(
              _core,
              _binders,
              _self_generic,
              field._type,
            ),
            default: None,
          },
        )
      }
      as_type(_core, RecordType { fields: stored, open })
    },
    TypeTuple { elements } => as_type(_core, TupleType {
      elements: type_expressions(_core, _binders, _self_generic, elements),
    }),
    TypeSum { members } => as_type(_core, SumType {
      members: type_expressions(_core, _binders, _self_generic, members),
    }),
    TypeFunction { parameters, result } => {
      mut stored: List[Parameter] = []
      for parameter in parameters {
        mut stored.push(
          Parameter {
            id: structural_id(parameter.name),
            _type: type_expression(
              _core,
              _binders,
              _self_generic,
              parameter._type,
            ),
            mode: parameter.mode,
            default: None,
          },
        )
      }
      as_type(_core, FunctionType {
        parameters: stored,
        result: type_expression(_core, _binders, _self_generic, result),
      })
    },
    TypeRefined { source, .. } => source,
    TypeGeneric { index } => if _self_generic && index == 0 {
      as_type(_core, SelfType)
    } else {
      match get(_binders, index) {
        Some(binder) => if binder >= 0 && binder < 4294967296 {
          as_type(_core, Local { binder })
        } else {
          as_type(_core, Hole { choices: [] })
        },
        None => as_type(_core, Hole { choices: [] }),
      }
    },
    TypeVariable { .. } => as_type(_core, Hole { choices: [] }),
  }
}

fn type_expressions(
  _core: CoreKeys,
  _binders: List[Int],
  _self_generic: Bool,
  _items: List[Type],
) -> List[Expression] {
  mut stored: List[Expression] = []
  for item in _items {
    mut stored.push(type_expression(_core, _binders, _self_generic, item))
  }
  stored
}

/// A type as an error message writes it. `generics` names the type parameters
/// in scope.
pub fn type_text(_world: World, _generics: List[String], _declared: Type) -> String {
  match _declared {
    TypeNamed { key, arguments } => {
      name := _world.names.get(key) or "?"
      if len(arguments) == 0 {
        name
      } else {
        f"{name}[{types_text(_world, _generics, arguments)}]"
      }
    },
    TypeRecord { fields, open } => {
      mut parts: List[String] = []
      for field in fields {
        mut parts.push(
          f"{field.name}: {type_text(_world, _generics, field._type)}",
        )
      }
      if open {
        mut parts.push("..")
      }
      "{ " + join(parts, ", ") + " }"
    },
    TypeTuple { elements } => f"({types_text(_world, _generics, elements)})",
    TypeSum { members } => {
      mut parts: List[String] = []
      for member in members {
        mut parts.push(type_text(_world, _generics, member))
      }
      join(parts, " | ")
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
          f"{mark}{parameter.name}: {type_text(_world, _generics, parameter._type)}",
        )
      }
      f"({join(parts, ", ")}) -> {type_text(_world, _generics, result)}"
    },
    TypeRefined { base, .. } => f"{type_text(_world, _generics, base)} where …",
    TypeGeneric { index } => get(_generics, index) or "Self",
    TypeVariable { .. } => "_",
  }
}

fn types_text(
  _world: World,
  _generics: List[String],
  _items: List[Type],
) -> String {
  mut parts: List[String] = []
  for item in _items {
    mut parts.push(type_text(_world, _generics, item))
  }
  join(parts, ", ")
}
