//! The prover's parts run on sample terms: hash-consed terms, the three kinds of verdict from z3, the proof cache with a core replayed, and rung 1 beside z3.
//! `prover [--z3 PATH] [--rung static|z3|kernel]`: `--rung` is for the last part, `verify` over sample obligations. The exit code is the number of checks that failed.

use core.interim.{print_line, is_folder}
use smt_terms.{
  Terms,
  TermId,
  TermError,
  NoSuchTerm,
  Operator,
  IntegerSort,
  BooleanSort,
  SequenceSort,
  DatatypeSort,
  Standing,
  Assertion,
  DatatypeDeclaration,
  ConstructorDeclaration,
  FieldDeclaration,
  Not,
  And,
  Implies,
  Add,
  Subtract,
  Multiply,
  Less,
  LessEqual,
  Greater,
  GreaterEqual,
  Equal,
  Distinct,
  SequenceLength,
  IsConstructor,
  empty_terms,
  unknown,
  integer,
  boolean,
  apply,
  declare_datatype,
  script,
  print_term,
  well_formed,
}
use solver.{find_solver, default_budget, read_answer, Unsatisfiable, Failed}
use verdict.{
  Proven,
  Refuted,
  Unknown,
  BudgetSpent,
  Static,
  Solver,
  verdict_of,
  verdict_text,
  is_proven,
}
use facts.{
  Fact,
  Obligation,
  CalleeContract,
  TypeRefinement,
  OwnCode,
  PathNode,
  goal_name,
}
use proof_cache.{
  ProofCache,
  empty_cache,
  prover_version,
  encode,
  decode,
  load,
  save,
}
use ladder.{
  Settings,
  Outcome,
  FromCache,
  ByCore,
  ByFullQuery,
  decide,
  how_text,
  static_verdict,
}
use obligations.{
  Stated,
  DivisorNotZero,
  IndexInRange,
  EnsuresAtReturn,
  Terminates,
  RequiresCanBeMet,
}
use verify.{Options, read_options, verify_stated, counts_of, accepted, report}

/// A stamp for a sample: 31 zeros and a digit.
fn stamp(_digit: String) -> String {
  "0000000000000000000000000000000" + _digit
}

/// The integer unknown of a sample's variable.
fn whole(mut terms: Terms, name: String) -> Result[TermId, TermError] {
  unknown(
    mut terms,
    standing: Standing { definition: "sample.f", node: 0, role: name },
    sort: IntegerSort,
  )
}

/// A term compared with a whole number.
fn against(
  mut terms: Terms,
  operator: Operator,
  left: TermId,
  right: Int,
) -> Result[TermId, TermError] {
  right_ := integer(mut terms, value: right)
  apply(mut terms, operator, arguments: [left, right_])
}

/// A fact of the sample definition's own code at a node.
fn own(term: TermId, node: Int) -> Fact {
  Fact { origin: OwnCode { node }, stamp: stamp("1"), term }
}

/// An obligation of the sample definition.
fn sample_obligation(facts: List[Fact], goal: TermId, node: Int) -> Obligation {
  Obligation {
    definition: "sample.f",
    code_hash: stamp("1"),
    stamp: stamp("2"),
    node,
    part: 0,
    facts,
    goal,
  }
}

/// Prints a check's result, and counts it when it failed.
fn check(mut failed: Int, label: String, passed: Bool) {
  if passed {
    print_line("  ok    " + label)
  } else {
    print_line("  FAIL  " + label)
    failed += 1
  }
}

/// `(x + 2) * (x + 2) > y`, made with its parts in one order or the other.
fn shared_sample(
  mut terms: Terms,
  reversed: Bool,
) -> Result[TermId, TermError] {
  if reversed {
    _ := whole(mut terms, name: "y")!
    _ := integer(mut terms, value: 7)
  }
  x := whole(mut terms, name: "x")!
  sum := against(mut terms, operator: Add, left: x, right: 2)!
  again := against(mut terms, operator: Add, left: x, right: 2)!
  if sum != again {
    return NoSuchTerm { id: again }
  }
  square := apply(mut terms, operator: Multiply, arguments: [sum, again])!
  y := whole(mut terms, name: "y")!
  apply(mut terms, operator: Greater, arguments: [square, y])
}

/// Whether equal terms get one id, a shared term is printed once, and a term's hash and text don't depend on the order terms were made in.
fn terms_are_shared() -> Bool {
  mut first := empty_terms()
  mut second := empty_terms()
  a := shared_sample(terms: mut first, reversed: false) except { return false }
  b := shared_sample(terms: mut second, reversed: true) except { return false }
  count := first.nodes.len()
  repeated := shared_sample(terms: mut first, reversed: false) except {
    return false
  }
  text := script(
    terms: first,
    assertions: [Assertion { name: "fact", term: a }],
  )
  repeated == a
    && first.nodes.len() == count
    && a != b
    && first.nodes[a].hash == second.nodes[b].hash
    && print_term(terms: first, id: a) == print_term(terms: second, id: b)
    && well_formed(first)
    && well_formed(second)
    && text.split("(+ |sample.f#0.x| 2)").len() == 2
}

/// Whether a term of the wrong sorts is refused.
fn wrong_sorts_are_refused() -> Bool {
  mut store := empty_terms()
  x := whole(terms: mut store, name: "x") except { return false }
  yes := boolean(terms: mut store, value: true)
  apply(terms: mut store, operator: Add, arguments: [x, yes]) is Err(_)
    && apply(terms: mut store, operator: Not, arguments: [x]) is Err(_)
    && apply(terms: mut store, operator: Add, arguments: [x, 99]) is Err(_)
    && unknown(
      terms: mut store,
      standing: Standing { definition: "sample.f", node: 0, role: "x" },
      sort: BooleanSort,
    ) is Err(_)
}

/// A query for the solver: `x > 2` and `x < 10`, with a goal that follows, one that doesn't, or one too hard for the budget.
fn solver_sample(
  mut terms: Terms,
  which: Int,
) -> Result[Obligation, TermError] {
  x := whole(mut terms, name: "x")!
  above := against(mut terms, operator: Greater, left: x, right: 2)!
  below := against(mut terms, operator: Less, left: x, right: 10)!
  goal := if which == 0 {
    square := apply(mut terms, operator: Multiply, arguments: [x, x])!
    against(mut terms, operator: Greater, left: square, right: 8)!
  } else if which == 1 {
    square := apply(mut terms, operator: Multiply, arguments: [x, x])!
    against(mut terms, operator: Greater, left: square, right: 20)!
  } else {
    y := whole(mut terms, name: "y")!
    z := whole(mut terms, name: "z")!
    cube_x := apply(mut terms, operator: Multiply, arguments: [x, x, x])!
    cube_y := apply(mut terms, operator: Multiply, arguments: [y, y, y])!
    cube_z := apply(mut terms, operator: Multiply, arguments: [z, z, z])!
    sum := apply(mut terms, operator: Add, arguments: [cube_x, cube_y, cube_z])!
    against(mut terms, operator: Distinct, left: sum, right: 114)!
  }
  sample_obligation(
    facts: [own(term: above, node: 1), own(term: below, node: 2)],
    goal,
    node: 3 + which,
  )
}

/// The three kinds of verdict, each asked of z3 through the ladder with no cache kept.
fn solver_verdicts(mut failed: Int, settings: Settings) {
  print_line("solver: one z3 process a query, 2 000 000 units")
  for which in 0..3 {
    mut store := empty_terms()
    mut cache := empty_cache(settings.prover)
    match solver_sample(terms: mut store, which) {
      Ok(obligation) => match decide(
        settings,
        terms: mut store,
        mut cache,
        obligation,
      ) {
        Ok(outcome) => {
          print_line("        " + verdict_text(outcome.verdict))
          expected := if which == 0 {
            match outcome.verdict {
              Proven { rung, core, .. } => rung == Solver && core.len() == 1,
              _ => false,
            }
          } else if which == 1 {
            match outcome.verdict {
              Refuted { model, .. } => model.len() == 1,
              _ => false,
            }
          } else {
            match outcome.verdict {
              Unknown { reason } => reason is BudgetSpent { .. },
              _ => false,
            }
          }
          label := if which == 0 {
            "a valid goal is proven, with its core"
          } else if which == 1 {
            "an invalid goal is refuted, with its model"
          } else {
            "a hard goal is unknown once the budget is spent"
          }
          check(mut failed, label, passed: expected)
        },
        Err(_) => check(
          mut failed,
          label: "the query's terms are made",
          passed: false,
        ),
      },
      Err(_) => check(
        mut failed,
        label: "the sample's terms are made",
        passed: false,
      ),
    }
  }
  check(
    mut failed,
    label: "an answer that is cut is no verdict",
    passed: read_answer("unsat\n(a b") is Failed { .. },
  )
  check(
    mut failed,
    label: "`unsat` with no core is no proof",
    passed: read_answer("unsat\n") is Failed { .. },
  )
  check(
    mut failed,
    label: "an error is never a yes",
    passed: !is_proven(
      verdict_of(
        answer: read_answer("(error \"no\")"),
        goal: goal_name(),
        budget: 10,
      ),
    ),
  )
}

/// An obligation with facts of five origins: `r > 4` from a callee's contract `r == x * x` and a refinement `x > 2`, beside three facts it does not need. `contract` picks the callee's contract, `other` the stamp of another callee.
fn cache_sample(
  mut terms: Terms,
  contract: Int,
  other: String,
) -> Result[Obligation, TermError] {
  x := whole(mut terms, name: "x")!
  r := whole(mut terms, name: "r")!
  y := whole(mut terms, name: "y")!
  w := whole(mut terms, name: "w")!
  result := if contract == 0 {
    apply(mut terms, operator: Multiply, arguments: [x, x])!
  } else if contract == 1 {
    apply(mut terms, operator: Multiply, arguments: [x, x, x])!
  } else {
    apply(mut terms, operator: Multiply, arguments: [x, y])!
  }
  promised := apply(mut terms, operator: Equal, arguments: [r, result])!
  refined := against(mut terms, operator: Greater, left: x, right: 2)!
  small := against(mut terms, operator: Less, left: y, right: 10)!
  natural := against(
    mut terms,
    operator: GreaterEqual,
    left: w,
    right: if other == stamp("5") {
      0
    } else {
      1
    },
  )!
  next := against(mut terms, operator: Add, left: y, right: 1)!
  path := apply(mut terms, operator: Less, arguments: [y, next])!
  goal := against(mut terms, operator: Greater, left: r, right: 4)!
  Obligation {
    definition: "sample.g",
    code_hash: stamp("1"),
    stamp: f"000000000000000000000000000000{contract}"
      + other.slice(from: 31, to: 32),
    node: 9,
    part: 0,
    facts: [
      Fact {
        origin: CalleeContract { callee: "sample.square" },
        stamp: stamp(f"{3 + contract}"),
        term: promised,
      },
      Fact {
        origin: TypeRefinement { refined: "sample.Large" },
        stamp: stamp("4"),
        term: refined,
      },
      Fact {
        origin: CalleeContract { callee: "sample.other" },
        stamp: other,
        term: natural,
      },
      own(term: small, node: 4),
      Fact { origin: PathNode { node: 5 }, stamp: stamp("1"), term: path },
    ],
    goal,
  }
}

/// One step of the cache's story: the obligation decided, its outcome printed and checked.
fn cache_step(
  mut failed: Int,
  settings: Settings,
  mut cache: ProofCache,
  label: String,
  expected: (Outcome) -> Bool,
  contract: Int,
  other: String,
) {
  mut store := empty_terms()
  match cache_sample(terms: mut store, contract, other) {
    Ok(obligation) => match decide(
      settings,
      terms: mut store,
      mut cache,
      obligation,
    ) {
      Ok(outcome) => {
        print_line(
          f"        {verdict_text(outcome.verdict)} ({how_text(outcome.how)})",
        )
        check(mut failed, label, passed: expected(outcome))
      },
      Err(_) => check(mut failed, label, passed: false),
    },
    Err(_) => check(mut failed, label, passed: false),
  }
}

/// The folder the sample cache is written in: this package's, when it is found from where the program runs.
fn proofs_folder() -> Option[String] {
  if is_folder("next/compiler-next/.next") {
    "next/compiler-next/.next"
  } else if is_folder(".next") {
    ".next"
  } else {
    None
  }
}

/// The proof cache: a verdict kept, used again while its stamps stand, its core asked again when one changes, the full query when the core no longer proves.
fn cache_story(mut failed: Int, settings: Settings) {
  print_line(
    "proof cache: verdicts by code hash, stamp and prover version; cores replayed",
  )
  mut cache := empty_cache(settings.prover)
  cache_step(
    mut failed,
    settings,
    mut cache,
    label: "first asked in full, proven by two of five facts",
    expected: outcome -> match outcome.verdict {
      Proven { core, .. } => core.len() == 2
        && outcome.how == ByFullQuery { fell_back: None },
      _ => false,
    },
    contract: 0,
    other: stamp("5"),
  )
  written := encode(cache)
  check(
    mut failed,
    label: "the cache's bytes read back as the cache",
    passed: decode(written) == Ok(cache),
  )
  check(
    mut failed,
    label: "a cut cache is refused",
    passed: decode(written.take(written.len() - 1)) is Err(_),
  )
  match proofs_folder() {
    Some(folder) => {
      saved := save(folder, cache)
      cache = load(folder, prover: settings.prover)
      check(
        mut failed,
        label: f"kept in {folder}/strata.proofs and read back",
        passed: saved is Ok(_) && cache.verdicts.len() == 1,
      )
      check(
        mut failed,
        label: "another prover's cache is not read",
        passed: load(folder, prover: "another prover").verdicts.len() == 0,
      )
    },
    None => print_line(
      "        (no package folder found: the file is not written)",
    ),
  }
  cache_step(
    mut failed,
    settings,
    mut cache,
    label: "the same code hash and stamp: the kept verdict, no solver",
    expected: outcome -> is_proven(outcome.verdict) && outcome.how == FromCache,
    contract: 0,
    other: stamp("5"),
  )
  cache_step(
    mut failed,
    settings,
    mut cache,
    label: "a callee it did not use changed: its core and that callee's fact",
    expected: outcome -> is_proven(outcome.verdict)
      && outcome.how == ByCore { sent: 3, of: 5 },
    contract: 0,
    other: stamp("6"),
  )
  cache_step(
    mut failed,
    settings,
    mut cache,
    label: "the callee it used changed: its core and the new contract",
    expected: outcome -> is_proven(outcome.verdict)
      && outcome.how == ByCore { sent: 2, of: 5 },
    contract: 1,
    other: stamp("6"),
  )
  cache_step(
    mut failed,
    settings,
    mut cache,
    label: "the core no longer proves it: the full query, refuted",
    expected: outcome -> outcome.verdict is Refuted { .. }
      && match outcome.how {
        ByFullQuery { fell_back } => fell_back is Some(_),
        _ => false,
      },
    contract: 2,
    other: stamp("6"),
  )
}

/// A sample for rung 1: its name, and its obligation.
fn static_sample(
  mut terms: Terms,
  which: Int,
) -> Result[(String, Obligation), TermError] {
  x := whole(mut terms, name: "x")!
  y := whole(mut terms, name: "y")!
  z := whole(mut terms, name: "z")!
  if which == 0 {
    fact := against(mut terms, operator: Greater, left: x, right: 2)!
    goal := against(mut terms, operator: Greater, left: x, right: 0)!
    return (
      "a range: x > 2 gives x > 0",
      sample_obligation(facts: [own(term: fact, node: 1)], goal, node: 2),
    )
  }
  if which == 1 {
    fact := against(mut terms, operator: Greater, left: x, right: 2)!
    goal := against(mut terms, operator: Distinct, left: x, right: 0)!
    return (
      "nonzero: x > 2 gives x != 0",
      sample_obligation(facts: [own(term: fact, node: 1)], goal, node: 2),
    )
  }
  if which == 2 {
    first := apply(mut terms, operator: LessEqual, arguments: [x, y])!
    second := apply(mut terms, operator: Less, arguments: [y, z])!
    goal := apply(mut terms, operator: Less, arguments: [x, z])!
    return (
      "differences: x <= y and y < z give x < z",
      sample_obligation(
        facts: [own(term: first, node: 1), own(term: second, node: 2)],
        goal,
        node: 3,
      ),
    )
  }
  if which == 3 {
    left := apply(mut terms, operator: Subtract, arguments: [x, y])!
    first := against(mut terms, operator: LessEqual, left, right: 3)!
    right := apply(mut terms, operator: Subtract, arguments: [y, z])!
    second := against(mut terms, operator: LessEqual, left: right, right: 4)!
    whole_difference := apply(mut terms, operator: Subtract, arguments: [x, z])!
    goal := against(
      mut terms,
      operator: LessEqual,
      left: whole_difference,
      right: 7,
    )!
    return (
      "differences: x - y <= 3 and y - z <= 4 give x - z <= 7",
      sample_obligation(
        facts: [own(term: first, node: 1), own(term: second, node: 2)],
        goal,
        node: 3,
      ),
    )
  }
  if which == 4 {
    sum := apply(mut terms, operator: Add, arguments: [x, y])!
    first := against(mut terms, operator: LessEqual, left: sum, right: 10)!
    second := against(mut terms, operator: GreaterEqual, left: x, right: 3)!
    goal := against(mut terms, operator: LessEqual, left: y, right: 7)!
    return (
      "linear: x + y <= 10 and x >= 3 give y <= 7",
      sample_obligation(
        facts: [own(term: first, node: 1), own(term: second, node: 2)],
        goal,
        node: 3,
      ),
    )
  }
  if which == 5 || which == 6 {
    items := unknown(
      mut terms,
      standing: Standing { definition: "sample.f", node: 0, role: "items" },
      sort: SequenceSort { element: IntegerSort },
    )!
    length := apply(mut terms, operator: SequenceLength, arguments: [items])!
    if which == 6 {
      goal := against(
        mut terms,
        operator: GreaterEqual,
        left: length,
        right: 0,
      )!
      return (
        "lengths: len(items) >= 0 with no fact",
        sample_obligation(facts: [], goal, node: 3),
      )
    }
    first := against(mut terms, operator: GreaterEqual, left: x, right: 0)!
    last := against(mut terms, operator: Subtract, left: length, right: 1)!
    second := apply(mut terms, operator: LessEqual, arguments: [x, last])!
    low := against(mut terms, operator: GreaterEqual, left: x, right: 0)!
    high := apply(mut terms, operator: Less, arguments: [x, length])!
    goal := apply(mut terms, operator: And, arguments: [low, high])!
    return (
      "an index in range: 0 <= x <= len(items) - 1",
      sample_obligation(
        facts: [own(term: first, node: 1), own(term: second, node: 2)],
        goal,
        node: 3,
      ),
    )
  }
  if which == 7 {
    declare_datatype(
      mut terms,
      declaration: DatatypeDeclaration {
        name: "sample.Shape",
        constructors: [
          ConstructorDeclaration {
            name: "Circle",
            fields: [FieldDeclaration { name: "radius", sort: IntegerSort }],
          },
          ConstructorDeclaration { name: "Dot", fields: [] },
        ],
      },
    )!
    shape := unknown(
      mut terms,
      standing: Standing { definition: "sample.f", node: 0, role: "shape" },
      sort: DatatypeSort { name: "sample.Shape" },
    )!
    round := apply(
      mut terms,
      operator: IsConstructor {
        datatype: "sample.Shape",
        constructor: "Circle",
      },
      arguments: [shape],
    )!
    dot := apply(
      mut terms,
      operator: IsConstructor { datatype: "sample.Shape", constructor: "Dot" },
      arguments: [shape],
    )!
    goal := apply(mut terms, operator: Not, arguments: [dot])!
    return (
      "variants: made by Circle, so not by Dot",
      sample_obligation(facts: [own(term: round, node: 1)], goal, node: 3),
    )
  }
  if which == 8 {
    flag := unknown(
      mut terms,
      standing: Standing { definition: "sample.f", node: 0, role: "ready" },
      sort: BooleanSort,
    )!
    large := against(mut terms, operator: Greater, left: x, right: 5)!
    rule := apply(mut terms, operator: Implies, arguments: [flag, large])!
    goal := against(mut terms, operator: Greater, left: x, right: 0)!
    return (
      "Booleans: ready, and ready ==> x > 5, give x > 0",
      sample_obligation(
        facts: [own(term: flag, node: 1), own(term: rule, node: 2)],
        goal,
        node: 3,
      ),
    )
  }
  if which == 9 {
    first := against(mut terms, operator: GreaterEqual, left: x, right: 0)!
    second := against(mut terms, operator: Distinct, left: x, right: 0)!
    goal := against(mut terms, operator: GreaterEqual, left: x, right: 1)!
    return (
      "nonzero moves a range's end: x >= 0 and x != 0 give x >= 1",
      sample_obligation(
        facts: [own(term: first, node: 1), own(term: second, node: 2)],
        goal,
        node: 3,
      ),
    )
  }
  if which == 10 {
    fact := against(mut terms, operator: Greater, left: x, right: 2)!
    goal := against(mut terms, operator: Greater, left: x, right: 5)!
    return (
      "refuted: x > 2 does not give x > 5",
      sample_obligation(facts: [own(term: fact, node: 1)], goal, node: 2),
    )
  }
  if which == 11 {
    first := against(mut terms, operator: Greater, left: x, right: 2)!
    second := against(mut terms, operator: Less, left: x, right: 1)!
    goal := boolean(mut terms, value: false)
    return (
      "facts that contradict: x > 2 and x < 1",
      sample_obligation(
        facts: [own(term: first, node: 1), own(term: second, node: 2)],
        goal,
        node: 3,
      ),
    )
  }
  if which == 12 {
    square := apply(mut terms, operator: Multiply, arguments: [x, x])!
    first := apply(mut terms, operator: Equal, arguments: [y, square])!
    second := against(mut terms, operator: Greater, left: x, right: 2)!
    goal := against(mut terms, operator: Greater, left: y, right: 4)!
    return (
      "passed up: y == x * x and x > 2 give y > 4",
      sample_obligation(
        facts: [own(term: first, node: 1), own(term: second, node: 2)],
        goal,
        node: 3,
      ),
    )
  }
  double := against(mut terms, operator: Multiply, left: x, right: 2)!
  triple := against(mut terms, operator: Multiply, left: y, right: 3)!
  sum := apply(mut terms, operator: Add, arguments: [double, triple])!
  first := against(mut terms, operator: LessEqual, left: sum, right: 12)!
  second := against(mut terms, operator: GreaterEqual, left: x, right: 0)!
  goal := against(mut terms, operator: LessEqual, left: y, right: 4)!
  (
    "passed up: 2x + 3y <= 12 and x >= 0 give y <= 4",
    sample_obligation(
      facts: [own(term: first, node: 1), own(term: second, node: 2)],
      goal,
      node: 3,
    ),
  )
}

/// The number of samples for rung 1.
fn static_sample_count() -> Int {
  14
}

/// Rung 1 on each sample, beside z3 on the same obligation: what rung 1 proves z3 proves, and what it refutes z3 refutes.
fn static_beside_solver(mut failed: Int, settings: Settings) {
  print_line("rung 1: one pass, no search; each answer beside z3's")
  mut decided := 0
  for which in 0..static_sample_count() {
    mut store := empty_terms()
    match static_sample(terms: mut store, which) {
      Ok(sample) => {
        (name, obligation) := sample
        first := static_verdict(terms: store, obligation)
        mut cache := empty_cache(settings.prover)
        second := decide(
          settings: Settings { ...settings, only: Solver },
          terms: mut store,
          mut cache,
          obligation,
        )
        match second {
          Ok(outcome) => {
            agree := match first {
              Some(Proven { .. }) => is_proven(outcome.verdict),
              Some(Refuted { .. }) => outcome.verdict is Refuted { .. },
              Some(_) => false,
              None => true,
            }
            mine := match first {
              Some(found) => {
                decided += 1
                verdict_text(found)
              },
              None => "passed up",
            }
            check(
              mut failed,
              label: f"{name}: {mine}; z3: {verdict_text(outcome.verdict)}",
              passed: agree,
            )
          },
          Err(_) => check(mut failed, label: name, passed: false),
        }
      },
      Err(_) => check(
        mut failed,
        label: f"sample {which} is made",
        passed: false,
      ),
    }
  }
  check(
    mut failed,
    label: f"rung 1 decided {decided} of {static_sample_count()}",
    passed: decided == 12,
  )
}

/// `--rung static` lets rung 1 alone decide: what it passes up stays unknown.
fn one_rung_alone(mut failed: Int, settings: Settings) {
  mut store := empty_terms()
  mut cache := empty_cache(settings.prover)
  match static_sample(terms: mut store, which: 12) {
    Ok(sample) => match decide(
      settings: Settings { ...settings, only: Static },
      terms: mut store,
      mut cache,
      obligation: sample.1,
    ) {
      Ok(outcome) => check(
        mut failed,
        label: "with rung 1 alone, what it passes up is unknown",
        passed: outcome.verdict is Unknown { .. } && cache.verdicts.len() == 0,
      ),
      Err(_) => check(mut failed, label: "with rung 1 alone", passed: false),
    },
    Err(_) => check(mut failed, label: "with rung 1 alone", passed: false),
  }
}

/// The obligations of two sample definitions, as the walk over a stored definition will state them: `sample.half` ends, `sample.search` is not known to.
fn stated_sample(mut _terms: Terms) -> Result[List[Stated], TermError] {
  mut stated: List[Stated] = []
  for which in [0, 5, 12] {
    (_, obligation) := static_sample(terms: mut _terms, which)!
    kind := if which == 0 {
      DivisorNotZero
    } else if which == 5 {
      IndexInRange
    } else {
      EnsuresAtReturn
    }
    mut stated.push(
      Stated {
        kind,
        obligation: Obligation {
          ...obligation,
          definition: "sample.half",
          node: 10 + which,
        },
        blocked: None,
      },
    )
  }
  x := whole(terms: mut _terms, name: "x")!
  positive := against(terms: mut _terms, operator: Greater, left: x, right: 0)!
  smaller := against(terms: mut _terms, operator: Subtract, left: x, right: 1)!
  below := apply(terms: mut _terms, operator: Less, arguments: [smaller, x])!
  natural := against(
    terms: mut _terms,
    operator: GreaterEqual,
    left: smaller,
    right: 0,
  )!
  shrinks := apply(
    terms: mut _terms,
    operator: And,
    arguments: [below, natural],
  )!
  mut stated.push(
    Stated {
      kind: Terminates,
      obligation: Obligation {
        ...sample_obligation(
          facts: [own(term: positive, node: 1)],
          goal: shrinks,
          node: 30,
        ),
        definition: "sample.half",
      },
      blocked: None,
    },
  )
  (_, ensured) := static_sample(terms: mut _terms, which: 12)!
  mut stated.push(
    Stated {
      kind: EnsuresAtReturn,
      obligation: Obligation {
        ...ensured,
        definition: "sample.search",
        node: 7,
      },
      blocked: None,
    },
  )
  hard := solver_sample(terms: mut _terms, which: 2)!
  mut stated.push(
    Stated {
      kind: Terminates,
      obligation: Obligation { ...hard, definition: "sample.search", node: 8 },
      blocked: None,
    },
  )
  (_, contradicting) := static_sample(terms: mut _terms, which: 11)!
  mut stated.push(
    Stated {
      kind: RequiresCanBeMet,
      obligation: Obligation {
        ...contradicting,
        definition: "sample.search",
        node: 2,
      },
      blocked: None,
    },
  )
  stated
}

/// `verify` over the sample obligations: a line each with its rung, the counts, and what `--require proven` accepts.
fn verify_story(mut failed: Int, settings: Settings, options: Options) {
  print_line(
    "verify: each obligation up the ladder, its verdict with its rung, the counts",
  )
  mut store := empty_terms()
  mut cache := empty_cache(settings.prover)
  stated := stated_sample(mut store) except {
    check(mut failed, label: "the sample obligations are made", passed: false)
    return
  }
  lines := verify_stated(
    settings: Settings { ...settings, only: options.rung },
    terms: mut store,
    mut cache,
    stated,
  )
  for line in report(lines) {
    print_line("        " + line)
  }
  counts := counts_of(lines)
  if options.rung is None {
    check(
      mut failed,
      label: "an `ensures` is proven outright only where termination is",
      passed: counts.proven == 4
        && counts.proven_if_it_ends == 1
        && counts.unknown == 1,
    )
    check(
      mut failed,
      label: "a `requires` no value meets is found",
      passed: counts.refuted == 1,
    )
  }
  check(
    mut failed,
    label: "`--require proven` accepts nothing but proven",
    passed: !accepted(
      counts,
      options: Options { ...options, require_proven: true },
    ),
  )
}

/// Runs every sample; the number of checks that failed.
pub fn run_samples(_arguments: List[String]) -> Int {
  mut failed := 0
  options := read_options(_arguments) except problem {
    print_line(problem)
    return 1
  }
  print_line("terms: hash-consed, printed once")
  check(
    mut failed,
    label: "equal terms get one id, one hash in any order, and are printed once",
    passed: terms_are_shared(),
  )
  check(
    mut failed,
    label: "a term of the wrong sorts is refused",
    passed: wrong_sorts_are_refused(),
  )
  z3 := find_solver(_arguments) except problem {
    print_line(problem)
    return failed + 1
  }
  settings := Settings {
    solver: z3,
    budget: default_budget(),
    prover: prover_version(),
    only: None,
  }
  solver_verdicts(mut failed, settings)
  cache_story(mut failed, settings)
  static_beside_solver(mut failed, settings)
  one_rung_alone(mut failed, settings)
  verify_story(mut failed, settings, options)
  print_line(if failed == 0 {
    "all checks passed"
  } else {
    f"{failed} checks failed"
  })
  failed
}

test equal_terms_share_an_id {
  assert terms_are_shared()
}

test wrong_sorts_make_no_term {
  assert wrong_sorts_are_refused()
}

test an_answer_that_is_cut_is_no_verdict {
  assert read_answer("unsat\n(a b") is Failed { .. }
  assert read_answer("sat\n") is Failed { .. }
  assert read_answer("unsat\n(a |b c|)\n(:rlimit 12)")
    == Unsatisfiable { core: ["a", "b c"], units: 12 }
}

test rung_one_proves_ranges_and_refutes_in_a_checked_world {
  mut store := empty_terms()
  match static_sample(terms: mut store, which: 0) {
    Ok(sample) => {
      assert static_verdict(
        terms: store,
        obligation: sample.1,
      ) is Some(Proven { .. })
    },
    Err(_) => {
      assert false
    },
  }
  mut other := empty_terms()
  match static_sample(terms: mut other, which: 10) {
    Ok(sample) => {
      assert static_verdict(
        terms: other,
        obligation: sample.1,
      ) is Some(Refuted { .. })
    },
    Err(_) => {
      assert false
    },
  }
}
