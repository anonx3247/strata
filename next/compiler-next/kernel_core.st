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
  | NotStrictlyPositive {
    pub member: Int,
    pub constructor: Int,
    pub field: Int,
  }
  | FieldTooLarge { pub member: Int, pub constructor: Int, pub field: Int }
  | NotAType { pub statement: Term }
  | OutOfFuel

/// One constructor of a new inductive type: its fields' types, each in the context of the group's parameters and the fields before it.
pub type ConstructorDeclaration = { pub fields: List[Term] }

/// One new inductive type: its constructors.
pub type InductiveDeclaration = {
  pub constructors: List[ConstructorDeclaration],
}

/// Inductive types declared together. They share their parameters (each in the context of those before it) and their level; member `t` is `Inductive(first + t)`, `first` being `inductive_count` before the group is added.
pub type InductiveGroup = {
  pub parameters: List[Term],
  pub level: Natural,
  pub types: List[InductiveDeclaration],
}

/// A constant: its type, its value when defined, the oracle that claimed it when admitted, and the oracle constants its value rests on.
type ConstantEntry = {
  statement: Term,
  value: Option[Term],
  oracle: Option[String],
  basis: List[Natural],
}

type ConstructorEntry = {
  statement: Term,
  fields: List[Term],
  recursive: List[Int],
}

type InductiveEntry = {
  statement: Term,
  parameters: List[Term],
  first: Int,
  group_size: Int,
  constructors: List[ConstructorEntry],
}

/// The constants and inductive types known so far. Only `define`, `declare` and `add_inductives` make a larger one.
pub type Environment = {
  constants: List[ConstantEntry],
  inductives: List[InductiveEntry],
}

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
pub fn constant_statement(
  environment: Environment,
  id: Int,
) -> Result[Term, KernelError] {
  if id < 0 || id >= environment.constants.len() {
    return UnknownConstant { id }
  }
  environment.constants[id].statement
}

/// The value of the constant `id`, when it was defined and not declared.
pub fn constant_value(
  environment: Environment,
  id: Int,
) -> Result[Option[Term], KernelError] {
  if id < 0 || id >= environment.constants.len() {
    return UnknownConstant { id }
  }
  environment.constants[id].value
}

/// The oracle that claimed the constant `id`, when it was admitted.
pub fn constant_oracle(
  environment: Environment,
  id: Int,
) -> Result[Option[String], KernelError] {
  if id < 0 || id >= environment.constants.len() {
    return UnknownConstant { id }
  }
  environment.constants[id].oracle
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
pub fn parameter_count(
  environment: Environment,
  id: Int,
) -> Result[Natural, KernelError] {
  entry := inductive_entry(environment, id)!
  entry.parameters.len()
}

/// The group the inductive type `id` was added in: its first member's id and how many members it has.
pub fn group_of(
  environment: Environment,
  id: Int,
) -> Result[(Natural, Natural), KernelError] {
  entry := inductive_entry(environment, id)!
  Ok((entry.first, entry.group_size))
}

/// How many constructors the inductive type `id` has.
pub fn constructor_count(
  environment: Environment,
  id: Int,
) -> Result[Natural, KernelError] {
  entry := inductive_entry(environment, id)!
  entry.constructors.len()
}

/// How many fields the constructor `index` of the inductive type `id` takes.
pub fn field_count(
  environment: Environment,
  id, index: Int,
) -> Result[Natural, KernelError] {
  entry := constructor_entry(environment, id, index)!
  entry.fields.len()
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

fn inductive_entry(
  environment: Environment,
  id: Int,
) -> Result[InductiveEntry, KernelError] {
  if id < 0 || id >= environment.inductives.len() {
    return UnknownInductive { id }
  }
  environment.inductives[id]
}

fn constructor_entry(
  environment: Environment,
  id, index: Int,
) -> Result[ConstructorEntry, KernelError] {
  entry := inductive_entry(environment, id)!
  if index < 0 || index >= entry.constructors.len() {
    return UnknownConstructor { inductive: id, index }
  }
  entry.constructors[index]
}

/// `function` applied to each of `arguments` in turn.
pub fn apply(function: Term, arguments: List[Term]) -> Term {
  mut result := function
  for argument in arguments {
    result = Apply { function: result, argument }
  }
  result
}

/// The head of a chain of applications, and its arguments in order.
pub fn spine(_term: Term) -> (Term, List[Term])
  ensures apply(function: it.0, arguments: it.1) == _term {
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
pub fn pis(domains: List[Term], body: Term) -> Term {
  mut result := body
  for domain in domains.reversed() {
    result = Pi { domain, body: result }
  }
  result
}

/// `body` under one `Lambda` per domain, the first outermost.
pub fn lambdas(domains: List[Term], body: Term) -> Term {
  mut result := body
  for domain in domains.reversed() {
    result = Lambda { domain, body: result }
  }
  result
}

/// `head` applied to the `count` variables `offset + count - 1` down to `offset`.
fn applied_to_variables(head: Term, count, offset: Int) -> Term {
  mut result := head
  for position in 0..count {
    result = Apply {
      function: result,
      argument: Variable(offset + count - 1 - position),
    }
  }
  result
}

/// `term` with every variable at or above `cutoff` raised by `amount`.
pub fn lift(term: Term, amount: Int, cutoff: Natural) -> Term
  ensures amount == 0 ==> it == term {
  match term {
    Variable(index) => if index >= cutoff {
      Variable(index + amount)
    } else {
      term
    },
    Pi { domain, body } => Pi {
      domain: lift(term: domain, amount, cutoff),
      body: lift(term: body, amount, cutoff: cutoff + 1),
    },
    Lambda { domain, body } => Lambda {
      domain: lift(term: domain, amount, cutoff),
      body: lift(term: body, amount, cutoff: cutoff + 1),
    },
    Apply { function, argument } => Apply {
      function: lift(term: function, amount, cutoff),
      argument: lift(term: argument, amount, cutoff),
    },
    _ => term,
  }
}

/// `body` with the variable `depth` replaced by `value` and every variable above it lowered by one. `value` is in the context outside that binder.
pub fn instantiate(body, value: Term, depth: Natural) -> Term {
  match body {
    Variable(index) => if index == depth {
      lift(term: value, amount: depth, cutoff: 0)
    } else if index > depth {
      Variable(index - 1)
    } else {
      body
    },
    Pi { domain, body: body_ } => Pi {
      domain: instantiate(body: domain, value, depth),
      body: instantiate(body: body_, value, depth: depth + 1),
    },
    Lambda { domain, body: body_ } => Lambda {
      domain: instantiate(body: domain, value, depth),
      body: instantiate(body: body_, value, depth: depth + 1),
    },
    Apply { function, argument } => Apply {
      function: instantiate(body: function, value, depth),
      argument: instantiate(body: argument, value, depth),
    },
    _ => body,
  }
}

/// `left == right` at `carrier`, a type of `Sort(level)`.
pub fn equal(level: Natural, carrier, left, right: Term) -> Term {
  apply(function: Equal(level), arguments: [carrier, left, right])
}

/// The function type from `domain` to `codomain`, both in one context.
pub fn arrow(domain, codomain: Term) -> Term {
  Pi { domain, body: lift(term: codomain, amount: 1, cutoff: 0) }
}

/// The integer sum `left + right`.
pub fn add(left, right: Term) -> Term {
  apply(function: IntegerAdd, arguments: [left, right])
}

/// The integer product `left * right`.
pub fn multiply(left, right: Term) -> Term {
  apply(function: IntegerMultiply, arguments: [left, right])
}

/// The proposition `left <= right` on integers.
pub fn less_equal(left, right: Term) -> Term {
  apply(function: LessEqual, arguments: [left, right])
}

fn integer_equal(left, right: Term) -> Term {
  equal(level: 0, carrier: Integer, left, right)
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
    AddAssociative => pis(
      domains: three,
      body: integer_equal(
        left: add(left: add(left: a3, right: b3), right: c3),
        right: add(left: a3, right: add(left: b3, right: c3)),
      ),
    ),
    // a + b == b + a
    AddCommutative => pis(
      domains: two,
      body: integer_equal(
        left: add(left: a2, right: b2),
        right: add(left: b2, right: a2),
      ),
    ),
    // a + 0 == a
    AddZero => pis(
      domains: one,
      body: integer_equal(
        left: add(left: a1, right: IntegerLiteral(0)),
        right: a1,
      ),
    ),
    // (a * b) * c == a * (b * c)
    MultiplyAssociative => pis(
      domains: three,
      body: integer_equal(
        left: multiply(left: multiply(left: a3, right: b3), right: c3),
        right: multiply(left: a3, right: multiply(left: b3, right: c3)),
      ),
    ),
    // a * b == b * a
    MultiplyCommutative => pis(
      domains: two,
      body: integer_equal(
        left: multiply(left: a2, right: b2),
        right: multiply(left: b2, right: a2),
      ),
    ),
    // a * 1 == a
    MultiplyOne => pis(
      domains: one,
      body: integer_equal(
        left: multiply(left: a1, right: IntegerLiteral(1)),
        right: a1,
      ),
    ),
    // a * 0 == 0
    MultiplyZero => pis(
      domains: one,
      body: integer_equal(
        left: multiply(left: a1, right: IntegerLiteral(0)),
        right: IntegerLiteral(0),
      ),
    ),
    // a * (b + c) == a * b + a * c
    Distributive => pis(
      domains: three,
      body: integer_equal(
        left: multiply(left: a3, right: add(left: b3, right: c3)),
        right: add(
          left: multiply(left: a3, right: b3),
          right: multiply(left: a3, right: c3),
        ),
      ),
    ),
    // a + (-1) * a == 0
    AddNegation => pis(
      domains: one,
      body: integer_equal(
        left: add(
          left: a1,
          right: multiply(left: IntegerLiteral(-1), right: a1),
        ),
        right: IntegerLiteral(0),
      ),
    ),
    // a <= a
    LessEqualReflexive => pis(
      domains: one,
      body: less_equal(left: a1, right: a1),
    ),
    // a <= b ==> b <= c ==> a <= c
    LessEqualTransitive => pis(
      domains: three,
      body: arrow(
        domain: less_equal(left: a3, right: b3),
        codomain: arrow(
          domain: less_equal(left: b3, right: c3),
          codomain: less_equal(left: a3, right: c3),
        ),
      ),
    ),
    // a <= b ==> b <= a ==> a == b
    LessEqualAntisymmetric => pis(
      domains: two,
      body: arrow(
        domain: less_equal(left: a2, right: b2),
        codomain: arrow(
          domain: less_equal(left: b2, right: a2),
          codomain: integer_equal(left: a2, right: b2),
        ),
      ),
    ),
    // for every proposition p: (a <= b ==> p) ==> (b + 1 <= a ==> p) ==> p
    LessEqualTotal => pis(
      domains: [Integer, Integer, Sort(0)],
      body: arrow(
        domain: arrow(domain: less_equal(left: a3, right: b3), codomain: c3),
        codomain: arrow(
          domain: arrow(
            domain: less_equal(
              left: add(left: b3, right: IntegerLiteral(1)),
              right: a3,
            ),
            codomain: c3,
          ),
          codomain: c3,
        ),
      ),
    ),
    // a <= b ==> a + c <= b + c
    LessEqualAdd => pis(
      domains: three,
      body: arrow(
        domain: less_equal(left: a3, right: b3),
        codomain: less_equal(
          left: add(left: a3, right: c3),
          right: add(left: b3, right: c3),
        ),
      ),
    ),
    // 0 <= c ==> a <= b ==> c * a <= c * b
    LessEqualMultiply => pis(
      domains: three,
      body: arrow(
        domain: less_equal(left: IntegerLiteral(0), right: c3),
        codomain: arrow(
          domain: less_equal(left: a3, right: b3),
          codomain: less_equal(
            left: multiply(left: c3, right: a3),
            right: multiply(left: c3, right: b3),
          ),
        ),
      ),
    ),
    // 1 <= c ==> c * a <= c * b ==> a <= b
    LessEqualCancel => pis(
      domains: three,
      body: arrow(
        domain: less_equal(left: IntegerLiteral(1), right: c3),
        codomain: arrow(
          domain: less_equal(
            left: multiply(left: c3, right: a3),
            right: multiply(left: c3, right: b3),
          ),
          codomain: less_equal(left: a3, right: b3),
        ),
      ),
    ),
    // for every type t of Sort(0), x and y of t: a <= b ==> choose(t, a, b, x, y) == x
    ChooseAtMost => pis(
      domains: choose_binders(),
      body: arrow(
        domain: less_equal(left: Variable(3), right: Variable(2)),
        codomain: equal(
          level: 0,
          carrier: Variable(4),
          left: chosen(),
          right: Variable(1),
        ),
      ),
    ),
    // b + 1 <= a ==> choose(t, a, b, x, y) == y
    ChooseAbove => pis(
      domains: choose_binders(),
      body: arrow(
        domain: less_equal(
          left: add(left: Variable(2), right: IntegerLiteral(1)),
          right: Variable(3),
        ),
        codomain: equal(
          level: 0,
          carrier: Variable(4),
          left: chosen(),
          right: Variable(0),
        ),
      ),
    ),
  }
}

/// The binders of `IntegerChoose`: a type of `Sort(0)`, two integers, two values of the type.
fn choose_binders() -> List[Term] {
  [Sort(0), Integer, Integer, Variable(2), Variable(3)]
}

/// `IntegerChoose` applied to its five binders.
fn chosen() -> Term {
  apply(
    function: IntegerChoose,
    arguments: [Variable(4), Variable(3), Variable(2), Variable(1), Variable(0)],
  )
}

/// The type of the recursor of the inductive type `inductive` whose motives give types of `Sort(motive_level)`: its parameters, one motive per type of its group, one case per constructor of the group (the constructor's fields, then one induction hypothesis per recursive field), the value taken apart, and the motive at that value.
fn recursor_statement(
  environment: Environment,
  inductive, motive_level: Int,
) -> Result[Term, KernelError] {
  entry := inductive_entry(environment, id: inductive)!
  parameters := entry.parameters.len()
  size := entry.group_size
  first := entry.first
  mut binders := entry.parameters
  for member in 0..size {
    mut binders.push(
      Pi {
        domain: applied_to_variables(
          head: Inductive(first + member),
          count: parameters,
          offset: member,
        ),
        body: Sort(motive_level),
      },
    )
  }
  mut cases := 0
  for member in 0..size {
    member_entry := inductive_entry(environment, id: first + member)!
    for index in 0..member_entry.constructors.len() {
      constructor := member_entry.constructors[index]
      fields := constructor.fields.len()
      mut case_binders: List[Term] = []
      for field in 0..fields {
        mut case_binders.push(
          lift(
            term: constructor.fields[field],
            amount: size + cases,
            cutoff: field,
          ),
        )
      }
      mut hypotheses := 0
      for field in 0..fields {
        target := constructor.recursive[field]
        if target >= 0 {
          mut case_binders.push(
            Apply {
              function: Variable(
                hypotheses + fields + cases + (size - 1 - target),
              ),
              argument: Variable(hypotheses + (fields - 1 - field)),
            },
          )
          hypotheses += 1
        }
      }
      built := applied_to_variables(
        head: applied_to_variables(
          head: Constructor { inductive: first + member, index },
          count: parameters,
          offset: hypotheses + fields + cases + size,
        ),
        count: fields,
        offset: hypotheses,
      )
      mut binders.push(
        pis(
          domains: case_binders,
          body: Apply {
            function: Variable(
              hypotheses + fields + cases + (size - 1 - member),
            ),
            argument: built,
          },
        ),
      )
      cases += 1
    }
  }
  mut binders.push(
    applied_to_variables(
      head: Inductive(inductive),
      count: parameters,
      offset: cases + size,
    ),
  )
  pis(
    domains: binders,
    body: Apply {
      function: Variable(1 + cases + (size - 1 - (inductive - first))),
      argument: Variable(0),
    },
  )
}

/// How many cases come before the case of constructor `index` of the group's member `member` in a recursor's arguments.
fn case_position(
  environment: Environment,
  first, member, index: Int,
) -> Result[Int, KernelError] {
  mut position := index
  for earlier in 0..member {
    entry := inductive_entry(environment, id: first + earlier)!
    position += entry.constructors.len()
  }
  position
}

/// How many cases the recursors of the group starting at `first` take.
fn case_count(
  environment: Environment,
  first, size: Int,
) -> Result[Int, KernelError] {
  case_position(environment, first, member: size, index: 0)
}

/// One step of reduction at the head of `head` applied to `arguments`, or `None` when there is none: a function applied (beta), a defined constant unfolded (delta), a recursor at a constructor, the equality recursor at `Reflexive`, an integer operation on literals.
fn head_step(
  environment: Environment,
  head: Term,
  arguments: List[Term],
  fuel: Int,
) -> Result[Option[Term], KernelError] {
  count := arguments.len()
  match head {
    Lambda { body, .. } => {
      if count == 0 {
        return Ok(None)
      }
      Ok(
        Some(
          apply(
            function: instantiate(body, value: arguments[0], depth: 0),
            arguments: arguments.drop(1),
          ),
        ),
      )
    },
    Constant(id) => {
      value := constant_value(environment, id)!
      match value {
        Some(unfolded) => Ok(Some(apply(function: unfolded, arguments))),
        None => Ok(None),
      }
    },
    Recursor { inductive, level } => {
      entry := inductive_entry(environment, id: inductive)!
      parameters := entry.parameters.len()
      cases := case_count(
        environment,
        first: entry.first,
        size: entry.group_size,
      )!
      before := parameters + entry.group_size + cases
      if count <= before {
        return Ok(None)
      }
      major := weak_head(environment, term: arguments[before], fuel)!
      (major_head, major_arguments) := spine(major)
      match major_head {
        Constructor { inductive: built, index } => {
          member := built - entry.first
          if member < 0 || member >= entry.group_size {
            return Ok(None)
          }
          constructor := constructor_entry(environment, id: built, index)!
          fields := constructor.fields.len()
          if major_arguments.len() != parameters + fields {
            return Ok(None)
          }
          position := case_position(
            environment,
            first: entry.first,
            member,
            index,
          )!
          mut result := arguments[parameters + entry.group_size + position]
          for field in 0..fields {
            result = Apply {
              function: result,
              argument: major_arguments[parameters + field],
            }
          }
          shared := arguments.take(before)
          for field in 0..fields {
            target := constructor.recursive[field]
            if target >= 0 {
              recursor := Recursor { inductive: entry.first + target, level }
              result = Apply {
                function: result,
                argument: Apply {
                  function: apply(function: recursor, arguments: shared),
                  argument: major_arguments[parameters + field],
                },
              }
            }
          }
          Ok(
            Some(apply(function: result, arguments: arguments.drop(before + 1))),
          )
        },
        _ => Ok(None),
      }
    },
    EqualRecursor { .. } => {
      if count < 6 {
        return Ok(None)
      }
      proof := weak_head(environment, term: arguments[5], fuel)!
      (proof_head, _) := spine(proof)
      match proof_head {
        Reflexive(_) => Ok(
          Some(apply(function: arguments[3], arguments: arguments.drop(6))),
        ),
        _ => Ok(None),
      }
    },
    IntegerAdd => integer_step(environment, arguments, fuel, is_add: true),
    IntegerMultiply => integer_step(
      environment,
      arguments,
      fuel,
      is_add: false,
    ),
    IntegerChoose => {
      if count < 5 {
        return Ok(None)
      }
      left := weak_head(environment, term: arguments[1], fuel)!
      right := weak_head(environment, term: arguments[2], fuel)!
      match left {
        IntegerLiteral(a) => match right {
          IntegerLiteral(b) => if a <= b {
            Ok(
              Some(apply(function: arguments[3], arguments: arguments.drop(5))),
            )
          } else {
            Ok(
              Some(apply(function: arguments[4], arguments: arguments.drop(5))),
            )
          },
          _ => Ok(None),
        },
        _ => Ok(None),
      }
    },
    _ => Ok(None),
  }
}

fn integer_step(
  environment: Environment,
  arguments: List[Term],
  fuel: Int,
  is_add: Bool,
) -> Result[Option[Term], KernelError] {
  if arguments.len() != 2 {
    return Ok(None)
  }
  left := weak_head(environment, term: arguments[0], fuel)!
  right := weak_head(environment, term: arguments[1], fuel)!
  match left {
    IntegerLiteral(a) => match right {
      IntegerLiteral(b) => if is_add {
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
pub fn weak_head(
  environment: Environment,
  term: Term,
  fuel: Int,
) -> Result[Term, KernelError] {
  mut current := term
  mut steps := 0
  while steps < fuel {
    steps += 1
    (head, arguments) := spine(current)
    next := head_step(environment, head, arguments, fuel: fuel - steps)!
    match next {
      Some(reduced) => {
        current = reduced
      },
      None => {
        return current
      },
    }
  }
  OutOfFuel
}

/// Whether `left` and `right` are equal by definition: equal after reduction, with a function equal to its eta expansion.
pub fn convertible(
  environment: Environment,
  left, right: Term,
  fuel: Int,
) -> Result[Bool, KernelError] {
  if left == right {
    return true
  }
  if fuel <= 0 {
    return OutOfFuel
  }
  fuel_ := fuel - 1
  left_ := weak_head(environment, term: left, fuel: fuel_)!
  right_ := weak_head(environment, term: right, fuel: fuel_)!
  if left_ == right_ {
    return true
  }
  match left_ {
    Pi { domain, body } => match right_ {
      Pi { domain: other_domain, body: other_body } => {
        same := convertible(
          environment,
          left: domain,
          right: other_domain,
          fuel: fuel_,
        )!
        if !same {
          return false
        }
        convertible(environment, left: body, right: other_body, fuel: fuel_)
      },
      _ => false,
    },
    Lambda { domain, body } => match right_ {
      Lambda { domain: other_domain, body: other_body } => {
        same := convertible(
          environment,
          left: domain,
          right: other_domain,
          fuel: fuel_,
        )!
        if !same {
          return false
        }
        convertible(environment, left: body, right: other_body, fuel: fuel_)
      },
      _ => convertible(
        environment,
        left: body,
        right: Apply {
          function: lift(term: right_, amount: 1, cutoff: 0),
          argument: Variable(0),
        },
        fuel: fuel_,
      ),
    },
    _ => match right_ {
      Lambda { body, .. } => convertible(
        environment,
        left: Apply {
          function: lift(term: left_, amount: 1, cutoff: 0),
          argument: Variable(0),
        },
        right: body,
        fuel: fuel_,
      ),
      _ => {
        (left_head, left_arguments) := spine(left_)
        (right_head, right_arguments) := spine(right_)
        if left_head != right_head
          || left_arguments.len() != right_arguments.len() {
          return false
        }
        for position in 0..left_arguments.len() {
          same := convertible(
            environment,
            left: left_arguments[position],
            right: right_arguments[position],
            fuel: fuel_,
          )!
          if !same {
            return false
          }
        }
        true
      },
    },
  }
}

/// The level of the sort `term` reduces to.
fn as_sort(
  environment: Environment,
  term: Term,
  fuel: Int,
) -> Result[Int, KernelError] {
  reduced := weak_head(environment, term, fuel)!
  match reduced {
    Sort(level) => level,
    _ => NotASort { found: reduced },
  }
}

/// The level of the sort the type `term` belongs to. `context` holds the types of the variables in scope, the outermost first, each in the context of those before it.
pub fn sort_of(
  environment: Environment,
  context: List[Term],
  term: Term,
  fuel: Int,
) -> Result[Natural, KernelError] {
  found := infer(environment, context, term, fuel)!
  as_sort(environment, term: found, fuel)
}

fn level_checked(level: Int, statement: Term) -> Result[Term, KernelError] {
  if level < 0 {
    return NegativeLevel
  }
  statement
}

/// The type of `term`, or why it has none.
pub fn infer(
  environment: Environment,
  context: List[Term],
  term: Term,
  fuel: Int,
) -> Result[Term, KernelError] {
  if fuel <= 0 {
    return OutOfFuel
  }
  fuel_ := fuel - 1
  match term {
    Sort(level) => level_checked(level, statement: Sort(level + 1)),
    Variable(index) => {
      if index < 0 || index >= context.len() {
        return UnboundVariable { index }
      }
      lift(
        term: context[context.len() - 1 - index],
        amount: index + 1,
        cutoff: 0,
      )
    },
    Pi { domain, body } => {
      domain_level := sort_of(environment, context, term: domain, fuel: fuel_)!
      body_level := sort_of(
        environment,
        context: context + [domain],
        term: body,
        fuel: fuel_,
      )!
      if domain_level >= body_level {
        Sort(domain_level)
      } else {
        Sort(body_level)
      }
    },
    Lambda { domain, body } => {
      _ := sort_of(environment, context, term: domain, fuel: fuel_)!
      body_type := infer(
        environment,
        context: context + [domain],
        term: body,
        fuel: fuel_,
      )!
      Pi { domain, body: body_type }
    },
    Apply { function, argument } => {
      function_type := infer(environment, context, term: function, fuel: fuel_)!
      reduced := weak_head(environment, term: function_type, fuel: fuel_)!
      match reduced {
        Pi { domain, body } => {
          check(
            environment,
            context,
            term: argument,
            expected: domain,
            fuel: fuel_,
          )!
          instantiate(body, value: argument, depth: 0)
        },
        _ => NotAFunction { found: reduced },
      }
    },
    Constant(id) => constant_statement(environment, id),
    Inductive(id) => {
      entry := inductive_entry(environment, id)!
      entry.statement
    },
    Constructor { inductive, index } => {
      entry := constructor_entry(environment, id: inductive, index)!
      entry.statement
    },
    Recursor { inductive, level } => {
      if level < 0 {
        return NegativeLevel
      }
      recursor_statement(environment, inductive, motive_level: level)
    },
    // for every type A of Sort(level): A -> A -> Sort(level)
    Equal(level) => level_checked(
      level,
      statement: pis(
        domains: [Sort(level), Variable(0), Variable(1)],
        body: Sort(level),
      ),
    ),
    // for every type A and a: A, a == a
    Reflexive(level) => level_checked(
      level,
      statement: pis(
        domains: [Sort(level), Variable(0)],
        body: equal(
          level,
          carrier: Variable(1),
          left: Variable(0),
          right: Variable(0),
        ),
      ),
    ),
    // for every type A, a: A, motive P over b: A and a proof of a == b, and a value of P(a, Reflexive): P(b, h) for every b and h: a == b
    EqualRecursor { level, motive_level } => {
      if motive_level < 0 {
        return NegativeLevel
      }
      level_checked(
        level,
        statement: pis(
          domains: [
            Sort(level),
            Variable(0),
            pis(
              domains: [
                Variable(1),
                equal(
                  level,
                  carrier: Variable(2),
                  left: Variable(1),
                  right: Variable(0),
                ),
              ],
              body: Sort(motive_level),
            ),
            apply(
              function: Variable(0),
              arguments: [
                Variable(1),
                apply(
                  function: Reflexive(level),
                  arguments: [Variable(2), Variable(1)],
                ),
              ],
            ),
            Variable(3),
            equal(
              level,
              carrier: Variable(4),
              left: Variable(3),
              right: Variable(0),
            ),
          ],
          body: apply(
            function: Variable(3),
            arguments: [Variable(1), Variable(0)],
          ),
        ),
      )
    },
    Integer => Sort(0),
    IntegerLiteral(_) => Integer,
    IntegerAdd => pis(domains: [Integer, Integer], body: Integer),
    IntegerMultiply => pis(domains: [Integer, Integer], body: Integer),
    LessEqual => pis(domains: [Integer, Integer], body: Sort(0)),
    IntegerChoose => pis(domains: choose_binders(), body: Variable(4)),
    LiteralLessEqual { left, right } => {
      if left > right {
        return FalseLiteralFact { left, right }
      }
      less_equal(left: IntegerLiteral(left), right: IntegerLiteral(right))
    },
    // left <= right gives every proposition of Sort(level), when left > right
    LiteralNotLessEqual { left, right, level } => {
      if left <= right {
        return FalseLiteralFact { left, right }
      }
      level_checked(
        level,
        statement: pis(
          domains: [
            less_equal(
              left: IntegerLiteral(left),
              right: IntegerLiteral(right),
            ),
            Sort(level),
          ],
          body: Variable(0),
        ),
      )
    },
    Axiom(axiom) => axiom_statement(axiom),
  }
}

/// Accepts `term` when its type is `expected` by definition.
pub fn check(
  environment: Environment,
  context: List[Term],
  term, expected: Term,
  fuel: Int,
) -> Result[(), KernelError] {
  found := infer(environment, context, term, fuel)!
  same := convertible(environment, left: found, right: expected, fuel)!
  if !same {
    return Mismatch { term, expected, found }
  }
  ()
}

/// A theorem for `statement`, when `statement` is a closed type and `proof` a closed term of that type.
pub fn prove(
  environment: Environment,
  statement, proof: Term,
) -> Result[Theorem, KernelError] {
  _ := sort_of(environment, context: [], term: statement, fuel: default_fuel)!
  check(
    environment,
    context: [],
    term: proof,
    expected: statement,
    fuel: default_fuel,
  )!
  mut basis: List[String] = []
  for id in term_basis(environment, term: proof) {
    match environment.constants[id].oracle {
      Some(name) => {
        if !basis.contains(name) {
          mut basis.push(name)
        }
      },
      None => {},
    }
  }
  Theorem { statement, proof, basis }
}

/// Adds a constant with the type `statement` and the value `value`, both closed, `value` of type `statement`. Gives the environment and the constant's id.
pub fn define(
  environment: Environment,
  statement, value: Term,
) -> Result[(Environment, Natural), KernelError] {
  _ := sort_of(environment, context: [], term: statement, fuel: default_fuel)!
  check(
    environment,
    context: [],
    term: value,
    expected: statement,
    fuel: default_fuel,
  )!
  id := environment.constants.len()
  Ok((
    Environment {
      ...environment,
      constants: environment.constants
        + [
          ConstantEntry {
            statement,
            value: value,
            oracle: None,
            basis: term_basis(environment, term: value),
          },
        ],
    },
    id,
  ))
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
pub fn declare(
  environment: Environment,
  statement: Term,
) -> Result[(Environment, Natural), KernelError] {
  _ := sort_of(environment, context: [], term: statement, fuel: default_fuel)!
  if !ends_in_sort(statement) {
    return NotAType { statement }
  }
  id := environment.constants.len()
  Ok((
    Environment {
      ...environment,
      constants: environment.constants
        + [ConstantEntry { statement, value: None, oracle: None, basis: [] }],
    },
    id,
  ))
}

/// Adds a constant of the type `statement` on the word of the oracle `oracle`: a statement an outside prover claims, with no proof. Every theorem whose proof uses it, directly or through a definition, names the oracle in its basis.
pub fn admit(
  environment: Environment,
  oracle: String,
  statement: Term,
) -> Result[(Environment, Natural), KernelError] {
  _ := sort_of(environment, context: [], term: statement, fuel: default_fuel)!
  id := environment.constants.len()
  Ok((
    Environment {
      ...environment,
      constants: environment.constants
        + [
          ConstantEntry { statement, value: None, oracle: oracle, basis: [id] },
        ],
    },
    id,
  ))
}

/// The oracle constants `term` rests on: those it names, and those the constants it names rest on.
fn term_basis(environment: Environment, term: Term) -> List[Natural] {
  mut found: List[Natural] = []
  mut waiting := [term]
  while waiting.len() > 0 {
    match mut waiting.pop() {
      Some(Constant(id)) => {
        if id >= 0 && id < environment.constants.len() {
          for oracle in environment.constants[id].basis {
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
fn mentions_from(term: Term, first: Int) -> Bool {
  match term {
    Inductive(id) => id >= first,
    Constructor { inductive, .. } => inductive >= first,
    Recursor { inductive, .. } => inductive >= first,
    Pi { domain, body } => mentions_from(term: domain, first)
      || mentions_from(term: body, first),
    Lambda { domain, body } => mentions_from(term: domain, first)
      || mentions_from(term: body, first),
    Apply { function, argument } => mentions_from(term: function, first)
      || mentions_from(term: argument, first),
    _ => false,
  }
}

/// The group member a field's type is, applied to the group's own parameters, or -1. `depth` is how many fields come before it.
fn recursive_target(field: Term, first, size, parameters, depth: Int) -> Int {
  (head, arguments) := spine(field)
  match head {
    Inductive(id) => {
      if id < first || id >= first + size || arguments.len() != parameters {
        return -1
      }
      for position in 0..parameters {
        if arguments[position] != Variable(depth + parameters - 1 - position) {
          return -1
        }
      }
      id - first
    },
    _ => -1,
  }
}

/// Adds a group of inductive types with their constructors and recursors. A field is recursive (a member of the group at the group's parameters) or doesn't mention the group at all, which makes every type strictly positive; every other field is a type no larger than the group's level. Gives the environment and the first member's id.
pub fn add_inductives(
  environment: Environment,
  group: InductiveGroup,
) -> Result[(Environment, Natural), KernelError] {
  if group.level < 0 {
    return NegativeLevel
  }
  mut context: List[Term] = []
  for parameter in group.parameters {
    _ := sort_of(environment, context, term: parameter, fuel: default_fuel)!
    mut context.push(parameter)
  }
  first := environment.inductives.len()
  size := group.types.len()
  parameters := group.parameters.len()
  statement := pis(domains: group.parameters, body: Sort(group.level))
  mut bare: List[InductiveEntry] = []
  for member in 0..size {
    mut bare.push(
      InductiveEntry {
        statement,
        parameters: group.parameters,
        first,
        group_size: size,
        constructors: [],
      },
    )
  }
  provisional := Environment {
    ...environment,
    inductives: environment.inductives + bare,
  }
  mut entries: List[InductiveEntry] = []
  for member in 0..size {
    declaration := group.types[member]
    mut constructors: List[ConstructorEntry] = []
    for index in 0..declaration.constructors.len() {
      fields := declaration.constructors[index].fields
      mut field_context := group.parameters
      mut recursive: List[Int] = []
      for field in 0..fields.len() {
        target := recursive_target(
          field: fields[field],
          first,
          size,
          parameters,
          depth: field,
        )
        if target < 0 {
          if mentions_from(term: fields[field], first) {
            return NotStrictlyPositive { member, constructor: index, field }
          }
          level := sort_of(
            environment: provisional,
            context: field_context,
            term: fields[field],
            fuel: default_fuel,
          )!
          if level > group.level {
            return FieldTooLarge { member, constructor: index, field }
          }
        }
        mut recursive.push(target)
        mut field_context.push(fields[field])
      }
      mut constructors.push(
        ConstructorEntry {
          statement: pis(
            domains: field_context,
            body: applied_to_variables(
              head: Inductive(first + member),
              count: parameters,
              offset: fields.len(),
            ),
          ),
          fields,
          recursive,
        },
      )
    }
    mut entries.push(
      InductiveEntry {
        statement,
        parameters: group.parameters,
        first,
        group_size: size,
        constructors,
      },
    )
  }
  Ok((
    Environment {
      ...environment,
      inductives: environment.inductives + entries,
    },
    first,
  ))
}

/// A theorem's statement is a type in the environment that proved it, and its proof has that type.
law theorem_is_well_typed(
  environment: Environment,
  statement, proof: Term,
  theorem: Theorem,
)
  requires prove(environment, statement, proof) == Ok(theorem)
  holds statement_of(theorem) == statement
    && sort_of(
      environment,
      context: [],
      term: statement,
      fuel: default_fuel,
    ) is Ok
    && check(
      environment,
      context: [],
      term: proof_of(theorem),
      expected: statement,
      fuel: default_fuel,
    ) is Ok

/// The type `infer` gives is one `check` accepts.
law inferred_type_checks(
  environment: Environment,
  context: List[Term],
  term, found: Term,
  fuel: Int,
)
  requires infer(environment, context, term, fuel) == Ok(found)
  holds check(environment, context, term, expected: found, fuel) is Ok

/// Reduction keeps a term's type.
law reduction_preserves_types(
  environment: Environment,
  context: List[Term],
  term, found, reduced: Term,
  fuel: Int,
)
  requires infer(environment, context, term, fuel) == Ok(found)
    && weak_head(environment, term, fuel) == Ok(reduced)
  holds check(environment, context, term: reduced, expected: found, fuel) is Ok

/// A term and its weak head normal form are equal by definition.
law reduction_is_conversion(
  environment: Environment,
  term, reduced: Term,
  fuel: Int,
)
  requires weak_head(environment, term, fuel) == Ok(reduced)
  holds convertible(environment, left: term, right: reduced, fuel) == Ok(true)

/// Conversion is reflexive.
law conversion_is_reflexive(environment: Environment, term: Term, fuel: Int)
  holds convertible(environment, left: term, right: term, fuel) == Ok(true)

/// Conversion is symmetric.
law conversion_is_symmetric(
  environment: Environment,
  left, right: Term,
  fuel: Int,
)
  requires convertible(environment, left, right, fuel) is Ok
    && convertible(environment, left: right, right: left, fuel) is Ok
  holds convertible(environment, left, right, fuel)
    == convertible(environment, left: right, right: left, fuel)

/// `define` never changes an earlier constant.
law define_keeps_constants(
  environment, larger: Environment,
  statement, value: Term,
  added, id: Natural,
)
  requires id < constant_count(environment)
    && define(environment, statement, value) == Ok((larger, added))
  holds constant_statement(environment: larger, id)
    == constant_statement(environment, id)
    && constant_value(environment: larger, id)
      == constant_value(environment, id)

/// The constant `define` adds is the one given, numbered next.
law define_adds_its_constant(
  environment, larger: Environment,
  statement, value: Term,
  added: Natural,
)
  requires define(environment, statement, value) == Ok((larger, added))
  holds added == constant_count(environment)
    && constant_statement(environment: larger, id: added) == Ok(statement)
    && constant_value(environment: larger, id: added) == Ok(Some(value))

/// `declare` never changes an earlier constant.
law declare_keeps_constants(
  environment, larger: Environment,
  statement: Term,
  added, id: Natural,
)
  requires id < constant_count(environment)
    && declare(environment, statement) == Ok((larger, added))
  holds constant_statement(environment: larger, id)
    == constant_statement(environment, id)
    && constant_value(environment: larger, id)
      == constant_value(environment, id)

/// `add_inductives` never changes a constant.
law add_inductives_keeps_constants(
  environment, larger: Environment,
  group: InductiveGroup,
  first, id: Natural,
)
  requires id < constant_count(environment)
    && add_inductives(environment, group) == Ok((larger, first))
  holds constant_statement(environment: larger, id)
    == constant_statement(environment, id)
    && constant_value(environment: larger, id)
      == constant_value(environment, id)

/// A term typed in an environment keeps its type in the environment `define` grows it into.
law define_keeps_types(
  environment, larger: Environment,
  statement, value: Term,
  added: Natural,
  context: List[Term],
  term, found: Term,
  fuel: Int,
)
  requires define(environment, statement, value) == Ok((larger, added))
    && infer(environment, context, term, fuel) == Ok(found)
  holds infer(environment: larger, context, term, fuel) == Ok(found)

/// Every integer axiom's statement is a closed type.
law axioms_are_statements(axiom: IntegerAxiom)
  holds sort_of(
    environment: empty_environment(),
    context: [],
    term: axiom_statement(axiom),
    fuel: default_fuel,
  ) is Ok

/// Instantiating a term lifted over the binder gives the term back.
law instantiate_undoes_lift(term, value: Term)
  holds instantiate(body: lift(term, amount: 1, cutoff: 0), value, depth: 0)
    == term

/// A theorem proven where no oracle was admitted rests on no oracle.
law no_oracle_no_basis(
  environment: Environment,
  statement, proof: Term,
  theorem: Theorem,
)
  requires prove(environment, statement, proof) == Ok(theorem)
    && oracle_count(environment) == 0
  holds basis_of(theorem) == []

/// `admit` never changes an earlier constant, and the constant it adds has no value.
law admit_keeps_constants(
  environment, larger: Environment,
  oracle: String,
  statement: Term,
  added, id: Natural,
)
  requires id < constant_count(environment)
    && admit(environment, oracle, statement) == Ok((larger, added))
  holds constant_statement(environment: larger, id)
    == constant_statement(environment, id)
    && constant_value(environment: larger, id)
      == constant_value(environment, id)
    && constant_value(environment: larger, id: added) == Ok(None)
    && constant_oracle(environment: larger, id: added) == Ok(Some(oracle))
