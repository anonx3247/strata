//! The integer lemmas the arithmetic procedure builds its terms from, each proven from the kernel's integer axioms by written steps and checked by `kernel_core`.
use kernel_names.{NamedTerm, Name, Number, Library, ProofError, call, for_all, equals}
use kernel_library.{base_library}
use kernel_steps.{Step, Simplify, Fact, Calc, CalcLink, IsEqual, IsLessEqual, proven}

fn integer() -> NamedTerm {
  Name("Integer")
}

fn plus(_left: NamedTerm, _right: NamedTerm) -> NamedTerm {
  call("Integer.add", [_left, _right])
}

fn times(_left: NamedTerm, _right: NamedTerm) -> NamedTerm {
  call("Integer.multiply", [_left, _right])
}

fn at_most(_left: NamedTerm, _right: NamedTerm) -> NamedTerm {
  call("Integer.less_equal", [_left, _right])
}

fn same(_left: NamedTerm, _right: NamedTerm) -> NamedTerm {
  equals(integer(), _left, _right)
}

/// The proof of `right == left` from `proof` of `left == right`.
fn turned(_left: NamedTerm, _right: NamedTerm, _proof: NamedTerm) -> NamedTerm {
  call("equal_symmetric", [integer(), _left, _right, _proof])
}

fn integers(_names: List[String]) -> List[(String, NamedTerm)] {
  _names.map(name -> (name, integer()))
}

fn by_fact(_proof: NamedTerm) -> List[Step] {
  [Fact { name: "known", proof: _proof }]
}

fn by_rewriting(_laws: List[NamedTerm]) -> List[Step] {
  [Simplify { laws: _laws, once_only: false }]
}

fn equal_to(_value: NamedTerm, _proof: List[Step]) -> CalcLink {
  CalcLink { relation: IsEqual, value: _value, proof: _proof }
}

fn at_most_link(_value: NamedTerm, _proof: List[Step]) -> CalcLink {
  CalcLink { relation: IsLessEqual, value: _value, proof: _proof }
}

fn added(_library: Library, _name: String, _statement: NamedTerm, _steps: List[Step]) -> Result[Library, ProofError] {
  result := proven(_library, _name, _statement, _steps)!
  Ok(result.0)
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
    _library,
    "Integer.add_congruent",
    for_all(
      integers(["a", "a2", "b", "b2"]) + [("first", same(a, a2)), ("second", same(b, b2))],
      same(plus(a, b), plus(a2, b2)),
    ),
    by_rewriting([]),
  )!
  library = added(
    library,
    "Integer.multiply_congruent",
    for_all(
      integers(["a", "a2", "b", "b2"]) + [("first", same(a, a2)), ("second", same(b, b2))],
      same(times(a, b), times(a2, b2)),
    ),
    by_rewriting([]),
  )!
  library = added(
    library,
    "Integer.add_left_commute",
    for_all(integers(["a", "b", "c"]), same(plus(a, plus(b, c)), plus(b, plus(a, c)))),
    [
      Calc {
        first: plus(a, plus(b, c)),
        links: [
          equal_to(
            plus(plus(a, b), c),
            by_fact(turned(plus(plus(a, b), c), plus(a, plus(b, c)), call("Integer.add_associative", [a, b, c]))),
          ),
          equal_to(plus(plus(b, a), c), by_rewriting([call("Integer.add_commutative", [a, b])])),
          equal_to(plus(b, plus(a, c)), by_fact(call("Integer.add_associative", [b, a, c]))),
        ],
      },
    ],
  )!
  library = added(
    library,
    "Integer.zero_add",
    for_all(integers(["a"]), same(plus(zero, a), a)),
    [
      Calc {
        first: plus(zero, a),
        links: [
          equal_to(plus(a, zero), by_fact(call("Integer.add_commutative", [zero, a]))),
          equal_to(a, by_fact(call("Integer.add_zero", [a]))),
        ],
      },
    ],
  )!
  library = added(
    library,
    "Integer.one_multiply",
    for_all(integers(["a"]), same(times(one, a), a)),
    [
      Calc {
        first: times(one, a),
        links: [
          equal_to(times(a, one), by_fact(call("Integer.multiply_commutative", [one, a]))),
          equal_to(a, by_fact(call("Integer.multiply_one", [a]))),
        ],
      },
    ],
  )!
  library = added(
    library,
    "Integer.zero_multiply",
    for_all(integers(["a"]), same(times(zero, a), zero)),
    [
      Calc {
        first: times(zero, a),
        links: [
          equal_to(times(a, zero), by_fact(call("Integer.multiply_commutative", [zero, a]))),
          equal_to(zero, by_fact(call("Integer.multiply_zero", [a]))),
        ],
      },
    ],
  )!
  added(
    library,
    "Integer.distribute_right",
    for_all(integers(["a", "b", "c"]), same(times(plus(a, b), c), plus(times(a, c), times(b, c)))),
    [
      Calc {
        first: times(plus(a, b), c),
        links: [
          equal_to(times(c, plus(a, b)), by_fact(call("Integer.multiply_commutative", [plus(a, b), c]))),
          equal_to(plus(times(c, a), times(c, b)), by_fact(call("Integer.distributive", [c, a, b]))),
          equal_to(
            plus(times(a, c), times(b, c)),
            by_rewriting([call("Integer.multiply_commutative", [c, a]), call("Integer.multiply_commutative", [c, b])]),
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
    _library,
    "Integer.add_same",
    for_all(
      integers(["k1", "k2", "x", "r1", "r2"]),
      same(
        plus(plus(times(k1, x), r1), plus(times(k2, x), r2)),
        plus(times(plus(k1, k2), x), plus(r1, r2)),
      ),
    ),
    [
      Calc {
        first: plus(plus(times(k1, x), r1), plus(times(k2, x), r2)),
        links: [
          equal_to(
            plus(times(k1, x), plus(r1, plus(times(k2, x), r2))),
            by_fact(call("Integer.add_associative", [times(k1, x), r1, plus(times(k2, x), r2)])),
          ),
          equal_to(
            plus(times(k1, x), plus(times(k2, x), plus(r1, r2))),
            by_rewriting([call("Integer.add_left_commute", [r1, times(k2, x), r2])]),
          ),
          equal_to(
            plus(plus(times(k1, x), times(k2, x)), plus(r1, r2)),
            by_fact(
              turned(
                plus(plus(times(k1, x), times(k2, x)), plus(r1, r2)),
                plus(times(k1, x), plus(times(k2, x), plus(r1, r2))),
                call("Integer.add_associative", [times(k1, x), times(k2, x), plus(r1, r2)]),
              ),
            ),
          ),
          equal_to(
            plus(times(plus(k1, k2), x), plus(r1, r2)),
            by_rewriting(
              [
                turned(
                  times(plus(k1, k2), x),
                  plus(times(k1, x), times(k2, x)),
                  call("Integer.distribute_right", [k1, k2, x]),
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
    "Integer.drop_zero",
    for_all(integers(["x", "r"]), same(plus(times(zero, x), r), r)),
    [
      Calc {
        first: plus(times(zero, x), r),
        links: [
          equal_to(plus(zero, r), by_rewriting([call("Integer.zero_multiply", [x])])),
          equal_to(r, by_fact(call("Integer.zero_add", [r]))),
        ],
      },
    ],
  )!
  library = added(
    library,
    "Integer.scale_step",
    for_all(
      integers(["k", "k1", "x", "r"]),
      same(times(k, plus(times(k1, x), r)), plus(times(times(k, k1), x), times(k, r))),
    ),
    [
      Calc {
        first: times(k, plus(times(k1, x), r)),
        links: [
          equal_to(
            plus(times(k, times(k1, x)), times(k, r)),
            by_fact(call("Integer.distributive", [k, times(k1, x), r])),
          ),
          equal_to(
            plus(times(times(k, k1), x), times(k, r)),
            by_rewriting(
              [
                turned(
                  times(times(k, k1), x),
                  times(k, times(k1, x)),
                  call("Integer.multiply_associative", [k, k1, x]),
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
    "Integer.as_term",
    for_all(integers(["x"]), same(x, plus(times(one, x), zero))),
    [
      Calc {
        first: x,
        links: [
          equal_to(times(one, x), by_fact(turned(times(one, x), x, call("Integer.one_multiply", [x])))),
          equal_to(
            plus(times(one, x), zero),
            by_fact(turned(plus(times(one, x), zero), times(one, x), call("Integer.add_zero", [times(one, x)]))),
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
    _library,
    "Integer.less_equal_add_both",
    for_all(
      integers(["a", "b", "c", "d"]) + [("first", at_most(a, b)), ("second", at_most(c, d))],
      at_most(plus(a, c), plus(b, d)),
    ),
    [
      Calc {
        first: plus(a, c),
        links: [
          at_most_link(plus(b, c), by_fact(call("Integer.less_equal_add", [a, b, c, Name("first")]))),
          equal_to(plus(c, b), by_fact(call("Integer.add_commutative", [b, c]))),
          at_most_link(plus(d, b), by_fact(call("Integer.less_equal_add", [c, d, b, Name("second")]))),
          equal_to(plus(b, d), by_fact(call("Integer.add_commutative", [d, b]))),
        ],
      },
    ],
  )!
  library = added(
    library,
    "Integer.less_equal_rewritten",
    for_all(
      integers(["a", "a2", "b", "b2"]) + [("first", same(a2, a)), ("second", same(b2, b)), ("bound", at_most(a, b))],
      at_most(a2, b2),
    ),
    [Simplify { laws: [], once_only: false }, Fact { name: "known", proof: Name("bound") }],
  )!
  added(
    library,
    "Integer.equal_gives_less_equal",
    for_all(integers(["a", "b"]) + [("equal", same(a, b))], at_most(a, b)),
    [Simplify { laws: [], once_only: false }, Fact { name: "known", proof: call("Integer.less_equal_reflexive", [b]) }],
  )
}

/// The base library with the integer lemmas: the library every proof starts from.
pub fn full_library() -> Result[Library, ProofError] {
  base := base_library()!
  ring := with_ring_lemmas(base)!
  normal := with_normal_form_lemmas(ring)!
  with_order_lemmas(normal)
}
