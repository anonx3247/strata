//! The integer lemmas the arithmetic procedure builds its terms from, each proven from the kernel's integer axioms by written steps and checked by `kernel_core`.

use kernel_names.{
  NamedTerm,
  Name,
  Number,
  Library,
  ProofError,
  call,
  for_all,
  equals,
}
use kernel_library.base_library
use kernel_steps.{
  Step,
  Simplify,
  Fact,
  Calc,
  CalcLink,
  IsEqual,
  IsLessEqual,
  proven,
}

fn integer() -> NamedTerm {
  Name("Integer")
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

fn same(left, right: NamedTerm) -> NamedTerm {
  equals(carrier: integer(), left, right)
}

/// The proof of `right == left` from `proof` of `left == right`.
fn turned(left, right, proof: NamedTerm) -> NamedTerm {
  call(function: "equal_symmetric", arguments: [integer(), left, right, proof])
}

fn integers(_names: List[String]) -> List[(String, NamedTerm)] {
  [(name, integer()) for name in _names]
}

fn by_fact(_proof: NamedTerm) -> List[Step] {
  [Fact { name: "known", proof: _proof }]
}

fn by_rewriting(_laws: List[NamedTerm]) -> List[Step] {
  [Simplify { laws: _laws, once_only: false }]
}

fn equal_to(value: NamedTerm, proof: List[Step]) -> CalcLink {
  CalcLink { relation: IsEqual, value, proof }
}

fn at_most_link(value: NamedTerm, proof: List[Step]) -> CalcLink {
  CalcLink { relation: IsLessEqual, value, proof }
}

fn added(
  library: Library,
  name: String,
  statement: NamedTerm,
  steps: List[Step],
) -> Result[Library, ProofError] {
  result := proven(library, name, statement, steps)!
  result.0
}

/// Equal terms give equal sums and products, and rearrangements of sums.
fn with_ring_lemmas(_library: Library) -> Result[Library, ProofError] {
  a := Name("a")
  b := Name("b")
  c := Name("c")
  a2 := Name("a2")
  b2 := Name("b2")
  zero := Number(0)
  one := Number(1)
  mut library := added(
    library: _library,
    name: "Integer.add_congruent",
    statement: for_all(
      binders: integers(["a", "a2", "b", "b2"])
        + [
          ("first", same(left: a, right: a2)),
          ("second", same(left: b, right: b2)),
        ],
      body: same(
        left: plus(left: a, right: b),
        right: plus(left: a2, right: b2),
      ),
    ),
    steps: by_rewriting([]),
  )!
  library = added(
    library,
    name: "Integer.multiply_congruent",
    statement: for_all(
      binders: integers(["a", "a2", "b", "b2"])
        + [
          ("first", same(left: a, right: a2)),
          ("second", same(left: b, right: b2)),
        ],
      body: same(
        left: times(left: a, right: b),
        right: times(left: a2, right: b2),
      ),
    ),
    steps: by_rewriting([]),
  )!
  library = added(
    library,
    name: "Integer.add_left_commute",
    statement: for_all(
      binders: integers(["a", "b", "c"]),
      body: same(
        left: plus(left: a, right: plus(left: b, right: c)),
        right: plus(left: b, right: plus(left: a, right: c)),
      ),
    ),
    steps: [
      Calc {
        first: plus(left: a, right: plus(left: b, right: c)),
        links: [
          equal_to(
            value: plus(left: plus(left: a, right: b), right: c),
            proof: by_fact(
              turned(
                left: plus(left: plus(left: a, right: b), right: c),
                right: plus(left: a, right: plus(left: b, right: c)),
                proof: call(
                  function: "Integer.add_associative",
                  arguments: [a, b, c],
                ),
              ),
            ),
          ),
          equal_to(
            value: plus(left: plus(left: b, right: a), right: c),
            proof: by_rewriting(
              [call(function: "Integer.add_commutative", arguments: [a, b])],
            ),
          ),
          equal_to(
            value: plus(left: b, right: plus(left: a, right: c)),
            proof: by_fact(
              call(function: "Integer.add_associative", arguments: [b, a, c]),
            ),
          ),
        ],
      },
    ],
  )!
  library = added(
    library,
    name: "Integer.zero_add",
    statement: for_all(
      binders: integers(["a"]),
      body: same(left: plus(left: zero, right: a), right: a),
    ),
    steps: [
      Calc {
        first: plus(left: zero, right: a),
        links: [
          equal_to(
            value: plus(left: a, right: zero),
            proof: by_fact(
              call(function: "Integer.add_commutative", arguments: [zero, a]),
            ),
          ),
          equal_to(
            value: a,
            proof: by_fact(call(function: "Integer.add_zero", arguments: [a])),
          ),
        ],
      },
    ],
  )!
  library = added(
    library,
    name: "Integer.one_multiply",
    statement: for_all(
      binders: integers(["a"]),
      body: same(left: times(left: one, right: a), right: a),
    ),
    steps: [
      Calc {
        first: times(left: one, right: a),
        links: [
          equal_to(
            value: times(left: a, right: one),
            proof: by_fact(
              call(
                function: "Integer.multiply_commutative",
                arguments: [one, a],
              ),
            ),
          ),
          equal_to(
            value: a,
            proof: by_fact(
              call(function: "Integer.multiply_one", arguments: [a]),
            ),
          ),
        ],
      },
    ],
  )!
  library = added(
    library,
    name: "Integer.zero_multiply",
    statement: for_all(
      binders: integers(["a"]),
      body: same(left: times(left: zero, right: a), right: zero),
    ),
    steps: [
      Calc {
        first: times(left: zero, right: a),
        links: [
          equal_to(
            value: times(left: a, right: zero),
            proof: by_fact(
              call(
                function: "Integer.multiply_commutative",
                arguments: [zero, a],
              ),
            ),
          ),
          equal_to(
            value: zero,
            proof: by_fact(
              call(function: "Integer.multiply_zero", arguments: [a]),
            ),
          ),
        ],
      },
    ],
  )!
  added(
    library,
    name: "Integer.distribute_right",
    statement: for_all(
      binders: integers(["a", "b", "c"]),
      body: same(
        left: times(left: plus(left: a, right: b), right: c),
        right: plus(
          left: times(left: a, right: c),
          right: times(left: b, right: c),
        ),
      ),
    ),
    steps: [
      Calc {
        first: times(left: plus(left: a, right: b), right: c),
        links: [
          equal_to(
            value: times(left: c, right: plus(left: a, right: b)),
            proof: by_fact(
              call(
                function: "Integer.multiply_commutative",
                arguments: [plus(left: a, right: b), c],
              ),
            ),
          ),
          equal_to(
            value: plus(
              left: times(left: c, right: a),
              right: times(left: c, right: b),
            ),
            proof: by_fact(
              call(function: "Integer.distributive", arguments: [c, a, b]),
            ),
          ),
          equal_to(
            value: plus(
              left: times(left: a, right: c),
              right: times(left: b, right: c),
            ),
            proof: by_rewriting(
              [
                call(
                  function: "Integer.multiply_commutative",
                  arguments: [c, a],
                ),
                call(
                  function: "Integer.multiply_commutative",
                  arguments: [c, b],
                ),
              ],
            ),
          ),
        ],
      },
    ],
  )
}

/// The steps of bringing a sum or a multiple to its normal form.
fn with_normal_form_lemmas(_library: Library) -> Result[Library, ProofError] {
  k := Name("k")
  k1 := Name("k1")
  k2 := Name("k2")
  x := Name("x")
  r := Name("r")
  r1 := Name("r1")
  r2 := Name("r2")
  zero := Number(0)
  one := Number(1)
  mut library := added(
    library: _library,
    name: "Integer.add_same",
    statement: for_all(
      binders: integers(["k1", "k2", "x", "r1", "r2"]),
      body: same(
        left: plus(
          left: plus(left: times(left: k1, right: x), right: r1),
          right: plus(left: times(left: k2, right: x), right: r2),
        ),
        right: plus(
          left: times(left: plus(left: k1, right: k2), right: x),
          right: plus(left: r1, right: r2),
        ),
      ),
    ),
    steps: [
      Calc {
        first: plus(
          left: plus(left: times(left: k1, right: x), right: r1),
          right: plus(left: times(left: k2, right: x), right: r2),
        ),
        links: [
          equal_to(
            value: plus(
              left: times(left: k1, right: x),
              right: plus(
                left: r1,
                right: plus(left: times(left: k2, right: x), right: r2),
              ),
            ),
            proof: by_fact(
              call(
                function: "Integer.add_associative",
                arguments: [
                  times(left: k1, right: x),
                  r1,
                  plus(left: times(left: k2, right: x), right: r2),
                ],
              ),
            ),
          ),
          equal_to(
            value: plus(
              left: times(left: k1, right: x),
              right: plus(
                left: times(left: k2, right: x),
                right: plus(left: r1, right: r2),
              ),
            ),
            proof: by_rewriting(
              [
                call(
                  function: "Integer.add_left_commute",
                  arguments: [r1, times(left: k2, right: x), r2],
                ),
              ],
            ),
          ),
          equal_to(
            value: plus(
              left: plus(
                left: times(left: k1, right: x),
                right: times(left: k2, right: x),
              ),
              right: plus(left: r1, right: r2),
            ),
            proof: by_fact(
              turned(
                left: plus(
                  left: plus(
                    left: times(left: k1, right: x),
                    right: times(left: k2, right: x),
                  ),
                  right: plus(left: r1, right: r2),
                ),
                right: plus(
                  left: times(left: k1, right: x),
                  right: plus(
                    left: times(left: k2, right: x),
                    right: plus(left: r1, right: r2),
                  ),
                ),
                proof: call(
                  function: "Integer.add_associative",
                  arguments: [
                    times(left: k1, right: x),
                    times(left: k2, right: x),
                    plus(left: r1, right: r2),
                  ],
                ),
              ),
            ),
          ),
          equal_to(
            value: plus(
              left: times(left: plus(left: k1, right: k2), right: x),
              right: plus(left: r1, right: r2),
            ),
            proof: by_rewriting(
              [
                turned(
                  left: times(left: plus(left: k1, right: k2), right: x),
                  right: plus(
                    left: times(left: k1, right: x),
                    right: times(left: k2, right: x),
                  ),
                  proof: call(
                    function: "Integer.distribute_right",
                    arguments: [k1, k2, x],
                  ),
                ),
              ],
            ),
          ),
        ],
      },
    ],
  )!
  library = added(
    library,
    name: "Integer.drop_zero",
    statement: for_all(
      binders: integers(["x", "r"]),
      body: same(
        left: plus(left: times(left: zero, right: x), right: r),
        right: r,
      ),
    ),
    steps: [
      Calc {
        first: plus(left: times(left: zero, right: x), right: r),
        links: [
          equal_to(
            value: plus(left: zero, right: r),
            proof: by_rewriting(
              [call(function: "Integer.zero_multiply", arguments: [x])],
            ),
          ),
          equal_to(
            value: r,
            proof: by_fact(call(function: "Integer.zero_add", arguments: [r])),
          ),
        ],
      },
    ],
  )!
  library = added(
    library,
    name: "Integer.scale_step",
    statement: for_all(
      binders: integers(["k", "k1", "x", "r"]),
      body: same(
        left: times(
          left: k,
          right: plus(left: times(left: k1, right: x), right: r),
        ),
        right: plus(
          left: times(left: times(left: k, right: k1), right: x),
          right: times(left: k, right: r),
        ),
      ),
    ),
    steps: [
      Calc {
        first: times(
          left: k,
          right: plus(left: times(left: k1, right: x), right: r),
        ),
        links: [
          equal_to(
            value: plus(
              left: times(left: k, right: times(left: k1, right: x)),
              right: times(left: k, right: r),
            ),
            proof: by_fact(
              call(
                function: "Integer.distributive",
                arguments: [k, times(left: k1, right: x), r],
              ),
            ),
          ),
          equal_to(
            value: plus(
              left: times(left: times(left: k, right: k1), right: x),
              right: times(left: k, right: r),
            ),
            proof: by_rewriting(
              [
                turned(
                  left: times(left: times(left: k, right: k1), right: x),
                  right: times(left: k, right: times(left: k1, right: x)),
                  proof: call(
                    function: "Integer.multiply_associative",
                    arguments: [k, k1, x],
                  ),
                ),
              ],
            ),
          ),
        ],
      },
    ],
  )!
  added(
    library,
    name: "Integer.as_term",
    statement: for_all(
      binders: integers(["x"]),
      body: same(
        left: x,
        right: plus(left: times(left: one, right: x), right: zero),
      ),
    ),
    steps: [
      Calc {
        first: x,
        links: [
          equal_to(
            value: times(left: one, right: x),
            proof: by_fact(
              turned(
                left: times(left: one, right: x),
                right: x,
                proof: call(function: "Integer.one_multiply", arguments: [x]),
              ),
            ),
          ),
          equal_to(
            value: plus(left: times(left: one, right: x), right: zero),
            proof: by_fact(
              turned(
                left: plus(left: times(left: one, right: x), right: zero),
                right: times(left: one, right: x),
                proof: call(
                  function: "Integer.add_zero",
                  arguments: [times(left: one, right: x)],
                ),
              ),
            ),
          ),
        ],
      },
    ],
  )
}

/// Inequalities added side by side, moved along equalities, and had from an equality.
fn with_order_lemmas(_library: Library) -> Result[Library, ProofError] {
  a := Name("a")
  b := Name("b")
  c := Name("c")
  d := Name("d")
  a2 := Name("a2")
  b2 := Name("b2")
  mut library := added(
    library: _library,
    name: "Integer.less_equal_add_both",
    statement: for_all(
      binders: integers(["a", "b", "c", "d"])
        + [
          ("first", at_most(left: a, right: b)),
          ("second", at_most(left: c, right: d)),
        ],
      body: at_most(
        left: plus(left: a, right: c),
        right: plus(left: b, right: d),
      ),
    ),
    steps: [
      Calc {
        first: plus(left: a, right: c),
        links: [
          at_most_link(
            value: plus(left: b, right: c),
            proof: by_fact(
              call(
                function: "Integer.less_equal_add",
                arguments: [a, b, c, Name("first")],
              ),
            ),
          ),
          equal_to(
            value: plus(left: c, right: b),
            proof: by_fact(
              call(function: "Integer.add_commutative", arguments: [b, c]),
            ),
          ),
          at_most_link(
            value: plus(left: d, right: b),
            proof: by_fact(
              call(
                function: "Integer.less_equal_add",
                arguments: [c, d, b, Name("second")],
              ),
            ),
          ),
          equal_to(
            value: plus(left: b, right: d),
            proof: by_fact(
              call(function: "Integer.add_commutative", arguments: [d, b]),
            ),
          ),
        ],
      },
    ],
  )!
  library = added(
    library,
    name: "Integer.less_equal_rewritten",
    statement: for_all(
      binders: integers(["a", "a2", "b", "b2"])
        + [
          ("first", same(left: a2, right: a)),
          ("second", same(left: b2, right: b)),
          ("bound", at_most(left: a, right: b)),
        ],
      body: at_most(left: a2, right: b2),
    ),
    steps: [
      Simplify { laws: [], once_only: false },
      Fact { name: "known", proof: Name("bound") },
    ],
  )!
  added(
    library,
    name: "Integer.equal_gives_less_equal",
    statement: for_all(
      binders: integers(["a", "b"]) + [("equal", same(left: a, right: b))],
      body: at_most(left: a, right: b),
    ),
    steps: [
      Simplify { laws: [], once_only: false },
      Fact {
        name: "known",
        proof: call(function: "Integer.less_equal_reflexive", arguments: [b]),
      },
    ],
  )
}

/// The base library with the integer lemmas: the library every proof starts from.
pub fn full_library() -> Result[Library, ProofError] {
  base := base_library()!
  ring := with_ring_lemmas(base)!
  normal := with_normal_form_lemmas(ring)!
  with_order_lemmas(normal)
}
