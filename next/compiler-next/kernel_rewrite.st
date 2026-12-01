//! Rewriting a goal with equalities: full reduction, matching a law's left side inside a statement, and the proof term of each rewrite, built on the equality recursor. Untrusted: `kernel_core` checks the terms it builds.
use kernel_core.{Term, Variable, Pi, Lambda, Apply, Equal, EqualRecursor, KernelError, OutOfFuel, Environment, weak_head, convertible, infer, sort_of, spine, apply, lift, instantiate, equal, default_fuel}
use kernel_names.{Library, ProofError, Goal, failed, refused_goal}

/// One rewrite of a statement: `left == right` at `carrier`, proven by `equation`, and the statement with `left` replaced by the variable 0.
pub type Rewrite = { carrier: Term, left: Term, right: Term, equation: Term, abstracted: Term, level: Natural }

/// A law usable for rewriting: its proof, how many variables it is for, the type of each (under the ones before it), and its left side with those variables as the innermost. A variable its left side doesn't hold is a hypothesis, found among the goal's.
type Pattern = { proof: Term, variables: Natural, domains: List[Term], left: Term }

/// `term` reduced everywhere, definitions unfolded: its normal form.
pub fn normalize(_environment: Environment, _term: Term, _fuel: Int) -> Result[Term, KernelError] {
  if _fuel <= 0 {
    return Err(OutOfFuel)
  }
  reduced := weak_head(_environment, _term, default_fuel)!
  match reduced {
    Pi { domain, body } => {
      normal_domain := normalize(_environment, domain, _fuel - 1)!
      normal_body := normalize(_environment, body, _fuel - 1)!
      Ok(Pi { domain: normal_domain, body: normal_body })
    },
    Lambda { domain, body } => {
      normal_domain := normalize(_environment, domain, _fuel - 1)!
      normal_body := normalize(_environment, body, _fuel - 1)!
      Ok(Lambda { domain: normal_domain, body: normal_body })
    },
    Apply { .. } => {
      (head, arguments) := spine(reduced)
      mut result := head
      for argument in arguments {
        normal := normalize(_environment, argument, _fuel - 1)!
        result = Apply { function: result, argument: normal }
      }
      Ok(result)
    },
    _ => Ok(reduced),
  }
}

/// `term`, written under `depth` binders more than it needs, in the context outside them; `None` when it uses one of them. `inner` counts the binders inside `term` itself.
pub fn lowered(_term: Term, _depth: Natural, _inner: Natural) -> Option[Term] {
  match _term {
    Variable(index) => if index < _inner {
      Some(_term)
    } else if index < _inner + _depth {
      None
    } else {
      Some(Variable(index - _depth))
    },
    Pi { domain, body } => {
      lowered_domain := lowered(domain, _depth, _inner)?
      lowered_body := lowered(body, _depth, _inner + 1)?
      Some(Pi { domain: lowered_domain, body: lowered_body })
    },
    Lambda { domain, body } => {
      lowered_domain := lowered(domain, _depth, _inner)?
      lowered_body := lowered(body, _depth, _inner + 1)?
      Some(Lambda { domain: lowered_domain, body: lowered_body })
    },
    Apply { function, argument } => {
      lowered_function := lowered(function, _depth, _inner)?
      lowered_argument := lowered(argument, _depth, _inner)?
      Some(Apply { function: lowered_function, argument: lowered_argument })
    },
    _ => Some(_term),
  }
}

/// The values of a pattern's variables that make it `subject`, added to `bindings`; `None` when there are none. The pattern's `variables` variables come just above its own `inner` binders.
fn matched(_pattern: Term, _subject: Term, _variables: Natural, _inner: Natural, _domains: List[Term], _bindings: List[Option[Term]]) -> Option[List[Option[Term]]] {
  match _pattern {
    Variable(index) => {
      if index < _inner {
        if _subject == _pattern {
          return Some(_bindings)
        }
        return None
      }
      if index >= _inner + _variables {
        if _subject == Variable(index - _variables) {
          return Some(_bindings)
        }
        return None
      }
      value := lowered(_subject, _inner, 0)?
      match _bindings[index - _inner] {
        Some(bound) => if bound == value {
          Some(_bindings)
        } else {
          None
        },
        None => {
          mut bindings := _bindings
          mut bindings[index - _inner] = Some(value)
          Some(bindings)
        },
      }
    },
    Pi { domain, body } => match _subject {
      Pi { domain: subject_domain, body: subject_body } => {
        bindings := matched(domain, subject_domain, _variables, _inner, _domains, _bindings)?
        matched(body, subject_body, _variables, _inner + 1, _domains + [subject_domain], bindings)
      },
      _ => None,
    },
    Lambda { domain, body } => match _subject {
      Lambda { domain: subject_domain, body: subject_body } => {
        bindings := matched(domain, subject_domain, _variables, _inner, _domains, _bindings)?
        matched(body, subject_body, _variables, _inner + 1, _domains + [subject_domain], bindings)
      },
      _ => None,
    },
    Apply { function, argument } => {
      first_order := match _subject {
        Apply { function: subject_function, argument: subject_argument } => match matched(function, subject_function, _variables, _inner, _domains, _bindings) {
          Some(bindings) => matched(argument, subject_argument, _variables, _inner, _domains, bindings),
          None => None,
        },
        _ => None,
      }
      if first_order is Some {
        return first_order
      }
      applied_to_binder(function, argument, _subject, _variables, _inner, _domains, _bindings)
    },
    _ => if _pattern == _subject {
      Some(_bindings)
    } else {
      None
    },
  }
}

/// A pattern's variable applied to a binder of the subject's (`f(x)` with `x` bound inside the pattern) matches any `subject`: the variable is the function of that binder `subject` is. Gives the bindings with that function, when the subject uses no other binder inside.
fn applied_to_binder(_function: Term, _argument: Term, _subject: Term, _variables: Natural, _inner: Natural, _domains: List[Term], _bindings: List[Option[Term]]) -> Option[List[Option[Term]]] {
  (index, binder) := match (_function, _argument) {
    (Variable(index), Variable(binder)) => (index, binder),
    _ => {
      return None
    },
  }
  if index < _inner || index >= _inner + _variables || binder >= _inner || _domains.len() != _inner {
    return None
  }
  domain := lowered(_domains[_inner - 1 - binder], _inner - 1 - binder, 0)?
  opened := replaced_variable(lift(_subject, 1, 0), binder + 1, Variable(0))
  body := lowered(opened, _inner, 1)?
  value := Lambda { domain, body }
  match _bindings[index - _inner] {
    Some(bound) => if bound == value {
      Some(_bindings)
    } else {
      None
    },
    None => {
      mut bindings := _bindings
      mut bindings[index - _inner] = Some(value)
      Some(bindings)
    },
  }
}

/// `term` with the variable `index` (counted at its top) replaced by `value`, under its binders.
fn replaced_variable(_term: Term, _index: Natural, _value: Term) -> Term {
  match _term {
    Variable(found) => if found == _index {
      _value
    } else {
      _term
    },
    Pi { domain, body } => Pi { domain: replaced_variable(domain, _index, _value), body: replaced_variable(body, _index + 1, lift(_value, 1, 0)) },
    Lambda { domain, body } => Lambda { domain: replaced_variable(domain, _index, _value), body: replaced_variable(body, _index + 1, lift(_value, 1, 0)) },
    Apply { function, argument } => Apply { function: replaced_variable(function, _index, _value), argument: replaced_variable(argument, _index, _value) },
    _ => _term,
  }
}

/// The arguments at which `pattern`'s left side is `subject`, in the order the law takes them.
fn instance(_pattern: Pattern, _subject: Term) -> Option[List[Option[Term]]] {
  mut unbound: List[Option[Term]] = []
  for position in 0.._pattern.variables {
    mut unbound.push(None)
  }
  bindings := matched(_pattern.left, _subject, _pattern.variables, 0, [], unbound)?
  mut arguments: List[Option[Term]] = []
  for position in 0.._pattern.variables {
    mut arguments.push(bindings[_pattern.variables - 1 - position])
  }
  Some(arguments)
}

/// The arguments of a law's instance with each hypothesis it left open taken from `hypotheses` (normal statements and their proofs, in the goal's context); `None` when one is not there.
fn discharged(_environment: Environment, _pattern: Pattern, _partial: List[Option[Term]], _hypotheses: List[(Term, Term)]) -> Option[List[Term]] {
  mut arguments: List[Term] = []
  for position in 0.._partial.len() {
    match _partial[position] {
      Some(argument) => {
        mut arguments.push(argument)
      },
      None => {
        mut domain := _pattern.domains[position]
        for step in 0..position {
          domain = instantiate(domain, arguments[position - 1 - step], 0)
        }
        wanted := match normalize(_environment, domain, 1000) {
          Ok(normal) => normal,
          Err(_) => {
            return None
          },
        }
        mut chosen: Option[Term] = None
        for hypothesis in _hypotheses {
          if chosen is None && hypothesis.0 == wanted {
            chosen = Some(hypothesis.1)
          }
        }
        mut arguments.push(chosen?)
      },
    }
  }
  Some(arguments)
}

/// The head of an application and how many arguments it has, without building them.
fn head_and_count(_term: Term) -> (Term, Int) {
  mut current := _term
  mut count := 0
  mut going := true
  while going {
    match current {
      Apply { function, .. } => {
        current = function
        count += 1
      },
      _ => {
        going = false
      },
    }
  }
  (current, count)
}

/// Whether `term` may be an instance of a pattern with the head `head` applied `count` times: a pattern headed by a variable may match anything.
fn may_match(_head: Term, _count: Int, _term: Term) -> Bool {
  match _head {
    Variable(_) => true,
    _ => {
      (head, count) := head_and_count(_term)
      count == _count && head == _head
    },
  }
}

/// The first place in `term` where `pattern` applies, largest terms first: the arguments it applies at. `depth` counts the binders of `term` passed; `head` and `count` are the pattern's left side's.
fn found_at(_pattern: Pattern, _head: Term, _count: Int, _term: Term, _depth: Natural) -> Option[List[Option[Term]]] {
  here := if !may_match(_head, _count, _term) {
    None
  } else if _depth == 0 {
    instance(_pattern, _term)
  } else {
    match lowered(_term, _depth, 0) {
      Some(subject) => instance(_pattern, subject),
      None => None,
    }
  }
  if here is Some {
    return here
  }
  match _term {
    Pi { domain, body } => {
      inside := found_at(_pattern, _head, _count, domain, _depth)
      if inside is Some {
        return inside
      }
      found_at(_pattern, _head, _count, body, _depth + 1)
    },
    Lambda { domain, body } => {
      inside := found_at(_pattern, _head, _count, domain, _depth)
      if inside is Some {
        return inside
      }
      found_at(_pattern, _head, _count, body, _depth + 1)
    },
    Apply { function, argument } => {
      inside := found_at(_pattern, _head, _count, function, _depth)
      if inside is Some {
        return inside
      }
      found_at(_pattern, _head, _count, argument, _depth)
    },
    _ => None,
  }
}

/// The first place in `term` where `pattern` applies, largest terms first: the arguments it applies at.
fn found(_pattern: Pattern, _term: Term, _depth: Natural) -> Option[List[Option[Term]]] {
  (head, count) := head_and_count(_pattern.left)
  found_at(_pattern, head, count, _term, _depth)
}

/// `term` under one more binder, with every occurrence of `target` replaced by that binder's variable.
pub fn abstracted(_term: Term, _target: Term, _depth: Natural) -> Term {
  mut lifted: List[Term] = []
  abstracted_at(_term, _target, mut lifted, _depth)
}

/// `abstracted`, with `lifted` holding the target as it reads under each number of binders asked for so far.
fn abstracted_at(_term: Term, _target: Term, mut _lifted: List[Term], _depth: Natural) -> Term {
  while _lifted.len() <= _depth {
    place := _lifted.len()
    mut _lifted.push(lift(_target, place, 0))
  }
  if _term == _lifted[_depth] {
    return Variable(_depth)
  }
  match _term {
    Variable(index) => if index >= _depth {
      Variable(index + 1)
    } else {
      _term
    },
    Pi { domain, body } => {
      changed_domain := abstracted_at(domain, _target, mut _lifted, _depth)
      changed_body := abstracted_at(body, _target, mut _lifted, _depth + 1)
      Pi { domain: changed_domain, body: changed_body }
    },
    Lambda { domain, body } => {
      changed_domain := abstracted_at(domain, _target, mut _lifted, _depth)
      changed_body := abstracted_at(body, _target, mut _lifted, _depth + 1)
      Lambda { domain: changed_domain, body: changed_body }
    },
    Apply { function, argument } => {
      changed_function := abstracted_at(function, _target, mut _lifted, _depth)
      changed_argument := abstracted_at(argument, _target, mut _lifted, _depth)
      Apply { function: changed_function, argument: changed_argument }
    },
    _ => _term,
  }
}

/// The sides of an equality at level 0: its carrier, left and right.
pub fn equality_sides(_statement: Term) -> Option[(Term, Term, Term)] {
  (head, arguments) := spine(_statement)
  if head == Equal(0) && arguments.len() == 3 {
    Some((arguments[0], arguments[1], arguments[2]))
  } else {
    None
  }
}

/// The pattern of the law `proof` proves, when its normal statement is an equality under any number of variables, and its left side is more than one of them.
fn pattern_of(_library: Library, _context: List[Term], _proof: Term) -> Result[Option[Pattern], KernelError] {
  statement := infer(_library.environment, _context, _proof, default_fuel)!
  mut body := normalize(_library.environment, statement, 1000)!
  mut variables := 0
  mut domains: List[Term] = []
  mut going := true
  while going {
    match body {
      Pi { domain, body: inner } => {
        body = inner
        variables += 1
        mut domains.push(domain)
      },
      _ => {
        going = false
      },
    }
  }
  match equality_sides(body) {
    Some(sides) => match sides.1 {
      Variable(index) => if index < variables {
        Ok(None)
      } else {
        Ok(Some(Pattern { proof: _proof, variables, domains, left: sides.1 }))
      },
      _ => Ok(Some(Pattern { proof: _proof, variables, domains, left: sides.1 })),
    },
    None => Ok(None),
  }
}

/// `goal`'s statement in normal form, rewritten left to right with `laws` (proof terms in the goal's context) and then with the equalities among the goal's hypotheses, until none applies, or once only. Gives the statement reached and the rewrites that lead to it.
pub fn simplified(_library: Library, _goal: Goal, _laws: List[Term], _once_only: Bool) -> Result[(Term, List[Rewrite]), ProofError] {
  environment := _library.environment
  mut patterns: List[Pattern] = []
  mut proofs := _laws
  for index in 0.._goal.context.len() {
    mut proofs.push(Variable(_goal.context.len() - 1 - index))
  }
  for proof in proofs {
    match pattern_of(_library, _goal.context, proof) {
      Ok(Some(pattern)) => {
        mut patterns.push(pattern)
      },
      Ok(None) => {},
      Err(error) => {
        return Err(refused_goal(_library, "simplify", _goal, error))
      },
    }
  }
  mut statement := normalize(environment, _goal.statement, 1000) except error {
    return Err(refused_goal(_library, "simplify", _goal, error))
  }
  level := sort_of(environment, _goal.context, _goal.statement, default_fuel) except error {
    return Err(refused_goal(_library, "simplify", _goal, error))
  }
  mut hypotheses: List[(Term, Term)] = []
  mut hypotheses_read := false
  size := _goal.context.len()
  mut rewrites: List[Rewrite] = []
  mut changed := true
  mut rounds := 0
  while changed {
    changed = false
    rounds += 1
    if rounds > 200 {
      return Err(failed(_library, "simplify", _goal, "the rewriting did not end in 200 rewrites"))
    }
    for pattern in patterns {
      if !changed {
        match found(pattern, statement, 0) {
          Some(partial) => {
            if !hypotheses_read && partial.any(one -> one is None) {
              hypotheses_read = true
              for position in 0..size {
                match normalize(environment, lift(_goal.context[position], size - position, 0), 1000) {
                  Ok(normal) => {
                    mut hypotheses.push((normal, Variable(size - 1 - position)))
                  },
                  Err(_) => {},
                }
              }
            }
            arguments := discharged(environment, pattern, partial, hypotheses) or {
              continue
            }
            equation := apply(pattern.proof, arguments)
            rewrite := rewrite_with(_library, _goal, statement, equation, level)!
            match rewrite {
              Some(step) => {
                statement = step.0
                mut rewrites.push(step.1)
                changed = true
              },
              None => {},
            }
          },
          None => {},
        }
      }
    }
    if _once_only {
      changed = false
    }
  }
  Ok((statement, rewrites))
}

/// `statement` with the left side of the equality `equation` proves replaced by its right side, in normal form, and the rewrite; `None` when that changes nothing.
pub fn rewrite_with(_library: Library, _goal: Goal, _statement: Term, _equation: Term, _level: Natural) -> Result[Option[(Term, Rewrite)], ProofError] {
  environment := _library.environment
  found_statement := infer(environment, _goal.context, _equation, default_fuel) except error {
    return Err(refused_goal(_library, "simplify", _goal, error))
  }
  normal := normalize(environment, found_statement, 1000) except error {
    return Err(refused_goal(_library, "simplify", _goal, error))
  }
  match equality_sides(normal) {
    Some(sides) => {
      if sides.1 == sides.2 {
        return Ok(None)
      }
      body := abstracted(_statement, sides.1, 0)
      next := normalize(environment, instantiate(body, sides.2, 0), 1000) except error {
        return Err(refused_goal(_library, "simplify", _goal, error))
      }
      if next == _statement {
        return Ok(None)
      }
      Ok(
        Some(
          (
            next,
            Rewrite { carrier: sides.0, left: sides.1, right: sides.2, equation: _equation, abstracted: body, level: _level },
          ),
        ),
      )
    },
    None => Ok(None),
  }
}

/// The proof of the statement `rewrites` started from, given `proof` of the statement they reached. `symmetric` is the library's proof that equality is symmetric.
pub fn rewritten(_rewrites: List[Rewrite], _proof: Term, _symmetric: Term) -> Term {
  mut proof := _proof
  for rewrite in _rewrites.reversed() {
    motive := Lambda {
      domain: rewrite.carrier,
      body: Lambda {
        domain: equal(0, lift(rewrite.carrier, 1, 0), lift(rewrite.right, 1, 0), Variable(0)),
        body: lift(rewrite.abstracted, 1, 0),
      },
    }
    proof = apply(
      EqualRecursor { level: 0, motive_level: rewrite.level },
      [
        rewrite.carrier,
        rewrite.right,
        motive,
        proof,
        rewrite.left,
        apply(_symmetric, [rewrite.carrier, rewrite.left, rewrite.right, rewrite.equation]),
      ],
    )
  }
  proof
}

/// A normal form is equal by definition to the term it came from.
law normal_form_is_convertible(environment: Environment, term, normal: Term, fuel: Int)
  requires normalize(environment, term, fuel) == Ok(normal)
  holds convertible(environment, term, normal, default_fuel) == Ok(true)

/// Putting the target back where it was taken out gives the term back.
law abstracted_then_instantiated(term, target: Term)
  holds instantiate(abstracted(term, target, 0), target, 0) == term
