//! Rewriting a goal with equalities: full reduction, matching a law's left side inside a statement, and the proof term of each rewrite, built on the equality recursor. Untrusted: `kernel_core` checks the terms it builds.

use kernel_core.{
  Term,
  Variable,
  Pi,
  Lambda,
  Apply,
  Equal,
  EqualRecursor,
  KernelError,
  OutOfFuel,
  Environment,
  weak_head,
  convertible,
  infer,
  sort_of,
  spine,
  apply,
  lift,
  instantiate,
  equal,
  default_fuel,
}
use kernel_names.{Library, ProofError, Goal, failed, refused_goal}

/// One rewrite of a statement: `left == right` at `carrier`, proven by `equation`, and the statement with `left` replaced by the variable 0.
pub type Rewrite = {
  carrier: Term,
  left: Term,
  right: Term,
  equation: Term,
  abstracted: Term,
  level: Natural,
}

/// A law usable for rewriting: its proof, how many variables it is for, the type of each (under the ones before it), and its left side with those variables as the innermost. A variable its left side doesn't hold is a hypothesis, found among the goal's.
type Pattern = {
  proof: Term,
  variables: Natural,
  domains: List[Term],
  left: Term,
}

/// `term` reduced everywhere, definitions unfolded: its normal form.
pub fn normalize(
  environment: Environment,
  term: Term,
  fuel: Int,
) -> Result[Term, KernelError] {
  if fuel <= 0 {
    return OutOfFuel
  }
  reduced := weak_head(environment, term, fuel: default_fuel)!
  match reduced {
    Pi { domain, body } => {
      normal_domain := normalize(environment, term: domain, fuel: fuel - 1)!
      normal_body := normalize(environment, term: body, fuel: fuel - 1)!
      Pi { domain: normal_domain, body: normal_body }
    },
    Lambda { domain, body } => {
      normal_domain := normalize(environment, term: domain, fuel: fuel - 1)!
      normal_body := normalize(environment, term: body, fuel: fuel - 1)!
      Lambda { domain: normal_domain, body: normal_body }
    },
    Apply { .. } => {
      (head, arguments) := spine(reduced)
      mut result := head
      for argument in arguments {
        normal := normalize(environment, term: argument, fuel: fuel - 1)!
        result = Apply { function: result, argument: normal }
      }
      result
    },
    _ => reduced,
  }
}

/// `term`, written under `depth` binders more than it needs, in the context outside them; `None` when it uses one of them. `inner` counts the binders inside `term` itself.
pub fn lowered(term: Term, depth, inner: Natural) -> Option[Term] {
  match term {
    Variable(index) => if index < inner {
      term
    } else if index < inner + depth {
      None
    } else {
      Variable(index - depth)
    },
    Pi { domain, body } => {
      lowered_domain := lowered(term: domain, depth, inner)?
      lowered_body := lowered(term: body, depth, inner: inner + 1)?
      Pi { domain: lowered_domain, body: lowered_body }
    },
    Lambda { domain, body } => {
      lowered_domain := lowered(term: domain, depth, inner)?
      lowered_body := lowered(term: body, depth, inner: inner + 1)?
      Lambda { domain: lowered_domain, body: lowered_body }
    },
    Apply { function, argument } => {
      lowered_function := lowered(term: function, depth, inner)?
      lowered_argument := lowered(term: argument, depth, inner)?
      Apply { function: lowered_function, argument: lowered_argument }
    },
    _ => term,
  }
}

/// The values of a pattern's variables that make it `subject`, added to `bindings`; `None` when there are none. The pattern's `variables` variables come just above its own `inner` binders.
fn matched(
  pattern, subject: Term,
  variables, inner: Natural,
  domains: List[Term],
  bindings: List[Option[Term]],
) -> Option[List[Option[Term]]] {
  match pattern {
    Variable(index) => {
      if index < inner {
        if subject == pattern {
          return bindings
        }
        return None
      }
      if index >= inner + variables {
        if subject == Variable(index - variables) {
          return bindings
        }
        return None
      }
      value := lowered(term: subject, depth: inner, inner: 0)?
      match bindings[index - inner] {
        Some(bound) => if bound == value {
          bindings
        } else {
          None
        },
        None => {
          mut bindings_ := bindings
          mut bindings_[index - inner] = Some(value)
          bindings_
        },
      }
    },
    Pi { domain, body } => match subject {
      Pi { domain: subject_domain, body: subject_body } => {
        bindings_ := matched(
          pattern: domain,
          subject: subject_domain,
          variables,
          inner,
          domains,
          bindings,
        )?
        matched(
          pattern: body,
          subject: subject_body,
          variables,
          inner: inner + 1,
          domains: domains + [subject_domain],
          bindings: bindings_,
        )
      },
      _ => None,
    },
    Lambda { domain, body } => match subject {
      Lambda { domain: subject_domain, body: subject_body } => {
        bindings_ := matched(
          pattern: domain,
          subject: subject_domain,
          variables,
          inner,
          domains,
          bindings,
        )?
        matched(
          pattern: body,
          subject: subject_body,
          variables,
          inner: inner + 1,
          domains: domains + [subject_domain],
          bindings: bindings_,
        )
      },
      _ => None,
    },
    Apply { function, argument } => {
      first_order := match subject {
        Apply { function: subject_function, argument: subject_argument } => match matched(
          pattern: function,
          subject: subject_function,
          variables,
          inner,
          domains,
          bindings,
        ) {
          Some(bindings_) => matched(
            pattern: argument,
            subject: subject_argument,
            variables,
            inner,
            domains,
            bindings: bindings_,
          ),
          None => None,
        },
        _ => None,
      }
      if first_order is Some {
        return first_order
      }
      applied_to_binder(
        function,
        argument,
        subject,
        variables,
        inner,
        domains,
        bindings,
      )
    },
    _ => if pattern == subject {
      bindings
    } else {
      None
    },
  }
}

/// A pattern's variable applied to a binder of the subject's (`f(x)` with `x` bound inside the pattern) matches any `subject`: the variable is the function of that binder `subject` is. Gives the bindings with that function, when the subject uses no other binder inside.
fn applied_to_binder(
  function, argument, subject: Term,
  variables, inner: Natural,
  domains: List[Term],
  bindings: List[Option[Term]],
) -> Option[List[Option[Term]]] {
  (index, binder) := match (function, argument) {
    (Variable(index), Variable(binder)) => (index, binder),
    _ => {
      return None
    },
  }
  if index < inner
    || index >= inner + variables
    || binder >= inner
    || domains.len() != inner {
    return None
  }
  domain := lowered(
    term: domains[inner - 1 - binder],
    depth: inner - 1 - binder,
    inner: 0,
  )?
  opened := replaced_variable(
    term: lift(term: subject, amount: 1, cutoff: 0),
    index: binder + 1,
    value: Variable(0),
  )
  body := lowered(term: opened, depth: inner, inner: 1)?
  value := Lambda { domain, body }
  match bindings[index - inner] {
    Some(bound) => if bound == value {
      bindings
    } else {
      None
    },
    None => {
      mut bindings_ := bindings
      mut bindings_[index - inner] = Some(value)
      bindings_
    },
  }
}

/// `term` with the variable `index` (counted at its top) replaced by `value`, under its binders.
fn replaced_variable(term: Term, index: Natural, value: Term) -> Term {
  match term {
    Variable(found) => if found == index {
      value
    } else {
      term
    },
    Pi { domain, body } => Pi {
      domain: replaced_variable(term: domain, index, value),
      body: replaced_variable(
        term: body,
        index: index + 1,
        value: lift(term: value, amount: 1, cutoff: 0),
      ),
    },
    Lambda { domain, body } => Lambda {
      domain: replaced_variable(term: domain, index, value),
      body: replaced_variable(
        term: body,
        index: index + 1,
        value: lift(term: value, amount: 1, cutoff: 0),
      ),
    },
    Apply { function, argument } => Apply {
      function: replaced_variable(term: function, index, value),
      argument: replaced_variable(term: argument, index, value),
    },
    _ => term,
  }
}

/// The arguments at which `pattern`'s left side is `subject`, in the order the law takes them.
fn instance(pattern: Pattern, subject: Term) -> Option[List[Option[Term]]] {
  mut unbound: List[Option[Term]] = []
  for position in 0..pattern.variables {
    mut unbound.push(None)
  }
  bindings := matched(
    pattern: pattern.left,
    subject,
    variables: pattern.variables,
    inner: 0,
    domains: [],
    bindings: unbound,
  )?
  mut arguments: List[Option[Term]] = []
  for position in 0..pattern.variables {
    mut arguments.push(bindings[pattern.variables - 1 - position])
  }
  arguments
}

/// The arguments of a law's instance with each hypothesis it left open taken from `hypotheses` (normal statements and their proofs, in the goal's context); `None` when one is not there.
fn discharged(
  environment: Environment,
  pattern: Pattern,
  partial: List[Option[Term]],
  hypotheses: List[(Term, Term)],
) -> Option[List[Term]] {
  mut arguments: List[Term] = []
  for position in 0..partial.len() {
    match partial[position] {
      Some(argument) => {
        mut arguments.push(argument)
      },
      None => {
        mut domain := pattern.domains[position]
        for step in 0..position {
          domain = instantiate(
            body: domain,
            value: arguments[position - 1 - step],
            depth: 0,
          )
        }
        wanted := match normalize(environment, term: domain, fuel: 1000) {
          Ok(normal) => normal,
          Err(_) => {
            return None
          },
        }
        mut chosen: Option[Term] = None
        for hypothesis in hypotheses {
          if chosen is None && hypothesis.0 == wanted {
            chosen = Some(hypothesis.1)
          }
        }
        mut arguments.push(chosen?)
      },
    }
  }
  arguments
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
fn may_match(head: Term, count: Int, term: Term) -> Bool {
  match head {
    Variable(_) => true,
    _ => {
      (head_, count_) := head_and_count(term)
      count_ == count && head_ == head
    },
  }
}

/// The first place in `term` where `pattern` applies, largest terms first: the arguments it applies at. `depth` counts the binders of `term` passed; `head` and `count` are the pattern's left side's.
fn found_at(
  pattern: Pattern,
  head: Term,
  count: Int,
  term: Term,
  depth: Natural,
) -> Option[List[Option[Term]]] {
  here := if !may_match(head, count, term) {
    None
  } else if depth == 0 {
    instance(pattern, subject: term)
  } else {
    match lowered(term, depth, inner: 0) {
      Some(subject) => instance(pattern, subject),
      None => None,
    }
  }
  if here is Some {
    return here
  }
  match term {
    Pi { domain, body } => {
      inside := found_at(pattern, head, count, term: domain, depth)
      if inside is Some {
        return inside
      }
      found_at(pattern, head, count, term: body, depth: depth + 1)
    },
    Lambda { domain, body } => {
      inside := found_at(pattern, head, count, term: domain, depth)
      if inside is Some {
        return inside
      }
      found_at(pattern, head, count, term: body, depth: depth + 1)
    },
    Apply { function, argument } => {
      inside := found_at(pattern, head, count, term: function, depth)
      if inside is Some {
        return inside
      }
      found_at(pattern, head, count, term: argument, depth)
    },
    _ => None,
  }
}

/// The first place in `term` where `pattern` applies, largest terms first: the arguments it applies at.
fn found(
  pattern: Pattern,
  term: Term,
  depth: Natural,
) -> Option[List[Option[Term]]] {
  (head, count) := head_and_count(pattern.left)
  found_at(pattern, head, count, term, depth)
}

/// `term` under one more binder, with every occurrence of `target` replaced by that binder's variable.
pub fn abstracted(term, target: Term, depth: Natural) -> Term {
  mut lifted: List[Term] = []
  abstracted_at(term, target, mut lifted, depth)
}

/// `abstracted`, with `lifted` holding the target as it reads under each number of binders asked for so far.
fn abstracted_at(
  term, target: Term,
  mut lifted: List[Term],
  depth: Natural,
) -> Term {
  while lifted.len() <= depth {
    place := lifted.len()
    mut lifted.push(lift(term: target, amount: place, cutoff: 0))
  }
  if term == lifted[depth] {
    return Variable(depth)
  }
  match term {
    Variable(index) => if index >= depth {
      Variable(index + 1)
    } else {
      term
    },
    Pi { domain, body } => {
      changed_domain := abstracted_at(term: domain, target, mut lifted, depth)
      changed_body := abstracted_at(
        term: body,
        target,
        mut lifted,
        depth: depth + 1,
      )
      Pi { domain: changed_domain, body: changed_body }
    },
    Lambda { domain, body } => {
      changed_domain := abstracted_at(term: domain, target, mut lifted, depth)
      changed_body := abstracted_at(
        term: body,
        target,
        mut lifted,
        depth: depth + 1,
      )
      Lambda { domain: changed_domain, body: changed_body }
    },
    Apply { function, argument } => {
      changed_function := abstracted_at(
        term: function,
        target,
        mut lifted,
        depth,
      )
      changed_argument := abstracted_at(
        term: argument,
        target,
        mut lifted,
        depth,
      )
      Apply { function: changed_function, argument: changed_argument }
    },
    _ => term,
  }
}

/// The sides of an equality at level 0: its carrier, left and right.
pub fn equality_sides(_statement: Term) -> Option[(Term, Term, Term)] {
  (head, arguments) := spine(_statement)
  if head == Equal(0) && arguments.len() == 3 {
    (arguments[0], arguments[1], arguments[2])
  } else {
    None
  }
}

/// The pattern of the law `proof` proves, when its normal statement is an equality under any number of variables, and its left side is more than one of them.
fn pattern_of(
  library: Library,
  context: List[Term],
  proof: Term,
) -> Result[Option[Pattern], KernelError] {
  statement := infer(
    environment: library.environment,
    context,
    term: proof,
    fuel: default_fuel,
  )!
  mut body := normalize(
    environment: library.environment,
    term: statement,
    fuel: 1000,
  )!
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
        Ok(Some(Pattern { proof, variables, domains, left: sides.1 }))
      },
      _ => Ok(Some(Pattern { proof, variables, domains, left: sides.1 })),
    },
    None => Ok(None),
  }
}

/// `goal`'s statement in normal form, rewritten left to right with `laws` (proof terms in the goal's context) and then with the equalities among the goal's hypotheses, until none applies, or once only. Gives the statement reached and the rewrites that lead to it.
pub fn simplified(
  library: Library,
  goal: Goal,
  laws: List[Term],
  once_only: Bool,
) -> Result[(Term, List[Rewrite]), ProofError] {
  environment := library.environment
  mut patterns: List[Pattern] = []
  mut proofs := laws
  for index in 0..goal.context.len() {
    mut proofs.push(Variable(goal.context.len() - 1 - index))
  }
  for proof in proofs {
    match pattern_of(library, context: goal.context, proof) {
      Ok(Some(pattern)) => {
        mut patterns.push(pattern)
      },
      Ok(None) => {},
      Err(error) => {
        return refused_goal(library, step: "simplify", goal, error)
      },
    }
  }
  mut statement := normalize(
    environment,
    term: goal.statement,
    fuel: 1000,
  ) except error { return refused_goal(library, step: "simplify", goal, error) }
  level := sort_of(
    environment,
    context: goal.context,
    term: goal.statement,
    fuel: default_fuel,
  ) except error { return refused_goal(library, step: "simplify", goal, error) }
  mut hypotheses: List[(Term, Term)] = []
  mut hypotheses_read := false
  size := goal.context.len()
  mut rewrites: List[Rewrite] = []
  mut changed := true
  mut rounds := 0
  while changed {
    changed = false
    rounds += 1
    if rounds > 200 {
      return failed(
        library,
        step: "simplify",
        goal,
        reason: "the rewriting did not end in 200 rewrites",
      )
    }
    for pattern in patterns {
      if !changed {
        match found(pattern, term: statement, depth: 0) {
          Some(partial) => {
            if !hypotheses_read && partial.any(one -> one is None) {
              hypotheses_read = true
              for position in 0..size {
                match normalize(
                  environment,
                  term: lift(
                    term: goal.context[position],
                    amount: size - position,
                    cutoff: 0,
                  ),
                  fuel: 1000,
                ) {
                  Ok(normal) => {
                    mut hypotheses.push((normal, Variable(size - 1 - position)))
                  },
                  Err(_) => {},
                }
              }
            }
            arguments := discharged(
              environment,
              pattern,
              partial,
              hypotheses,
            ) or continue
            equation := apply(function: pattern.proof, arguments)
            rewrite := rewrite_with(library, goal, statement, equation, level)!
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
    if once_only {
      changed = false
    }
  }
  (statement, rewrites)
}

/// `statement` with the left side of the equality `equation` proves replaced by its right side, in normal form, and the rewrite; `None` when that changes nothing.
pub fn rewrite_with(
  library: Library,
  goal: Goal,
  statement, equation: Term,
  level: Natural,
) -> Result[Option[(Term, Rewrite)], ProofError] {
  environment := library.environment
  found_statement := infer(
    environment,
    context: goal.context,
    term: equation,
    fuel: default_fuel,
  ) except error { return refused_goal(library, step: "simplify", goal, error) }
  normal := normalize(
    environment,
    term: found_statement,
    fuel: 1000,
  ) except error { return refused_goal(library, step: "simplify", goal, error) }
  match equality_sides(normal) {
    Some(sides) => {
      if sides.1 == sides.2 {
        return Ok(None)
      }
      body := abstracted(term: statement, target: sides.1, depth: 0)
      next := normalize(
        environment,
        term: instantiate(body, value: sides.2, depth: 0),
        fuel: 1000,
      ) except error {
        return refused_goal(library, step: "simplify", goal, error)
      }
      if next == statement {
        return Ok(None)
      }
      Ok(
        Some((
          next,
          Rewrite {
            carrier: sides.0,
            left: sides.1,
            right: sides.2,
            equation,
            abstracted: body,
            level,
          },
        )),
      )
    },
    None => Ok(None),
  }
}

/// The proof of the statement `rewrites` started from, given `proof` of the statement they reached. `symmetric` is the library's proof that equality is symmetric.
pub fn rewritten(rewrites: List[Rewrite], proof, symmetric: Term) -> Term {
  mut proof_ := proof
  for rewrite in rewrites.reversed() {
    motive := Lambda {
      domain: rewrite.carrier,
      body: Lambda {
        domain: equal(
          level: 0,
          carrier: lift(term: rewrite.carrier, amount: 1, cutoff: 0),
          left: lift(term: rewrite.right, amount: 1, cutoff: 0),
          right: Variable(0),
        ),
        body: lift(term: rewrite.abstracted, amount: 1, cutoff: 0),
      },
    }
    proof_ = apply(
      function: EqualRecursor { level: 0, motive_level: rewrite.level },
      arguments: [
        rewrite.carrier,
        rewrite.right,
        motive,
        proof_,
        rewrite.left,
        apply(
          function: symmetric,
          arguments: [
            rewrite.carrier,
            rewrite.left,
            rewrite.right,
            rewrite.equation,
          ],
        ),
      ],
    )
  }
  proof_
}

/// A normal form is equal by definition to the term it came from.
law normal_form_is_convertible(
  environment: Environment,
  term, normal: Term,
  fuel: Int,
)
  requires normalize(environment, term, fuel) == Ok(normal)
  holds convertible(environment, left: term, right: normal, fuel: default_fuel)
    == Ok(true)

/// Putting the target back where it was taken out gives the term back.
law abstracted_then_instantiated(term, target: Term)
  holds instantiate(
    body: abstracted(term, target, depth: 0),
    value: target,
    depth: 0,
  )
    == term
