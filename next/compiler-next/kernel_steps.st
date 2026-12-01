//! The proof steps of SPEC.md section 8.4 and the checker that runs a written proof: each step turns a goal into a kernel term, and `proven` gives a law only when `kernel_core` accepts the whole term. Untrusted: a step can fail, and can never make a theorem the kernel refuses.
use kernel_core.{Term, Variable, Pi, Lambda, Apply, Constant, Inductive, Recursor, Reflexive, EqualRecursor, Integer, IntegerLiteral, IntegerChoose, Axiom, LessEqualTransitive, ChooseAtMost, ChooseAbove, add, Theorem, weak_head, infer, check, convertible, sort_of, spine, apply, pis, lambdas, lift, equal, less_equal, prove, constructor_count, constant_value, default_fuel, statement_of, proof_of, group_of, instantiate}
use kernel_names.{NamedTerm, ForAll, Library, ProofError, Goal, resolve, show, failed, refused_goal, with_constant}
use kernel_rewrite.{Rewrite, simplified, rewritten, rewrite_with, normalize, equality_sides, abstracted}
use linear_arithmetic.{linear}

/// One line of a proof.
pub type Step =
  /// Rewrites the goal with `laws`, the hypotheses and the definitions until nothing changes, or once.
  | Simplify { pub laws: List[NamedTerm], pub once_only: Bool }
  /// A law or hypothesis at its arguments: on a line, a hypothesis `name` for the lines after; as the last line, the goal's proof.
  | Fact { pub name: String, pub proof: NamedTerm }
  /// Replaces the named functions by their bodies.
  | Unfold { pub functions: List[String] }
  /// The value for an `Exists`.
  | Witness { pub value: NamedTerm }
  /// Takes the goal's condition `condition` as the hypothesis `name`.
  | Assume { pub name: String, pub condition: NamedTerm }
  /// Trusts the goal. No goal of the kernel's is closed this way.
  | Trust
  /// Proves `statement` and names it for the lines after.
  | Lemma { pub name: String, pub statement: NamedTerm, pub proof: List[Step] }
  /// A chain of equalities and inequalities from `first`, each link with its proof.
  | Calc { pub first: NamedTerm, pub links: List[CalcLink] }
  /// A decision procedure.
  | Decide(Procedure)
  /// Splits on the `Bool` value `condition`: `name` is the hypothesis that it is `true` in the first proof and `false` in the second.
  | Cases { pub condition: NamedTerm, pub name: String, pub holds_proof: List[Step], pub fails_proof: List[Step] }
  /// Takes the variable `subject` apart by its type's constructors, one arm per constructor. A recursive field brings its induction hypothesis.
  | Match { pub subject: String, pub arms: List[ProofArm] }
  /// Takes the value `subject` apart as `Match` does a variable: the goal is first stated for every value in its place.
  | MatchValue { pub subject: NamedTerm, pub arms: List[ProofArm] }

/// One arm of a `Match`: names for the constructor's fields, then for its induction hypotheses, and the arm's proof.
pub type ProofArm = { pub names: List[String], pub proof: List[Step] }

/// One link of a `Calc`: the relation to the value before, the next value, and the link's proof (none: `Auto`).
pub type CalcLink = { pub relation: Relation, pub value: NamedTerm, pub proof: List[Step] }

/// The relations a `Calc` chains.
pub type Relation =
  | IsEqual
  | IsLessEqual

/// The decision procedures.
pub type Procedure =
  | Arithmetic
  | Nonlinear
  | Bits
  | Compute
  | Auto

fn library_term(_library: Library, _name: String, _goal: Goal) -> Result[Term, ProofError] {
  match _library.table.get(_name) {
    Some(term) => Ok(term),
    None => Err(failed(_library, "library", _goal, f"the base library has no `{_name}`")),
  }
}

/// `goal` with one more hypothesis.
fn extended(_goal: Goal, _name: String, _statement: Term) -> Goal {
  Goal {
    context: _goal.context + [_statement],
    names: _goal.names + [_name],
    statement: lift(_goal.statement, 1, 0),
  }
}

/// The leading `Pi`s of `term`, at most `limit` of them, and what is under them.
fn peeled(_term: Term, _limit: Int) -> (List[Term], Term) {
  mut domains: List[Term] = []
  mut body := _term
  mut going := true
  while going && domains.len() < _limit {
    match body {
      Pi { domain, body: inner } => {
        mut domains.push(domain)
        body = inner
      },
      _ => {
        going = false
      },
    }
  }
  (domains, body)
}

/// The names of the leading named binders of a statement: its variables and named hypotheses. A condition with no name (`_`) stays in the goal, for `Assume`.
fn binder_names(_named: NamedTerm) -> List[String] {
  mut found: List[String] = []
  mut current := _named
  mut going := true
  while going {
    match current {
      ForAll { name, body, .. } => {
        if name == "_" {
          going = false
        } else {
          mut found.push(name)
          current = body
        }
      },
      _ => {
        going = false
      },
    }
  }
  found
}

/// The proof of a goal that holds by evaluation: an equality whose sides are equal by definition, or `True`.
fn computed(_library: Library, _goal: Goal, _step: String) -> Result[Term, ProofError] {
  environment := _library.environment
  reduced := weak_head(environment, _goal.statement, default_fuel) except error {
    return Err(refused_goal(_library, _step, _goal, error))
  }
  match equality_sides(reduced) {
    Some(sides) => {
      same := convertible(environment, sides.1, sides.2, default_fuel) except error {
        return Err(refused_goal(_library, _step, _goal, error))
      }
      if same {
        Ok(apply(Reflexive(0), [sides.0, sides.1]))
      } else {
        Err(failed(_library, _step, _goal, "the two sides are not equal by evaluation"))
      }
    },
    None => {
      truth := library_term(_library, "True", _goal)!
      if reduced == truth {
        library_term(_library, "trivial", _goal)
      } else {
        Err(failed(_library, _step, _goal, "the goal is still open"))
      }
    },
  }
}

/// The term `named` stands for in `goal`'s scope, and its type.
fn typed(_library: Library, _goal: Goal, _step: String, _named: NamedTerm) -> Result[(Term, Term), ProofError] {
  term := resolve(_library, _goal.names, _named)!
  match infer(_library.environment, _goal.context, term, default_fuel) {
    Ok(statement) => Ok((term, statement)),
    Err(error) => Err(refused_goal(_library, _step, _goal, error)),
  }
}

/// The proof term of `goal` that `steps` build. The last step closes the goal; with none, the goal holds by evaluation.
pub fn run(_library: Library, _goal: Goal, _steps: List[Step]) -> Result[Term, ProofError] {
  if _steps.len() == 0 {
    return computed(_library, _goal, "the end of the proof")
  }
  environment := _library.environment
  rest := _steps.drop(1)
  match _steps[0] {
    Simplify { laws, once_only } => {
      facts := bool_facts(_library, _goal)
      if facts.len() > 0 {
        inner := run(_library, with_facts(_goal, facts), _steps)!
        return Ok(using_facts(facts, inner))
      }
      mut proofs: List[Term] = []
      for given_law in laws {
        resolved := typed(_library, _goal, "simplify", given_law)!
        mut proofs.push(resolved.0)
      }
      result := simplified(_library, _goal, proofs, once_only)!
      mut statement := result.0
      mut rewrites := result.1
      mut rounds := 0
      mut deciding := !once_only
      while deciding && rounds < 40 {
        deciding = false
        rounds += 1
        match decided_choice(_library, Goal { ..._goal, statement }, statement) {
          Some(equation) => {
            level := sort_of(environment, _goal.context, _goal.statement, default_fuel) except error {
              return Err(refused_goal(_library, "simplify", _goal, error))
            }
            match rewrite_with(_library, _goal, statement, equation, level)! {
              Some(step) => {
                mut rewrites.push(step.1)
                again := simplified(_library, Goal { ..._goal, statement: step.0 }, proofs, once_only)!
                statement = again.0
                rewrites += again.1
                deciding = true
              },
              None => {},
            }
          },
          None => {},
        }
      }
      inner := run(_library, Goal { ..._goal, statement }, rest)!
      symmetric := library_term(_library, "equal_symmetric", _goal)!
      Ok(rewritten(rewrites, inner, symmetric))
    },
    Fact { name, proof } => {
      resolved := typed(_library, _goal, "a fact", proof)!
      if rest.len() == 0 {
        same := convertible(environment, resolved.1, _goal.statement, default_fuel) except error {
          return Err(refused_goal(_library, "a fact", _goal, error))
        }
        if !same {
          return Err(
            failed(_library, "a fact", _goal, f"the fact states `{show(_library, _goal.names, resolved.1)}`, which is not the goal"),
          )
        }
        return Ok(resolved.0)
      }
      inner := run(_library, extended(_goal, name, resolved.1), rest)!
      Ok(Apply { function: Lambda { domain: resolved.1, body: inner }, argument: resolved.0 })
    },
    Unfold { functions } => {
      mut statement := _goal.statement
      for function in functions {
        constant := library_term(_library, function, _goal)!
        match constant {
          Constant(id) => {
            value := constant_value(environment, id) except error {
              return Err(refused_goal(_library, "unfold", _goal, error))
            }
            match value {
              Some(body) => {
                statement = replaced(statement, constant, body)
              },
              None => {
                return Err(failed(_library, "unfold", _goal, f"`{function}` has no body"))
              },
            }
          },
          _ => {
            return Err(failed(_library, "unfold", _goal, f"`{function}` is not a defined function"))
          },
        }
      }
      run(_library, Goal { ..._goal, statement }, rest)
    },
    Witness { value } => {
      reduced := weak_head(environment, _goal.statement, default_fuel) except error {
        return Err(refused_goal(_library, "witness", _goal, error))
      }
      (head, arguments) := spine(reduced)
      exists := library_term(_library, "Exists", _goal)!
      if head != exists || arguments.len() != 2 {
        return Err(failed(_library, "witness", _goal, "the goal is not an `Exists`"))
      }
      given := resolve(_library, _goal.names, value)!
      inner := run(_library, Goal { ..._goal, statement: Apply { function: arguments[1], argument: given } }, rest)!
      witnessed := library_term(_library, "witnessed", _goal)!
      Ok(apply(witnessed, [arguments[0], arguments[1], given, inner]))
    },
    Assume { name, condition } => {
      reduced := weak_head(environment, _goal.statement, default_fuel) except error {
        return Err(refused_goal(_library, "assume", _goal, error))
      }
      given := resolve(_library, _goal.names, condition)!
      match reduced {
        Pi { domain, body } => {
          same := convertible(environment, domain, given, default_fuel) except error {
            return Err(refused_goal(_library, "assume", _goal, error))
          }
          if !same {
            return Err(failed(_library, "assume", _goal, "the goal's condition is another one"))
          }
          inner := run(
            _library,
            Goal { context: _goal.context + [domain], names: _goal.names + [name], statement: body },
            rest,
          )!
          Ok(Lambda { domain, body: inner })
        },
        _ => Err(failed(_library, "assume", _goal, "the goal has no condition to assume")),
      }
    },
    Trust => Err(failed(_library, "assume", _goal, "a goal is trusted only in capability code; the kernel proves nothing by trust")),
    Lemma { name, statement, proof } => {
      resolved := resolve(_library, _goal.names, statement)!
      lemma_proof := introduced(
        _library,
        Goal { ..._goal, statement: resolved },
        binder_names(statement),
        proof,
      )!
      inner := run(_library, extended(_goal, name, resolved), rest)!
      Ok(Apply { function: Lambda { domain: resolved, body: inner }, argument: lemma_proof })
    },
    Calc { first, links } => {
      chain := chained(_library, _goal, first, links)!
      if rest.len() == 0 {
        same := convertible(environment, chain.1, _goal.statement, default_fuel) except error {
          return Err(refused_goal(_library, "calc", _goal, error))
        }
        if !same {
          return Err(
            failed(_library, "calc", _goal, f"the chain gives `{show(_library, _goal.names, chain.1)}`, which is not the goal"),
          )
        }
        return Ok(chain.0)
      }
      inner := run(_library, extended(_goal, "_", chain.1), rest)!
      Ok(Apply { function: Lambda { domain: chain.1, body: inner }, argument: chain.0 })
    },
    Decide(procedure) => match procedure {
      Compute => computed(_library, _goal, "compute"),
      Arithmetic => {
        facts := bool_facts(_library, _goal)
        if facts.len() > 0 {
          inner := run(_library, with_facts(_goal, facts), _steps)!
          return Ok(using_facts(facts, inner))
        }
        direct := linear(_library, _goal)
        if direct is Ok {
          return direct
        }
        match alike(_library, _goal) {
          Some(proof) => Ok(proof),
          None => direct,
        }
      },
      Nonlinear => Err(failed(_library, "nonlinear", _goal, "the Z3 oracle is not connected to this kernel yet")),
      Bits => Err(failed(_library, "bits", _goal, "the Z3 oracle is not connected to this kernel yet")),
      Auto => {
        by_evaluation := computed(_library, _goal, "auto")
        if by_evaluation is Ok {
          return by_evaluation
        }
        by_rewriting := run(_library, _goal, [Simplify { laws: [], once_only: false }])
        if by_rewriting is Ok {
          return by_rewriting
        }
        by_arithmetic := linear(_library, _goal)
        if by_arithmetic is Ok {
          return by_arithmetic
        }
        for index in 0.._goal.context.len() {
          position := _goal.context.len() - 1 - index
          by_cases := split_alike(_library, _goal, _goal.names[position], [Simplify { laws: [], once_only: false }])
          if by_cases is Ok {
            return by_cases
          }
        }
        Err(failed(_library, "auto", _goal, "evaluation, rewriting with the hypotheses, linear arithmetic and one split of a variable all leave the goal open"))
      },
    },
    Match { subject, arms } => split(_library, _goal, subject, arms),
    MatchValue { subject, arms } => {
      resolved := typed(_library, _goal, "match", subject)!
      normal_goal := normalize(environment, _goal.statement, 1000) except error {
        return Err(refused_goal(_library, "match", _goal, error))
      }
      normal_subject := normalize(environment, resolved.0, 1000) except error {
        return Err(refused_goal(_library, "match", _goal, error))
      }
      generalized := Pi { domain: resolved.1, body: abstracted(normal_goal, normal_subject, 0) }
      name := f"matched.{_goal.context.len()}"
      inner := introduced(_library, Goal { ..._goal, statement: generalized }, [name], [Match { subject: name, arms }])!
      Ok(Apply { function: inner, argument: resolved.0 })
    },
    Cases { condition, name, holds_proof, fails_proof } => {
      resolved := typed(_library, _goal, "if", condition)!
      bool := library_term(_library, "Bool", _goal)!
      recursor := library_term(_library, "Bool.recursor", _goal)!
      level := sort_of(environment, _goal.context, _goal.statement, default_fuel) except error {
        return Err(refused_goal(_library, "if", _goal, error))
      }
      mut cases: List[Term] = []
      for value in ["true", "false"] {
        constructor := library_term(_library, value, _goal)!
        hypothesis := equal(0, bool, resolved.0, constructor)
        steps := if value == "true" {
          holds_proof
        } else {
          fails_proof
        }
        inner := run(_library, extended(_goal, name, hypothesis), steps)!
        mut cases.push(Lambda { domain: hypothesis, body: inner })
      }
      motive := Lambda {
        domain: bool,
        body: Pi { domain: equal(0, bool, lift(resolved.0, 1, 0), Variable(0)), body: lift(_goal.statement, 2, 0) },
      }
      leveled := match recursor {
        Recursor { inductive, .. } => Recursor { inductive, level },
        _ => recursor,
      }
      Ok(apply(leveled, [motive, cases[0], cases[1], resolved.0, apply(Reflexive(0), [bool, resolved.0])]))
    },
  }
}

/// What the goal's `Bool` hypotheses say, one fact each: `Bool.and(x, y) == true` gives `x == true` and `y == true`, and a decided order of two integers its inequality. Gives each new fact's statement and proof in the goal's context.
fn bool_facts(_library: Library, _goal: Goal) -> List[(Term, Term)] {
  mut found: List[(Term, Term)] = []
  size := _goal.context.len()
  for position in 0..size {
    statement := lift(_goal.context[position], size - position, 0)
    found += facts_of(_library, _goal, statement, Variable(size - 1 - position), 8)
  }
  mut fresh: List[(Term, Term)] = []
  for fact in found {
    mut known := false
    for position in 0..size {
      if lift(_goal.context[position], size - position, 0) == fact.0 {
        known = true
      }
    }
    for other in fresh {
      if other.0 == fact.0 {
        known = true
      }
    }
    if !known {
      mut fresh.push(fact)
    }
  }
  fresh
}

/// The facts `proof` of `statement` gives apart, `depth` levels down.
fn facts_of(_library: Library, _goal: Goal, _statement: Term, _proof: Term, _depth: Int) -> List[(Term, Term)] {
  if _depth <= 0 {
    return []
  }
  table := _library.table
  bool := table.get("Bool") or {
    return []
  }
  truth := table.get("true") or {
    return []
  }
  falsity := table.get("false") or {
    return []
  }
  written := equality_sides(_statement) or {
    return []
  }
  if written.0 != bool {
    return []
  }
  normal := match normalize(_library.environment, _statement, 1000) {
    Ok(term) => term,
    Err(_) => {
      return []
    },
  }
  sides := equality_sides(normal) or {
    return []
  }
  (head, arguments) := spine(sides.1)
  mut found: List[(Term, Term)] = []
  match head {
    Recursor { inductive, .. } => {
      if Inductive(inductive) == bool && arguments.len() == 4 && arguments[2] == falsity && sides.2 == truth {
        left := table.get("Bool.and_left") or {
          return []
        }
        right := table.get("Bool.and_right") or {
          return []
        }
        first := (equal(0, bool, arguments[3], truth), apply(left, [arguments[3], arguments[1], _proof]))
        second := (equal(0, bool, arguments[1], truth), apply(right, [arguments[3], arguments[1], _proof]))
        mut found.push(first)
        mut found.push(second)
        found += facts_of(_library, _goal, first.0, first.1, _depth - 1)
        found += facts_of(_library, _goal, second.0, second.1, _depth - 1)
      }
    },
    IntegerChoose => {
      if arguments.len() == 5 && arguments[0] == bool && arguments[3] == truth && arguments[4] == falsity {
        if sides.2 == truth {
          gives := table.get("Integer.at_most_value_gives") or {
            return []
          }
          mut found.push((less_equal(arguments[1], arguments[2]), apply(gives, [arguments[1], arguments[2], _proof])))
        } else if sides.2 == falsity {
          denies := table.get("Integer.at_most_value_denies") or {
            return []
          }
          mut found.push((less_equal(add(arguments[2], IntegerLiteral(1)), arguments[1]), apply(denies, [arguments[1], arguments[2], _proof])))
        }
      }
    },
    _ => {},
  }
  found
}

/// `goal` with `facts` as hypotheses after its own.
fn with_facts(_goal: Goal, _facts: List[(Term, Term)]) -> Goal {
  mut goal := _goal
  for index in 0.._facts.len() {
    goal = extended(goal, f"known.{_goal.context.len() + index}", lift(_facts[index].0, index, 0))
  }
  goal
}

/// The proof of a goal from `inner`, the proof of the goal `with_facts` made.
fn using_facts(_facts: List[(Term, Term)], _inner: Term) -> Term {
  mut proof := _inner
  for step in 0.._facts.len() {
    index := _facts.len() - 1 - step
    proof = Apply { function: Lambda { domain: lift(_facts[index].0, index, 0), body: proof }, argument: lift(_facts[index].1, index, 0) }
  }
  proof
}

/// The first choice between two integers in `term`, outside every binder, that linear arithmetic decides from the goal's hypotheses: the equation that replaces the choice by the value chosen.
fn decided_choice(_library: Library, _goal: Goal, _term: Term) -> Option[Term] {
  (head, arguments) := spine(_term)
  if head == IntegerChoose && arguments.len() >= 5 {
    below := linear(_library, Goal { ..._goal, statement: less_equal(arguments[1], arguments[2]) })
    match below {
      Ok(proof) => {
        return Some(apply(Axiom(ChooseAtMost), arguments.take(5) + [proof]))
      },
      Err(_) => {},
    }
    above := linear(_library, Goal { ..._goal, statement: less_equal(add(arguments[2], IntegerLiteral(1)), arguments[1]) })
    match above {
      Ok(proof) => {
        return Some(apply(Axiom(ChooseAbove), arguments.take(5) + [proof]))
      },
      Err(_) => {},
    }
  }
  match _term {
    Apply { function, argument } => {
      inside := decided_choice(_library, _goal, function)
      if inside is Some {
        return inside
      }
      decided_choice(_library, _goal, argument)
    },
    _ => None,
  }
}

/// Where two terms of one shape differ in integers: each pair of integers that must be equal for the terms to be. `None` when they differ elsewhere.
fn differences(_library: Library, _goal: Goal, _left: Term, _right: Term, _found: List[(Term, Term)]) -> Option[List[(Term, Term)]] {
  if _left == _right {
    return Some(_found)
  }
  match infer(_library.environment, _goal.context, _left, default_fuel) {
    Ok(found_type) => {
      if found_type == Integer {
        return Some(_found + [(_left, _right)])
      }
    },
    Err(_) => {
      return None
    },
  }
  (left_head, left_arguments) := spine(_left)
  (right_head, right_arguments) := spine(_right)
  if left_head != right_head || left_arguments.len() != right_arguments.len() || left_arguments.len() == 0 {
    return None
  }
  mut found := _found
  for index in 0..left_arguments.len() {
    found = differences(_library, _goal, left_arguments[index], right_arguments[index], found)?
  }
  Some(found)
}

/// The proof of an equality of two values made alike, whose integers linear arithmetic proves equal one pair at a time.
fn alike(_library: Library, _goal: Goal) -> Option[Term] {
  environment := _library.environment
  mut statement := match normalize(environment, _goal.statement, 1000) {
    Ok(normal) => normal,
    Err(_) => {
      return None
    },
  }
  sides := equality_sides(statement)?
  pairs := differences(_library, _goal, sides.1, sides.2, [])?
  level := match sort_of(environment, _goal.context, _goal.statement, default_fuel) {
    Ok(found) => found,
    Err(_) => {
      return None
    },
  }
  mut rewrites: List[Rewrite] = []
  for pair in pairs {
    equation := match linear(_library, Goal { ..._goal, statement: equal(0, Integer, pair.0, pair.1) }) {
      Ok(proof) => proof,
      Err(_) => {
        return None
      },
    }
    match rewrite_with(_library, _goal, statement, equation, level) {
      Ok(Some(step)) => {
        statement = step.0
        mut rewrites.push(step.1)
      },
      _ => {},
    }
  }
  inner := match computed(_library, Goal { ..._goal, statement }, "arithmetic") {
    Ok(proof) => proof,
    Err(_) => {
      return None
    },
  }
  symmetric := _library.table.get("equal_symmetric")?
  Some(rewritten(rewrites, inner, symmetric))
}

/// The proof of `goal` by cases on the variable `subject`, every case by the same `steps`.
fn split_alike(_library: Library, _goal: Goal, _subject: String, _steps: List[Step]) -> Result[Term, ProofError] {
  mut position := -1
  for index in 0.._goal.names.len() {
    if _goal.names[index] == _subject {
      position = index
    }
  }
  if position < 0 {
    return Err(failed(_library, "match", _goal, f"no `{_subject}` is in scope"))
  }
  reduced := weak_head(_library.environment, _goal.context[position], default_fuel) except error {
    return Err(refused_goal(_library, "match", _goal, error))
  }
  (head, _) := spine(reduced)
  match head {
    Inductive(id) => {
      count := constructor_count(_library.environment, id) except error {
        return Err(refused_goal(_library, "match", _goal, error))
      }
      mut arms: List[ProofArm] = []
      for index in 0..count {
        mut arms.push(ProofArm { names: [], proof: _steps })
      }
      split(_library, _goal, _subject, arms)
    },
    _ => Err(failed(_library, "match", _goal, f"`{_subject}` is not of an inductive type")),
  }
}

/// `term` with every `target` replaced by the closed term `value`.
fn replaced(_term: Term, _target: Term, _value: Term) -> Term {
  if _term == _target {
    return _value
  }
  match _term {
    Pi { domain, body } => Pi { domain: replaced(domain, _target, _value), body: replaced(body, _target, _value) },
    Lambda { domain, body } => Lambda { domain: replaced(domain, _target, _value), body: replaced(body, _target, _value) },
    Apply { function, argument } => Apply { function: replaced(function, _target, _value), argument: replaced(argument, _target, _value) },
    _ => _term,
  }
}

/// The proof of `goal` whose leading binders become variables and hypotheses, named by `binders`, before `steps` run.
fn introduced(_library: Library, _goal: Goal, _binders: List[String], _steps: List[Step]) -> Result[Term, ProofError] {
  (domains, body) := peeled(_goal.statement, _binders.len())
  inner := run(
    _library,
    Goal { context: _goal.context + domains, names: _goal.names + _binders.take(domains.len()), statement: body },
    _steps,
  )!
  Ok(lambdas(domains, inner))
}

/// `names` cut or filled with `_` to `count` names.
fn padded(_names: List[String], _count: Int) -> List[String] {
  mut result := _names.take(_count)
  while result.len() < _count {
    mut result.push("_")
  }
  result
}

/// The proof of `goal` by cases on the variable `subject`: the recursor of its type, at the motive that takes the variable and every hypothesis after it, with one case per arm.
fn split(_library: Library, _goal: Goal, _subject: String, _arms: List[ProofArm]) -> Result[Term, ProofError] {
  environment := _library.environment
  size := _goal.context.len()
  mut position := -1
  for index in 0..size {
    if _goal.names[index] == _subject {
      position = index
    }
  }
  if position < 0 {
    return Err(failed(_library, "match", _goal, f"no `{_subject}` is in scope"))
  }
  outer := _goal.context.take(position)
  outer_names := _goal.names.take(position)
  subject_type := _goal.context[position]
  later := _goal.context.drop(position + 1)
  later_names := _goal.names.drop(position + 1)
  reduced := weak_head(environment, subject_type, default_fuel) except error {
    return Err(refused_goal(_library, "match", _goal, error))
  }
  (head, parameters) := spine(reduced)
  match head {
    Inductive(id) => {
      count := constructor_count(environment, id) except error {
        return Err(refused_goal(_library, "match", _goal, error))
      }
      if _arms.len() != count {
        return Err(failed(_library, "match", _goal, f"`{_subject}`'s type has {count} constructors, and the match has {_arms.len()} arms"))
      }
      motive_body := pis(later, _goal.statement)
      level := sort_of(environment, outer + [subject_type], motive_body, default_fuel) except error {
        return Err(refused_goal(_library, "match", _goal, error))
      }
      group := group_of(environment, id) except error {
        return Err(refused_goal(_library, "match", _goal, error))
      }
      truth := library_term(_library, "True", _goal)!
      trivially := library_term(_library, "trivial", _goal)!
      mut recursor := apply(Recursor { inductive: id, level }, parameters)
      mut remaining := infer(environment, [], Recursor { inductive: id, level }, default_fuel) except error {
        return Err(refused_goal(_library, "match", _goal, error))
      }
      for parameter in parameters {
        match remaining {
          Pi { body, .. } => {
            remaining = instantiate(body, parameter, 0)
          },
          _ => {},
        }
      }
      for member in 0..group.1 {
        match remaining {
          Pi { domain: motive_type, body } => {
            given := if group.0 + member == id {
              Lambda { domain: subject_type, body: motive_body }
            } else {
              match motive_type {
                Pi { domain: carrier, .. } => Lambda { domain: carrier, body: truth },
                _ => truth,
              }
            }
            remaining = instantiate(body, given, 0)
            recursor = Apply { function: recursor, argument: given }
          },
          _ => {
            return Err(failed(_library, "match", _goal, "the recursor takes no motive here"))
          },
        }
      }
      for member in 0..group.1 {
        own := group.0 + member == id
        cases := constructor_count(environment, group.0 + member) except error {
          return Err(refused_goal(_library, "match", _goal, error))
        }
        for index in 0..cases {
          match remaining {
            Pi { domain, body } => {
              (binders, conclusion) := peeled(domain, 1000000)
              mut built := lambdas(binders, trivially)
              if own {
                names := padded(_arms[index].names, binders.len())
                opened := weak_head(environment, conclusion, default_fuel) except error {
                  return Err(refused_goal(_library, "match", _goal, error))
                }
                (later_binders, statement) := peeled(opened, later.len())
                arm_goal := Goal {
                  context: outer + binders + later_binders,
                  names: outer_names + names + later_names,
                  statement,
                }
                arm_proof := run(_library, arm_goal, _arms[index].proof)!
                built = lambdas(binders + later_binders, arm_proof)
              }
              remaining = instantiate(body, built, 0)
              recursor = Apply { function: recursor, argument: built }
            },
            _ => {
              return Err(failed(_library, "match", _goal, "the recursor takes no case here"))
            },
          }
        }
      }
      mut result := lift(recursor, size - position, 0)
      for index in position..size {
        result = Apply { function: result, argument: Variable(size - 1 - index) }
      }
      Ok(result)
    },
    _ => Err(failed(_library, "match", _goal, f"`{_subject}` is not of an inductive type")),
  }
}

/// The proof and the statement of a chain: `first`, related to each link's value in turn.
fn chained(_library: Library, _goal: Goal, _first: NamedTerm, _links: List[CalcLink]) -> Result[(Term, Term), ProofError] {
  start := typed(_library, _goal, "calc", _first)!
  carrier := start.1
  symmetric := library_term(_library, "equal_symmetric", _goal)!
  transitive := library_term(_library, "equal_transitive", _goal)!
  mut previous := start.0
  mut proof := apply(Reflexive(0), [carrier, start.0])
  mut strict := false
  for link in _links {
    value := resolve(_library, _goal.names, link.value)!
    link_statement := match link.relation {
      IsEqual => equal(0, carrier, previous, value),
      IsLessEqual => less_equal(previous, value),
    }
    steps := if link.proof.len() == 0 {
      [Decide(Auto)]
    } else {
      link.proof
    }
    link_proof := run(_library, Goal { ..._goal, statement: link_statement }, steps)!
    match link.relation {
      IsEqual => {
        if strict {
          // start <= previous and previous == value
          motive := Lambda {
            domain: Integer,
            body: Lambda {
              domain: equal(0, Integer, lift(previous, 1, 0), Variable(0)),
              body: less_equal(lift(start.0, 2, 0), Variable(1)),
            },
          }
          proof = apply(EqualRecursor { level: 0, motive_level: 0 }, [Integer, previous, motive, proof, value, link_proof])
        } else {
          proof = apply(transitive, [carrier, start.0, previous, value, proof, link_proof])
        }
      },
      IsLessEqual => {
        if strict {
          proof = apply(Axiom(LessEqualTransitive), [start.0, previous, value, proof, link_proof])
        } else {
          // start == previous and previous <= value
          motive := Lambda {
            domain: Integer,
            body: Lambda {
              domain: equal(0, Integer, lift(previous, 1, 0), Variable(0)),
              body: less_equal(Variable(1), lift(value, 2, 0)),
            },
          }
          proof = apply(
            EqualRecursor { level: 0, motive_level: 0 },
            [Integer, previous, motive, link_proof, start.0, apply(symmetric, [Integer, start.0, previous, proof])],
          )
          strict = true
        }
      },
    }
    previous = value
  }
  if strict {
    Ok((proof, less_equal(start.0, previous)))
  } else {
    Ok((proof, equal(0, carrier, start.0, previous)))
  }
}

/// The library with the law `name`: `statement`, proven by `steps` with its leading binders as the variables and hypotheses, checked by `kernel_core.prove`, and added as a constant by `define`. Gives the theorem too.
pub fn proven(_library: Library, _name: String, _statement: NamedTerm, _steps: List[Step]) -> Result[(Library, Theorem), ProofError] {
  statement := resolve(_library, [], _statement)!
  whole := Goal { context: [], names: [], statement }
  proof := introduced(_library, whole, binder_names(_statement), _steps)!
  match prove(_library.environment, statement, proof) {
    Ok(theorem) => {
      library := with_constant(_library, _name, statement_of(theorem), proof_of(theorem))!
      Ok((library, theorem))
    },
    Err(error) => Err(refused_goal(_library, f"the kernel's check of {_name}", whole, error)),
  }
}

/// A law `proven` gives is one `kernel_core.prove` gives for the same statement: no step makes a theorem of its own.
law steps_agree_with_kernel(library, larger: Library, name: String, statement: NamedTerm, steps: List[Step], theorem: Theorem, resolved: Term)
  requires proven(library, name, statement, steps) == Ok((larger, theorem)) && resolve(library, [], statement) == Ok(resolved)
  holds statement_of(theorem) == resolved
    && prove(library.environment, resolved, proof_of(theorem)) == Ok(theorem)

/// A proof term `run` gives is checked before it counts: where `proven` succeeds, the kernel accepts the term for the statement.
law run_is_checked(library, larger: Library, name: String, statement: NamedTerm, steps: List[Step], theorem: Theorem)
  requires proven(library, name, statement, steps) == Ok((larger, theorem))
  holds check(library.environment, [], proof_of(theorem), statement_of(theorem), default_fuel) is Ok

/// The steps by name, for a module that also reads the stored tree's proof statements of the same names.
pub fn step_simplify(_laws: List[NamedTerm], _once_only: Bool) -> Step {
  Simplify { laws: _laws, once_only: _once_only }
}

pub fn step_fact(_name: String, _proof: NamedTerm) -> Step {
  Fact { name: _name, proof: _proof }
}

pub fn step_unfold(_functions: List[String]) -> Step {
  Unfold { functions: _functions }
}

pub fn step_witness(_value: NamedTerm) -> Step {
  Witness { value: _value }
}

pub fn step_assume(_name: String, _condition: NamedTerm) -> Step {
  Assume { name: _name, condition: _condition }
}

pub fn step_lemma(_name: String, _statement: NamedTerm, _proof: List[Step]) -> Step {
  Lemma { name: _name, statement: _statement, proof: _proof }
}

pub fn step_calc(_first: NamedTerm, _links: List[CalcLink]) -> Step {
  Calc { first: _first, links: _links }
}

/// A link of a chain: `==` when `is_equal`, else `<=`.
pub fn calc_link(_is_equal: Bool, _value: NamedTerm, _proof: List[Step]) -> CalcLink {
  if _is_equal {
    CalcLink { relation: IsEqual, value: _value, proof: _proof }
  } else {
    CalcLink { relation: IsLessEqual, value: _value, proof: _proof }
  }
}

/// The procedure numbered 0 to 4: arithmetic, nonlinear, bits, compute, auto.
pub fn step_decide(_procedure: Int) -> Step {
  if _procedure == 0 {
    Decide(Arithmetic)
  } else if _procedure == 1 {
    Decide(Nonlinear)
  } else if _procedure == 2 {
    Decide(Bits)
  } else if _procedure == 3 {
    Decide(Compute)
  } else {
    Decide(Auto)
  }
}

pub fn step_match(_subject: String, _arms: List[ProofArm]) -> Step {
  Match { subject: _subject, arms: _arms }
}

pub fn step_match_value(_subject: NamedTerm, _arms: List[ProofArm]) -> Step {
  MatchValue { subject: _subject, arms: _arms }
}

pub fn step_arm(_names: List[String], _proof: List[Step]) -> ProofArm {
  ProofArm { names: _names, proof: _proof }
}

pub fn step_cases(_condition: NamedTerm, _name: String, _holds_proof: List[Step], _fails_proof: List[Step]) -> Step {
  Cases { condition: _condition, name: _name, holds_proof: _holds_proof, fails_proof: _fails_proof }
}
