//! The models of what core decides and computes, as kernel definitions with their lemmas: the order and equality of integers as `Bool` values, and core's `map`, `all` and `any` over a list. Untrusted: each definition and lemma is checked by `kernel_core` as it is added.

use kernel_core.{Inductive, Recursor}
use kernel_names.{
  NamedTerm,
  Name,
  Number,
  Applied,
  Exactly,
  Library,
  ProofError,
  call,
  for_all,
  function_of,
  implies,
  equals,
  with_definition,
}
use kernel_integers.full_library
use kernel_steps.{
  Step,
  Simplify,
  Fact,
  Match,
  ProofArm,
  Decide,
  Compute,
  proven,
}

fn bool() -> NamedTerm {
  Name("Bool")
}

fn integer() -> NamedTerm {
  Name("Integer")
}

fn is_true(_value: NamedTerm) -> NamedTerm {
  equals(carrier: bool(), left: _value, right: Name("true"))
}

fn is_false(_value: NamedTerm) -> NamedTerm {
  equals(carrier: bool(), left: _value, right: Name("false"))
}

/// `left <= right` as a `Bool`.
pub fn at_most_value(left, right: NamedTerm) -> NamedTerm {
  call(function: "Integer.at_most_value", arguments: [left, right])
}

/// `left == right` of two integers as a `Bool`.
pub fn same_value(left, right: NamedTerm) -> NamedTerm {
  call(function: "Integer.same_value", arguments: [left, right])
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

/// The proof of `goal` from a proof that `value` is both `true` and `false`.
fn absurd(goal, value, holds_, fails: NamedTerm) -> NamedTerm {
  call(
    function: "False.recursor",
    arguments: [
      function_of(binders: [("_", Name("False"))], body: goal),
      call(
        function: "Bool.distinct",
        arguments: [
          call(
            function: "equal_transitive",
            arguments: [
              bool(),
              Name("true"),
              value,
              Name("false"),
              call(
                function: "equal_symmetric",
                arguments: [bool(), value, Name("true"), holds_],
              ),
              fails,
            ],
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
      return ProofError {
        step: "library",
        goal: "",
        reason: "the base library has no `Bool`",
      }
    },
  }
  mut library := with_definition(
    library: _library,
    name: "Bool.distinct",
    statement: implies(
      condition: equals(
        carrier: bool(),
        left: Name("true"),
        right: Name("false"),
      ),
      conclusion: Name("False"),
    ),
    value: function_of(
      binders: [
        ("h", equals(carrier: bool(), left: Name("true"), right: Name("false"))),
      ],
      body: call(
        function: "Equal.recursor",
        arguments: [
          bool(),
          Name("true"),
          function_of(
            binders: [
              ("c", bool()),
              (
                "_",
                equals(carrier: bool(), left: Name("true"), right: Name("c")),
              ),
            ],
            body: Applied {
              function: Exactly(Recursor { inductive: bool_type, level: 1 }),
              arguments: [
                function_of(binders: [("_", bool())], body: Name("Type")),
                Name("True"),
                Name("False"),
                Name("c"),
              ],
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
  both := ("holds", is_true(call(function: "Bool.and", arguments: [x, y])))
  library = added(
    library,
    name: "Bool.and_left",
    statement: for_all(
      binders: [("x", bool()), ("y", bool()), both],
      body: is_true(x),
    ),
    steps: [
      Match {
        subject: "x",
        arms: [
          ProofArm { names: [], proof: [Decide(Compute)] },
          ProofArm {
            names: [],
            proof: [Fact { name: "known", proof: Name("holds") }],
          },
        ],
      },
    ],
  )!
  added(
    library,
    name: "Bool.and_right",
    statement: for_all(
      binders: [("x", bool()), ("y", bool()), both],
      body: is_true(y),
    ),
    steps: [
      Match {
        subject: "x",
        arms: [
          ProofArm {
            names: [],
            proof: [Fact { name: "known", proof: Name("holds") }],
          },
          ProofArm {
            names: [],
            proof: [
              Fact {
                name: "known",
                proof: call(
                  function: "False.recursor",
                  arguments: [
                    function_of(
                      binders: [("_", Name("False"))],
                      body: is_true(y),
                    ),
                    call(
                      function: "Bool.distinct",
                      arguments: [
                        call(
                          function: "equal_symmetric",
                          arguments: [
                            bool(),
                            Name("false"),
                            Name("true"),
                            Name("holds"),
                          ],
                        ),
                      ],
                    ),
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
  below := call(function: "Integer.less_equal", arguments: [a, b])
  above := call(
    function: "Integer.less_equal",
    arguments: [call(function: "Integer.add", arguments: [b, Number(1)]), a],
  )
  mut library := with_definition(
    library: _library,
    name: "Integer.at_most_value",
    statement: implies(
      condition: integer(),
      conclusion: implies(condition: integer(), conclusion: bool()),
    ),
    value: function_of(
      binders: two,
      body: call(
        function: "Integer.choose",
        arguments: [bool(), a, b, Name("true"), Name("false")],
      ),
    ),
  )!
  library = with_definition(
    library,
    name: "Integer.same_value",
    statement: implies(
      condition: integer(),
      conclusion: implies(condition: integer(), conclusion: bool()),
    ),
    value: function_of(
      binders: two,
      body: call(
        function: "Bool.and",
        arguments: [
          at_most_value(left: a, right: b),
          at_most_value(left: b, right: a),
        ],
      ),
    ),
  )!
  decided := at_most_value(left: a, right: b)
  library = with_definition(
    library,
    name: "Integer.at_most_value_gives",
    statement: for_all(
      binders: two,
      body: implies(condition: is_true(decided), conclusion: below),
    ),
    value: function_of(
      binders: two + [("holds", is_true(decided))],
      body: call(
        function: "Integer.less_equal_total",
        arguments: [
          a,
          b,
          below,
          function_of(binders: [("k", below)], body: Name("k")),
          function_of(
            binders: [("k", above)],
            body: absurd(
              goal: below,
              value: decided,
              holds_: Name("holds"),
              fails: call(
                function: "Integer.choose_above",
                arguments: [
                  bool(),
                  a,
                  b,
                  Name("true"),
                  Name("false"),
                  Name("k"),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  )!
  library = with_definition(
    library,
    name: "Integer.at_most_value_denies",
    statement: for_all(
      binders: two,
      body: implies(condition: is_false(decided), conclusion: above),
    ),
    value: function_of(
      binders: two + [("fails", is_false(decided))],
      body: call(
        function: "Integer.less_equal_total",
        arguments: [
          a,
          b,
          above,
          function_of(
            binders: [("k", below)],
            body: absurd(
              goal: above,
              value: decided,
              holds_: call(
                function: "Integer.choose_at_most",
                arguments: [
                  bool(),
                  a,
                  b,
                  Name("true"),
                  Name("false"),
                  Name("k"),
                ],
              ),
              fails: Name("fails"),
            ),
          ),
          function_of(binders: [("k", above)], body: Name("k")),
        ],
      ),
    ),
  )!
  for decision in [
    ("Integer.at_most_value_holds", below, "Integer.choose_at_most", is_true(decided)),
    ("Integer.at_most_value_fails", above, "Integer.choose_above", is_false(decided)),
  ] {
    library = with_definition(
      library,
      name: decision.0,
      statement: for_all(
        binders: two,
        body: implies(condition: decision.1, conclusion: decision.3),
      ),
      value: function_of(
        binders: two + [("k", decision.1)],
        body: call(
          function: decision.2,
          arguments: [bool(), a, b, Name("true"), Name("false"), Name("k")],
        ),
      ),
    )!
  }
  library = added(
    library,
    name: "Integer.same_value_reflexive",
    statement: for_all(
      binders: [("a", integer())],
      body: is_true(same_value(left: a, right: a)),
    ),
    steps: [
      Fact {
        name: "below",
        proof: call(
          function: "Integer.at_most_value_holds",
          arguments: [
            a,
            a,
            call(function: "Integer.less_equal_reflexive", arguments: [a]),
          ],
        ),
      },
      Simplify { laws: [], once_only: false },
    ],
  )!
  reversed := at_most_value(left: b, right: a)
  with_definition(
    library,
    name: "Integer.same_value_gives",
    statement: for_all(
      binders: two,
      body: implies(
        condition: is_true(same_value(left: a, right: b)),
        conclusion: equals(carrier: integer(), left: a, right: b),
      ),
    ),
    value: function_of(
      binders: two + [("holds", is_true(same_value(left: a, right: b)))],
      body: call(
        function: "Integer.less_equal_antisymmetric",
        arguments: [
          a,
          b,
          call(
            function: "Integer.at_most_value_gives",
            arguments: [
              a,
              b,
              call(
                function: "Bool.and_left",
                arguments: [decided, reversed, Name("holds")],
              ),
            ],
          ),
          call(
            function: "Integer.at_most_value_gives",
            arguments: [
              b,
              a,
              call(
                function: "Bool.and_right",
                arguments: [decided, reversed, Name("holds")],
              ),
            ],
          ),
        ],
      ),
    ),
  )
}

/// Core's `map`, `all` and `any` over a list, each by recursion on the list.
fn with_list_functions(_library: Library) -> Result[Library, ProofError] {
  item := ("item", Name("Type"))
  other := ("other", Name("Type"))
  items := call(function: "List", arguments: [Name("item")])
  others := call(function: "List", arguments: [Name("other")])
  change := implies(condition: Name("item"), conclusion: Name("other"))
  predicate := implies(condition: Name("item"), conclusion: bool())
  mut library := with_definition(
    library: _library,
    name: "List.map",
    statement: for_all(
      binders: [item, other],
      body: implies(
        condition: items,
        conclusion: implies(condition: change, conclusion: others),
      ),
    ),
    value: function_of(
      binders: [item, other, ("xs", items), ("change", change)],
      body: call(
        function: "List.recursor",
        arguments: [
          Name("item"),
          function_of(binders: [("_", items)], body: others),
          call(function: "empty", arguments: [Name("other")]),
          function_of(
            binders: [
              ("head", Name("item")),
              ("tail", items),
              ("mapped", others),
            ],
            body: call(
              function: "prepend",
              arguments: [
                Name("other"),
                call(function: "change", arguments: [Name("head")]),
                Name("mapped"),
              ],
            ),
          ),
          Name("xs"),
        ],
      ),
    ),
  )!
  library = with_definition(
    library,
    name: "List.all",
    statement: for_all(
      binders: [item],
      body: implies(
        condition: items,
        conclusion: implies(condition: predicate, conclusion: bool()),
      ),
    ),
    value: function_of(
      binders: [item, ("xs", items), ("holds_for", predicate)],
      body: call(
        function: "List.recursor",
        arguments: [
          Name("item"),
          function_of(binders: [("_", items)], body: bool()),
          Name("true"),
          function_of(
            binders: [
              ("head", Name("item")),
              ("tail", items),
              ("rest", bool()),
            ],
            body: call(
              function: "Bool.and",
              arguments: [
                call(function: "holds_for", arguments: [Name("head")]),
                Name("rest"),
              ],
            ),
          ),
          Name("xs"),
        ],
      ),
    ),
  )!
  with_definition(
    library,
    name: "List.any",
    statement: for_all(
      binders: [item],
      body: implies(
        condition: items,
        conclusion: implies(condition: predicate, conclusion: bool()),
      ),
    ),
    value: function_of(
      binders: [item, ("xs", items), ("holds_for", predicate)],
      body: call(
        function: "List.recursor",
        arguments: [
          Name("item"),
          function_of(binders: [("_", items)], body: bool()),
          Name("false"),
          function_of(
            binders: [
              ("head", Name("item")),
              ("tail", items),
              ("rest", bool()),
            ],
            body: call(
              function: "Bool.or",
              arguments: [
                call(function: "holds_for", arguments: [Name("head")]),
                Name("rest"),
              ],
            ),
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
