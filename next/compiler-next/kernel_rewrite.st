//! Rewriting a goal with equalities: full reduction, matching a law's left side inside a statement, and the proof term of each rewrite, built on the equality recursor. Untrusted: `kernel_core` checks the terms it builds.

use kernel_core.{
  Term,
  Variable,
  Pi,
  Lambda,
  Apply,
  Constant,
  Recursor,
  IntegerChoose,
  Equal,
  EqualRecursor,
  KernelError,
  OutOfFuel,
  Environment,
  weak_head,
  constant_value,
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

/// `term` reduced everywhere, every definition unfolded.
pub fn normalize_fully(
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
      normal_domain := normalize_fully(environment, term: domain, fuel: fuel - 1)!
      normal_body := normalize_fully(environment, term: body, fuel: fuel - 1)!
      Pi { domain: normal_domain, body: normal_body }
    },
    Lambda { domain, body } => {
      normal_domain := normalize_fully(environment, term: domain, fuel: fuel - 1)!
      normal_body := normalize_fully(environment, term: body, fuel: fuel - 1)!
      Lambda { domain: normal_domain, body: normal_body }
    },
    Apply { .. } => {
      (head, arguments) := spine(reduced)
      mut result := head
      for argument in arguments {
        normal := normalize_fully(environment, term: argument, fuel: fuel - 1)!
        result = Apply { function: result, argument: normal }
      }
      result
    },
    _ => reduced,
  }
}

/// What a rewrite is looking for, for `normalize_for` to leave in sight: heads (each with how many arguments it takes, any number when negative), and laws' left sides.
pub type Wanted = {
  heads: List[(Term, Int)],
  patterns: List[Pattern],
}

/// The wanted terms that are headed by one of `heads`.
pub fn wanted_heads(_heads: List[(Term, Int)]) -> Wanted {
  Wanted { heads: _heads, patterns: [] }
}

/// A definition that may be folded back: the constant, how many arguments its value takes, and its value's body reduced at the head, with those arguments as the innermost variables.
type Folding = {
  constant: Int,
  variables: Natural,
  pattern: Term,
}

/// `term` in normal form, a definition unfolded only where that computes: a call whose value stops at a recursor on a value that is no constructor stays the call, and the recursor a recursive function leaves behind is written as the function again. Equal to `term` by definition.
pub fn normalize(
  environment: Environment,
  term: Term,
  fuel: Int,
) -> Result[Term, KernelError] {
  normalized(environment, term, fuel)
}

/// `normalize`, then each call outside the binders opened (written as its value) where what it waits for is one of `wanted`: a rewrite of that term may let the call compute.
pub fn normalize_for(
  environment: Environment,
  term: Term,
  fuel: Int,
  wanted: Wanted,
) -> Result[Term, KernelError] {
  mut current := normalize(environment, term, fuel)!
  mut rounds := 0
  while rounds < 50 {
    rounds += 1
    match opened_once(environment, term: current, wanted)! {
      Some(opened) => {
        current = opened
      },
      None => {
        return current
      },
    }
  }
  current
}

/// `term` with the first call outside its binders that waits for one of `wanted` written as its value, its arguments in normal form; `None` when no call does.
pub fn opened_once(
  environment: Environment,
  term: Term,
  wanted: Wanted,
) -> Result[Option[Term], KernelError] {
  (head, arguments) := spine(term)
  if arguments.len() == 0 {
    return None
  }
  match head {
    Constant(id) => {
      if constant_value(environment, id)! is Some(_) {
        reduced := weak_head(environment, term, fuel: default_fuel)!
        if is_waiting(reduced)
          && stays_open(environment, reduced, wanted, visible: arguments) {
          (inner_head, inner) := spine(reduced)
          mut result := inner_head
          for argument in inner {
            normal := normalize(environment, term: argument, fuel: 1000)!
            result = Apply { function: result, argument: normal }
          }
          return Some(result)
        }
      }
    },
    _ => {},
  }
  for position in 0..arguments.len() {
    match arguments[position] {
      Apply { .. } => {
        match opened_once(environment, term: arguments[position], wanted)! {
          Some(opened) => {
            mut result := head
            for other in 0..arguments.len() {
              result = Apply {
                function: result,
                argument: if other == position {
                  opened
                } else {
                  arguments[other]
                },
              }
            }
            return Some(result)
          },
          None => {},
        }
      },
      _ => {},
    }
  }
  None
}

/// `term` in normal form: see `normalize`.
fn normalized(
  environment: Environment,
  term: Term,
  fuel: Int,
) -> Result[Term, KernelError] {
  mut foldings: List[Folding] = []
  note_all(environment, term, foldings: mut foldings)!
  settled(environment, term, fuel, foldings: mut foldings)
}

/// Notes every definition `term` names, and those their values name.
fn note_all(
  environment: Environment,
  term: Term,
  mut foldings: List[Folding],
) -> Result[(), KernelError] {
  mut waiting: List[Term] = [term]
  while waiting.len() > 0 {
    match (mut waiting.pop()) {
      Some(Constant(id)) => {
        if !foldings.any(known -> known.constant == id) {
          match constant_value(environment, id)! {
            Some(value) => {
              noted(environment, id, value, foldings: mut foldings)!
              mut waiting.push(value)
            },
            None => {},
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
  ()
}

/// The heads of the comparisons of integers as values, which `simplify` decides by arithmetic.
pub fn decision_heads(library: Library) -> List[(Term, Int)] {
  mut heads: List[(Term, Int)] = [(IntegerChoose, -1)]
  match library.table.get("Integer.at_most_value") {
    Some(head) => {
      mut heads.push((head, 2))
    },
    None => {},
  }
  heads
}

/// Whether `term`, outside its binders, holds a term headed by one of `wanted`, or a call that waits for one, `depth` calls deep.
fn holds_wanted(
  environment: Environment,
  term: Term,
  wanted: Wanted,
  depth: Int,
) -> Bool {
  (head, arguments) := spine(term)
  for one in wanted.heads {
    if one.0 == head && (one.1 < 0 || one.1 == arguments.len()) {
      return true
    }
  }
  for pattern in wanted.patterns {
    (pattern_head, count) := head_and_count(pattern.left)
    if may_match(head: pattern_head, count, term) {
      match normalize(environment, term, fuel: 1000) {
        Ok(normal) => {
          if instance(pattern, subject: normal) is Some(_) {
            return true
          }
        },
        Err(_) => {},
      }
    }
  }
  match head {
    Constant(id) => {
      if depth > 0 && arguments.len() > 0 {
        match constant_value(environment, id) {
          Ok(Some(_)) => match weak_head(environment, term, fuel: default_fuel) {
            Ok(reduced) => {
              if is_waiting(reduced) {
                (_, inner) := spine(reduced)
                for argument in inner {
                  if holds_wanted(
                    environment,
                    term: argument,
                    wanted,
                    depth: depth - 1,
                  ) {
                    return true
                  }
                }
              }
            },
            Err(_) => {},
          },
          _ => {},
        }
      }
    },
    _ => {},
  }
  for argument in arguments {
    match argument {
      Apply { .. } => {
        if holds_wanted(environment, term: argument, wanted, depth) {
          return true
        }
      },
      _ => {
        for one in wanted.heads {
          if one.0 == argument && one.1 <= 0 {
            return true
          }
        }
      },
    }
  }
  false
}

/// Whether an elimination waiting for its value should stay open rather than be written as a call: one of its arguments, other than the call's own (`visible`), holds a wanted term.
fn stays_open(
  environment: Environment,
  reduced: Term,
  wanted: Wanted,
  visible: List[Term],
) -> Bool {
  if wanted.heads.len() == 0 && wanted.patterns.len() == 0 {
    return false
  }
  (_, arguments) := spine(reduced)
  for argument in arguments {
    if !visible.contains(argument)
      && holds_wanted(environment, term: argument, wanted, depth: 3) {
      return true
    }
  }
  false
}

/// Whether a term reduced at the head is an elimination waiting for its value.
fn is_waiting(_term: Term) -> Bool {
  (head, count) := head_and_count(_term)
  match head {
    Recursor { .. } => count > 0,
    EqualRecursor { .. } => count > 0,
    IntegerChoose => count > 0,
    _ => false,
  }
}

/// Notes the constant `id` as one that may be folded back, when its value is a function whose body waits for a value.
fn noted(
  environment: Environment,
  id: Int,
  value: Term,
  mut foldings: List[Folding],
) -> Result[(), KernelError] {
  if foldings.any(known -> known.constant == id) {
    return ()
  }
  mut body := value
  mut variables := 0
  mut going := true
  while going {
    match body {
      Lambda { body: inner, .. } => {
        body = inner
        variables += 1
      },
      _ => {
        going = false
      },
    }
  }
  pattern := weak_head(environment, term: body, fuel: default_fuel)!
  if is_waiting(pattern) {
    mut foldings.push(Folding { constant: id, variables, pattern })
  } else {
    mut foldings.push(Folding { constant: id, variables: 0, pattern: Constant(id) })
  }
  ()
}

/// The call of a noted definition that `term`, an elimination waiting for its value, is the value of.
fn folded_back(_term: Term, foldings: List[Folding]) -> Option[Term] {
  for folding in foldings {
    if folding.pattern != Constant(folding.constant) {
      mut unbound: List[Option[Term]] = []
      for position in 0..folding.variables {
        mut unbound.push(None)
      }
      match matched(
        pattern: folding.pattern,
        subject: _term,
        variables: folding.variables,
        inner: 0,
        domains: [],
        bindings: unbound,
      ) {
        Some(bindings) => {
          mut result := Constant(folding.constant)
          mut whole := true
          for position in 0..folding.variables {
            match bindings[folding.variables - 1 - position] {
              Some(argument) => {
                result = Apply { function: result, argument }
              },
              None => {
                whole = false
              },
            }
          }
          if whole {
            return result
          }
        },
        None => {},
      }
    }
  }
  None
}

/// `term`, an application, with each argument in normal form.
fn with_settled_arguments(
  environment: Environment,
  term: Term,
  fuel: Int,
  mut foldings: List[Folding],
) -> Result[Term, KernelError] {
  (head, arguments) := spine(term)
  mut result := head
  for argument in arguments {
    normal := settled(
      environment,
      term: argument,
      fuel: fuel - 1,
      foldings: mut foldings,
    )!
    result = Apply { function: result, argument: normal }
  }
  result
}

fn settled(
  environment: Environment,
  term: Term,
  fuel: Int,
  mut foldings: List[Folding],
) -> Result[Term, KernelError] {
  if fuel <= 0 {
    return OutOfFuel
  }
  (head, _) := head_and_count(term)
  reduced := weak_head(environment, term, fuel: default_fuel)!
  match head {
    Constant(id) => {
      match constant_value(environment, id)! {
        Some(value) => {
          noted(environment, id, value, foldings: mut foldings)!
        },
        None => {},
      }
    },
    _ => {},
  }
  if is_waiting(reduced) {
    match folded_back(reduced, foldings) {
      Some(call) => {
        return with_settled_arguments(
          environment,
          term: call,
          fuel,
          foldings: mut foldings,
        )
      },
      None => {},
    }
  }
  match reduced {
    Pi { domain, body } => {
      normal_domain := settled(
        environment,
        term: domain,
        fuel: fuel - 1,
        foldings: mut foldings,
      )!
      normal_body := settled(
        environment,
        term: body,
        fuel: fuel - 1,
        foldings: mut foldings,
      )!
      Pi { domain: normal_domain, body: normal_body }
    },
    Lambda { domain, body } => {
      normal_domain := settled(
        environment,
        term: domain,
        fuel: fuel - 1,
        foldings: mut foldings,
      )!
      normal_body := settled(
        environment,
        term: body,
        fuel: fuel - 1,
        foldings: mut foldings,
      )!
      Lambda { domain: normal_domain, body: normal_body }
    },
    Apply { .. } => with_settled_arguments(
      environment,
      term: reduced,
      fuel,
      foldings: mut foldings,
    ),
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
        Some(bound) => if same_term(bound, value) {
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
    Some(bound) => if same_term(bound, value) {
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
          if chosen is None && same_term(hypothesis.0, wanted) {
            chosen = Some(hypothesis.1)
          }
        }
        mut arguments.push(chosen?)
      },
    }
  }
  arguments
}

/// Whether two terms are the same, an application's argument compared before its function: two calls that differ in their last argument are told apart without reading what they share.
fn same_term(_left: Term, _right: Term) -> Bool {
  match _left {
    Apply { function, argument } => match _right {
      Apply { function: other_function, argument: other_argument } => same_term(argument, other_argument)
        && same_term(function, other_function),
      _ => false,
    },
    Lambda { domain, body } => match _right {
      Lambda { domain: other_domain, body: other_body } => same_term(body, other_body)
        && same_term(domain, other_domain),
      _ => false,
    },
    Pi { domain, body } => match _right {
      Pi { domain: other_domain, body: other_body } => same_term(body, other_body)
        && same_term(domain, other_domain),
      _ => false,
    },
    _ => _left == _right,
  }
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
  if same_term(term, lifted[depth]) {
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
  mut heads := decision_heads(library)
  mut general: List[Pattern] = []
  for pattern in patterns {
    (head, count) := head_and_count(pattern.left)
    match head {
      Variable(index) => {
        if index >= pattern.variables && count == 0 {
          mut heads.push((Variable(index - pattern.variables), 0))
        }
      },
      _ => {
        mut general.push(pattern)
      },
    }
  }
  wanted := Wanted { heads, patterns: general }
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
    if !changed && !once_only {
      opened := opened_once(environment, term: statement, wanted) except error {
        return refused_goal(library, step: "simplify", goal, error)
      }
      match opened {
        Some(next) => {
          statement = next
          changed = true
        },
        None => {},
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
      if same_term(sides.1, sides.2) {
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
      if same_term(next, statement) {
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
