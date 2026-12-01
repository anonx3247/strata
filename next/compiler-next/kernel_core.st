//! The trusted part of the kernel (SPEC.md section 8.5): the terms of a dependent type theory, type inference, reduction and conversion, inductive types with their recursors, the built-in equality, integers and axioms, and the three ways to add a constant. Constants are numbered; it holds no names.

/// A term. Variables are de Bruijn indices: `Variable(0)` is the nearest binder.
pub type Term =
  | Sort(Natural)
  | Variable(Natural)
  | Pi { pub domain: Term, pub body: Term }
  | Lambda { pub domain: Term, pub body: Term }
  | Apply { pub function: Term, pub argument: Term }
  | Constant(Natural)
  | Inductive(Natural)
  | Constructor { pub inductive: Natural, pub index: Natural }
  | Recursor { pub inductive: Natural, pub level: Natural }
  | Equal(Natural)
  | Reflexive(Natural)
  | EqualRecursor { pub level: Natural, pub motive_level: Natural }
  | Integer
  | IntegerLiteral(Int)
  | IntegerAdd
  | IntegerMultiply
  | LessEqual
  /// `IntegerChoose(T, a, b, x, y)` is `x` when `a <= b` and `y` otherwise, for `T` of `Sort(0)`: the order of the integers decided as a value.
  | IntegerChoose
  | LiteralLessEqual { pub left: Int, pub right: Int }
  | LiteralNotLessEqual { pub left: Int, pub right: Int, pub level: Natural }
  | Axiom(IntegerAxiom)

/// The facts about the built-in integers that are taken without proof. `axiom_statement` gives each one's statement.
pub type IntegerAxiom =
  | AddAssociative
  | AddCommutative
  | AddZero
  | MultiplyAssociative
  | MultiplyCommutative
  | MultiplyOne
  | MultiplyZero
  | Distributive
  | AddNegation
  | LessEqualReflexive
  | LessEqualTransitive
  | LessEqualAntisymmetric
  | LessEqualTotal
  | LessEqualAdd
  | LessEqualMultiply
  | LessEqualCancel
  | ChooseAtMost
  | ChooseAbove

/// Why the kernel refused a term.
pub type KernelError =
  | UnboundVariable { pub index: Int }
  | UnknownConstant { pub id: Int }
  | UnknownInductive { pub id: Int }
  | UnknownConstructor { pub inductive: Int, pub index: Int }
  | NegativeLevel
  | NotASort { pub found: Term }
  | NotAFunction { pub found: Term }
  | Mismatch { pub term: Term, pub expected: Term, pub found: Term }
  | FalseLiteralFact { pub left: Int, pub right: Int }
  | NotStrictlyPositive { pub member: Int, pub constructor: Int, pub field: Int }
  | FieldTooLarge { pub member: Int, pub constructor: Int, pub field: Int }
  | NotAType { pub statement: Term }
  | OutOfFuel

/// One constructor of a new inductive type: its fields' types, each in the context of the group's parameters and the fields before it.
pub type ConstructorDeclaration = { pub fields: List[Term] }

/// One new inductive type: its constructors.
pub type InductiveDeclaration = { pub constructors: List[ConstructorDeclaration] }

/// Inductive types declared together. They share their parameters (each in the context of those before it) and their level; member `t` is `Inductive(first + t)`, `first` being `inductive_count` before the group is added.
pub type InductiveGroup = { pub parameters: List[Term], pub level: Natural, pub types: List[InductiveDeclaration] }

/// A constant: its type, its value when defined, the oracle that claimed it when admitted, and the oracle constants its value rests on.
type ConstantEntry = { statement: Term, value: Option[Term], oracle: Option[String], basis: List[Natural] }

type ConstructorEntry = { statement: Term, fields: List[Term], recursive: List[Int] }

type InductiveEntry = {
  statement: Term,
  parameters: List[Term],
  first: Int,
  group_size: Int,
  constructors: List[ConstructorEntry],
}

/// The constants and inductive types known so far. Only `define`, `declare` and `add_inductives` make a larger one.
pub type Environment = { constants: List[ConstantEntry], inductives: List[InductiveEntry] }

/// A statement with a proof the kernel checked, and the names of the oracles the proof rests on. Only `prove` makes one.
pub type Theorem = { statement: Term, proof: Term, basis: List[String] }

/// The reduction steps one check may take.
pub let default_fuel: Int = 1000000

/// The environment with the built-ins only.
pub fn empty_environment() -> Environment {
  Environment { constants: [], inductives: [] }
}

/// How many constants `environment` holds: their ids are `0` up to it.
pub fn constant_count(_environment: Environment) -> Natural {
  _environment.constants.len()
}

/// How many inductive types `environment` holds.
pub fn inductive_count(_environment: Environment) -> Natural {
  _environment.inductives.len()
}

/// The type of the constant `id`.
pub fn constant_statement(_environment: Environment, _id: Int) -> Result[Term, KernelError] {
  if _id < 0 || _id >= _environment.constants.len() {
    return Err(UnknownConstant { id: _id })
  }
  Ok(_environment.constants[_id].statement)
}

/// The value of the constant `id`, when it was defined and not declared.
pub fn constant_value(_environment: Environment, _id: Int) -> Result[Option[Term], KernelError] {
  if _id < 0 || _id >= _environment.constants.len() {
    return Err(UnknownConstant { id: _id })
  }
  Ok(_environment.constants[_id].value)
}

/// The oracle that claimed the constant `id`, when it was admitted.
pub fn constant_oracle(_environment: Environment, _id: Int) -> Result[Option[String], KernelError] {
  if _id < 0 || _id >= _environment.constants.len() {
    return Err(UnknownConstant { id: _id })
  }
  Ok(_environment.constants[_id].oracle)
}

/// How many constants of `environment` were admitted on an oracle's word.
pub fn oracle_count(_environment: Environment) -> Natural {
  mut count := 0
  for entry in _environment.constants {
    if entry.oracle is Some {
      count += 1
    }
  }
  count
}

/// How many parameters the inductive type `id` takes.
pub fn parameter_count(_environment: Environment, _id: Int) -> Result[Natural, KernelError] {
  entry := inductive_entry(_environment, _id)!
  Ok(entry.parameters.len())
}

/// The group the inductive type `id` was added in: its first member's id and how many members it has.
pub fn group_of(_environment: Environment, _id: Int) -> Result[(Natural, Natural), KernelError] {
  entry := inductive_entry(_environment, _id)!
  Ok((entry.first, entry.group_size))
}

/// How many constructors the inductive type `id` has.
pub fn constructor_count(_environment: Environment, _id: Int) -> Result[Natural, KernelError] {
  entry := inductive_entry(_environment, _id)!
  Ok(entry.constructors.len())
}

/// How many fields the constructor `index` of the inductive type `id` takes.
pub fn field_count(_environment: Environment, _id: Int, _index: Int) -> Result[Natural, KernelError] {
  entry := constructor_entry(_environment, _id, _index)!
  Ok(entry.fields.len())
}

/// The statement a theorem proves.
pub fn statement_of(_theorem: Theorem) -> Term {
  _theorem.statement
}

/// The oracles a theorem rests on: none when the kernel alone proved it.
pub fn basis_of(_theorem: Theorem) -> List[String] {
  _theorem.basis
}

/// The proof term the kernel checked for a theorem.
pub fn proof_of(_theorem: Theorem) -> Term {
  _theorem.proof
}

fn inductive_entry(_environment: Environment, _id: Int) -> Result[InductiveEntry, KernelError] {
  if _id < 0 || _id >= _environment.inductives.len() {
    return Err(UnknownInductive { id: _id })
  }
  Ok(_environment.inductives[_id])
}

fn constructor_entry(_environment: Environment, _id: Int, _index: Int) -> Result[ConstructorEntry, KernelError] {
  entry := inductive_entry(_environment, _id)!
  if _index < 0 || _index >= entry.constructors.len() {
    return Err(UnknownConstructor { inductive: _id, index: _index })
  }
  Ok(entry.constructors[_index])
}

/// `function` applied to each of `arguments` in turn.
pub fn apply(_function: Term, _arguments: List[Term]) -> Term {
  mut result := _function
  for argument in _arguments {
    result = Apply { function: result, argument }
  }
  result
}

/// The head of a chain of applications, and its arguments in order.
pub fn spine(_term: Term) -> (Term, List[Term])
  ensures apply(it.0, it.1) == _term {
  mut current := _term
  mut reversed: List[Term] = []
  mut going := true
  while going {
    match current {
      Apply { function, argument } => {
        mut reversed.push(argument)
        current = function
      },
      _ => {
        going = false
      },
    }
  }
  (current, reversed.reversed())
}

/// `body` under one `Pi` per domain, the first outermost. Each domain is in the context of those before it.
pub fn pis(_domains: List[Term], _body: Term) -> Term {
  mut result := _body
  for domain in _domains.reversed() {
    result = Pi { domain, body: result }
  }
  result
}

/// `body` under one `Lambda` per domain, the first outermost.
pub fn lambdas(_domains: List[Term], _body: Term) -> Term {
  mut result := _body
  for domain in _domains.reversed() {
    result = Lambda { domain, body: result }
  }
  result
}

/// `head` applied to the `count` variables `offset + count - 1` down to `offset`.
fn applied_to_variables(_head: Term, _count: Int, _offset: Int) -> Term {
  mut result := _head
  for position in 0.._count {
    result = Apply { function: result, argument: Variable(_offset + _count - 1 - position) }
  }
  result
}

/// `term` with every variable at or above `cutoff` raised by `amount`.
pub fn lift(_term: Term, _amount: Int, _cutoff: Natural) -> Term
  ensures _amount == 0 ==> it == _term {
  match _term {
    Variable(index) => if index >= _cutoff {
      Variable(index + _amount)
    } else {
      _term
    },
    Pi { domain, body } => Pi { domain: lift(domain, _amount, _cutoff), body: lift(body, _amount, _cutoff + 1) },
    Lambda { domain, body } => Lambda { domain: lift(domain, _amount, _cutoff), body: lift(body, _amount, _cutoff + 1) },
    Apply { function, argument } => Apply { function: lift(function, _amount, _cutoff), argument: lift(argument, _amount, _cutoff) },
    _ => _term,
  }
}

/// `body` with the variable `depth` replaced by `value` and every variable above it lowered by one. `value` is in the context outside that binder.
pub fn instantiate(_body: Term, _value: Term, _depth: Natural) -> Term {
  match _body {
    Variable(index) => if index == _depth {
      lift(_value, _depth, 0)
    } else if index > _depth {
      Variable(index - 1)
    } else {
      _body
    },
    Pi { domain, body } => Pi { domain: instantiate(domain, _value, _depth), body: instantiate(body, _value, _depth + 1) },
    Lambda { domain, body } => Lambda { domain: instantiate(domain, _value, _depth), body: instantiate(body, _value, _depth + 1) },
    Apply { function, argument } => Apply { function: instantiate(function, _value, _depth), argument: instantiate(argument, _value, _depth) },
    _ => _body,
  }
}

/// `left == right` at `carrier`, a type of `Sort(level)`.
pub fn equal(_level: Natural, _carrier: Term, _left: Term, _right: Term) -> Term {
  apply(Equal(_level), [_carrier, _left, _right])
}

/// The function type from `domain` to `codomain`, both in one context.
pub fn arrow(_domain: Term, _codomain: Term) -> Term {
  Pi { domain: _domain, body: lift(_codomain, 1, 0) }
}

/// The integer sum `left + right`.
pub fn add(_left: Term, _right: Term) -> Term {
  apply(IntegerAdd, [_left, _right])
}

/// The integer product `left * right`.
pub fn multiply(_left: Term, _right: Term) -> Term {
  apply(IntegerMultiply, [_left, _right])
}

/// The proposition `left <= right` on integers.
pub fn less_equal(_left: Term, _right: Term) -> Term {
  apply(LessEqual, [_left, _right])
}

fn integer_equal(_left: Term, _right: Term) -> Term {
  equal(0, Integer, _left, _right)
}

/// The statement of an integer axiom, a closed term. `a`, `b` and `c` below are its integers, bound in that order.
pub fn axiom_statement(_axiom: IntegerAxiom) -> Term {
  a1 := Variable(0)
  a2 := Variable(1)
  b2 := Variable(0)
  a3 := Variable(2)
  b3 := Variable(1)
  c3 := Variable(0)
  one := [Integer]
  two := [Integer, Integer]
  three := [Integer, Integer, Integer]
  match _axiom {
    // (a + b) + c == a + (b + c)
    AddAssociative => pis(three, integer_equal(add(add(a3, b3), c3), add(a3, add(b3, c3)))),
    // a + b == b + a
    AddCommutative => pis(two, integer_equal(add(a2, b2), add(b2, a2))),
    // a + 0 == a
    AddZero => pis(one, integer_equal(add(a1, IntegerLiteral(0)), a1)),
    // (a * b) * c == a * (b * c)
    MultiplyAssociative => pis(three, integer_equal(multiply(multiply(a3, b3), c3), multiply(a3, multiply(b3, c3)))),
    // a * b == b * a
    MultiplyCommutative => pis(two, integer_equal(multiply(a2, b2), multiply(b2, a2))),
    // a * 1 == a
    MultiplyOne => pis(one, integer_equal(multiply(a1, IntegerLiteral(1)), a1)),
    // a * 0 == 0
    MultiplyZero => pis(one, integer_equal(multiply(a1, IntegerLiteral(0)), IntegerLiteral(0))),
    // a * (b + c) == a * b + a * c
    Distributive => pis(three, integer_equal(multiply(a3, add(b3, c3)), add(multiply(a3, b3), multiply(a3, c3)))),
    // a + (-1) * a == 0
    AddNegation => pis(one, integer_equal(add(a1, multiply(IntegerLiteral(-1), a1)), IntegerLiteral(0))),
    // a <= a
    LessEqualReflexive => pis(one, less_equal(a1, a1)),
    // a <= b ==> b <= c ==> a <= c
    LessEqualTransitive => pis(three, arrow(less_equal(a3, b3), arrow(less_equal(b3, c3), less_equal(a3, c3)))),
    // a <= b ==> b <= a ==> a == b
    LessEqualAntisymmetric => pis(two, arrow(less_equal(a2, b2), arrow(less_equal(b2, a2), integer_equal(a2, b2)))),
    // for every proposition p: (a <= b ==> p) ==> (b + 1 <= a ==> p) ==> p
    LessEqualTotal => pis(
      [Integer, Integer, Sort(0)],
      arrow(
        arrow(less_equal(a3, b3), c3),
        arrow(arrow(less_equal(add(b3, IntegerLiteral(1)), a3), c3), c3),
      ),
    ),
    // a <= b ==> a + c <= b + c
    LessEqualAdd => pis(three, arrow(less_equal(a3, b3), less_equal(add(a3, c3), add(b3, c3)))),
    // 0 <= c ==> a <= b ==> c * a <= c * b
    LessEqualMultiply => pis(
      three,
      arrow(
        less_equal(IntegerLiteral(0), c3),
        arrow(less_equal(a3, b3), less_equal(multiply(c3, a3), multiply(c3, b3))),
      ),
    ),
    // 1 <= c ==> c * a <= c * b ==> a <= b
    LessEqualCancel => pis(
      three,
      arrow(
        less_equal(IntegerLiteral(1), c3),
        arrow(less_equal(multiply(c3, a3), multiply(c3, b3)), less_equal(a3, b3)),
      ),
    ),
    // for every type t of Sort(0), x and y of t: a <= b ==> choose(t, a, b, x, y) == x
    ChooseAtMost => pis(
      choose_binders(),
      arrow(less_equal(Variable(3), Variable(2)), equal(0, Variable(4), chosen(), Variable(1))),
    ),
    // b + 1 <= a ==> choose(t, a, b, x, y) == y
    ChooseAbove => pis(
      choose_binders(),
      arrow(less_equal(add(Variable(2), IntegerLiteral(1)), Variable(3)), equal(0, Variable(4), chosen(), Variable(0))),
    ),
  }
}

/// The binders of `IntegerChoose`: a type of `Sort(0)`, two integers, two values of the type.
fn choose_binders() -> List[Term] {
  [Sort(0), Integer, Integer, Variable(2), Variable(3)]
}

/// `IntegerChoose` applied to its five binders.
fn chosen() -> Term {
  apply(IntegerChoose, [Variable(4), Variable(3), Variable(2), Variable(1), Variable(0)])
}

/// The type of the recursor of the inductive type `inductive` whose motives give types of `Sort(motive_level)`: its parameters, one motive per type of its group, one case per constructor of the group (the constructor's fields, then one induction hypothesis per recursive field), the value taken apart, and the motive at that value.
fn recursor_statement(_environment: Environment, _inductive: Int, _motive_level: Int) -> Result[Term, KernelError] {
  entry := inductive_entry(_environment, _inductive)!
  parameters := entry.parameters.len()
  size := entry.group_size
  first := entry.first
  mut binders: List[Term] = entry.parameters
  for member in 0..size {
    mut binders.push(
      Pi { domain: applied_to_variables(Inductive(first + member), parameters, member), body: Sort(_motive_level) },
    )
  }
  mut cases := 0
  for member in 0..size {
    member_entry := inductive_entry(_environment, first + member)!
    for index in 0..member_entry.constructors.len() {
      constructor := member_entry.constructors[index]
      fields := constructor.fields.len()
      mut case_binders: List[Term] = []
      for field in 0..fields {
        mut case_binders.push(lift(constructor.fields[field], size + cases, field))
      }
      mut hypotheses := 0
      for field in 0..fields {
        target := constructor.recursive[field]
        if target >= 0 {
          mut case_binders.push(
            Apply {
              function: Variable(hypotheses + fields + cases + (size - 1 - target)),
              argument: Variable(hypotheses + (fields - 1 - field)),
            },
          )
          hypotheses += 1
        }
      }
      built := applied_to_variables(
        applied_to_variables(
          Constructor { inductive: first + member, index },
          parameters,
          hypotheses + fields + cases + size,
        ),
        fields,
        hypotheses,
      )
      mut binders.push(
        pis(
          case_binders,
          Apply { function: Variable(hypotheses + fields + cases + (size - 1 - member)), argument: built },
        ),
      )
      cases += 1
    }
  }
  mut binders.push(applied_to_variables(Inductive(_inductive), parameters, cases + size))
  Ok(
    pis(
      binders,
      Apply { function: Variable(1 + cases + (size - 1 - (_inductive - first))), argument: Variable(0) },
    ),
  )
}

/// How many cases come before the case of constructor `index` of the group's member `member` in a recursor's arguments.
fn case_position(_environment: Environment, _first: Int, _member: Int, _index: Int) -> Result[Int, KernelError] {
  mut position := _index
  for earlier in 0.._member {
    entry := inductive_entry(_environment, _first + earlier)!
    position += entry.constructors.len()
  }
  Ok(position)
}

/// How many cases the recursors of the group starting at `first` take.
fn case_count(_environment: Environment, _first: Int, _size: Int) -> Result[Int, KernelError] {
  case_position(_environment, _first, _size, 0)
}

/// One step of reduction at the head of `head` applied to `arguments`, or `None` when there is none: a function applied (beta), a defined constant unfolded (delta), a recursor at a constructor, the equality recursor at `Reflexive`, an integer operation on literals.
fn head_step(_environment: Environment, _head: Term, _arguments: List[Term], _fuel: Int) -> Result[Option[Term], KernelError] {
  count := _arguments.len()
  match _head {
    Lambda { body, .. } => {
      if count == 0 {
        return Ok(None)
      }
      Ok(Some(apply(instantiate(body, _arguments[0], 0), _arguments.drop(1))))
    },
    Constant(id) => {
      value := constant_value(_environment, id)!
      match value {
        Some(unfolded) => Ok(Some(apply(unfolded, _arguments))),
        None => Ok(None),
      }
    },
    Recursor { inductive, level } => {
      entry := inductive_entry(_environment, inductive)!
      parameters := entry.parameters.len()
      cases := case_count(_environment, entry.first, entry.group_size)!
      before := parameters + entry.group_size + cases
      if count <= before {
        return Ok(None)
      }
      major := weak_head(_environment, _arguments[before], _fuel)!
      (major_head, major_arguments) := spine(major)
      match major_head {
        Constructor { inductive: built, index } => {
          member := built - entry.first
          if member < 0 || member >= entry.group_size {
            return Ok(None)
          }
          constructor := constructor_entry(_environment, built, index)!
          fields := constructor.fields.len()
          if major_arguments.len() != parameters + fields {
            return Ok(None)
          }
          position := case_position(_environment, entry.first, member, index)!
          mut result := _arguments[parameters + entry.group_size + position]
          for field in 0..fields {
            result = Apply { function: result, argument: major_arguments[parameters + field] }
          }
          shared := _arguments.take(before)
          for field in 0..fields {
            target := constructor.recursive[field]
            if target >= 0 {
              recursor := Recursor { inductive: entry.first + target, level }
              result = Apply {
                function: result,
                argument: Apply { function: apply(recursor, shared), argument: major_arguments[parameters + field] },
              }
            }
          }
          Ok(Some(apply(result, _arguments.drop(before + 1))))
        },
        _ => Ok(None),
      }
    },
    EqualRecursor { .. } => {
      if count < 6 {
        return Ok(None)
      }
      proof := weak_head(_environment, _arguments[5], _fuel)!
      (proof_head, _) := spine(proof)
      match proof_head {
        Reflexive(_) => Ok(Some(apply(_arguments[3], _arguments.drop(6)))),
        _ => Ok(None),
      }
    },
    IntegerAdd => integer_step(_environment, _arguments, _fuel, true),
    IntegerMultiply => integer_step(_environment, _arguments, _fuel, false),
    IntegerChoose => {
      if count < 5 {
        return Ok(None)
      }
      left := weak_head(_environment, _arguments[1], _fuel)!
      right := weak_head(_environment, _arguments[2], _fuel)!
      match left {
        IntegerLiteral(a) => match right {
          IntegerLiteral(b) => if a <= b {
            Ok(Some(apply(_arguments[3], _arguments.drop(5))))
          } else {
            Ok(Some(apply(_arguments[4], _arguments.drop(5))))
          },
          _ => Ok(None),
        },
        _ => Ok(None),
      }
    },
    _ => Ok(None),
  }
}

fn integer_step(_environment: Environment, _arguments: List[Term], _fuel: Int, _is_add: Bool) -> Result[Option[Term], KernelError] {
  if _arguments.len() != 2 {
    return Ok(None)
  }
  left := weak_head(_environment, _arguments[0], _fuel)!
  right := weak_head(_environment, _arguments[1], _fuel)!
  match left {
    IntegerLiteral(a) => match right {
      IntegerLiteral(b) => if _is_add {
        Ok(Some(IntegerLiteral(a + b)))
      } else {
        Ok(Some(IntegerLiteral(a * b)))
      },
      _ => Ok(None),
    },
    _ => Ok(None),
  }
}

/// `term` reduced until its head can't take a step (its weak head normal form), in at most `fuel` steps.
pub fn weak_head(_environment: Environment, _term: Term, _fuel: Int) -> Result[Term, KernelError] {
  mut current := _term
  mut steps := 0
  while steps < _fuel {
    steps += 1
    (head, arguments) := spine(current)
    next := head_step(_environment, head, arguments, _fuel - steps)!
    match next {
      Some(reduced) => {
        current = reduced
      },
      None => {
        return Ok(current)
      },
    }
  }
  Err(OutOfFuel)
}

/// Whether `left` and `right` are equal by definition: equal after reduction, with a function equal to its eta expansion.
pub fn convertible(_environment: Environment, _left: Term, _right: Term, _fuel: Int) -> Result[Bool, KernelError] {
  if _left == _right {
    return Ok(true)
  }
  if _fuel <= 0 {
    return Err(OutOfFuel)
  }
  fuel := _fuel - 1
  left := weak_head(_environment, _left, fuel)!
  right := weak_head(_environment, _right, fuel)!
  if left == right {
    return Ok(true)
  }
  match left {
    Pi { domain, body } => match right {
      Pi { domain: other_domain, body: other_body } => {
        same := convertible(_environment, domain, other_domain, fuel)!
        if !same {
          return Ok(false)
        }
        convertible(_environment, body, other_body, fuel)
      },
      _ => Ok(false),
    },
    Lambda { domain, body } => match right {
      Lambda { domain: other_domain, body: other_body } => {
        same := convertible(_environment, domain, other_domain, fuel)!
        if !same {
          return Ok(false)
        }
        convertible(_environment, body, other_body, fuel)
      },
      _ => convertible(_environment, body, Apply { function: lift(right, 1, 0), argument: Variable(0) }, fuel),
    },
    _ => match right {
      Lambda { body, .. } => convertible(
        _environment,
        Apply { function: lift(left, 1, 0), argument: Variable(0) },
        body,
        fuel,
      ),
      _ => {
        (left_head, left_arguments) := spine(left)
        (right_head, right_arguments) := spine(right)
        if left_head != right_head || left_arguments.len() != right_arguments.len() {
          return Ok(false)
        }
        for position in 0..left_arguments.len() {
          same := convertible(_environment, left_arguments[position], right_arguments[position], fuel)!
          if !same {
            return Ok(false)
          }
        }
        Ok(true)
      },
    },
  }
}

/// The level of the sort `term` reduces to.
fn as_sort(_environment: Environment, _term: Term, _fuel: Int) -> Result[Int, KernelError] {
  reduced := weak_head(_environment, _term, _fuel)!
  match reduced {
    Sort(level) => Ok(level),
    _ => Err(NotASort { found: reduced }),
  }
}

/// The level of the sort the type `term` belongs to. `context` holds the types of the variables in scope, the outermost first, each in the context of those before it.
pub fn sort_of(_environment: Environment, _context: List[Term], _term: Term, _fuel: Int) -> Result[Natural, KernelError] {
  found := infer(_environment, _context, _term, _fuel)!
  as_sort(_environment, found, _fuel)
}

fn level_checked(_level: Int, _statement: Term) -> Result[Term, KernelError] {
  if _level < 0 {
    return Err(NegativeLevel)
  }
  Ok(_statement)
}

/// The type of `term`, or why it has none.
pub fn infer(_environment: Environment, _context: List[Term], _term: Term, _fuel: Int) -> Result[Term, KernelError] {
  if _fuel <= 0 {
    return Err(OutOfFuel)
  }
  fuel := _fuel - 1
  match _term {
    Sort(level) => level_checked(level, Sort(level + 1)),
    Variable(index) => {
      if index < 0 || index >= _context.len() {
        return Err(UnboundVariable { index })
      }
      Ok(lift(_context[_context.len() - 1 - index], index + 1, 0))
    },
    Pi { domain, body } => {
      domain_level := sort_of(_environment, _context, domain, fuel)!
      body_level := sort_of(_environment, _context + [domain], body, fuel)!
      if domain_level >= body_level {
        Ok(Sort(domain_level))
      } else {
        Ok(Sort(body_level))
      }
    },
    Lambda { domain, body } => {
      _ := sort_of(_environment, _context, domain, fuel)!
      body_type := infer(_environment, _context + [domain], body, fuel)!
      Ok(Pi { domain, body: body_type })
    },
    Apply { function, argument } => {
      function_type := infer(_environment, _context, function, fuel)!
      reduced := weak_head(_environment, function_type, fuel)!
      match reduced {
        Pi { domain, body } => {
          check(_environment, _context, argument, domain, fuel)!
          Ok(instantiate(body, argument, 0))
        },
        _ => Err(NotAFunction { found: reduced }),
      }
    },
    Constant(id) => constant_statement(_environment, id),
    Inductive(id) => {
      entry := inductive_entry(_environment, id)!
      Ok(entry.statement)
    },
    Constructor { inductive, index } => {
      entry := constructor_entry(_environment, inductive, index)!
      Ok(entry.statement)
    },
    Recursor { inductive, level } => {
      if level < 0 {
        return Err(NegativeLevel)
      }
      recursor_statement(_environment, inductive, level)
    },
    // for every type A of Sort(level): A -> A -> Sort(level)
    Equal(level) => level_checked(
      level,
      pis([Sort(level), Variable(0), Variable(1)], Sort(level)),
    ),
    // for every type A and a: A, a == a
    Reflexive(level) => level_checked(
      level,
      pis([Sort(level), Variable(0)], equal(level, Variable(1), Variable(0), Variable(0))),
    ),
    // for every type A, a: A, motive P over b: A and a proof of a == b, and a value of P(a, Reflexive): P(b, h) for every b and h: a == b
    EqualRecursor { level, motive_level } => {
      if motive_level < 0 {
        return Err(NegativeLevel)
      }
      level_checked(
        level,
        pis(
          [
            Sort(level),
            Variable(0),
            pis([Variable(1), equal(level, Variable(2), Variable(1), Variable(0))], Sort(motive_level)),
            apply(Variable(0), [Variable(1), apply(Reflexive(level), [Variable(2), Variable(1)])]),
            Variable(3),
            equal(level, Variable(4), Variable(3), Variable(0)),
          ],
          apply(Variable(3), [Variable(1), Variable(0)]),
        ),
      )
    },
    Integer => Ok(Sort(0)),
    IntegerLiteral(_) => Ok(Integer),
    IntegerAdd => Ok(pis([Integer, Integer], Integer)),
    IntegerMultiply => Ok(pis([Integer, Integer], Integer)),
    LessEqual => Ok(pis([Integer, Integer], Sort(0))),
    IntegerChoose => Ok(pis(choose_binders(), Variable(4))),
    LiteralLessEqual { left, right } => {
      if left > right {
        return Err(FalseLiteralFact { left, right })
      }
      Ok(less_equal(IntegerLiteral(left), IntegerLiteral(right)))
    },
    // left <= right gives every proposition of Sort(level), when left > right
    LiteralNotLessEqual { left, right, level } => {
      if left <= right {
        return Err(FalseLiteralFact { left, right })
      }
      level_checked(
        level,
        pis([less_equal(IntegerLiteral(left), IntegerLiteral(right)), Sort(level)], Variable(0)),
      )
    },
    Axiom(axiom) => Ok(axiom_statement(axiom)),
  }
}

/// Accepts `term` when its type is `expected` by definition.
pub fn check(_environment: Environment, _context: List[Term], _term: Term, _expected: Term, _fuel: Int) -> Result[(), KernelError] {
  found := infer(_environment, _context, _term, _fuel)!
  same := convertible(_environment, found, _expected, _fuel)!
  if !same {
    return Err(Mismatch { term: _term, expected: _expected, found })
  }
  Ok(())
}

/// A theorem for `statement`, when `statement` is a closed type and `proof` a closed term of that type.
pub fn prove(_environment: Environment, _statement: Term, _proof: Term) -> Result[Theorem, KernelError] {
  _ := sort_of(_environment, [], _statement, default_fuel)!
  check(_environment, [], _proof, _statement, default_fuel)!
  mut basis: List[String] = []
  for id in term_basis(_environment, _proof) {
    match _environment.constants[id].oracle {
      Some(name) => {
        if !basis.contains(name) {
          mut basis.push(name)
        }
      },
      None => {},
    }
  }
  Ok(Theorem { statement: _statement, proof: _proof, basis })
}

/// Adds a constant with the type `statement` and the value `value`, both closed, `value` of type `statement`. Gives the environment and the constant's id.
pub fn define(_environment: Environment, _statement: Term, _value: Term) -> Result[(Environment, Natural), KernelError] {
  _ := sort_of(_environment, [], _statement, default_fuel)!
  check(_environment, [], _value, _statement, default_fuel)!
  id := _environment.constants.len()
  Ok(
    (
      Environment { ..._environment, constants: _environment.constants + [ConstantEntry { statement: _statement, value: Some(_value), oracle: None, basis: term_basis(_environment, _value) }] },
      id,
    ),
  )
}

/// Whether `term` is a sort under any number of `Pi`s, without reducing it.
fn ends_in_sort(_term: Term) -> Bool {
  match _term {
    Sort(_) => true,
    Pi { body, .. } => ends_in_sort(body),
    _ => false,
  }
}

/// Adds a constant with no value: a type, or a family of types, about which nothing is known. `statement` is closed and ends in a sort, so the constant is never a proof.
pub fn declare(_environment: Environment, _statement: Term) -> Result[(Environment, Natural), KernelError] {
  _ := sort_of(_environment, [], _statement, default_fuel)!
  if !ends_in_sort(_statement) {
    return Err(NotAType { statement: _statement })
  }
  id := _environment.constants.len()
  Ok(
    (
      Environment { ..._environment, constants: _environment.constants + [ConstantEntry { statement: _statement, value: None, oracle: None, basis: [] }] },
      id,
    ),
  )
}

/// Adds a constant of the type `statement` on the word of the oracle `oracle`: a statement an outside prover claims, with no proof. Every theorem whose proof uses it, directly or through a definition, names the oracle in its basis.
pub fn admit(_environment: Environment, _oracle: String, _statement: Term) -> Result[(Environment, Natural), KernelError] {
  _ := sort_of(_environment, [], _statement, default_fuel)!
  id := _environment.constants.len()
  Ok(
    (
      Environment { ..._environment, constants: _environment.constants + [ConstantEntry { statement: _statement, value: None, oracle: Some(_oracle), basis: [id] }] },
      id,
    ),
  )
}

/// The oracle constants `term` rests on: those it names, and those the constants it names rest on.
fn term_basis(_environment: Environment, _term: Term) -> List[Natural] {
  mut found: List[Natural] = []
  mut waiting: List[Term] = [_term]
  while waiting.len() > 0 {
    match (mut waiting.pop()) {
      Some(Constant(id)) => {
        if id >= 0 && id < _environment.constants.len() {
          for oracle in _environment.constants[id].basis {
            if !found.contains(oracle) {
              mut found.push(oracle)
            }
          }
        }
      },
      Some(Pi { domain, body }) => {
        mut waiting.push(domain)
        mut waiting.push(body)
      },
      Some(Lambda { domain, body }) => {
        mut waiting.push(domain)
        mut waiting.push(body)
      },
      Some(Apply { function, argument }) => {
        mut waiting.push(function)
        mut waiting.push(argument)
      },
      _ => {},
    }
  }
  found
}

/// Whether `term` names an inductive type numbered `first` or above, a constructor of one or a recursor of one.
fn mentions_from(_term: Term, _first: Int) -> Bool {
  match _term {
    Inductive(id) => id >= _first,
    Constructor { inductive, .. } => inductive >= _first,
    Recursor { inductive, .. } => inductive >= _first,
    Pi { domain, body } => mentions_from(domain, _first) || mentions_from(body, _first),
    Lambda { domain, body } => mentions_from(domain, _first) || mentions_from(body, _first),
    Apply { function, argument } => mentions_from(function, _first) || mentions_from(argument, _first),
    _ => false,
  }
}

/// The group member a field's type is, applied to the group's own parameters, or -1. `depth` is how many fields come before it.
fn recursive_target(_field: Term, _first: Int, _size: Int, _parameters: Int, _depth: Int) -> Int {
  (head, arguments) := spine(_field)
  match head {
    Inductive(id) => {
      if id < _first || id >= _first + _size || arguments.len() != _parameters {
        return -1
      }
      for position in 0.._parameters {
        if arguments[position] != Variable(_depth + _parameters - 1 - position) {
          return -1
        }
      }
      id - _first
    },
    _ => -1,
  }
}

/// Adds a group of inductive types with their constructors and recursors. A field is recursive (a member of the group at the group's parameters) or doesn't mention the group at all, which makes every type strictly positive; every other field is a type no larger than the group's level. Gives the environment and the first member's id.
pub fn add_inductives(_environment: Environment, _group: InductiveGroup) -> Result[(Environment, Natural), KernelError] {
  if _group.level < 0 {
    return Err(NegativeLevel)
  }
  mut context: List[Term] = []
  for parameter in _group.parameters {
    _ := sort_of(_environment, context, parameter, default_fuel)!
    mut context.push(parameter)
  }
  first := _environment.inductives.len()
  size := _group.types.len()
  parameters := _group.parameters.len()
  statement := pis(_group.parameters, Sort(_group.level))
  mut bare: List[InductiveEntry] = []
  for member in 0..size {
    mut bare.push(
      InductiveEntry { statement, parameters: _group.parameters, first, group_size: size, constructors: [] },
    )
  }
  provisional := Environment { ..._environment, inductives: _environment.inductives + bare }
  mut entries: List[InductiveEntry] = []
  for member in 0..size {
    declaration := _group.types[member]
    mut constructors: List[ConstructorEntry] = []
    for index in 0..declaration.constructors.len() {
      fields := declaration.constructors[index].fields
      mut field_context := _group.parameters
      mut recursive: List[Int] = []
      for field in 0..fields.len() {
        target := recursive_target(fields[field], first, size, parameters, field)
        if target < 0 {
          if mentions_from(fields[field], first) {
            return Err(NotStrictlyPositive { member, constructor: index, field })
          }
          level := sort_of(provisional, field_context, fields[field], default_fuel)!
          if level > _group.level {
            return Err(FieldTooLarge { member, constructor: index, field })
          }
        }
        mut recursive.push(target)
        mut field_context.push(fields[field])
      }
      mut constructors.push(
        ConstructorEntry {
          statement: pis(
            field_context,
            applied_to_variables(Inductive(first + member), parameters, fields.len()),
          ),
          fields,
          recursive,
        },
      )
    }
    mut entries.push(
      InductiveEntry { statement, parameters: _group.parameters, first, group_size: size, constructors },
    )
  }
  Ok((Environment { ..._environment, inductives: _environment.inductives + entries }, first))
}

/// A theorem's statement is a type in the environment that proved it, and its proof has that type.
law theorem_is_well_typed(environment: Environment, statement, proof: Term, theorem: Theorem)
  requires prove(environment, statement, proof) == Ok(theorem)
  holds statement_of(theorem) == statement
    && sort_of(environment, [], statement, default_fuel) is Ok
    && check(environment, [], proof_of(theorem), statement, default_fuel) is Ok

/// The type `infer` gives is one `check` accepts.
law inferred_type_checks(environment: Environment, context: List[Term], term, found: Term, fuel: Int)
  requires infer(environment, context, term, fuel) == Ok(found)
  holds check(environment, context, term, found, fuel) is Ok

/// Reduction keeps a term's type.
law reduction_preserves_types(environment: Environment, context: List[Term], term, found, reduced: Term, fuel: Int)
  requires infer(environment, context, term, fuel) == Ok(found) && weak_head(environment, term, fuel) == Ok(reduced)
  holds check(environment, context, reduced, found, fuel) is Ok

/// A term and its weak head normal form are equal by definition.
law reduction_is_conversion(environment: Environment, term, reduced: Term, fuel: Int)
  requires weak_head(environment, term, fuel) == Ok(reduced)
  holds convertible(environment, term, reduced, fuel) == Ok(true)

/// Conversion is reflexive.
law conversion_is_reflexive(environment: Environment, term: Term, fuel: Int)
  holds convertible(environment, term, term, fuel) == Ok(true)

/// Conversion is symmetric.
law conversion_is_symmetric(environment: Environment, left, right: Term, fuel: Int)
  requires convertible(environment, left, right, fuel) is Ok && convertible(environment, right, left, fuel) is Ok
  holds convertible(environment, left, right, fuel) == convertible(environment, right, left, fuel)

/// `define` never changes an earlier constant.
law define_keeps_constants(environment, larger: Environment, statement, value: Term, added, id: Natural)
  requires id < constant_count(environment) && define(environment, statement, value) == Ok((larger, added))
  holds constant_statement(larger, id) == constant_statement(environment, id)
    && constant_value(larger, id) == constant_value(environment, id)

/// The constant `define` adds is the one given, numbered next.
law define_adds_its_constant(environment, larger: Environment, statement, value: Term, added: Natural)
  requires define(environment, statement, value) == Ok((larger, added))
  holds added == constant_count(environment)
    && constant_statement(larger, added) == Ok(statement)
    && constant_value(larger, added) == Ok(Some(value))

/// `declare` never changes an earlier constant.
law declare_keeps_constants(environment, larger: Environment, statement: Term, added, id: Natural)
  requires id < constant_count(environment) && declare(environment, statement) == Ok((larger, added))
  holds constant_statement(larger, id) == constant_statement(environment, id)
    && constant_value(larger, id) == constant_value(environment, id)

/// `add_inductives` never changes a constant.
law add_inductives_keeps_constants(environment, larger: Environment, group: InductiveGroup, first, id: Natural)
  requires id < constant_count(environment) && add_inductives(environment, group) == Ok((larger, first))
  holds constant_statement(larger, id) == constant_statement(environment, id)
    && constant_value(larger, id) == constant_value(environment, id)

/// A term typed in an environment keeps its type in the environment `define` grows it into.
law define_keeps_types(environment, larger: Environment, statement, value: Term, added: Natural, context: List[Term], term, found: Term, fuel: Int)
  requires define(environment, statement, value) == Ok((larger, added)) && infer(environment, context, term, fuel) == Ok(found)
  holds infer(larger, context, term, fuel) == Ok(found)

/// Every integer axiom's statement is a closed type.
law axioms_are_statements(axiom: IntegerAxiom)
  holds sort_of(empty_environment(), [], axiom_statement(axiom), default_fuel) is Ok

/// Instantiating a term lifted over the binder gives the term back.
law instantiate_undoes_lift(term, value: Term)
  holds instantiate(lift(term, 1, 0), value, 0) == term

/// A theorem proven where no oracle was admitted rests on no oracle.
law no_oracle_no_basis(environment: Environment, statement, proof: Term, theorem: Theorem)
  requires prove(environment, statement, proof) == Ok(theorem)
    && oracle_count(environment) == 0
  holds basis_of(theorem) == []

/// `admit` never changes an earlier constant, and the constant it adds has no value.
law admit_keeps_constants(environment, larger: Environment, oracle: String, statement: Term, added, id: Natural)
  requires id < constant_count(environment) && admit(environment, oracle, statement) == Ok((larger, added))
  holds constant_statement(larger, id) == constant_statement(environment, id)
    && constant_value(larger, id) == constant_value(environment, id)
    && constant_value(larger, added) == Ok(None)
    && constant_oracle(larger, added) == Ok(Some(oracle))
