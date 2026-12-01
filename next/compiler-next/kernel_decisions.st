//! The models of what core decides and computes, as kernel definitions with their lemmas: the order and equality of integers as `Bool` values, and core's `map`, `all` and `any` over a list. Untrusted: each definition and lemma is checked by `kernel_core` as it is added.

use kernel_core.{Inductive, Recursor}

use kernel_names.{NamedTerm, Name, Number, Applied, Exactly, Library, ProofError, call, for_all, function_of, implies, equals, with_definition}

use kernel_integers.{full_library}

use kernel_steps.{Step, Simplify, Fact, Match, ProofArm, Decide, Compute, proven}

fn bool() -> NamedTerm {
  Name("Bool")
}

fn integer() -> NamedTerm {
  Name("Integer")
}

fn is_true(_value: NamedTerm) -> NamedTerm {
  equals(bool(), _value, Name("true"))
}

fn is_false(_value: NamedTerm) -> NamedTerm {
  equals(bool(), _value, Name("false"))
}

/// `left <= right` as a `Bool`.
pub fn at_most_value(_left: NamedTerm, _right: NamedTerm) -> NamedTerm {
  call("Integer.at_most_value", [_left, _right])
}

/// `left == right` of two integers as a `Bool`.
pub fn same_value(_left: NamedTerm, _right: NamedTerm) -> NamedTerm {
  call("Integer.same_value", [_left, _right])
}

fn added(_library: Library, _name: String, _statement: NamedTerm, _steps: List[Step]) -> Result[Library, ProofError] {
  result := proven(_library, _name, _statement, _steps)!
  Ok(result.0)
}

/// The proof of `goal` from a proof that `value` is both `true` and `false`.
fn absurd(_goal: NamedTerm, _value: NamedTerm, _holds: NamedTerm, _fails: NamedTerm) -> NamedTerm {
  call(
    "False.recursor",
    [
      function_of([("_", Name("False"))], _goal),
      call(
        "Bool.distinct",
        [
          call(
            "equal_transitive",
            [bool(), Name("true"), _value, Name("false"), call("equal_symmetric", [bool(), _value, Name("true"), _holds]), _fails],
          ),
        ],
      ),
    ],
  )
}

/// `true` is not `false`, and what a conjunction that holds gives.
fn with_bool_lemmas(_library: Library) -> Result[Library, ProofError] {
  bool_type := match _library.table.get("Bool") {
    Some(Inductive(id)) => id,
    _ => {
      return Err(ProofError { step: "library", goal: "", reason: "the base library has no `Bool`" })
    },
  }
  mut library := with_definition(
    _library,
    "Bool.distinct",
    implies(equals(bool(), Name("true"), Name("false")), Name("False")),
    function_of(
      [("h", equals(bool(), Name("true"), Name("false")))],
      call(
        "Equal.recursor",
        [
          bool(),
          Name("true"),
          function_of(
            [("c", bool()), ("_", equals(bool(), Name("true"), Name("c")))],
            Applied {
              function: Exactly(Recursor { inductive: bool_type, level: 1 }),
              arguments: [function_of([("_", bool())], Name("Type")), Name("True"), Name("False"), Name("c")],
            },
          ),
          Name("trivial"),
          Name("false"),
          Name("h"),
        ],
      ),
    ),
  )!
  x := Name("x")
  y := Name("y")
  both := ("holds", is_true(call("Bool.and", [x, y])))
  library = added(
    library,
    "Bool.and_left",
    for_all([("x", bool()), ("y", bool()), both], is_true(x)),
    [
      Match {
        subject: "x",
        arms: [
          ProofArm { names: [], proof: [Decide(Compute)] },
          ProofArm { names: [], proof: [Fact { name: "known", proof: Name("holds") }] },
        ],
      },
    ],
  )!
  added(
    library,
    "Bool.and_right",
    for_all([("x", bool()), ("y", bool()), both], is_true(y)),
    [
      Match {
        subject: "x",
        arms: [
          ProofArm { names: [], proof: [Fact { name: "known", proof: Name("holds") }] },
          ProofArm {
            names: [],
            proof: [
              Fact {
                name: "known",
                proof: call(
                  "False.recursor",
                  [
                    function_of([("_", Name("False"))], is_true(y)),
                    call("Bool.distinct", [call("equal_symmetric", [bool(), Name("false"), Name("true"), Name("holds")])]),
                  ],
                ),
              },
            ],
          },
        ],
      },
    ],
  )
}

/// The order and the equality of integers as `Bool` values, each tied to its proposition both ways.
fn with_integer_decisions(_library: Library) -> Result[Library, ProofError] {
  a := Name("a")
  b := Name("b")
  two := [("a", integer()), ("b", integer())]
  below := call("Integer.less_equal", [a, b])
  above := call("Integer.less_equal", [call("Integer.add", [b, Number(1)]), a])
  mut library := with_definition(
    _library,
    "Integer.at_most_value",
    implies(integer(), implies(integer(), bool())),
    function_of(two, call("Integer.choose", [bool(), a, b, Name("true"), Name("false")])),
  )!
  library = with_definition(
    library,
    "Integer.same_value",
    implies(integer(), implies(integer(), bool())),
    function_of(two, call("Bool.and", [at_most_value(a, b), at_most_value(b, a)])),
  )!
  decided := at_most_value(a, b)
  library = with_definition(
    library,
    "Integer.at_most_value_gives",
    for_all(two, implies(is_true(decided), below)),
    function_of(
      two + [("holds", is_true(decided))],
      call(
        "Integer.less_equal_total",
        [
          a,
          b,
          below,
          function_of([("k", below)], Name("k")),
          function_of(
            [("k", above)],
            absurd(below, decided, Name("holds"), call("Integer.choose_above", [bool(), a, b, Name("true"), Name("false"), Name("k")])),
          ),
        ],
      ),
    ),
  )!
  library = with_definition(
    library,
    "Integer.at_most_value_denies",
    for_all(two, implies(is_false(decided), above)),
    function_of(
      two + [("fails", is_false(decided))],
      call(
        "Integer.less_equal_total",
        [
          a,
          b,
          above,
          function_of(
            [("k", below)],
            absurd(above, decided, call("Integer.choose_at_most", [bool(), a, b, Name("true"), Name("false"), Name("k")]), Name("fails")),
          ),
          function_of([("k", above)], Name("k")),
        ],
      ),
    ),
  )!
  library = added(
    library,
    "Integer.same_value_reflexive",
    for_all([("a", integer())], is_true(same_value(a, a))),
    [
      Fact {
        name: "below",
        proof: call(
          "Integer.choose_at_most",
          [bool(), a, a, Name("true"), Name("false"), call("Integer.less_equal_reflexive", [a])],
        ),
      },
      Simplify { laws: [], once_only: false },
    ],
  )!
  reversed := at_most_value(b, a)
  with_definition(
    library,
    "Integer.same_value_gives",
    for_all(two, implies(is_true(same_value(a, b)), equals(integer(), a, b))),
    function_of(
      two + [("holds", is_true(same_value(a, b)))],
      call(
        "Integer.less_equal_antisymmetric",
        [
          a,
          b,
          call("Integer.at_most_value_gives", [a, b, call("Bool.and_left", [decided, reversed, Name("holds")])]),
          call("Integer.at_most_value_gives", [b, a, call("Bool.and_right", [decided, reversed, Name("holds")])]),
        ],
      ),
    ),
  )
}

/// Core's `map`, `all` and `any` over a list, each by recursion on the list.
fn with_list_functions(_library: Library) -> Result[Library, ProofError] {
  item := ("item", Name("Type"))
  other := ("other", Name("Type"))
  items := call("List", [Name("item")])
  others := call("List", [Name("other")])
  change := implies(Name("item"), Name("other"))
  predicate := implies(Name("item"), bool())
  mut library := with_definition(
    _library,
    "List.map",
    for_all([item, other], implies(items, implies(change, others))),
    function_of(
      [item, other, ("xs", items), ("change", change)],
      call(
        "List.recursor",
        [
          Name("item"),
          function_of([("_", items)], others),
          call("empty", [Name("other")]),
          function_of(
            [("head", Name("item")), ("tail", items), ("mapped", others)],
            call("prepend", [Name("other"), call("change", [Name("head")]), Name("mapped")]),
          ),
          Name("xs"),
        ],
      ),
    ),
  )!
  library = with_definition(
    library,
    "List.all",
    for_all([item], implies(items, implies(predicate, bool()))),
    function_of(
      [item, ("xs", items), ("holds_for", predicate)],
      call(
        "List.recursor",
        [
          Name("item"),
          function_of([("_", items)], bool()),
          Name("true"),
          function_of(
            [("head", Name("item")), ("tail", items), ("rest", bool())],
            call("Bool.and", [call("holds_for", [Name("head")]), Name("rest")]),
          ),
          Name("xs"),
        ],
      ),
    ),
  )!
  with_definition(
    library,
    "List.any",
    for_all([item], implies(items, implies(predicate, bool()))),
    function_of(
      [item, ("xs", items), ("holds_for", predicate)],
      call(
        "List.recursor",
        [
          Name("item"),
          function_of([("_", items)], bool()),
          Name("false"),
          function_of(
            [("head", Name("item")), ("tail", items), ("rest", bool())],
            call("Bool.or", [call("holds_for", [Name("head")]), Name("rest")]),
          ),
          Name("xs"),
        ],
      ),
    ),
  )
}

/// The library the translation starts from: the integer lemmas, then the decisions and core's list functions.
pub fn decision_library() -> Result[Library, ProofError] {
  integers := full_library()!
  booleans := with_bool_lemmas(integers)!
  decisions := with_integer_decisions(booleans)!
  with_list_functions(decisions)
}
