//! The kernel's tests: the classic goals proven, false statements refused by every step, and the kernel's laws tried on examples. It prints one line per goal and returns how many went wrong.

use core.interim.print_line
use kernel_core.{
  Sort,
  Variable,
  Pi,
  Lambda,
  Apply,
  Inductive,
  Reflexive,
  Integer,
  IntegerLiteral,
  LiteralLessEqual,
  LiteralNotLessEqual,
  IntegerAxiom,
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
  InductiveGroup,
  InductiveDeclaration,
  ConstructorDeclaration,
  empty_environment,
  constant_count,
  inductive_count,
  constant_statement,
  constant_value,
  infer,
  check,
  sort_of,
  prove,
  define,
  declare,
  add_inductives,
  axiom_statement,
  lift,
  instantiate,
  default_fuel,
  statement_of,
  proof_of,
  admit,
  basis_of,
  oracle_count,
  apply,
  LessEqual,
  IntegerMultiply,
  Constant,
}
use kernel_names.{
  NamedTerm,
  Name,
  Number,
  Library,
  call,
  for_all,
  function_of,
  implies,
  equals,
  resolve,
}
use kernel_integers.full_library
use kernel_steps.{
  Step,
  Simplify,
  Fact,
  Unfold,
  Witness,
  Assume,
  Trust,
  Lemma,
  Calc,
  Decide,
  Match,
  ProofArm,
  CalcLink,
  IsEqual,
  Arithmetic,
  Nonlinear,
  Bits,
  Compute,
  Auto,
  proven,
}

fn natural() -> NamedTerm {
  Name("Natural")
}

fn sum(left, right: NamedTerm) -> NamedTerm {
  call(function: "Natural.add", arguments: [left, right])
}

fn next(_value: NamedTerm) -> NamedTerm {
  call(function: "successor", arguments: [_value])
}

fn rewriting() -> Step {
  Simplify { laws: [], once_only: false }
}

fn rewriting_by(_laws: List[String]) -> Step {
  Simplify { laws: [Name(name) for name in _laws], once_only: false }
}

/// Proves the law and prints its line; the library is unchanged, and the failure printed, when the proof fails.
fn law_added(
  library: Library,
  name: String,
  statement: NamedTerm,
  steps: List[Step],
  mut failures: Int,
) -> Library {
  match proven(library, name, statement, steps) {
    Ok(result) => {
      print_line(f"proven   {name}")
      result.0
    },
    Err(error) => {
      print_line(
        f"FAILED   {name}: {error.step}: {error.reason}; goal: {error.goal}",
      )
      failures += 1
      library
    },
  }
}

/// Tries a proof that must fail, and prints its line.
fn law_refused(
  library: Library,
  name: String,
  statement: NamedTerm,
  steps: List[Step],
  mut failures: Int,
) {
  match proven(library, name, statement, steps) {
    Ok(_) => {
      print_line(f"FAILED   {name}: a false statement was proven")
      failures += 1
    },
    Err(error) => {
      print_line(f"refused  {name}: {error.step}")
    },
  }
}

fn expected(name: String, holds_: Bool, mut failures: Int) {
  if holds_ {
    print_line(f"holds    {name}")
  } else {
    print_line(f"FAILED   {name}")
    failures += 1
  }
}

/// The laws about natural numbers: `a + 0 == a`, and addition is commutative, by induction.
fn natural_laws(library: Library, mut failures: Int) -> Library {
  a := Name("a")
  b := Name("b")
  by_cases := [
    Match {
      subject: "a",
      arms: [
        ProofArm { names: [], proof: [Decide(Compute)] },
        ProofArm { names: ["previous", "hypothesis"], proof: [rewriting()] },
      ],
    },
  ]
  mut library_ := law_added(
    library,
    name: "Natural.add_zero",
    statement: for_all(
      binders: [("a", natural())],
      body: equals(
        carrier: natural(),
        left: sum(left: a, right: Name("zero")),
        right: a,
      ),
    ),
    steps: by_cases,
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "Natural.add_successor",
    statement: for_all(
      binders: [("a", natural()), ("b", natural())],
      body: equals(
        carrier: natural(),
        left: sum(left: a, right: next(b)),
        right: next(sum(left: a, right: b)),
      ),
    ),
    steps: by_cases,
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "Natural.add_commutative",
    statement: for_all(
      binders: [("a", natural()), ("b", natural())],
      body: equals(
        carrier: natural(),
        left: sum(left: a, right: b),
        right: sum(left: b, right: a),
      ),
    ),
    steps: [
      Match {
        subject: "a",
        arms: [
          ProofArm { names: [], proof: [rewriting_by(["Natural.add_zero"])] },
          ProofArm {
            names: ["previous", "hypothesis"],
            proof: [rewriting_by(["Natural.add_successor"])],
          },
        ],
      },
    ],
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "Natural.add_associative",
    statement: for_all(
      binders: [("a", natural()), ("b", natural()), ("c", natural())],
      body: equals(
        carrier: natural(),
        left: sum(left: sum(left: a, right: b), right: Name("c")),
        right: sum(left: a, right: sum(left: b, right: Name("c"))),
      ),
    ),
    steps: by_cases,
    mut failures,
  )
  library_
}

/// The laws about lists: `append` is associative, and the length of an `append` is the sum of the lengths.
fn list_laws(library: Library, mut failures: Int) -> Library {
  item := Name("item")
  items := call(function: "List", arguments: [item])
  xs := Name("xs")
  ys := Name("ys")
  zs := Name("zs")
  by_cases := [
    Match {
      subject: "xs",
      arms: [
        ProofArm { names: [], proof: [Decide(Compute)] },
        ProofArm { names: ["head", "tail", "hypothesis"], proof: [rewriting()] },
      ],
    },
  ]
  mut library_ := law_added(
    library,
    name: "List.append_associative",
    statement: for_all(
      binders: [
        ("item", Name("Type")),
        ("xs", items),
        ("ys", items),
        ("zs", items),
      ],
      body: equals(
        carrier: items,
        left: call(
          function: "List.append",
          arguments: [
            item,
            call(function: "List.append", arguments: [item, xs, ys]),
            zs,
          ],
        ),
        right: call(
          function: "List.append",
          arguments: [
            item,
            xs,
            call(function: "List.append", arguments: [item, ys, zs]),
          ],
        ),
      ),
    ),
    steps: by_cases,
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "List.length_append",
    statement: for_all(
      binders: [("item", Name("Type")), ("xs", items), ("ys", items)],
      body: equals(
        carrier: natural(),
        left: call(
          function: "List.length",
          arguments: [
            item,
            call(function: "List.append", arguments: [item, xs, ys]),
          ],
        ),
        right: sum(
          left: call(function: "List.length", arguments: [item, xs]),
          right: call(function: "List.length", arguments: [item, ys]),
        ),
      ),
    ),
    steps: by_cases,
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "List.append_empty",
    statement: for_all(
      binders: [("item", Name("Type")), ("xs", items)],
      body: equals(
        carrier: items,
        left: call(
          function: "List.append",
          arguments: [item, xs, call(function: "empty", arguments: [item])],
        ),
        right: xs,
      ),
    ),
    steps: by_cases,
    mut failures,
  )
  library_
}

/// The other steps: a fact as the last line, a lemma, a chain, a witness, an assumed condition, unfolding.
fn step_laws(library: Library, mut failures: Int) -> Library {
  a := Name("a")
  b := Name("b")
  two := next(next(Name("zero")))
  mut library_ := law_added(
    library,
    name: "fact_closes_the_goal",
    statement: for_all(
      binders: [("a", natural()), ("b", natural())],
      body: equals(
        carrier: natural(),
        left: sum(left: b, right: a),
        right: sum(left: a, right: b),
      ),
    ),
    steps: [
      Fact {
        name: "swapped",
        proof: call(function: "Natural.add_commutative", arguments: [b, a]),
      },
    ],
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "hypothesis_rewrites",
    statement: for_all(
      binders: [
        ("a", natural()),
        ("b", natural()),
        ("same", equals(carrier: natural(), left: a, right: b)),
      ],
      body: equals(carrier: natural(), left: next(a), right: next(b)),
    ),
    steps: [rewriting()],
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "chain_of_equalities",
    statement: for_all(
      binders: [("a", natural()), ("b", natural())],
      body: equals(
        carrier: natural(),
        left: sum(left: sum(left: a, right: Name("zero")), right: b),
        right: sum(left: b, right: a),
      ),
    ),
    steps: [
      Calc {
        first: sum(left: sum(left: a, right: Name("zero")), right: b),
        links: [
          CalcLink {
            relation: IsEqual,
            value: sum(left: a, right: b),
            proof: [rewriting_by(["Natural.add_zero"])],
          },
          CalcLink {
            relation: IsEqual,
            value: sum(left: b, right: a),
            proof: [
              Fact {
                name: "swapped",
                proof: call(
                  function: "Natural.add_commutative",
                  arguments: [a, b],
                ),
              },
            ],
          },
        ],
      },
    ],
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "lemma_then_fact",
    statement: for_all(
      binders: [("a", natural())],
      body: equals(
        carrier: natural(),
        left: sum(left: a, right: two),
        right: next(next(a)),
      ),
    ),
    steps: [
      Lemma {
        name: "moved",
        statement: for_all(
          binders: [("n", natural()), ("m", natural())],
          body: equals(
            carrier: natural(),
            left: sum(left: n_of(), right: next(Name("m"))),
            right: next(sum(left: n_of(), right: Name("m"))),
          ),
        ),
        proof: [
          Fact {
            name: "known",
            proof: call(
              function: "Natural.add_successor",
              arguments: [n_of(), Name("m")],
            ),
          },
        ],
      },
      rewriting_by(["moved", "Natural.add_zero"]),
    ],
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "witness_for_exists",
    statement: call(
      function: "Exists",
      arguments: [
        natural(),
        function_of(
          binders: [("n", natural())],
          body: equals(
            carrier: natural(),
            left: sum(left: n_of(), right: n_of()),
            right: two,
          ),
        ),
      ],
    ),
    steps: [Witness { value: next(Name("zero")) }, Decide(Compute)],
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "assumed_condition",
    statement: for_all(
      binders: [("a", natural())],
      body: implies(
        condition: equals(carrier: natural(), left: a, right: Name("zero")),
        conclusion: equals(
          carrier: natural(),
          left: sum(left: a, right: a),
          right: Name("zero"),
        ),
      ),
    ),
    steps: [
      Assume {
        name: "is_zero",
        condition: equals(carrier: natural(), left: a, right: Name("zero")),
      },
      rewriting(),
    ],
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "unfolded_not",
    statement: for_all(
      binders: [("p", Name("Type")), ("absurd", Name("False"))],
      body: call(function: "Not", arguments: [Name("p")]),
    ),
    steps: [
      Unfold { functions: ["Not"] },
      Assume { name: "given", condition: Name("p") },
      Fact { name: "done", proof: Name("absurd") },
    ],
    mut failures,
  )
  library_
}

fn plus(left, right: NamedTerm) -> NamedTerm {
  call(function: "Integer.add", arguments: [left, right])
}

fn times(left, right: NamedTerm) -> NamedTerm {
  call(function: "Integer.multiply", arguments: [left, right])
}

fn at_most(left, right: NamedTerm) -> NamedTerm {
  call(function: "Integer.less_equal", arguments: [left, right])
}

/// Linear integer arithmetic: equalities by normal forms, inequalities from hypotheses, and false statements refused.
fn integer_laws(library: Library, mut failures: Int) -> Library {
  integer: NamedTerm = Name("Integer")
  a := Name("a")
  b := Name("b")
  c := Name("c")
  three := [("a", integer), ("b", integer), ("c", integer)]
  by_arithmetic := [Decide(Arithmetic)]
  mut library_ := law_added(
    library,
    name: "Integer.add_zero_by_arithmetic",
    statement: for_all(
      binders: [("a", integer)],
      body: equals(
        carrier: integer,
        left: plus(left: a, right: Number(0)),
        right: a,
      ),
    ),
    steps: by_arithmetic,
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "Integer.add_commutative_by_arithmetic",
    statement: for_all(
      binders: [("a", integer), ("b", integer)],
      body: equals(
        carrier: integer,
        left: plus(left: a, right: b),
        right: plus(left: b, right: a),
      ),
    ),
    steps: by_arithmetic,
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "Integer.rearranged",
    statement: for_all(
      binders: three,
      body: equals(
        carrier: integer,
        left: plus(
          left: times(left: Number(2), right: plus(left: a, right: b)),
          right: c,
        ),
        right: plus(
          left: plus(left: c, right: times(left: b, right: Number(2))),
          right: plus(left: a, right: a),
        ),
      ),
    ),
    steps: by_arithmetic,
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "Integer.cancelled",
    statement: for_all(
      binders: [("a", integer), ("b", integer)],
      body: equals(
        carrier: integer,
        left: plus(
          left: plus(left: a, right: b),
          right: times(left: Number(-1), right: b),
        ),
        right: a,
      ),
    ),
    steps: [Decide(Auto)],
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "Integer.bounds_chain",
    statement: for_all(
      binders: three
        + [
          ("first", at_most(left: a, right: b)),
          ("second", at_most(left: b, right: c)),
        ],
      body: at_most(left: a, right: plus(left: c, right: Number(1))),
    ),
    steps: by_arithmetic,
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "Integer.doubled_bound",
    statement: for_all(
      binders: three
        + [
          ("first", at_most(left: times(left: Number(2), right: a), right: b)),
          ("second", at_most(left: b, right: times(left: Number(2), right: c))),
        ],
      body: at_most(left: a, right: c),
    ),
    steps: by_arithmetic,
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "Integer.equality_as_bound",
    statement: for_all(
      binders: [
        ("a", integer),
        ("b", integer),
        ("equal", equals(carrier: integer, left: a, right: b)),
      ],
      body: at_most(
        left: plus(left: a, right: Number(1)),
        right: plus(left: b, right: Number(2)),
      ),
    ),
    steps: by_arithmetic,
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "Integer.squeezed",
    statement: for_all(
      binders: [
        ("a", integer),
        ("b", integer),
        ("first", at_most(left: a, right: b)),
        ("second", at_most(left: b, right: a)),
      ],
      body: equals(
        carrier: integer,
        left: plus(left: a, right: a),
        right: plus(left: b, right: b),
      ),
    ),
    steps: by_arithmetic,
    mut failures,
  )
  library_ = law_added(
    library: library_,
    name: "Integer.from_contradiction",
    statement: for_all(
      binders: [
        ("a", integer),
        ("b", integer),
        ("absurd", at_most(left: plus(left: a, right: Number(1)), right: a)),
      ],
      body: at_most(left: b, right: Number(3)),
    ),
    steps: by_arithmetic,
    mut failures,
  )
  law_refused(
    library: library_,
    name: "false: a <= a - 1",
    statement: for_all(
      binders: [("a", integer)],
      body: at_most(left: a, right: plus(left: a, right: Number(-1))),
    ),
    steps: by_arithmetic,
    mut failures,
  )
  law_refused(
    library: library_,
    name: "false: a + b == a",
    statement: for_all(
      binders: [("a", integer), ("b", integer)],
      body: equals(carrier: integer, left: plus(left: a, right: b), right: a),
    ),
    steps: by_arithmetic,
    mut failures,
  )
  law_refused(
    library: library_,
    name: "false: a <= b gives b <= a",
    statement: for_all(
      binders: [
        ("a", integer),
        ("b", integer),
        ("first", at_most(left: a, right: b)),
      ],
      body: at_most(left: b, right: a),
    ),
    steps: by_arithmetic,
    mut failures,
  )
  law_refused(
    library: library_,
    name: "false: a <= b gives b <= a, by auto",
    statement: for_all(
      binders: [
        ("a", integer),
        ("b", integer),
        ("first", at_most(left: a, right: b)),
      ],
      body: at_most(left: b, right: a),
    ),
    steps: [Decide(Auto)],
    mut failures,
  )
  library_
}

fn n_of() -> NamedTerm {
  Name("n")
}

/// A false statement about natural numbers, `a + 0 == successor(a)`: every step fails to prove it, and the kernel refuses a forged proof.
fn false_statements(library: Library, mut failures: Int) {
  a := Name("a")
  statement := for_all(
    binders: [("a", natural())],
    body: equals(
      carrier: natural(),
      left: sum(left: a, right: Name("zero")),
      right: next(a),
    ),
  )
  law_refused(
    library,
    name: "false by compute",
    statement,
    steps: [Decide(Compute)],
    mut failures,
  )
  law_refused(
    library,
    name: "false by simplify",
    statement,
    steps: [rewriting()],
    mut failures,
  )
  law_refused(
    library,
    name: "false by simplify by a law",
    statement,
    steps: [rewriting_by(["Natural.add_zero"])],
    mut failures,
  )
  law_refused(
    library,
    name: "false by arithmetic",
    statement,
    steps: [Decide(Arithmetic)],
    mut failures,
  )
  law_refused(
    library,
    name: "false by nonlinear",
    statement,
    steps: [Decide(Nonlinear)],
    mut failures,
  )
  law_refused(
    library,
    name: "false by bits",
    statement,
    steps: [Decide(Bits)],
    mut failures,
  )
  law_refused(
    library,
    name: "false by auto",
    statement,
    steps: [Decide(Auto)],
    mut failures,
  )
  law_refused(
    library,
    name: "false by trust",
    statement,
    steps: [Trust],
    mut failures,
  )
  law_refused(
    library,
    name: "false by no step",
    statement,
    steps: [],
    mut failures,
  )
  law_refused(
    library,
    name: "false by a fact",
    statement,
    steps: [
      Fact {
        name: "known",
        proof: call(function: "Natural.add_zero", arguments: [a]),
      },
    ],
    mut failures,
  )
  law_refused(
    library,
    name: "false by a forged fact",
    statement,
    steps: [
      Fact {
        name: "forged",
        proof: call(function: "Reflexive", arguments: [natural(), a]),
      },
    ],
    mut failures,
  )
  law_refused(
    library,
    name: "false by induction",
    statement,
    steps: [
      Match {
        subject: "a",
        arms: [
          ProofArm { names: [], proof: [Decide(Auto)] },
          ProofArm { names: ["previous", "hypothesis"], proof: [rewriting()] },
        ],
      },
    ],
    mut failures,
  )
  law_refused(
    library,
    name: "false by a chain",
    statement,
    steps: [
      Calc {
        first: sum(left: a, right: Name("zero")),
        links: [
          CalcLink {
            relation: IsEqual,
            value: a,
            proof: [rewriting_by(["Natural.add_zero"])],
          },
          CalcLink { relation: IsEqual, value: next(a), proof: [] },
        ],
      },
    ],
    mut failures,
  )
  law_refused(
    library,
    name: "false by a witness",
    statement,
    steps: [Witness { value: a }],
    mut failures,
  )
  law_refused(
    library,
    name: "false by a lemma",
    statement,
    steps: [
      Lemma {
        name: "wish",
        statement: equals(carrier: natural(), left: a, right: next(a)),
        proof: [Decide(Auto)],
      },
      rewriting(),
    ],
    mut failures,
  )
  law_refused(
    library,
    name: "false by unfold",
    statement,
    steps: [Unfold { functions: ["Natural.add"] }],
    mut failures,
  )
  law_refused(
    library,
    name: "false by assume",
    statement,
    steps: [
      Assume {
        name: "wish",
        condition: equals(carrier: natural(), left: a, right: next(a)),
      },
    ],
    mut failures,
  )
  forged := match resolve(library, scope_: [], named: statement) {
    Ok(resolved) => prove(
      environment: library.environment,
      statement: resolved,
      proof: Lambda {
        domain: Inductive(4),
        body: Apply {
          function: Apply { function: Reflexive(0), argument: Inductive(4) },
          argument: Variable(0),
        },
      },
    ) is Err,
    Err(_) => false,
  }
  expected(
    name: "the kernel refuses a forged proof term",
    holds_: forged,
    mut failures,
  )
}

/// What `kernel_core` must refuse whoever asks.
fn kernel_refusals(library: Library, mut failures: Int) {
  environment := library.environment
  expected(
    name: "Type is not of type Type",
    holds_: check(
      environment,
      context: [],
      term: Sort(0),
      expected: Sort(0),
      fuel: default_fuel,
    ) is Err,
    mut failures,
  )
  expected(
    name: "a free variable is refused",
    holds_: define(environment, statement: Sort(1), value: Variable(0)) is Err,
    mut failures,
  )
  expected(
    name: "a value of the wrong type is refused",
    holds_: define(environment, statement: Integer, value: Sort(0)) is Err,
    mut failures,
  )
  expected(
    name: "a declared proof of False is refused",
    holds_: declare(environment, statement: Inductive(0)) is Err,
    mut failures,
  )
  expected(
    name: "a declared family of types is taken",
    holds_: declare(
      environment,
      statement: Pi { domain: Integer, body: Sort(0) },
    ) is Ok,
    mut failures,
  )
  own := inductive_count(environment)
  negative := InductiveGroup {
    parameters: [],
    level: 0,
    types: [
      InductiveDeclaration {
        constructors: [
          ConstructorDeclaration {
            fields: [Pi { domain: Inductive(own), body: Inductive(0) }],
          },
        ],
      },
    ],
  }
  expected(
    name: "a type used to the left of an arrow in its own field is refused",
    holds_: add_inductives(environment, group: negative) is Err,
    mut failures,
  )
  large := InductiveGroup {
    parameters: [],
    level: 0,
    types: [
      InductiveDeclaration {
        constructors: [ConstructorDeclaration { fields: [Sort(0)] }],
      },
    ],
  }
  expected(
    name: "a field larger than its type is refused",
    holds_: add_inductives(environment, group: large) is Err,
    mut failures,
  )
  expected(
    name: "3 <= 2 is no literal fact",
    holds_: infer(
      environment,
      context: [],
      term: LiteralLessEqual { left: 3, right: 2 },
      fuel: default_fuel,
    ) is Err,
    mut failures,
  )
  expected(
    name: "2 <= 3 is refuted by no literal fact",
    holds_: infer(
      environment,
      context: [],
      term: LiteralNotLessEqual { left: 2, right: 3, level: 0 },
      fuel: default_fuel,
    ) is Err,
    mut failures,
  )
  expected(
    name: "a negative level is refused",
    holds_: infer(
      environment,
      context: [],
      term: Sort(-1),
      fuel: default_fuel,
    ) is Err,
    mut failures,
  )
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
fn kernel_laws(library: Library, mut failures: Int) {
  environment := library.environment
  expected(
    name: "axioms_are_statements, for each axiom",
    holds_: every_axiom().all(
      axiom -> sort_of(
        environment: empty_environment(),
        context: [],
        term: axiom_statement(axiom),
        fuel: default_fuel,
      ) is Ok,
    ),
    mut failures,
  )
  mut typed := true
  mut kept := true
  for id in 0..constant_count(environment) {
    match constant_value(environment, id) {
      Ok(Some(value)) => match infer(
        environment,
        context: [],
        term: value,
        fuel: default_fuel,
      ) {
        Ok(found) => {
          typed = typed
            && check(
              environment,
              context: [],
              term: value,
              expected: found,
              fuel: default_fuel,
            ) is Ok
        },
        Err(_) => {
          typed = false
        },
      },
      _ => {},
    }
    match define(environment, statement: Integer, value: IntegerLiteral(7)) {
      Ok(larger) => {
        kept = kept
          && constant_statement(environment: larger.0, id)
            == constant_statement(environment, id)
          && constant_value(environment: larger.0, id)
            == constant_value(environment, id)
          && larger.1 == constant_count(environment)
      },
      Err(_) => {
        kept = false
      },
    }
  }
  expected(
    name: "inferred_type_checks, for each constant's value",
    holds_: typed,
    mut failures,
  )
  expected(
    name: "define_keeps_constants and define_adds_its_constant, for each constant",
    holds_: kept,
    mut failures,
  )
  restated := match proven(
    library,
    name: "restated",
    statement: for_all(
      binders: [("a", natural())],
      body: equals(
        carrier: natural(),
        left: sum(left: Name("zero"), right: Name("a")),
        right: Name("a"),
      ),
    ),
    steps: [Decide(Compute)],
  ) {
    Ok(result) => prove(
      environment: library.environment,
      statement: statement_of(result.1),
      proof: proof_of(result.1),
    )
      == Ok(result.1)
      && constant_statement(
        environment: result.0.environment,
        id: constant_count(environment),
      )
        == Ok(statement_of(result.1)),
    Err(_) => false,
  }
  expected(
    name: "steps_agree_with_kernel and theorem_is_well_typed, on a law",
    holds_: restated,
    mut failures,
  )
  claimed := Pi {
    domain: Integer,
    body: apply(
      function: LessEqual,
      arguments: [
        IntegerLiteral(0),
        apply(function: IntegerMultiply, arguments: [Variable(0), Variable(0)]),
      ],
    ),
  }
  rests := match admit(
    environment,
    oracle: "z3 nonlinear",
    statement: claimed,
  ) {
    Ok(admitted) => match define(
      environment: admitted.0,
      statement: claimed,
      value: Constant(admitted.1),
    ) {
      Ok(defined) => match prove(
        environment: defined.0,
        statement: claimed,
        proof: Constant(defined.1),
      ) {
        Ok(theorem) => basis_of(theorem) == ["z3 nonlinear"]
          && oracle_count(defined.0) == 1,
        Err(_) => false,
      },
      Err(_) => false,
    },
    Err(_) => false,
  }
  expected(
    name: "a theorem through an admitted constant names its oracle",
    holds_: rests,
    mut failures,
  )
  alone := match prove(
    environment,
    statement: Integer,
    proof: IntegerLiteral(1),
  ) {
    Ok(theorem) => basis_of(theorem) == [] && oracle_count(environment) == 0,
    Err(_) => false,
  }
  expected(
    name: "no_oracle_no_basis, on a theorem of the base library",
    holds_: alone,
    mut failures,
  )
  sample := Pi {
    domain: Sort(0),
    body: Apply { function: Variable(3), argument: Variable(0) },
  }
  expected(
    name: "instantiate_undoes_lift, on a sample",
    holds_: instantiate(
      body: lift(term: sample, amount: 1, cutoff: 0),
      value: Sort(2),
      depth: 0,
    )
      == sample,
    mut failures,
  )
}

/// How many goals went wrong, over the whole program.
pub fn failures_of_all() -> Int {
  mut failures := 0
  match full_library() {
    Ok(base) => {
      print_line(
        f"base library: {constant_count(base.environment)} constants, {inductive_count(base.environment)} inductive types",
      )
      naturals := natural_laws(library: base, mut failures)
      lists := list_laws(library: naturals, mut failures)
      stepped := step_laws(library: lists, mut failures)
      library := integer_laws(library: stepped, mut failures)
      false_statements(library, mut failures)
      kernel_refusals(library, mut failures)
      kernel_laws(library, mut failures)
    },
    Err(error) => {
      print_line(
        f"FAILED   base library: {error.step}: {error.reason} ({error.goal})",
      )
      failures += 1
    },
  }
  failures
}

/// Every goal is proven, every false statement refused, and every law holds on its examples.
test kernel_goals {
  assert failures_of_all() == 0
}
