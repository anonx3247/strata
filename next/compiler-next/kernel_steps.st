//! The proof steps of SPEC.md section 8.4 and the checker that runs a written proof: each step turns a goal into a kernel term, and `proven` gives a law only when `kernel_core` accepts the whole term. Untrusted: a step can fail, and can never make a theorem the kernel refuses.

use kernel_core.{
  Term,
  Variable,
  Pi,
  Lambda,
  Apply,
  Constant,
  Inductive,
  Recursor,
  Reflexive,
  EqualRecursor,
  Integer,
  IntegerLiteral,
  IntegerChoose,
  Axiom,
  LessEqualTransitive,
  ChooseAtMost,
  ChooseAbove,
  add,
  Theorem,
  weak_head,
  infer,
  check,
  convertible,
  sort_of,
  spine,
  apply,
  pis,
  lambdas,
  lift,
  equal,
  less_equal,
  prove,
  constructor_count,
  constant_value,
  default_fuel,
  statement_of,
  proof_of,
  group_of,
  instantiate,
}
use kernel_names.{
  NamedTerm,
  ForAll,
  Library,
  ProofError,
  Goal,
  resolve,
  show,
  failed,
  refused_goal,
  with_constant,
}
use kernel_rewrite.{
  Rewrite,
  simplified,
  rewritten,
  rewrite_with,
  normalize,
  normalize_for,
  wanted_heads,
  equality_sides,
  abstracted,
}
use linear_arithmetic.linear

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
  | Cases {
    pub condition: NamedTerm,
    pub name: String,
    pub holds_proof: List[Step],
    pub fails_proof: List[Step],
  }
  /// Takes the variable `subject` apart by its type's constructors, one arm per constructor. A recursive field brings its induction hypothesis.
  | Match { pub subject: String, pub arms: List[ProofArm] }
  /// Takes the value `subject` apart as `Match` does a variable: the goal is first stated for every value in its place.
  | MatchValue { pub subject: NamedTerm, pub arms: List[ProofArm] }

/// One arm of a `Match`: names for the constructor's fields, then for its induction hypotheses, and the arm's proof.
pub type ProofArm = { pub names: List[String], pub proof: List[Step] }

/// One link of a `Calc`: the relation to the value before, the next value, and the link's proof (none: `Auto`).
pub type CalcLink = {
  pub relation: Relation,
  pub value: NamedTerm,
  pub proof: List[Step],
}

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

fn library_term(
  library: Library,
  name: String,
  goal: Goal,
) -> Result[Term, ProofError] {
  match library.table.get(name) {
    Some(term) => term,
    None => failed(
      library,
      step: "library",
      goal,
      reason: f"the base library has no `{name}`",
    ),
  }
}

/// `goal` with one more hypothesis.
fn extended(goal: Goal, name: String, statement: Term) -> Goal {
  Goal {
    context: goal.context + [statement],
    names: goal.names + [name],
    statement: lift(term: goal.statement, amount: 1, cutoff: 0),
  }
}

/// The leading `Pi`s of `term`, at most `limit` of them, and what is under them.
fn peeled(term: Term, limit: Int) -> (List[Term], Term) {
  mut domains: List[Term] = []
  mut body := term
  mut going := true
  while going && domains.len() < limit {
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
fn computed(
  library: Library,
  goal: Goal,
  step: String,
) -> Result[Term, ProofError] {
  environment := library.environment
  reduced := weak_head(
    environment,
    term: goal.statement,
    fuel: default_fuel,
  ) except error { return refused_goal(library, step, goal, error) }
  match equality_sides(reduced) {
    Some(sides) => {
      same := convertible(
        environment,
        left: sides.1,
        right: sides.2,
        fuel: default_fuel,
      ) except error { return refused_goal(library, step, goal, error) }
      if same {
        apply(function: Reflexive(0), arguments: [sides.0, sides.1])
      } else {
        failed(
          library,
          step,
          goal,
          reason: "the two sides are not equal by evaluation",
        )
      }
    },
    None => {
      truth := library_term(library, name: "True", goal)!
      if reduced == truth {
        library_term(library, name: "trivial", goal)
      } else {
        failed(library, step, goal, reason: "the goal is still open")
      }
    },
  }
}

/// The term `named` stands for in `goal`'s scope, and its type.
fn typed(
  library: Library,
  goal: Goal,
  step: String,
  named: NamedTerm,
) -> Result[(Term, Term), ProofError] {
  term := resolve(library, scope_: goal.names, named)!
  match infer(
    environment: library.environment,
    context: goal.context,
    term,
    fuel: default_fuel,
  ) {
    Ok(statement) => (term, statement),
    Err(error) => refused_goal(library, step, goal, error),
  }
}

/// The proof term of `goal` that `steps` build. The last step closes the goal; with none, the goal holds by evaluation.
pub fn run(
  library: Library,
  goal: Goal,
  steps: List[Step],
) -> Result[Term, ProofError] {
  if steps.len() == 0 {
    return computed(library, goal, step: "the end of the proof")
  }
  environment := library.environment
  rest := steps.drop(1)
  match steps[0] {
    Simplify { laws, once_only } => {
      facts := bool_facts(library, goal)
      if facts.len() > 0 {
        inner := run(library, goal: with_facts(goal, facts), steps)!
        return using_facts(facts, inner)
      }
      mut proofs: List[Term] = []
      for given_law in laws {
        resolved := typed(library, goal, step: "simplify", named: given_law)!
        mut proofs.push(resolved.0)
      }
      result := simplified(library, goal, laws: proofs, once_only)!
      mut statement := result.0
      mut rewrites := result.1
      mut rounds := 0
      mut deciding := !once_only
      while deciding && rounds < 40 {
        deciding = false
        rounds += 1
        match decided_choice(
          library,
          goal: Goal { ...goal, statement },
          term: statement,
        ) {
          Some(equation) => {
            level := sort_of(
              environment,
              context: goal.context,
              term: goal.statement,
              fuel: default_fuel,
            ) except error {
              return refused_goal(library, step: "simplify", goal, error)
            }
            match rewrite_with(library, goal, statement, equation, level)! {
              Some(step) => {
                mut rewrites.push(step.1)
                again := simplified(
                  library,
                  goal: Goal { ...goal, statement: step.0 },
                  laws: proofs,
                  once_only,
                )!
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
      inner := run(library, goal: Goal { ...goal, statement }, steps: rest)!
      symmetric := library_term(library, name: "equal_symmetric", goal)!
      rewritten(rewrites, proof: inner, symmetric)
    },
    Fact { name, proof } => {
      resolved := typed(library, goal, step: "a fact", named: proof)!
      if rest.len() == 0 {
        same := convertible(
          environment,
          left: resolved.1,
          right: goal.statement,
          fuel: default_fuel,
        ) except error {
          return refused_goal(library, step: "a fact", goal, error)
        }
        if !same {
          return failed(
            library,
            step: "a fact",
            goal,
            reason: f"the fact states `{show(library, scope_: goal.names, term: resolved.1)}`, which is not the goal",
          )
        }
        return resolved.0
      }
      inner := run(
        library,
        goal: extended(goal, name, statement: resolved.1),
        steps: rest,
      )!
      Apply {
        function: Lambda { domain: resolved.1, body: inner },
        argument: resolved.0,
      }
    },
    Unfold { functions } => {
      mut statement := goal.statement
      for function in functions {
        constant := library_term(library, name: function, goal)!
        match constant {
          Constant(id) => {
            value := constant_value(environment, id) except error {
              return refused_goal(library, step: "unfold", goal, error)
            }
            match value {
              Some(body) => {
                statement = replaced(
                  term: statement,
                  target: constant,
                  value: body,
                )
              },
              None => {
                return failed(
                  library,
                  step: "unfold",
                  goal,
                  reason: f"`{function}` has no body",
                )
              },
            }
          },
          _ => {
            return failed(
              library,
              step: "unfold",
              goal,
              reason: f"`{function}` is not a defined function",
            )
          },
        }
      }
      run(library, goal: Goal { ...goal, statement }, steps: rest)
    },
    Witness { value } => {
      reduced := weak_head(
        environment,
        term: goal.statement,
        fuel: default_fuel,
      ) except error {
        return refused_goal(library, step: "witness", goal, error)
      }
      (head, arguments) := spine(reduced)
      exists := library_term(library, name: "Exists", goal)!
      if head != exists || arguments.len() != 2 {
        return failed(
          library,
          step: "witness",
          goal,
          reason: "the goal is not an `Exists`",
        )
      }
      given := resolve(library, scope_: goal.names, named: value)!
      inner := run(
        library,
        goal: Goal {
          ...goal,
          statement: Apply { function: arguments[1], argument: given },
        },
        steps: rest,
      )!
      witnessed := library_term(library, name: "witnessed", goal)!
      apply(
        function: witnessed,
        arguments: [arguments[0], arguments[1], given, inner],
      )
    },
    Assume { name, condition } => {
      reduced := weak_head(
        environment,
        term: goal.statement,
        fuel: default_fuel,
      ) except error {
        return refused_goal(library, step: "assume", goal, error)
      }
      given := resolve(library, scope_: goal.names, named: condition)!
      match reduced {
        Pi { domain, body } => {
          same := convertible(
            environment,
            left: domain,
            right: given,
            fuel: default_fuel,
          ) except error {
            return refused_goal(library, step: "assume", goal, error)
          }
          if !same {
            return failed(
              library,
              step: "assume",
              goal,
              reason: "the goal's condition is another one",
            )
          }
          inner := run(
            library,
            goal: Goal {
              context: goal.context + [domain],
              names: goal.names + [name],
              statement: body,
            },
            steps: rest,
          )!
          Lambda { domain, body: inner }
        },
        _ => failed(
          library,
          step: "assume",
          goal,
          reason: "the goal has no condition to assume",
        ),
      }
    },
    Trust => failed(
      library,
      step: "assume",
      goal,
      reason: "a goal is trusted only in capability code; the kernel proves nothing by trust",
    ),
    Lemma { name, statement, proof } => {
      resolved := resolve(library, scope_: goal.names, named: statement)!
      lemma_proof := introduced(
        library,
        goal: Goal { ...goal, statement: resolved },
        binders: binder_names(statement),
        steps: proof,
      )!
      inner := run(
        library,
        goal: extended(goal, name, statement: resolved),
        steps: rest,
      )!
      Apply {
        function: Lambda { domain: resolved, body: inner },
        argument: lemma_proof,
      }
    },
    Calc { first, links } => {
      chain := chained(library, goal, first, links)!
      if rest.len() == 0 {
        same := convertible(
          environment,
          left: chain.1,
          right: goal.statement,
          fuel: default_fuel,
        ) except error {
          return refused_goal(library, step: "calc", goal, error)
        }
        if !same {
          return failed(
            library,
            step: "calc",
            goal,
            reason: f"the chain gives `{show(library, scope_: goal.names, term: chain.1)}`, which is not the goal",
          )
        }
        return chain.0
      }
      inner := run(
        library,
        goal: extended(goal, name: "_", statement: chain.1),
        steps: rest,
      )!
      Apply {
        function: Lambda { domain: chain.1, body: inner },
        argument: chain.0,
      }
    },
    Decide(procedure) => match procedure {
      Compute => computed(library, goal, step: "compute"),
      Arithmetic => {
        facts := bool_facts(library, goal)
        if facts.len() > 0 {
          inner := run(library, goal: with_facts(goal, facts), steps)!
          return using_facts(facts, inner)
        }
        direct := linear(library, goal)
        if direct is Ok {
          return direct
        }
        match alike(library, goal) {
          Some(proof) => proof,
          None => direct,
        }
      },
      Nonlinear => failed(
        library,
        step: "nonlinear",
        goal,
        reason: "the Z3 oracle is not connected to this kernel yet",
      ),
      Bits => failed(
        library,
        step: "bits",
        goal,
        reason: "the Z3 oracle is not connected to this kernel yet",
      ),
      Auto => {
        by_evaluation := computed(library, goal, step: "auto")
        if by_evaluation is Ok {
          return by_evaluation
        }
        by_rewriting := run(
          library,
          goal,
          steps: [Simplify { laws: [], once_only: false }],
        )
        if by_rewriting is Ok {
          return by_rewriting
        }
        by_arithmetic := linear(library, goal)
        if by_arithmetic is Ok {
          return by_arithmetic
        }
        for index in 0..goal.context.len() {
          position := goal.context.len() - 1 - index
          by_cases := split_alike(
            library,
            goal,
            subject: goal.names[position],
            steps: [Simplify { laws: [], once_only: false }],
          )
          if by_cases is Ok {
            return by_cases
          }
        }
        failed(
          library,
          step: "auto",
          goal,
          reason: "evaluation, rewriting with the hypotheses, linear arithmetic and one split of a variable all leave the goal open",
        )
      },
    },
    Match { subject, arms } => split(library, goal, subject, arms),
    MatchValue { subject, arms } => {
      resolved := typed(library, goal, step: "match", named: subject)!
      normal_subject := normalize(
        environment,
        term: resolved.0,
        fuel: 1000,
      ) except error {
        return refused_goal(library, step: "match", goal, error)
      }
      (subject_head, subject_arguments) := spine(normal_subject)
      normal_goal := normalize_for(
        environment,
        term: goal.statement,
        fuel: 1000,
        wanted: wanted_heads([(subject_head, subject_arguments.len())]),
      ) except error {
        return refused_goal(library, step: "match", goal, error)
      }
      generalized := Pi {
        domain: resolved.1,
        body: abstracted(term: normal_goal, target: normal_subject, depth: 0),
      }
      name := f"matched.{goal.context.len()}"
      inner := introduced(
        library,
        goal: Goal { ...goal, statement: generalized },
        binders: [name],
        steps: [Match { subject: name, arms }],
      )!
      Apply { function: inner, argument: resolved.0 }
    },
    Cases { condition, name, holds_proof, fails_proof } => {
      resolved := typed(library, goal, step: "if", named: condition)!
      bool := library_term(library, name: "Bool", goal)!
      recursor := library_term(library, name: "Bool.recursor", goal)!
      level := sort_of(
        environment,
        context: goal.context,
        term: goal.statement,
        fuel: default_fuel,
      ) except error { return refused_goal(library, step: "if", goal, error) }
      mut cases: List[Term] = []
      for value in ["true", "false"] {
        constructor := library_term(library, name: value, goal)!
        hypothesis := equal(
          level: 0,
          carrier: bool,
          left: resolved.0,
          right: constructor,
        )
        steps_ := if value == "true" {
          holds_proof
        } else {
          fails_proof
        }
        inner := run(
          library,
          goal: extended(goal, name, statement: hypothesis),
          steps: steps_,
        )!
        mut cases.push(Lambda { domain: hypothesis, body: inner })
      }
      motive := Lambda {
        domain: bool,
        body: Pi {
          domain: equal(
            level: 0,
            carrier: bool,
            left: lift(term: resolved.0, amount: 1, cutoff: 0),
            right: Variable(0),
          ),
          body: lift(term: goal.statement, amount: 2, cutoff: 0),
        },
      }
      leveled := match recursor {
        Recursor { inductive, .. } => Recursor { inductive, level },
        _ => recursor,
      }
      apply(
        function: leveled,
        arguments: [
          motive,
          cases[0],
          cases[1],
          resolved.0,
          apply(function: Reflexive(0), arguments: [bool, resolved.0]),
        ],
      )
    },
  }
}

/// What the goal's `Bool` hypotheses say, one fact each: `Bool.and(x, y) == true` gives `x == true` and `y == true`, and a decided order of two integers its inequality. Gives each new fact's statement and proof in the goal's context.
fn bool_facts(library: Library, goal: Goal) -> List[(Term, Term)] {
  mut found: List[(Term, Term)] = []
  size := goal.context.len()
  for position in 0..size {
    statement := lift(
      term: goal.context[position],
      amount: size - position,
      cutoff: 0,
    )
    found += facts_of(
      library,
      goal,
      statement,
      proof: Variable(size - 1 - position),
      depth: 8,
    )
  }
  mut fresh: List[(Term, Term)] = []
  for fact in found {
    mut known := false
    for position in 0..size {
      if lift(term: goal.context[position], amount: size - position, cutoff: 0)
        == fact.0 {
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
fn facts_of(
  library: Library,
  goal: Goal,
  statement, proof: Term,
  depth: Int,
) -> List[(Term, Term)] {
  if depth <= 0 {
    return []
  }
  table := library.table
  bool := table.get("Bool") or { return [] }
  truth := table.get("true") or { return [] }
  falsity := table.get("false") or { return [] }
  written := equality_sides(statement) or { return [] }
  if written.0 != bool {
    return []
  }
  normal := match normalize(
    environment: library.environment,
    term: statement,
    fuel: 1000,
  ) {
    Ok(term) => term,
    Err(_) => {
      return []
    },
  }
  sides := equality_sides(normal) or { return [] }
  (head, arguments) := spine(sides.1)
  mut found: List[(Term, Term)] = []
  if arguments.len() == 2 && sides.2 == truth {
    if Some(head) == table.get("Bool.and") {
      left := table.get("Bool.and_left") or { return [] }
      right := table.get("Bool.and_right") or { return [] }
      first := (
        equal(level: 0, carrier: bool, left: arguments[0], right: truth),
        apply(function: left, arguments: arguments + [proof]),
      )
      second := (
        equal(level: 0, carrier: bool, left: arguments[1], right: truth),
        apply(function: right, arguments: arguments + [proof]),
      )
      found = [first, second]
      found += facts_of(
        library,
        goal,
        statement: first.0,
        proof: first.1,
        depth: depth - 1,
      )
      found += facts_of(
        library,
        goal,
        statement: second.0,
        proof: second.1,
        depth: depth - 1,
      )
      return found
    }
    if Some(head) == table.get("Integer.same_value") {
      gives := table.get("Integer.same_value_gives") or { return [] }
      return [
        (
          equal(level: 0, carrier: Integer, left: arguments[0], right: arguments[1]),
          apply(function: gives, arguments: arguments + [proof]),
        ),
      ]
    }
  }
  if arguments.len() == 2 && Some(head) == table.get("Integer.at_most_value") {
    if sides.2 == truth {
      gives := table.get("Integer.at_most_value_gives") or { return [] }
      return [
        (
          less_equal(left: arguments[0], right: arguments[1]),
          apply(function: gives, arguments: arguments + [proof]),
        ),
      ]
    }
    if sides.2 == falsity {
      denies := table.get("Integer.at_most_value_denies") or { return [] }
      return [
        (
          less_equal(
            left: add(left: arguments[1], right: IntegerLiteral(1)),
            right: arguments[0],
          ),
          apply(function: denies, arguments: arguments + [proof]),
        ),
      ]
    }
  }
  match head {
    Recursor { inductive, .. } => {
      if Inductive(inductive) == bool
        && arguments.len() == 4
        && arguments[2] == falsity
        && sides.2 == truth {
        left := table.get("Bool.and_left") or { return [] }
        right := table.get("Bool.and_right") or { return [] }
        first := (
          equal(level: 0, carrier: bool, left: arguments[3], right: truth),
          apply(function: left, arguments: [arguments[3], arguments[1], proof]),
        )
        second := (
          equal(level: 0, carrier: bool, left: arguments[1], right: truth),
          apply(function: right, arguments: [arguments[3], arguments[1], proof]),
        )
        mut found.push(first)
        mut found.push(second)
        found += facts_of(
          library,
          goal,
          statement: first.0,
          proof: first.1,
          depth: depth - 1,
        )
        found += facts_of(
          library,
          goal,
          statement: second.0,
          proof: second.1,
          depth: depth - 1,
        )
      }
    },
    IntegerChoose => {
      if arguments.len() == 5
        && arguments[0] == bool
        && arguments[3] == truth
        && arguments[4] == falsity {
        if sides.2 == truth {
          gives := table.get("Integer.at_most_value_gives") or { return [] }
          mut found.push(
            (
              less_equal(left: arguments[1], right: arguments[2]),
              apply(
                function: gives,
                arguments: [arguments[1], arguments[2], proof],
              ),
            ),
          )
        } else if sides.2 == falsity {
          denies := table.get("Integer.at_most_value_denies") or { return [] }
          mut found.push(
            (
              less_equal(
                left: add(left: arguments[2], right: IntegerLiteral(1)),
                right: arguments[1],
              ),
              apply(
                function: denies,
                arguments: [arguments[1], arguments[2], proof],
              ),
            ),
          )
        }
      }
    },
    _ => {},
  }
  found
}

/// `goal` with `facts` as hypotheses after its own.
fn with_facts(goal: Goal, facts: List[(Term, Term)]) -> Goal {
  mut goal_ := goal
  for index in 0..facts.len() {
    goal_ = extended(
      goal: goal_,
      name: f"known.{goal.context.len() + index}",
      statement: lift(term: facts[index].0, amount: index, cutoff: 0),
    )
  }
  goal_
}

/// The proof of a goal from `inner`, the proof of the goal `with_facts` made.
fn using_facts(facts: List[(Term, Term)], inner: Term) -> Term {
  mut proof := inner
  for step in 0..facts.len() {
    index := facts.len() - 1 - step
    proof = Apply {
      function: Lambda {
        domain: lift(term: facts[index].0, amount: index, cutoff: 0),
        body: proof,
      },
      argument: lift(term: facts[index].1, amount: index, cutoff: 0),
    }
  }
  proof
}

/// The first choice between two integers in `term`, outside every binder, that linear arithmetic decides from the goal's hypotheses: the equation that replaces the choice by the value chosen.
fn decided_choice(library: Library, goal: Goal, term: Term) -> Option[Term] {
  (head, arguments) := spine(term)
  if head == IntegerChoose && arguments.len() >= 5 {
    below := linear(
      library,
      goal: Goal {
        ...goal,
        statement: less_equal(left: arguments[1], right: arguments[2]),
      },
    )
    match below {
      Ok(proof) => {
        return apply(
          function: Axiom(ChooseAtMost),
          arguments: arguments.take(5) + [proof],
        )
      },
      Err(_) => {},
    }
    above := linear(
      library,
      goal: Goal {
        ...goal,
        statement: less_equal(
          left: add(left: arguments[2], right: IntegerLiteral(1)),
          right: arguments[1],
        ),
      },
    )
    match above {
      Ok(proof) => {
        return apply(
          function: Axiom(ChooseAbove),
          arguments: arguments.take(5) + [proof],
        )
      },
      Err(_) => {},
    }
  }
  if Some(head) == library.table.get("Integer.at_most_value")
    && arguments.len() == 2 {
    below := linear(
      library,
      goal: Goal {
        ...goal,
        statement: less_equal(left: arguments[0], right: arguments[1]),
      },
    )
    match (below, library.table.get("Integer.at_most_value_holds")) {
      (Ok(proof), Some(holds_)) => {
        return apply(function: holds_, arguments: arguments + [proof])
      },
      _ => {},
    }
    above := linear(
      library,
      goal: Goal {
        ...goal,
        statement: less_equal(
          left: add(left: arguments[1], right: IntegerLiteral(1)),
          right: arguments[0],
        ),
      },
    )
    match (above, library.table.get("Integer.at_most_value_fails")) {
      (Ok(proof), Some(fails)) => {
        return apply(function: fails, arguments: arguments + [proof])
      },
      _ => {},
    }
  }
  match term {
    Apply { function, argument } => {
      inside := decided_choice(library, goal, term: function)
      if inside is Some {
        return inside
      }
      decided_choice(library, goal, term: argument)
    },
    _ => None,
  }
}

/// Where two terms of one shape differ in integers: each pair of integers that must be equal for the terms to be. `None` when they differ elsewhere.
fn differences(
  library: Library,
  goal: Goal,
  left, right: Term,
  found: List[(Term, Term)],
) -> Option[List[(Term, Term)]] {
  if left == right {
    return found
  }
  match infer(
    environment: library.environment,
    context: goal.context,
    term: left,
    fuel: default_fuel,
  ) {
    Ok(found_type) => {
      if found_type == Integer {
        return found + [(left, right)]
      }
    },
    Err(_) => {
      return None
    },
  }
  (left_head, left_arguments) := spine(left)
  (right_head, right_arguments) := spine(right)
  if left_head != right_head
    || left_arguments.len() != right_arguments.len()
    || left_arguments.len() == 0 {
    return None
  }
  mut found_ := found
  for index in 0..left_arguments.len() {
    found_ = differences(
      library,
      goal,
      left: left_arguments[index],
      right: right_arguments[index],
      found: found_,
    )?
  }
  found_
}

/// The proof of an equality of two values made alike, whose integers linear arithmetic proves equal one pair at a time.
fn alike(library: Library, goal: Goal) -> Option[Term] {
  environment := library.environment
  mut statement := match normalize(
    environment,
    term: goal.statement,
    fuel: 1000,
  ) {
    Ok(normal) => normal,
    Err(_) => {
      return None
    },
  }
  sides := equality_sides(statement)?
  pairs := differences(library, goal, left: sides.1, right: sides.2, found: [])?
  level := match sort_of(
    environment,
    context: goal.context,
    term: goal.statement,
    fuel: default_fuel,
  ) {
    Ok(found) => found,
    Err(_) => {
      return None
    },
  }
  mut rewrites: List[Rewrite] = []
  for pair in pairs {
    equation := match linear(
      library,
      goal: Goal {
        ...goal,
        statement: equal(
          level: 0,
          carrier: Integer,
          left: pair.0,
          right: pair.1,
        ),
      },
    ) {
      Ok(proof) => proof,
      Err(_) => {
        return None
      },
    }
    match rewrite_with(library, goal, statement, equation, level) {
      Ok(Some(step)) => {
        statement = step.0
        mut rewrites.push(step.1)
      },
      _ => {},
    }
  }
  inner := match computed(
    library,
    goal: Goal { ...goal, statement },
    step: "arithmetic",
  ) {
    Ok(proof) => proof,
    Err(_) => {
      return None
    },
  }
  symmetric := library.table.get("equal_symmetric")?
  rewritten(rewrites, proof: inner, symmetric)
}

/// The proof of `goal` by cases on the variable `subject`, every case by the same `steps`.
fn split_alike(
  library: Library,
  goal: Goal,
  subject: String,
  steps: List[Step],
) -> Result[Term, ProofError] {
  mut position := -1
  for index in 0..goal.names.len() {
    if goal.names[index] == subject {
      position = index
    }
  }
  if position < 0 {
    return failed(
      library,
      step: "match",
      goal,
      reason: f"no `{subject}` is in scope",
    )
  }
  reduced := weak_head(
    environment: library.environment,
    term: goal.context[position],
    fuel: default_fuel,
  ) except error { return refused_goal(library, step: "match", goal, error) }
  (head, _) := spine(reduced)
  match head {
    Inductive(id) => {
      count := constructor_count(
        environment: library.environment,
        id,
      ) except error {
        return refused_goal(library, step: "match", goal, error)
      }
      mut arms: List[ProofArm] = []
      for index in 0..count {
        mut arms.push(ProofArm { names: [], proof: steps })
      }
      split(library, goal, subject, arms)
    },
    _ => failed(
      library,
      step: "match",
      goal,
      reason: f"`{subject}` is not of an inductive type",
    ),
  }
}

/// `term` with every `target` replaced by the closed term `value`.
fn replaced(term, target, value: Term) -> Term {
  if term == target {
    return value
  }
  match term {
    Pi { domain, body } => Pi {
      domain: replaced(term: domain, target, value),
      body: replaced(term: body, target, value),
    },
    Lambda { domain, body } => Lambda {
      domain: replaced(term: domain, target, value),
      body: replaced(term: body, target, value),
    },
    Apply { function, argument } => Apply {
      function: replaced(term: function, target, value),
      argument: replaced(term: argument, target, value),
    },
    _ => term,
  }
}

/// The proof of `goal` whose leading binders become variables and hypotheses, named by `binders`, before `steps` run.
fn introduced(
  library: Library,
  goal: Goal,
  binders: List[String],
  steps: List[Step],
) -> Result[Term, ProofError] {
  (domains, body) := peeled(term: goal.statement, limit: binders.len())
  inner := run(
    library,
    goal: Goal {
      context: goal.context + domains,
      names: goal.names + binders.take(domains.len()),
      statement: body,
    },
    steps,
  )!
  lambdas(domains, body: inner)
}

/// `names` cut or filled with `_` to `count` names.
fn padded(names: List[String], count: Int) -> List[String] {
  mut result := names.take(count)
  while result.len() < count {
    mut result.push("_")
  }
  result
}

/// The proof of `goal` by cases on the variable `subject`: the recursor of its type, at the motive that takes the variable and every hypothesis after it, with one case per arm.
fn split(
  library: Library,
  goal: Goal,
  subject: String,
  arms: List[ProofArm],
) -> Result[Term, ProofError] {
  environment := library.environment
  size := goal.context.len()
  mut position := -1
  for index in 0..size {
    if goal.names[index] == subject {
      position = index
    }
  }
  if position < 0 {
    return failed(
      library,
      step: "match",
      goal,
      reason: f"no `{subject}` is in scope",
    )
  }
  outer := goal.context.take(position)
  outer_names := goal.names.take(position)
  subject_type := goal.context[position]
  later := goal.context.drop(position + 1)
  later_names := goal.names.drop(position + 1)
  reduced := weak_head(
    environment,
    term: subject_type,
    fuel: default_fuel,
  ) except error { return refused_goal(library, step: "match", goal, error) }
  (head, parameters) := spine(reduced)
  match head {
    Inductive(id) => {
      count := constructor_count(environment, id) except error {
        return refused_goal(library, step: "match", goal, error)
      }
      if arms.len() != count {
        return failed(
          library,
          step: "match",
          goal,
          reason: f"`{subject}`'s type has {count} constructors, and the match has {arms.len()} arms",
        )
      }
      motive_body := pis(domains: later, body: goal.statement)
      level := sort_of(
        environment,
        context: outer + [subject_type],
        term: motive_body,
        fuel: default_fuel,
      ) except error {
        return refused_goal(library, step: "match", goal, error)
      }
      group := group_of(environment, id) except error {
        return refused_goal(library, step: "match", goal, error)
      }
      truth := library_term(library, name: "True", goal)!
      trivially := library_term(library, name: "trivial", goal)!
      mut recursor := apply(
        function: Recursor { inductive: id, level },
        arguments: parameters,
      )
      mut remaining := infer(
        environment,
        context: [],
        term: Recursor { inductive: id, level },
        fuel: default_fuel,
      ) except error {
        return refused_goal(library, step: "match", goal, error)
      }
      for parameter in parameters {
        match remaining {
          Pi { body, .. } => {
            remaining = instantiate(body, value: parameter, depth: 0)
          },
          _ => {},
        }
      }
      for member in 0..group.1 {
        match remaining {
          Pi { domain: motive_type, body } => {
            given: Term = if group.0 + member == id {
              Lambda { domain: subject_type, body: motive_body }
            } else {
              match motive_type {
                Pi { domain: carrier, .. } => Lambda {
                  domain: carrier,
                  body: truth,
                },
                _ => truth,
              }
            }
            remaining = instantiate(body, value: given, depth: 0)
            recursor = Apply { function: recursor, argument: given }
          },
          _ => {
            return failed(
              library,
              step: "match",
              goal,
              reason: "the recursor takes no motive here",
            )
          },
        }
      }
      for member in 0..group.1 {
        own := group.0 + member == id
        cases := constructor_count(
          environment,
          id: group.0 + member,
        ) except error {
          return refused_goal(library, step: "match", goal, error)
        }
        for index in 0..cases {
          match remaining {
            Pi { domain, body } => {
              (binders, conclusion) := peeled(term: domain, limit: 1000000)
              mut built := lambdas(domains: binders, body: trivially)
              if own {
                names := padded(names: arms[index].names, count: binders.len())
                opened := weak_head(
                  environment,
                  term: conclusion,
                  fuel: default_fuel,
                ) except error {
                  return refused_goal(library, step: "match", goal, error)
                }
                (later_binders, statement) := peeled(
                  term: opened,
                  limit: later.len(),
                )
                arm_goal := Goal {
                  context: outer + binders + later_binders,
                  names: outer_names + names + later_names,
                  statement,
                }
                arm_proof := run(
                  library,
                  goal: arm_goal,
                  steps: arms[index].proof,
                )!
                built = lambdas(
                  domains: binders + later_binders,
                  body: arm_proof,
                )
              }
              remaining = instantiate(body, value: built, depth: 0)
              recursor = Apply { function: recursor, argument: built }
            },
            _ => {
              return failed(
                library,
                step: "match",
                goal,
                reason: "the recursor takes no case here",
              )
            },
          }
        }
      }
      mut result := lift(term: recursor, amount: size - position, cutoff: 0)
      for index in position..size {
        result = Apply {
          function: result,
          argument: Variable(size - 1 - index),
        }
      }
      result
    },
    _ => failed(
      library,
      step: "match",
      goal,
      reason: f"`{subject}` is not of an inductive type",
    ),
  }
}

/// The proof and the statement of a chain: `first`, related to each link's value in turn.
fn chained(
  library: Library,
  goal: Goal,
  first: NamedTerm,
  links: List[CalcLink],
) -> Result[(Term, Term), ProofError] {
  start := typed(library, goal, step: "calc", named: first)!
  carrier := start.1
  symmetric := library_term(library, name: "equal_symmetric", goal)!
  transitive := library_term(library, name: "equal_transitive", goal)!
  mut previous := start.0
  mut proof := apply(function: Reflexive(0), arguments: [carrier, start.0])
  mut strict := false
  for link in links {
    value := resolve(library, scope_: goal.names, named: link.value)!
    link_statement := match link.relation {
      IsEqual => equal(level: 0, carrier, left: previous, right: value),
      IsLessEqual => less_equal(left: previous, right: value),
    }
    steps: List[Step] = if link.proof.len() == 0 {
      [Decide(Auto)]
    } else {
      link.proof
    }
    link_proof := run(
      library,
      goal: Goal { ...goal, statement: link_statement },
      steps,
    )!
    match link.relation {
      IsEqual => {
        if strict {
          // start <= previous and previous == value
          motive := Lambda {
            domain: Integer,
            body: Lambda {
              domain: equal(
                level: 0,
                carrier: Integer,
                left: lift(term: previous, amount: 1, cutoff: 0),
                right: Variable(0),
              ),
              body: less_equal(
                left: lift(term: start.0, amount: 2, cutoff: 0),
                right: Variable(1),
              ),
            },
          }
          proof = apply(
            function: EqualRecursor { level: 0, motive_level: 0 },
            arguments: [Integer, previous, motive, proof, value, link_proof],
          )
        } else {
          proof = apply(
            function: transitive,
            arguments: [carrier, start.0, previous, value, proof, link_proof],
          )
        }
      },
      IsLessEqual => {
        if strict {
          proof = apply(
            function: Axiom(LessEqualTransitive),
            arguments: [start.0, previous, value, proof, link_proof],
          )
        } else {
          // start == previous and previous <= value
          motive := Lambda {
            domain: Integer,
            body: Lambda {
              domain: equal(
                level: 0,
                carrier: Integer,
                left: lift(term: previous, amount: 1, cutoff: 0),
                right: Variable(0),
              ),
              body: less_equal(
                left: Variable(1),
                right: lift(term: value, amount: 2, cutoff: 0),
              ),
            },
          }
          proof = apply(
            function: EqualRecursor { level: 0, motive_level: 0 },
            arguments: [
              Integer,
              previous,
              motive,
              link_proof,
              start.0,
              apply(
                function: symmetric,
                arguments: [Integer, start.0, previous, proof],
              ),
            ],
          )
          strict = true
        }
      },
    }
    previous = value
  }
  if strict {
    (proof, less_equal(left: start.0, right: previous))
  } else {
    (proof, equal(level: 0, carrier, left: start.0, right: previous))
  }
}

/// The library with the law `name`: `statement`, proven by `steps` with its leading binders as the variables and hypotheses, checked by `kernel_core.prove`, and added as a constant by `define`. Gives the theorem too.
pub fn proven(
  library: Library,
  name: String,
  statement: NamedTerm,
  steps: List[Step],
) -> Result[(Library, Theorem), ProofError] {
  statement_ := resolve(library, scope_: [], named: statement)!
  whole := Goal { context: [], names: [], statement: statement_ }
  proof := introduced(
    library,
    goal: whole,
    binders: binder_names(statement),
    steps,
  )!
  match prove(environment: library.environment, statement: statement_, proof) {
    Ok(theorem) => {
      library_ := with_constant(
        library,
        name,
        statement: statement_of(theorem),
        value: proof_of(theorem),
      )!
      (library_, theorem)
    },
    Err(error) => refused_goal(
      library,
      step: f"the kernel's check of {name}",
      goal: whole,
      error,
    ),
  }
}

/// A law `proven` gives is one `kernel_core.prove` gives for the same statement: no step makes a theorem of its own.
law steps_agree_with_kernel(
  library, larger: Library,
  name: String,
  statement: NamedTerm,
  steps: List[Step],
  theorem: Theorem,
  resolved: Term,
)
  requires proven(library, name, statement, steps) == Ok((larger, theorem))
    && resolve(library, scope_: [], named: statement) == Ok(resolved)
  holds statement_of(theorem) == resolved
    && prove(
      environment: library.environment,
      statement: resolved,
      proof: proof_of(theorem),
    )
      == Ok(theorem)

/// A proof term `run` gives is checked before it counts: where `proven` succeeds, the kernel accepts the term for the statement.
law run_is_checked(
  library, larger: Library,
  name: String,
  statement: NamedTerm,
  steps: List[Step],
  theorem: Theorem,
)
  requires proven(library, name, statement, steps) == Ok((larger, theorem))
  holds check(
    environment: library.environment,
    context: [],
    term: proof_of(theorem),
    expected: statement_of(theorem),
    fuel: default_fuel,
  ) is Ok

/// The steps by name, for a module that also reads the stored tree's proof statements of the same names.
pub fn step_simplify(laws: List[NamedTerm], once_only: Bool) -> Step {
  Simplify { laws, once_only }
}

pub fn step_fact(name: String, proof: NamedTerm) -> Step {
  Fact { name, proof }
}

pub fn step_unfold(_functions: List[String]) -> Step {
  Unfold { functions: _functions }
}

pub fn step_witness(_value: NamedTerm) -> Step {
  Witness { value: _value }
}

pub fn step_assume(name: String, condition: NamedTerm) -> Step {
  Assume { name, condition }
}

pub fn step_lemma(
  name: String,
  statement: NamedTerm,
  proof: List[Step],
) -> Step {
  Lemma { name, statement, proof }
}

pub fn step_calc(first: NamedTerm, links: List[CalcLink]) -> Step {
  Calc { first, links }
}

/// A link of a chain: `==` when `is_equal`, else `<=`.
pub fn calc_link(
  is_equal: Bool,
  value: NamedTerm,
  proof: List[Step],
) -> CalcLink {
  if is_equal {
    CalcLink { relation: IsEqual, value, proof }
  } else {
    CalcLink { relation: IsLessEqual, value, proof }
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

pub fn step_match(subject: String, arms: List[ProofArm]) -> Step {
  Match { subject, arms }
}

pub fn step_match_value(subject: NamedTerm, arms: List[ProofArm]) -> Step {
  MatchValue { subject, arms }
}

pub fn step_arm(names: List[String], proof: List[Step]) -> ProofArm {
  ProofArm { names, proof }
}

pub fn step_cases(
  condition: NamedTerm,
  name: String,
  holds_proof, fails_proof: List[Step],
) -> Step {
  Cases { condition, name, holds_proof, fails_proof }
}
