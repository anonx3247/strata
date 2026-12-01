//! The prover's parts run on sample terms: hash-consed terms, the three kinds of verdict from z3, the proof cache with a core replayed, and rung 1 beside z3.
//! `prover [--z3 PATH] [--rung static|z3|kernel]`: `--rung` is for the last part, `verify` over sample obligations. The exit code is the number of checks that failed.

use core.interim.{print_line, is_folder}

use smt_terms.{
  Terms, TermId, TermError, NoSuchTerm, Operator, IntegerSort, BooleanSort, SequenceSort, DatatypeSort,
  Standing, Assertion, DatatypeDeclaration, ConstructorDeclaration, FieldDeclaration,
  Not, And, Implies, Add, Subtract, Multiply, Less, LessEqual, Greater, GreaterEqual, Equal, Distinct,
  SequenceLength, IsConstructor,
  empty_terms, unknown, integer, boolean, apply, declare_datatype, script, print_term, well_formed,
}

use solver.{find_solver, default_budget, read_answer, Unsatisfiable, Failed}

use verdict.{Proven, Refuted, Unknown, BudgetSpent, Static, Solver, verdict_of, verdict_text, is_proven}

use facts.{Fact, Obligation, CalleeContract, TypeRefinement, OwnCode, PathNode, goal_name}

use proof_cache.{ProofCache, empty_cache, prover_version, encode, decode, load, save}

use ladder.{Settings, Outcome, FromCache, ByCore, ByFullQuery, decide, how_text, static_verdict}

use obligations.{Stated, DivisorNotZero, IndexInRange, EnsuresAtReturn, Terminates, RequiresCanBeMet}

use verify.{Options, read_options, verify_stated, counts_of, accepted, report}

/// A stamp for a sample: 31 zeros and a digit.
fn stamp(_digit: String) -> String {
  "0000000000000000000000000000000" + _digit
}

/// The integer unknown of a sample's variable.
fn whole(mut _terms: Terms, _name: String) -> Result[TermId, TermError] {
  unknown(mut _terms, Standing { definition: "sample.f", node: 0, role: _name }, IntegerSort)
}

/// A term compared with a whole number.
fn against(mut _terms: Terms, _operator: Operator, _left: TermId, _right: Int) -> Result[TermId, TermError] {
  right := integer(mut _terms, _right)
  apply(mut _terms, _operator, [_left, right])
}

/// A fact of the sample definition's own code at a node.
fn own(_term: TermId, node: Int) -> Fact {
  Fact { origin: OwnCode { node }, stamp: stamp("1"), term: _term }
}

/// An obligation of the sample definition.
fn sample_obligation(_facts: List[Fact], goal: TermId, node: Int) -> Obligation {
  Obligation { definition: "sample.f", code_hash: stamp("1"), stamp: stamp("2"), node, part: 0, facts: _facts, goal }
}

/// Prints a check's result, and counts it when it failed.
fn check(mut _failed: Int, _label: String, _passed: Bool) {
  if _passed {
    print_line("  ok    " + _label)
  } else {
    print_line("  FAIL  " + _label)
    _failed += 1
  }
}

/// `(x + 2) * (x + 2) > y`, made with its parts in one order or the other.
fn shared_sample(mut _terms: Terms, reversed: Bool) -> Result[TermId, TermError] {
  if reversed {
    _ := whole(mut _terms, "y")!
    _ := integer(mut _terms, 7)
  }
  x := whole(mut _terms, "x")!
  sum := against(mut _terms, Add, x, 2)!
  again := against(mut _terms, Add, x, 2)!
  if sum != again {
    return Err(NoSuchTerm { id: again })
  }
  square := apply(mut _terms, Multiply, [sum, again])!
  y := whole(mut _terms, "y")!
  apply(mut _terms, Greater, [square, y])
}

/// Whether equal terms get one id, a shared term is printed once, and a term's hash and text don't depend on the order terms were made in.
fn terms_are_shared() -> Bool {
  mut first := empty_terms()
  mut second := empty_terms()
  a := shared_sample(mut first, reversed: false) except {
    return false
  }
  b := shared_sample(mut second, reversed: true) except {
    return false
  }
  count := first.nodes.len()
  repeated := shared_sample(mut first, reversed: false) except {
    return false
  }
  text := script(first, [Assertion { name: "fact", term: a }])
  repeated == a && first.nodes.len() == count && a != b
    && first.nodes[a].hash == second.nodes[b].hash
    && print_term(first, a) == print_term(second, b)
    && well_formed(first) && well_formed(second)
    && text.split("(+ |sample.f#0.x| 2)").len() == 2
}

/// Whether a term of the wrong sorts is refused.
fn wrong_sorts_are_refused() -> Bool {
  mut store := empty_terms()
  x := whole(mut store, "x") except {
    return false
  }
  yes := boolean(mut store, true)
  apply(mut store, Add, [x, yes]) is Err(_) && apply(mut store, Not, [x]) is Err(_) && apply(mut store, Add, [x, 99]) is Err(_)
    && unknown(mut store, Standing { definition: "sample.f", node: 0, role: "x" }, BooleanSort) is Err(_)
}

/// A query for the solver: `x > 2` and `x < 10`, with a goal that follows, one that doesn't, or one too hard for the budget.
fn solver_sample(mut _terms: Terms, _which: Int) -> Result[Obligation, TermError] {
  x := whole(mut _terms, "x")!
  above := against(mut _terms, Greater, x, 2)!
  below := against(mut _terms, Less, x, 10)!
  goal := if _which == 0 {
    square := apply(mut _terms, Multiply, [x, x])!
    against(mut _terms, Greater, square, 8)!
  } else if _which == 1 {
    square := apply(mut _terms, Multiply, [x, x])!
    against(mut _terms, Greater, square, 20)!
  } else {
    y := whole(mut _terms, "y")!
    z := whole(mut _terms, "z")!
    cube_x := apply(mut _terms, Multiply, [x, x, x])!
    cube_y := apply(mut _terms, Multiply, [y, y, y])!
    cube_z := apply(mut _terms, Multiply, [z, z, z])!
    sum := apply(mut _terms, Add, [cube_x, cube_y, cube_z])!
    against(mut _terms, Distinct, sum, 114)!
  }
  Ok(sample_obligation([own(above, node: 1), own(below, node: 2)], goal, node: 3 + _which))
}

/// The three kinds of verdict, each asked of z3 through the ladder with no cache kept.
fn solver_verdicts(mut _failed: Int, _settings: Settings) {
  print_line("solver: one z3 process a query, 2 000 000 units")
  for which in 0..3 {
    mut store := empty_terms()
    mut cache := empty_cache(_settings.prover)
    match solver_sample(mut store, which) {
      Ok(obligation) => match decide(_settings, mut store, mut cache, obligation) {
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
          check(mut _failed, label, expected)
        },
        Err(_) => check(mut _failed, "the query's terms are made", false),
      },
      Err(_) => check(mut _failed, "the sample's terms are made", false),
    }
  }
  check(mut _failed, "an answer that is cut is no verdict", read_answer("unsat\n(a b") is Failed { .. })
  check(mut _failed, "`unsat` with no core is no proof", read_answer("unsat\n") is Failed { .. })
  check(mut _failed, "an error is never a yes", !is_proven(verdict_of(read_answer("(error \"no\")"), goal: goal_name(), budget: 10)))
}

/// An obligation with facts of five origins: `r > 4` from a callee's contract `r == x * x` and a refinement `x > 2`, beside three facts it does not need. `contract` picks the callee's contract, `other` the stamp of another callee.
fn cache_sample(mut _terms: Terms, contract: Int, other: String) -> Result[Obligation, TermError] {
  x := whole(mut _terms, "x")!
  r := whole(mut _terms, "r")!
  y := whole(mut _terms, "y")!
  w := whole(mut _terms, "w")!
  result := if contract == 0 {
    apply(mut _terms, Multiply, [x, x])!
  } else if contract == 1 {
    apply(mut _terms, Multiply, [x, x, x])!
  } else {
    apply(mut _terms, Multiply, [x, y])!
  }
  promised := apply(mut _terms, Equal, [r, result])!
  refined := against(mut _terms, Greater, x, 2)!
  small := against(mut _terms, Less, y, 10)!
  natural := against(mut _terms, GreaterEqual, w, if other == stamp("5") { 0 } else { 1 })!
  next := against(mut _terms, Add, y, 1)!
  path := apply(mut _terms, Less, [y, next])!
  goal := against(mut _terms, Greater, r, 4)!
  Ok(Obligation {
    definition: "sample.g",
    code_hash: stamp("1"),
    stamp: f"000000000000000000000000000000{contract}" + other.slice(31, 32),
    node: 9,
    part: 0,
    facts: [
      Fact { origin: CalleeContract { callee: "sample.square" }, stamp: stamp(f"{3 + contract}"), term: promised },
      Fact { origin: TypeRefinement { refined: "sample.Large" }, stamp: stamp("4"), term: refined },
      Fact { origin: CalleeContract { callee: "sample.other" }, stamp: other, term: natural },
      own(small, node: 4),
      Fact { origin: PathNode { node: 5 }, stamp: stamp("1"), term: path },
    ],
    goal,
  })
}

/// One step of the cache's story: the obligation decided, its outcome printed and checked.
fn cache_step(mut _failed: Int, _settings: Settings, mut _cache: ProofCache, _label: String, _expected: (Outcome) -> Bool, contract: Int, other: String) {
  mut store := empty_terms()
  match cache_sample(mut store, contract, other) {
    Ok(obligation) => match decide(_settings, mut store, mut _cache, obligation) {
      Ok(outcome) => {
        print_line(f"        {verdict_text(outcome.verdict)} ({how_text(outcome.how)})")
        check(mut _failed, _label, _expected(outcome))
      },
      Err(_) => check(mut _failed, _label, false),
    },
    Err(_) => check(mut _failed, _label, false),
  }
}

/// The folder the sample cache is written in: this package's, when it is found from where the program runs.
fn proofs_folder() -> Option[String] {
  if is_folder("next/compiler-next/.next") {
    Some("next/compiler-next/.next")
  } else if is_folder(".next") {
    Some(".next")
  } else {
    None
  }
}

/// The proof cache: a verdict kept, used again while its stamps stand, its core asked again when one changes, the full query when the core no longer proves.
fn cache_story(mut _failed: Int, _settings: Settings) {
  print_line("proof cache: verdicts by code hash, stamp and prover version; cores replayed")
  mut cache := empty_cache(_settings.prover)
  cache_step(mut _failed, _settings, mut cache, "first asked in full, proven by two of five facts", outcome -> match outcome.verdict {
    Proven { core, .. } => core.len() == 2 && outcome.how == ByFullQuery { fell_back: None },
    _ => false,
  }, contract: 0, other: stamp("5"))
  written := encode(cache)
  check(mut _failed, "the cache's bytes read back as the cache", decode(written) == Ok(cache))
  check(mut _failed, "a cut cache is refused", decode(written.take(written.len() - 1)) is Err(_))
  match proofs_folder() {
    Some(folder) => {
      saved := save(folder, cache)
      cache = load(folder, prover: _settings.prover)
      check(mut _failed, f"kept in {folder}/strata.proofs and read back", saved is Ok(_) && cache.verdicts.len() == 1)
      check(mut _failed, "another prover's cache is not read", load(folder, prover: "another prover").verdicts.len() == 0)
    },
    None => print_line("        (no package folder found: the file is not written)"),
  }
  cache_step(mut _failed, _settings, mut cache, "the same code hash and stamp: the kept verdict, no solver", outcome -> is_proven(outcome.verdict) && outcome.how == FromCache, contract: 0, other: stamp("5"))
  cache_step(mut _failed, _settings, mut cache, "a callee it did not use changed: its core and that callee's fact", outcome -> is_proven(outcome.verdict) && outcome.how == ByCore { sent: 3, of: 5 }, contract: 0, other: stamp("6"))
  cache_step(mut _failed, _settings, mut cache, "the callee it used changed: its core and the new contract", outcome -> is_proven(outcome.verdict) && outcome.how == ByCore { sent: 2, of: 5 }, contract: 1, other: stamp("6"))
  cache_step(mut _failed, _settings, mut cache, "the core no longer proves it: the full query, refuted", outcome -> outcome.verdict is Refuted { .. } && match outcome.how {
    ByFullQuery { fell_back } => fell_back is Some(_),
    _ => false,
  }, contract: 2, other: stamp("6"))
}

/// A sample for rung 1: its name, and its obligation.
fn static_sample(mut _terms: Terms, _which: Int) -> Result[(String, Obligation), TermError] {
  x := whole(mut _terms, "x")!
  y := whole(mut _terms, "y")!
  z := whole(mut _terms, "z")!
  if _which == 0 {
    fact := against(mut _terms, Greater, x, 2)!
    goal := against(mut _terms, Greater, x, 0)!
    return Ok(("a range: x > 2 gives x > 0", sample_obligation([own(fact, node: 1)], goal, node: 2)))
  }
  if _which == 1 {
    fact := against(mut _terms, Greater, x, 2)!
    goal := against(mut _terms, Distinct, x, 0)!
    return Ok(("nonzero: x > 2 gives x != 0", sample_obligation([own(fact, node: 1)], goal, node: 2)))
  }
  if _which == 2 {
    first := apply(mut _terms, LessEqual, [x, y])!
    second := apply(mut _terms, Less, [y, z])!
    goal := apply(mut _terms, Less, [x, z])!
    return Ok(("differences: x <= y and y < z give x < z", sample_obligation([own(first, node: 1), own(second, node: 2)], goal, node: 3)))
  }
  if _which == 3 {
    left := apply(mut _terms, Subtract, [x, y])!
    first := against(mut _terms, LessEqual, left, 3)!
    right := apply(mut _terms, Subtract, [y, z])!
    second := against(mut _terms, LessEqual, right, 4)!
    whole_difference := apply(mut _terms, Subtract, [x, z])!
    goal := against(mut _terms, LessEqual, whole_difference, 7)!
    return Ok(("differences: x - y <= 3 and y - z <= 4 give x - z <= 7", sample_obligation([own(first, node: 1), own(second, node: 2)], goal, node: 3)))
  }
  if _which == 4 {
    sum := apply(mut _terms, Add, [x, y])!
    first := against(mut _terms, LessEqual, sum, 10)!
    second := against(mut _terms, GreaterEqual, x, 3)!
    goal := against(mut _terms, LessEqual, y, 7)!
    return Ok(("linear: x + y <= 10 and x >= 3 give y <= 7", sample_obligation([own(first, node: 1), own(second, node: 2)], goal, node: 3)))
  }
  if _which == 5 || _which == 6 {
    items := unknown(mut _terms, Standing { definition: "sample.f", node: 0, role: "items" }, SequenceSort { element: IntegerSort })!
    length := apply(mut _terms, SequenceLength, [items])!
    if _which == 6 {
      goal := against(mut _terms, GreaterEqual, length, 0)!
      return Ok(("lengths: len(items) >= 0 with no fact", sample_obligation([], goal, node: 3)))
    }
    first := against(mut _terms, GreaterEqual, x, 0)!
    last := against(mut _terms, Subtract, length, 1)!
    second := apply(mut _terms, LessEqual, [x, last])!
    low := against(mut _terms, GreaterEqual, x, 0)!
    high := apply(mut _terms, Less, [x, length])!
    goal := apply(mut _terms, And, [low, high])!
    return Ok(("an index in range: 0 <= x <= len(items) - 1", sample_obligation([own(first, node: 1), own(second, node: 2)], goal, node: 3)))
  }
  if _which == 7 {
    declare_datatype(mut _terms, DatatypeDeclaration {
      name: "sample.Shape",
      constructors: [
        ConstructorDeclaration { name: "Circle", fields: [FieldDeclaration { name: "radius", sort: IntegerSort }] },
        ConstructorDeclaration { name: "Dot", fields: [] },
      ],
    })!
    shape := unknown(mut _terms, Standing { definition: "sample.f", node: 0, role: "shape" }, DatatypeSort { name: "sample.Shape" })!
    round := apply(mut _terms, IsConstructor { datatype: "sample.Shape", constructor: "Circle" }, [shape])!
    dot := apply(mut _terms, IsConstructor { datatype: "sample.Shape", constructor: "Dot" }, [shape])!
    goal := apply(mut _terms, Not, [dot])!
    return Ok(("variants: made by Circle, so not by Dot", sample_obligation([own(round, node: 1)], goal, node: 3)))
  }
  if _which == 8 {
    flag := unknown(mut _terms, Standing { definition: "sample.f", node: 0, role: "ready" }, BooleanSort)!
    large := against(mut _terms, Greater, x, 5)!
    rule := apply(mut _terms, Implies, [flag, large])!
    goal := against(mut _terms, Greater, x, 0)!
    return Ok(("Booleans: ready, and ready ==> x > 5, give x > 0", sample_obligation([own(flag, node: 1), own(rule, node: 2)], goal, node: 3)))
  }
  if _which == 9 {
    first := against(mut _terms, GreaterEqual, x, 0)!
    second := against(mut _terms, Distinct, x, 0)!
    goal := against(mut _terms, GreaterEqual, x, 1)!
    return Ok(("nonzero moves a range's end: x >= 0 and x != 0 give x >= 1", sample_obligation([own(first, node: 1), own(second, node: 2)], goal, node: 3)))
  }
  if _which == 10 {
    fact := against(mut _terms, Greater, x, 2)!
    goal := against(mut _terms, Greater, x, 5)!
    return Ok(("refuted: x > 2 does not give x > 5", sample_obligation([own(fact, node: 1)], goal, node: 2)))
  }
  if _which == 11 {
    first := against(mut _terms, Greater, x, 2)!
    second := against(mut _terms, Less, x, 1)!
    goal := boolean(mut _terms, false)
    return Ok(("facts that contradict: x > 2 and x < 1", sample_obligation([own(first, node: 1), own(second, node: 2)], goal, node: 3)))
  }
  if _which == 12 {
    square := apply(mut _terms, Multiply, [x, x])!
    first := apply(mut _terms, Equal, [y, square])!
    second := against(mut _terms, Greater, x, 2)!
    goal := against(mut _terms, Greater, y, 4)!
    return Ok(("passed up: y == x * x and x > 2 give y > 4", sample_obligation([own(first, node: 1), own(second, node: 2)], goal, node: 3)))
  }
  double := against(mut _terms, Multiply, x, 2)!
  triple := against(mut _terms, Multiply, y, 3)!
  sum := apply(mut _terms, Add, [double, triple])!
  first := against(mut _terms, LessEqual, sum, 12)!
  second := against(mut _terms, GreaterEqual, x, 0)!
  goal := against(mut _terms, LessEqual, y, 4)!
  Ok(("passed up: 2x + 3y <= 12 and x >= 0 give y <= 4", sample_obligation([own(first, node: 1), own(second, node: 2)], goal, node: 3)))
}

/// The number of samples for rung 1.
fn static_sample_count() -> Int {
  14
}

/// Rung 1 on each sample, beside z3 on the same obligation: what rung 1 proves z3 proves, and what it refutes z3 refutes.
fn static_beside_solver(mut _failed: Int, _settings: Settings) {
  print_line("rung 1: one pass, no search; each answer beside z3's")
  mut decided := 0
  for which in 0..static_sample_count() {
    mut store := empty_terms()
    match static_sample(mut store, which) {
      Ok(sample) => {
        (name, obligation) := sample
        first := static_verdict(store, obligation)
        mut cache := empty_cache(_settings.prover)
        second := decide(Settings { ..._settings, only: Some(Solver) }, mut store, mut cache, obligation)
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
            check(mut _failed, f"{name}: {mine}; z3: {verdict_text(outcome.verdict)}", agree)
          },
          Err(_) => check(mut _failed, name, false),
        }
      },
      Err(_) => check(mut _failed, f"sample {which} is made", false),
    }
  }
  check(mut _failed, f"rung 1 decided {decided} of {static_sample_count()}", decided == 12)
}

/// `--rung static` lets rung 1 alone decide: what it passes up stays unknown.
fn one_rung_alone(mut _failed: Int, _settings: Settings) {
  mut store := empty_terms()
  mut cache := empty_cache(_settings.prover)
  match static_sample(mut store, 12) {
    Ok(sample) => match decide(Settings { ..._settings, only: Some(Static) }, mut store, mut cache, sample.1) {
      Ok(outcome) => check(mut _failed, "with rung 1 alone, what it passes up is unknown", outcome.verdict is Unknown { .. } && cache.verdicts.len() == 0),
      Err(_) => check(mut _failed, "with rung 1 alone", false),
    },
    Err(_) => check(mut _failed, "with rung 1 alone", false),
  }
}

/// The obligations of two sample definitions, as the walk over a stored definition will state them: `sample.half` ends, `sample.search` is not known to.
fn stated_sample(mut _terms: Terms) -> Result[List[Stated], TermError] {
  mut stated: List[Stated] = []
  for which in [0, 5, 12] {
    (_, obligation) := static_sample(mut _terms, which)!
    kind := if which == 0 {
      DivisorNotZero
    } else if which == 5 {
      IndexInRange
    } else {
      EnsuresAtReturn
    }
    mut stated.push(Stated { kind, obligation: Obligation { ...obligation, definition: "sample.half", node: 10 + which }, blocked: None })
  }
  x := whole(mut _terms, "x")!
  positive := against(mut _terms, Greater, x, 0)!
  smaller := against(mut _terms, Subtract, x, 1)!
  below := apply(mut _terms, Less, [smaller, x])!
  natural := against(mut _terms, GreaterEqual, smaller, 0)!
  shrinks := apply(mut _terms, And, [below, natural])!
  mut stated.push(Stated { kind: Terminates, obligation: Obligation { ...sample_obligation([own(positive, node: 1)], goal: shrinks, node: 30), definition: "sample.half" }, blocked: None })
  (_, ensured) := static_sample(mut _terms, 12)!
  mut stated.push(Stated { kind: EnsuresAtReturn, obligation: Obligation { ...ensured, definition: "sample.search", node: 7 }, blocked: None })
  hard := solver_sample(mut _terms, 2)!
  mut stated.push(Stated { kind: Terminates, obligation: Obligation { ...hard, definition: "sample.search", node: 8 }, blocked: None })
  (_, contradicting) := static_sample(mut _terms, 11)!
  mut stated.push(Stated { kind: RequiresCanBeMet, obligation: Obligation { ...contradicting, definition: "sample.search", node: 2 }, blocked: None })
  Ok(stated)
}

/// `verify` over the sample obligations: a line each with its rung, the counts, and what `--require proven` accepts.
fn verify_story(mut _failed: Int, _settings: Settings, _options: Options) {
  print_line("verify: each obligation up the ladder, its verdict with its rung, the counts")
  mut store := empty_terms()
  mut cache := empty_cache(_settings.prover)
  stated := stated_sample(mut store) except {
    check(mut _failed, "the sample obligations are made", false)
    return
  }
  lines := verify_stated(Settings { ..._settings, only: _options.rung }, mut store, mut cache, stated)
  for line in report(lines) {
    print_line("        " + line)
  }
  counts := counts_of(lines)
  if _options.rung is None {
    check(mut _failed, "an `ensures` is proven outright only where termination is", counts.proven == 4 && counts.proven_if_it_ends == 1 && counts.unknown == 1)
    check(mut _failed, "a `requires` no value meets is found", counts.refuted == 1)
  }
  check(mut _failed, "`--require proven` accepts nothing but proven", !accepted(counts, Options { ..._options, require_proven: true }))
}

/// Runs every sample; the number of checks that failed.
pub fn run_samples(_arguments: List[String]) -> Int {
  mut failed := 0
  options := read_options(_arguments) except problem {
    print_line(problem)
    return 1
  }
  print_line("terms: hash-consed, printed once")
  check(mut failed, "equal terms get one id, one hash in any order, and are printed once", terms_are_shared())
  check(mut failed, "a term of the wrong sorts is refused", wrong_sorts_are_refused())
  z3 := find_solver(_arguments) except problem {
    print_line(problem)
    return failed + 1
  }
  settings := Settings { solver: z3, budget: default_budget(), prover: prover_version(), only: None }
  solver_verdicts(mut failed, settings)
  cache_story(mut failed, settings)
  static_beside_solver(mut failed, settings)
  one_rung_alone(mut failed, settings)
  verify_story(mut failed, settings, options)
  print_line(if failed == 0 { "all checks passed" } else { f"{failed} checks failed" })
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
  assert read_answer("unsat\n(a |b c|)\n(:rlimit 12)") == Unsatisfiable { core: ["a", "b c"], units: 12 }
}

test rung_one_proves_ranges_and_refutes_in_a_checked_world {
  mut store := empty_terms()
  match static_sample(mut store, 0) {
    Ok(sample) => {
      assert static_verdict(store, sample.1) is Some(Proven { .. })
    },
    Err(_) => {
      assert false
    },
  }
  mut other := empty_terms()
  match static_sample(mut other, 10) {
    Ok(sample) => {
      assert static_verdict(other, sample.1) is Some(Refuted { .. })
    },
    Err(_) => {
      assert false
    },
  }
}
