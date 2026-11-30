//! The base library, as kernel declarations: the logical connectives, equality's lemmas, natural numbers and lists. Each is checked by `kernel_core` as it is added.
use kernel_names.{NamedTerm, Name, Library, ProofError, call, for_all, function_of, implies, equals, empty_library, with_definition, with_inductive, Number}

fn type_of_types() -> NamedTerm {
  Name("Type")
}

fn natural() -> NamedTerm {
  Name("Natural")
}

fn list_of(_item: NamedTerm) -> NamedTerm {
  call("List", [_item])
}

/// `False`, `True`, `Not`, `And`, `Or` and `Exists`.
fn with_logic(_library: Library) -> Result[Library, ProofError] {
  mut library := with_inductive(_library, "False", [], 0, [])!
  library = with_inductive(library, "True", [], 0, [("trivial", [])])!
  library = with_definition(
    library,
    "Not",
    implies(type_of_types(), type_of_types()),
    function_of([("p", type_of_types())], implies(Name("p"), Name("False"))),
  )!
  library = with_inductive(
    library,
    "And",
    [("p", type_of_types()), ("q", type_of_types())],
    0,
    [("both", [("left", Name("p")), ("right", Name("q"))])],
  )!
  library = with_inductive(
    library,
    "Or",
    [("p", type_of_types()), ("q", type_of_types())],
    0,
    [("in_left", [("left", Name("p"))]), ("in_right", [("right", Name("q"))])],
  )!
  with_inductive(
    library,
    "Exists",
    [("carrier", type_of_types()), ("predicate", implies(Name("carrier"), type_of_types()))],
    0,
    [("witnessed", [("value", Name("carrier")), ("proof", call("predicate", [Name("value")]))])],
  )
}

/// Equality is symmetric and transitive, and every function keeps it.
fn with_equality(_library: Library) -> Result[Library, ProofError] {
  carrier := ("carrier", type_of_types())
  mut library := with_definition(
    _library,
    "equal_symmetric",
    for_all(
      [carrier, ("a", Name("carrier")), ("b", Name("carrier"))],
      implies(equals(Name("carrier"), Name("a"), Name("b")), equals(Name("carrier"), Name("b"), Name("a"))),
    ),
    function_of(
      [carrier, ("a", Name("carrier")), ("b", Name("carrier")), ("h", equals(Name("carrier"), Name("a"), Name("b")))],
      call(
        "Equal.recursor",
        [
          Name("carrier"),
          Name("a"),
          function_of(
            [("c", Name("carrier")), ("_", equals(Name("carrier"), Name("a"), Name("c")))],
            equals(Name("carrier"), Name("c"), Name("a")),
          ),
          call("Reflexive", [Name("carrier"), Name("a")]),
          Name("b"),
          Name("h"),
        ],
      ),
    ),
  )!
  library = with_definition(
    library,
    "equal_transitive",
    for_all(
      [carrier, ("a", Name("carrier")), ("b", Name("carrier")), ("c", Name("carrier"))],
      implies(
        equals(Name("carrier"), Name("a"), Name("b")),
        implies(equals(Name("carrier"), Name("b"), Name("c")), equals(Name("carrier"), Name("a"), Name("c"))),
      ),
    ),
    function_of(
      [
        carrier,
        ("a", Name("carrier")),
        ("b", Name("carrier")),
        ("c", Name("carrier")),
        ("first", equals(Name("carrier"), Name("a"), Name("b"))),
        ("second", equals(Name("carrier"), Name("b"), Name("c"))),
      ],
      call(
        "Equal.recursor",
        [
          Name("carrier"),
          Name("b"),
          function_of(
            [("d", Name("carrier")), ("_", equals(Name("carrier"), Name("b"), Name("d")))],
            equals(Name("carrier"), Name("a"), Name("d")),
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
    "equal_congruent",
    for_all(
      [
        ("domain", type_of_types()),
        ("codomain", type_of_types()),
        ("f", implies(Name("domain"), Name("codomain"))),
        ("a", Name("domain")),
        ("b", Name("domain")),
      ],
      implies(
        equals(Name("domain"), Name("a"), Name("b")),
        equals(Name("codomain"), call("f", [Name("a")]), call("f", [Name("b")])),
      ),
    ),
    function_of(
      [
        ("domain", type_of_types()),
        ("codomain", type_of_types()),
        ("f", implies(Name("domain"), Name("codomain"))),
        ("a", Name("domain")),
        ("b", Name("domain")),
        ("h", equals(Name("domain"), Name("a"), Name("b"))),
      ],
      call(
        "Equal.recursor",
        [
          Name("domain"),
          Name("a"),
          function_of(
            [("c", Name("domain")), ("_", equals(Name("domain"), Name("a"), Name("c")))],
            equals(Name("codomain"), call("f", [Name("a")]), call("f", [Name("c")])),
          ),
          call("Reflexive", [Name("codomain"), call("f", [Name("a")])]),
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
    _library,
    "Natural",
    [],
    0,
    [("zero", []), ("successor", [("previous", natural())])],
  )!
  with_definition(
    library,
    "Natural.add",
    implies(natural(), implies(natural(), natural())),
    function_of(
      [("a", natural()), ("b", natural())],
      call(
        "Natural.recursor",
        [
          function_of([("_", natural())], natural()),
          Name("b"),
          function_of([("previous", natural()), ("sum", natural())], call("successor", [Name("sum")])),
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
    _library,
    "List",
    [item],
    0,
    [("empty", []), ("prepend", [("head", Name("item")), ("tail", items)])],
  )!
  library = with_definition(
    library,
    "List.append",
    for_all([item], implies(items, implies(items, items))),
    function_of(
      [item, ("xs", items), ("ys", items)],
      call(
        "List.recursor",
        [
          Name("item"),
          function_of([("_", items)], items),
          Name("ys"),
          function_of(
            [("head", Name("item")), ("tail", items), ("appended", items)],
            call("prepend", [Name("item"), Name("head"), Name("appended")]),
          ),
          Name("xs"),
        ],
      ),
    ),
  )!
  with_definition(
    library,
    "List.length",
    for_all([item], implies(items, natural())),
    function_of(
      [item, ("xs", items)],
      call(
        "List.recursor",
        [
          Name("item"),
          function_of([("_", items)], natural()),
          Name("zero"),
          function_of(
            [("head", Name("item")), ("tail", items), ("counted", natural())],
            call("successor", [Name("counted")]),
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
  constant := function_of([("_", bool)], bool)
  mut library := with_inductive(_library, "Bool", [], 0, [("true", []), ("false", [])])!
  library = with_definition(
    library,
    "Bool.not",
    implies(bool, bool),
    function_of([("a", bool)], call("Bool.recursor", [constant, Name("false"), Name("true"), Name("a")])),
  )!
  library = with_definition(
    library,
    "Bool.and",
    implies(bool, implies(bool, bool)),
    function_of([("a", bool), ("b", bool)], call("Bool.recursor", [constant, Name("b"), Name("false"), Name("a")])),
  )!
  with_definition(
    library,
    "Bool.or",
    implies(bool, implies(bool, bool)),
    function_of([("a", bool), ("b", bool)], call("Bool.recursor", [constant, Name("true"), Name("b"), Name("a")])),
  )
}

/// `List.count`, a list's length as an integer.
fn with_counts(_library: Library) -> Result[Library, ProofError] {
  item := ("item", type_of_types())
  items := list_of(Name("item"))
  with_definition(
    _library,
    "List.count",
    for_all([item], implies(items, Name("Integer"))),
    function_of(
      [item, ("xs", items)],
      call(
        "List.recursor",
        [
          Name("item"),
          function_of([("_", items)], Name("Integer")),
          Number(0),
          function_of(
            [("head", Name("item")), ("tail", items), ("counted", Name("Integer"))],
            call("Integer.add", [Number(1), Name("counted")]),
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
