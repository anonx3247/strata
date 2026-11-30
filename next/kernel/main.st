//! The kernel's tests, as a program: the classic goals proven, false statements refused by every step, and the kernel's laws tried on examples. It prints one line per goal and returns how many went wrong.
use kernel_core.{
  Term, Sort, Variable, Pi, Lambda, Apply, Constant, Inductive, Reflexive, Integer, IntegerLiteral,
  LiteralLessEqual, LiteralNotLessEqual, Axiom, IntegerAxiom, AddAssociative, AddCommutative, AddZero,
  MultiplyAssociative, MultiplyCommutative, MultiplyOne, MultiplyZero, Distributive, AddNegation,
  LessEqualReflexive, LessEqualTransitive, LessEqualAntisymmetric, LessEqualTotal, LessEqualAdd,
  LessEqualMultiply, LessEqualCancel, Environment, InductiveGroup, InductiveDeclaration, ConstructorDeclaration,
  empty_environment, constant_count, inductive_count, constant_statement, constant_value, infer, check, sort_of,
  prove, define, declare, add_inductives, axiom_statement, lift, instantiate, default_fuel,
}
use names.{Named, Name, Number, Exactly, Library, ProofError, call, for_all, function_of, implies, equals, resolve, show}
use library.{base_library}
use steps.{
  Step, Simplify, Fact, Unfold, Witness, Assume, Trust, Lemma, Calc, Decide, Match, Arm, CalcLink, IsEqual,
  IsLessEqual, Arithmetic, Nonlinear, Bits, Compute, Auto, proven,
}

fn natural() -> Named {
  Name("Natural")
}

fn sum(_left: Named, _right: Named) -> Named {
  call("Natural.add", [_left, _right])
}

fn next(_value: Named) -> Named {
  call("successor", [_value])
}

fn rewriting() -> Step {
  Simplify { laws: [], once_only: false }
}

fn rewriting_by(_laws: List[String]) -> Step {
  Simplify { laws: _laws.map(name -> Name(name)), once_only: false }
}

/// Proves the law and prints its line; the library is unchanged, and the failure printed, when the proof fails.
fn law_added(_library: Library, _name: String, _statement: Named, _steps: List[Step], mut failures: Int) -> Library {
  match proven(_library, _name, _statement, _steps) {
    Ok(result) => {
      print_line(f"proven   {_name}")
      result.0
    },
    Err(error) => {
      print_line(f"FAILED   {_name}: {error.step}: {error.reason}; goal: {error.goal}")
      failures += 1
      _library
    },
  }
}

/// Tries a proof that must fail, and prints its line.
fn law_refused(_library: Library, _name: String, _statement: Named, _steps: List[Step], mut failures: Int) {
  match proven(_library, _name, _statement, _steps) {
    Ok(_) => {
      print_line(f"FAILED   {_name}: a false statement was proven")
      failures += 1
    },
    Err(error) => {
      print_line(f"refused  {_name}: {error.step}")
    },
  }
}

fn expected(_name: String, _holds: Bool, mut failures: Int) {
  if _holds {
    print_line(f"holds    {_name}")
  } else {
    print_line(f"FAILED   {_name}")
    failures += 1
  }
}

/// The laws about natural numbers: `a + 0 == a`, and addition is commutative, by induction.
fn natural_laws(_library: Library, mut failures: Int) -> Library {
  a := Name("a")
  b := Name("b")
  by_cases := [
    Match {
      subject: "a",
      arms: [
        Arm { names: [], proof: [Decide(Compute)] },
        Arm { names: ["previous", "hypothesis"], proof: [rewriting()] },
      ],
    },
  ]
  mut library := law_added(
    _library,
    "Natural.add_zero",
    for_all([("a", natural())], equals(natural(), sum(a, Name("zero")), a)),
    by_cases,
    mut failures,
  )
  library = law_added(
    library,
    "Natural.add_successor",
    for_all([("a", natural()), ("b", natural())], equals(natural(), sum(a, next(b)), next(sum(a, b)))),
    by_cases,
    mut failures,
  )
  library = law_added(
    library,
    "Natural.add_commutative",
    for_all([("a", natural()), ("b", natural())], equals(natural(), sum(a, b), sum(b, a))),
    [
      Match {
        subject: "a",
        arms: [
          Arm { names: [], proof: [rewriting_by(["Natural.add_zero"])] },
          Arm { names: ["previous", "hypothesis"], proof: [rewriting_by(["Natural.add_successor"])] },
        ],
      },
    ],
    mut failures,
  )
  library = law_added(
    library,
    "Natural.add_associative",
    for_all(
      [("a", natural()), ("b", natural()), ("c", natural())],
      equals(natural(), sum(sum(a, b), Name("c")), sum(a, sum(b, Name("c")))),
    ),
    by_cases,
    mut failures,
  )
  library
}

/// The laws about lists: `append` is associative, and the length of an `append` is the sum of the lengths.
fn list_laws(_library: Library, mut failures: Int) -> Library {
  item := Name("item")
  items := call("List", [item])
  xs := Name("xs")
  ys := Name("ys")
  zs := Name("zs")
  by_cases := [
    Match {
      subject: "xs",
      arms: [
        Arm { names: [], proof: [Decide(Compute)] },
        Arm { names: ["head", "tail", "hypothesis"], proof: [rewriting()] },
      ],
    },
  ]
  mut library := law_added(
    _library,
    "List.append_associative",
    for_all(
      [("item", Name("Type")), ("xs", items), ("ys", items), ("zs", items)],
      equals(
        items,
        call("List.append", [item, call("List.append", [item, xs, ys]), zs]),
        call("List.append", [item, xs, call("List.append", [item, ys, zs])]),
      ),
    ),
    by_cases,
    mut failures,
  )
  library = law_added(
    library,
    "List.length_append",
    for_all(
      [("item", Name("Type")), ("xs", items), ("ys", items)],
      equals(
        natural(),
        call("List.length", [item, call("List.append", [item, xs, ys])]),
        sum(call("List.length", [item, xs]), call("List.length", [item, ys])),
      ),
    ),
    by_cases,
    mut failures,
  )
  library = law_added(
    library,
    "List.append_empty",
    for_all(
      [("item", Name("Type")), ("xs", items)],
      equals(items, call("List.append", [item, xs, call("empty", [item])]), xs),
    ),
    by_cases,
    mut failures,
  )
  library
}

/// The other steps: a fact as the last line, a lemma, a chain, a witness, an assumed condition, unfolding.
fn step_laws(_library: Library, mut failures: Int) -> Library {
  a := Name("a")
  b := Name("b")
  two := next(next(Name("zero")))
  mut library := law_added(
    _library,
    "fact_closes_the_goal",
    for_all([("a", natural()), ("b", natural())], equals(natural(), sum(b, a), sum(a, b))),
    [Fact { name: "swapped", proof: call("Natural.add_commutative", [b, a]) }],
    mut failures,
  )
  library = law_added(
    library,
    "hypothesis_rewrites",
    for_all(
      [("a", natural()), ("b", natural()), ("same", equals(natural(), a, b))],
      equals(natural(), next(a), next(b)),
    ),
    [rewriting()],
    mut failures,
  )
  library = law_added(
    library,
    "chain_of_equalities",
    for_all([("a", natural()), ("b", natural())], equals(natural(), sum(sum(a, Name("zero")), b), sum(b, a))),
    [
      Calc {
        first: sum(sum(a, Name("zero")), b),
        links: [
          CalcLink { relation: IsEqual, value: sum(a, b), proof: [rewriting_by(["Natural.add_zero"])] },
          CalcLink { relation: IsEqual, value: sum(b, a), proof: [Fact { name: "swapped", proof: call("Natural.add_commutative", [a, b]) }] },
        ],
      },
    ],
    mut failures,
  )
  library = law_added(
    library,
    "lemma_then_fact",
    for_all([("a", natural())], equals(natural(), sum(a, two), next(next(a)))),
    [
      Lemma {
        name: "moved",
        statement: for_all([("n", natural()), ("m", natural())], equals(natural(), sum(n_of(), next(Name("m"))), next(sum(n_of(), Name("m"))))),
        proof: [Fact { name: "known", proof: call("Natural.add_successor", [n_of(), Name("m")]) }],
      },
      rewriting_by(["moved", "Natural.add_zero"]),
    ],
    mut failures,
  )
  library = law_added(
    library,
    "witness_for_exists",
    call("Exists", [natural(), function_of([("n", natural())], equals(natural(), sum(n_of(), n_of()), two))]),
    [Witness { value: next(Name("zero")) }, Decide(Compute)],
    mut failures,
  )
  library = law_added(
    library,
    "assumed_condition",
    for_all([("a", natural())], implies(equals(natural(), a, Name("zero")), equals(natural(), sum(a, a), Name("zero")))),
    [Assume { name: "is_zero", condition: equals(natural(), a, Name("zero")) }, rewriting()],
    mut failures,
  )
  library = law_added(
    library,
    "unfolded_not",
    for_all([("p", Name("Type")), ("absurd", Name("False"))], call("Not", [Name("p")])),
    [
      Unfold { functions: ["Not"] },
      Assume { name: "given", condition: Name("p") },
      Fact { name: "done", proof: Name("absurd") },
    ],
    mut failures,
  )
  library
}

fn n_of() -> Named {
  Name("n")
}

/// A false statement about natural numbers, `a + 0 == successor(a)`: every step fails to prove it, and the kernel refuses a forged proof.
fn false_statements(_library: Library, mut failures: Int) {
  a := Name("a")
  statement := for_all([("a", natural())], equals(natural(), sum(a, Name("zero")), next(a)))
  law_refused(_library, "false by compute", statement, [Decide(Compute)], mut failures)
  law_refused(_library, "false by simplify", statement, [rewriting()], mut failures)
  law_refused(_library, "false by simplify by a law", statement, [rewriting_by(["Natural.add_zero"])], mut failures)
  law_refused(_library, "false by arithmetic", statement, [Decide(Arithmetic)], mut failures)
  law_refused(_library, "false by nonlinear", statement, [Decide(Nonlinear)], mut failures)
  law_refused(_library, "false by bits", statement, [Decide(Bits)], mut failures)
  law_refused(_library, "false by auto", statement, [Decide(Auto)], mut failures)
  law_refused(_library, "false by trust", statement, [Trust], mut failures)
  law_refused(_library, "false by no step", statement, [], mut failures)
  law_refused(
    _library,
    "false by a fact",
    statement,
    [Fact { name: "known", proof: call("Natural.add_zero", [a]) }],
    mut failures,
  )
  law_refused(
    _library,
    "false by a forged fact",
    statement,
    [Fact { name: "forged", proof: call("Reflexive", [natural(), a]) }],
    mut failures,
  )
  law_refused(
    _library,
    "false by induction",
    statement,
    [
      Match {
        subject: "a",
        arms: [
          Arm { names: [], proof: [Decide(Auto)] },
          Arm { names: ["previous", "hypothesis"], proof: [rewriting()] },
        ],
      },
    ],
    mut failures,
  )
  law_refused(
    _library,
    "false by a chain",
    statement,
    [
      Calc {
        first: sum(a, Name("zero")),
        links: [
          CalcLink { relation: IsEqual, value: a, proof: [rewriting_by(["Natural.add_zero"])] },
          CalcLink { relation: IsEqual, value: next(a), proof: [] },
        ],
      },
    ],
    mut failures,
  )
  law_refused(_library, "false by a witness", statement, [Witness { value: a }], mut failures)
  law_refused(
    _library,
    "false by a lemma",
    statement,
    [Lemma { name: "wish", statement: equals(natural(), a, next(a)), proof: [Decide(Auto)] }, rewriting()],
    mut failures,
  )
  law_refused(_library, "false by unfold", statement, [Unfold { functions: ["Natural.add"] }], mut failures)
  law_refused(
    _library,
    "false by assume",
    statement,
    [Assume { name: "wish", condition: equals(natural(), a, next(a)) }],
    mut failures,
  )
  forged := match resolve(_library, [], statement) {
    Ok(resolved) => prove(
      _library.environment,
      resolved,
      Lambda { domain: Inductive(4), body: Apply { function: Apply { function: Reflexive(0), argument: Inductive(4) }, argument: Variable(0) } },
    ) is Err,
    Err(_) => false,
  }
  expected("the kernel refuses a forged proof term", forged, mut failures)
}

/// What `kernel_core` must refuse whoever asks.
fn kernel_refusals(_library: Library, mut failures: Int) {
  environment := _library.environment
  expected("Type is not of type Type", check(environment, [], Sort(0), Sort(0), default_fuel) is Err, mut failures)
  expected("a free variable is refused", define(environment, Sort(1), Variable(0)) is Err, mut failures)
  expected(
    "a value of the wrong type is refused",
    define(environment, Integer, Sort(0)) is Err,
    mut failures,
  )
  expected("a declared proof of False is refused", declare(environment, Inductive(0)) is Err, mut failures)
  expected(
    "a declared family of types is taken",
    declare(environment, Pi { domain: Integer, body: Sort(0) }) is Ok,
    mut failures,
  )
  own := inductive_count(environment)
  negative := InductiveGroup {
    parameters: [],
    level: 0,
    types: [
      InductiveDeclaration {
        constructors: [ConstructorDeclaration { fields: [Pi { domain: Inductive(own), body: Inductive(0) }] }],
      },
    ],
  }
  expected("a type used to the left of an arrow in its own field is refused", add_inductives(environment, negative) is Err, mut failures)
  large := InductiveGroup {
    parameters: [],
    level: 0,
    types: [InductiveDeclaration { constructors: [ConstructorDeclaration { fields: [Sort(0)] }] }],
  }
  expected("a field larger than its type is refused", add_inductives(environment, large) is Err, mut failures)
  expected("3 <= 2 is no literal fact", infer(environment, [], LiteralLessEqual { left: 3, right: 2 }, default_fuel) is Err, mut failures)
  expected("2 <= 3 is refuted by no literal fact", infer(environment, [], LiteralNotLessEqual { left: 2, right: 3, level: 0 }, default_fuel) is Err, mut failures)
  expected("a negative level is refused", infer(environment, [], Sort(-1), default_fuel) is Err, mut failures)
}

fn every_axiom() -> List[IntegerAxiom] {
  [
    AddAssociative,
    AddCommutative,
    AddZero,
    MultiplyAssociative,
    MultiplyCommutative,
    MultiplyOne,
    MultiplyZero,
    Distributive,
    AddNegation,
    LessEqualReflexive,
    LessEqualTransitive,
    LessEqualAntisymmetric,
    LessEqualTotal,
    LessEqualAdd,
    LessEqualMultiply,
    LessEqualCancel,
  ]
}

/// The laws `kernel_core` states, tried on examples.
fn kernel_laws(_library: Library, mut failures: Int) {
  environment := _library.environment
  expected(
    "axioms_are_statements, for each axiom",
    every_axiom().all(axiom -> sort_of(empty_environment(), [], axiom_statement(axiom), default_fuel) is Ok),
    mut failures,
  )
  mut typed := true
  mut kept := true
  for id in 0..constant_count(environment) {
    match constant_value(environment, id) {
      Ok(Some(value)) => match infer(environment, [], value, default_fuel) {
        Ok(found) => {
          typed = typed && check(environment, [], value, found, default_fuel) is Ok
        },
        Err(_) => {
          typed = false
        },
      },
      _ => {},
    }
    match define(environment, Integer, IntegerLiteral(7)) {
      Ok(larger) => {
        kept = kept && constant_statement(larger.0, id) == constant_statement(environment, id) && constant_value(larger.0, id) == constant_value(environment, id) && larger.1 == constant_count(environment)
      },
      Err(_) => {
        kept = false
      },
    }
  }
  expected("inferred_type_checks, for each constant's value", typed, mut failures)
  expected("define_keeps_constants and define_adds_its_constant, for each constant", kept, mut failures)
  sample := Pi { domain: Sort(0), body: Apply { function: Variable(3), argument: Variable(0) } }
  expected("instantiate_undoes_lift, on a sample", instantiate(lift(sample, 1, 0), Sort(2), 0) == sample, mut failures)
}

fn main() -> Int {
  mut failures := 0
  match base_library() {
    Ok(base) => {
      print_line(f"base library: {constant_count(base.environment)} constants, {inductive_count(base.environment)} inductive types")
      naturals := natural_laws(base, mut failures)
      lists := list_laws(naturals, mut failures)
      library := step_laws(lists, mut failures)
      false_statements(library, mut failures)
      kernel_refusals(library, mut failures)
      kernel_laws(library, mut failures)
    },
    Err(error) => {
      print_line(f"FAILED   base library: {error.step}: {error.reason} ({error.goal})")
      failures += 1
    },
  }
  print_line(f"{failures} failures")
  failures
}
