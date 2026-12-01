//! The base library, as kernel declarations: the logical connectives, equality's lemmas, natural numbers and lists. Each is checked by `kernel_core` as it is added.

use kernel_names.{
  NamedTerm,
  Name,
  Library,
  ProofError,
  call,
  for_all,
  function_of,
  implies,
  equals,
  empty_library,
  with_definition,
  with_inductive,
  Number,
}

fn type_of_types() -> NamedTerm {
  Name("Type")
}

fn natural() -> NamedTerm {
  Name("Natural")
}

fn list_of(_item: NamedTerm) -> NamedTerm {
  call(function: "List", arguments: [_item])
}

/// `False`, `True`, `Not`, `And`, `Or` and `Exists`.
fn with_logic(_library: Library) -> Result[Library, ProofError] {
  mut library := with_inductive(
    library: _library,
    name: "False",
    parameters: [],
    level: 0,
    constructors: [],
  )!
  library = with_inductive(
    library,
    name: "True",
    parameters: [],
    level: 0,
    constructors: [("trivial", [])],
  )!
  library = with_definition(
    library,
    name: "Not",
    statement: implies(condition: type_of_types(), conclusion: type_of_types()),
    value: function_of(
      binders: [("p", type_of_types())],
      body: implies(condition: Name("p"), conclusion: Name("False")),
    ),
  )!
  library = with_inductive(
    library,
    name: "And",
    parameters: [("p", type_of_types()), ("q", type_of_types())],
    level: 0,
    constructors: [("both", [("left", Name("p")), ("right", Name("q"))])],
  )!
  library = with_inductive(
    library,
    name: "Or",
    parameters: [("p", type_of_types()), ("q", type_of_types())],
    level: 0,
    constructors: [
      ("in_left", [("left", Name("p"))]),
      ("in_right", [("right", Name("q"))]),
    ],
  )!
  with_inductive(
    library,
    name: "Exists",
    parameters: [
      ("carrier", type_of_types()),
      (
        "predicate",
        implies(condition: Name("carrier"), conclusion: type_of_types()),
      ),
    ],
    level: 0,
    constructors: [
      (
        "witnessed",
        [
          ("value", Name("carrier")),
          ("proof", call(function: "predicate", arguments: [Name("value")])),
        ],
      ),
    ],
  )
}

/// Equality is symmetric and transitive, and every function keeps it.
fn with_equality(_library: Library) -> Result[Library, ProofError] {
  carrier := ("carrier", type_of_types())
  mut library := with_definition(
    library: _library,
    name: "equal_symmetric",
    statement: for_all(
      binders: [carrier, ("a", Name("carrier")), ("b", Name("carrier"))],
      body: implies(
        condition: equals(
          carrier: Name("carrier"),
          left: Name("a"),
          right: Name("b"),
        ),
        conclusion: equals(
          carrier: Name("carrier"),
          left: Name("b"),
          right: Name("a"),
        ),
      ),
    ),
    value: function_of(
      binders: [
        carrier,
        ("a", Name("carrier")),
        ("b", Name("carrier")),
        (
          "h",
          equals(carrier: Name("carrier"), left: Name("a"), right: Name("b")),
        ),
      ],
      body: call(
        function: "Equal.recursor",
        arguments: [
          Name("carrier"),
          Name("a"),
          function_of(
            binders: [
              ("c", Name("carrier")),
              (
                "_",
                equals(
                  carrier: Name("carrier"),
                  left: Name("a"),
                  right: Name("c"),
                ),
              ),
            ],
            body: equals(
              carrier: Name("carrier"),
              left: Name("c"),
              right: Name("a"),
            ),
          ),
          call(function: "Reflexive", arguments: [Name("carrier"), Name("a")]),
          Name("b"),
          Name("h"),
        ],
      ),
    ),
  )!
  library = with_definition(
    library,
    name: "equal_transitive",
    statement: for_all(
      binders: [
        carrier,
        ("a", Name("carrier")),
        ("b", Name("carrier")),
        ("c", Name("carrier")),
      ],
      body: implies(
        condition: equals(
          carrier: Name("carrier"),
          left: Name("a"),
          right: Name("b"),
        ),
        conclusion: implies(
          condition: equals(
            carrier: Name("carrier"),
            left: Name("b"),
            right: Name("c"),
          ),
          conclusion: equals(
            carrier: Name("carrier"),
            left: Name("a"),
            right: Name("c"),
          ),
        ),
      ),
    ),
    value: function_of(
      binders: [
        carrier,
        ("a", Name("carrier")),
        ("b", Name("carrier")),
        ("c", Name("carrier")),
        (
          "first",
          equals(carrier: Name("carrier"), left: Name("a"), right: Name("b")),
        ),
        (
          "second",
          equals(carrier: Name("carrier"), left: Name("b"), right: Name("c")),
        ),
      ],
      body: call(
        function: "Equal.recursor",
        arguments: [
          Name("carrier"),
          Name("b"),
          function_of(
            binders: [
              ("d", Name("carrier")),
              (
                "_",
                equals(
                  carrier: Name("carrier"),
                  left: Name("b"),
                  right: Name("d"),
                ),
              ),
            ],
            body: equals(
              carrier: Name("carrier"),
              left: Name("a"),
              right: Name("d"),
            ),
          ),
          Name("first"),
          Name("c"),
          Name("second"),
        ],
      ),
    ),
  )!
  with_definition(
    library,
    name: "equal_congruent",
    statement: for_all(
      binders: [
        ("domain", type_of_types()),
        ("codomain", type_of_types()),
        ("f", implies(condition: Name("domain"), conclusion: Name("codomain"))),
        ("a", Name("domain")),
        ("b", Name("domain")),
      ],
      body: implies(
        condition: equals(
          carrier: Name("domain"),
          left: Name("a"),
          right: Name("b"),
        ),
        conclusion: equals(
          carrier: Name("codomain"),
          left: call(function: "f", arguments: [Name("a")]),
          right: call(function: "f", arguments: [Name("b")]),
        ),
      ),
    ),
    value: function_of(
      binders: [
        ("domain", type_of_types()),
        ("codomain", type_of_types()),
        ("f", implies(condition: Name("domain"), conclusion: Name("codomain"))),
        ("a", Name("domain")),
        ("b", Name("domain")),
        (
          "h",
          equals(carrier: Name("domain"), left: Name("a"), right: Name("b")),
        ),
      ],
      body: call(
        function: "Equal.recursor",
        arguments: [
          Name("domain"),
          Name("a"),
          function_of(
            binders: [
              ("c", Name("domain")),
              (
                "_",
                equals(
                  carrier: Name("domain"),
                  left: Name("a"),
                  right: Name("c"),
                ),
              ),
            ],
            body: equals(
              carrier: Name("codomain"),
              left: call(function: "f", arguments: [Name("a")]),
              right: call(function: "f", arguments: [Name("c")]),
            ),
          ),
          call(
            function: "Reflexive",
            arguments: [
              Name("codomain"),
              call(function: "f", arguments: [Name("a")]),
            ],
          ),
          Name("b"),
          Name("h"),
        ],
      ),
    ),
  )
}

/// The natural numbers with `Natural.add`, by recursion on its first argument.
fn with_naturals(_library: Library) -> Result[Library, ProofError] {
  library := with_inductive(
    library: _library,
    name: "Natural",
    parameters: [],
    level: 0,
    constructors: [("zero", []), ("successor", [("previous", natural())])],
  )!
  with_definition(
    library,
    name: "Natural.add",
    statement: implies(
      condition: natural(),
      conclusion: implies(condition: natural(), conclusion: natural()),
    ),
    value: function_of(
      binders: [("a", natural()), ("b", natural())],
      body: call(
        function: "Natural.recursor",
        arguments: [
          function_of(binders: [("_", natural())], body: natural()),
          Name("b"),
          function_of(
            binders: [("previous", natural()), ("sum", natural())],
            body: call(function: "successor", arguments: [Name("sum")]),
          ),
          Name("a"),
        ],
      ),
    ),
  )
}

/// Lists with `List.append` and `List.length`, each by recursion on its list.
fn with_lists(_library: Library) -> Result[Library, ProofError] {
  item := ("item", type_of_types())
  items := list_of(Name("item"))
  mut library := with_inductive(
    library: _library,
    name: "List",
    parameters: [item],
    level: 0,
    constructors: [
      ("empty", []),
      ("prepend", [("head", Name("item")), ("tail", items)]),
    ],
  )!
  library = with_definition(
    library,
    name: "List.append",
    statement: for_all(
      binders: [item],
      body: implies(
        condition: items,
        conclusion: implies(condition: items, conclusion: items),
      ),
    ),
    value: function_of(
      binders: [item, ("xs", items), ("ys", items)],
      body: call(
        function: "List.recursor",
        arguments: [
          Name("item"),
          function_of(binders: [("_", items)], body: items),
          Name("ys"),
          function_of(
            binders: [
              ("head", Name("item")),
              ("tail", items),
              ("appended", items),
            ],
            body: call(
              function: "prepend",
              arguments: [Name("item"), Name("head"), Name("appended")],
            ),
          ),
          Name("xs"),
        ],
      ),
    ),
  )!
  with_definition(
    library,
    name: "List.length",
    statement: for_all(
      binders: [item],
      body: implies(condition: items, conclusion: natural()),
    ),
    value: function_of(
      binders: [item, ("xs", items)],
      body: call(
        function: "List.recursor",
        arguments: [
          Name("item"),
          function_of(binders: [("_", items)], body: natural()),
          Name("zero"),
          function_of(
            binders: [
              ("head", Name("item")),
              ("tail", items),
              ("counted", natural()),
            ],
            body: call(function: "successor", arguments: [Name("counted")]),
          ),
          Name("xs"),
        ],
      ),
    ),
  )
}

/// `Bool` with `Bool.not`, `Bool.and` and `Bool.or`, each by cases on its first argument.
fn with_booleans(_library: Library) -> Result[Library, ProofError] {
  bool := Name("Bool")
  constant := function_of(binders: [("_", bool)], body: bool)
  mut library := with_inductive(
    library: _library,
    name: "Bool",
    parameters: [],
    level: 0,
    constructors: [("true", []), ("false", [])],
  )!
  library = with_definition(
    library,
    name: "Bool.not",
    statement: implies(condition: bool, conclusion: bool),
    value: function_of(
      binders: [("a", bool)],
      body: call(
        function: "Bool.recursor",
        arguments: [constant, Name("false"), Name("true"), Name("a")],
      ),
    ),
  )!
  library = with_definition(
    library,
    name: "Bool.and",
    statement: implies(
      condition: bool,
      conclusion: implies(condition: bool, conclusion: bool),
    ),
    value: function_of(
      binders: [("a", bool), ("b", bool)],
      body: call(
        function: "Bool.recursor",
        arguments: [constant, Name("b"), Name("false"), Name("a")],
      ),
    ),
  )!
  with_definition(
    library,
    name: "Bool.or",
    statement: implies(
      condition: bool,
      conclusion: implies(condition: bool, conclusion: bool),
    ),
    value: function_of(
      binders: [("a", bool), ("b", bool)],
      body: call(
        function: "Bool.recursor",
        arguments: [constant, Name("true"), Name("b"), Name("a")],
      ),
    ),
  )
}

/// `List.count`, a list's length as an integer.
fn with_counts(_library: Library) -> Result[Library, ProofError] {
  item := ("item", type_of_types())
  items := list_of(Name("item"))
  with_definition(
    library: _library,
    name: "List.count",
    statement: for_all(
      binders: [item],
      body: implies(condition: items, conclusion: Name("Integer")),
    ),
    value: function_of(
      binders: [item, ("xs", items)],
      body: call(
        function: "List.recursor",
        arguments: [
          Name("item"),
          function_of(binders: [("_", items)], body: Name("Integer")),
          Number(0),
          function_of(
            binders: [
              ("head", Name("item")),
              ("tail", items),
              ("counted", Name("Integer")),
            ],
            body: call(
              function: "Integer.add",
              arguments: [Number(1), Name("counted")],
            ),
          ),
          Name("xs"),
        ],
      ),
    ),
  )
}

/// The library every proof starts from.
pub fn base_library() -> Result[Library, ProofError] {
  logic := with_logic(empty_library())!
  equality := with_equality(logic)!
  naturals := with_naturals(equality)!
  lists := with_lists(naturals)!
  booleans := with_booleans(lists)!
  with_counts(booleans)
}
