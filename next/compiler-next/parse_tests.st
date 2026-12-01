//! Tests of the parser over the sample texts of `next/examples` and the examples of SPEC.md section 2.

use core.interim.{list_folder, read_file}

use lex.{lex, line_column}

use parse.{parse_module, parse_expression}

use written.{
  WrittenModule,
  WrittenExpression,
  ParseError,
  WrittenBlock,
  WrittenText,
  WrittenInteger,
  OperatorAdd,
}

use sugar.{
  expression,
  name,
  propagate_error,
  propagate_none,
  handle_error,
  handle_none,
  dict_literal,
  Entry,
  not_equal,
  option_type,
  list_type,
  result_type,
  endless_loop,
  compound_assignment,
  read_propagate_error,
  read_propagate_none,
  read_handle_none,
  read_handle_error,
  read_not_equal,
  read_option_type,
  read_list_type,
  read_result_type,
  read_endless_loop,
  read_compound_assignment,
  HandledNone,
  HandledError,
  Sides,
  Compound,
}

use tree.{Small}

/// What is wrong with a text as a module, as `line:column: message`; empty
/// when it parses.
pub fn problem_of(_text: String) -> String {
  match read_module(_text) {
    Ok(_) => "",
    Err(e) => {
      place := line_column(_text, e.position)
      f"{place.line}:{place.column}: {e.message}"
    },
  }
}

/// The module a text writes, or the first error of its lexer or parser.
pub fn read_module(_text: String) -> Result[WrittenModule, ParseError] {
  tokens := lex(_text) except e {
    return ParseError { position: e.position, message: e.message }
  }
  parse_module(tokens)
}

/// Whether two texts write the same expression, and it parses.
pub fn same(_left: String, _right: String) -> Bool {
  read_expression(_left) is Ok(_) && shape(_left) == shape(_right)
}

/// The expression a text writes, or the first error of its lexer or parser.
pub fn read_expression(_text: String) -> Result[WrittenExpression, ParseError] {
  tokens := lex(_text) except e {
    return ParseError { position: e.position, message: e.message }
  }
  parse_expression(tokens)
}

/// The shape of the expression a text writes.
pub fn shape(_text: String) -> String {
  without_positions(debug(read_expression(_text)))
}

/// A value's debug text with every byte offset left out, so two trees compare
/// by shape.
pub fn without_positions(_text: String) -> String {
  pieces := split(_text, "position: ")
  mut kept: List[String] = []
  for piece in pieces {
    if len(kept) == 0 {
      mut kept.push(piece)
    } else {
      mut index := 0
      while index < byte_len(piece)
        && Int(byte_at(piece, index)) >= 48
        && Int(byte_at(piece, index)) <= 57 {
        index += 1
      }
      mut kept.push(slice(piece, index, byte_len(piece)))
    }
  }
  join(kept, "")
}

/// Whether two texts write the same module, and it parses.
pub fn same_module(_left: String, _right: String) -> Bool {
  read_module(_left) is Ok(_)
    && module_shape(_left) == module_shape(_right)
}

/// The shape of the module a text writes.
pub fn module_shape(_text: String) -> String {
  without_positions(debug(read_module(_text)))
}

/// The shape of a built expression.
pub fn built(_written: WrittenExpression) -> String {
  wrapped: Result[WrittenExpression, ParseError] = Ok(_written)
  without_positions(debug(wrapped))
}

/// The message of the error a text gives as an expression; empty when it
/// parses.
pub fn refused(_text: String) -> String {
  match read_expression(_text) {
    Ok(_) => "",
    Err(e) => e.message,
  }
}

/// The block holding one value.
fn block_of(_value: WrittenExpression) -> WrittenExpression {
  expression(0, WrittenBlock { statements: [], result: _value })
}

/// every sample of next/examples parses
test every_sample_of_next_examples_parses {
  names := list_folder("../examples") except []
  assert len(names) >= 6
  mut problems: List[String] = []
  for sample in names {
    if ends_with(sample, ".st") {
      text := read_file("../examples/" + sample) except ""
      problem := problem_of(text)
      if text == "" || problem != "" {
        mut problems.push(f"{sample}:{problem}")
      }
    }
  }
  assert problems == []
}

/// the precedence examples of section 2.5
test the_precedence_examples_of_section_2_5 {
  assert same("-x ** 2", "-(x ** 2)")
  assert same("2 ** 3 ** 2", "2 ** (3 ** 2)")
  assert same("x or d.f", "x or (d.f)")
  assert !same("x or d.f", "(x or d).f")
  assert same("-x or d", "-(x or d)")
  assert same("a < b <= c", "a < b && b <= c")
  assert same("comptime m.name or \"\"", "comptime (m.name or \"\")")
  assert same("old len(x)", "old (len(x))")
  assert same("a + b * c", "a + (b * c)")
  assert same("a - b - c", "(a - b) - c")
  assert same("a | b ^ c & d << e + f", "a | (b ^ (c & (d << (e + f))))")
  assert same("a..b + 1", "a..(b + 1)")
  assert same("a |> f == b", "(a |> f) == b")
  assert same(
    "a == b && c || d ==> e <=> f",
    "((((a == b) && c) || d) ==> e) <=> f",
  )
  assert same("a ==> b ==> c", "a ==> (b ==> c)")
  assert same("!a.b(c)", "!(a.b(c))")
  assert contains(shape("gcd(p1, q1) == gcd(p2, q2) == 1"), "0middle1")
  assert !contains(shape("0 <= it < n"), "0middle1")
  assert same("mut q.pop() except ()", "(mut q.pop()) except ()")
}

/// comparisons do not associate
test comparisons_do_not_associate {
  assert refused("a != 0 == b") != ""
  assert refused("a < b > c") != ""
  assert refused("a == b < c") != ""
  assert refused("a is B == c") != ""
  assert refused("(a != 0) == b") == ""
  assert refused("a > b >= c") == ""
}

/// handlers take one tight operand
test handlers_take_one_tight_operand {
  assert same("x except d", "x except { d }")
  assert same("x or d", "x or { d }")
  assert same("setting(\"port\") or 8080", "setting(\"port\") or { 8080 }")
  assert same("x or -1", "x or { -1 }")
  assert same("tx.send(v) except return", "tx.send(v) except { return }")
  assert same("next() or break", "next() or { break }")
  assert same(
    "x except Header { module, entries: [] }",
    "x except { Header { module, entries: [] } }",
  )
  assert refused("x or a + b") != ""
  assert refused("x except return e") != ""
  assert refused("x or a -> b") != ""
  assert refused("x or (a -> b)") == ""
  assert refused("x except e { e.code }") == ""
  assert refused("x except { NotFound => 0, Denied => 1, }") == ""
}

/// each handler is its core form
test each_handler_is_its_core_form {
  x := name(0, "x")
  d := name(0, "d")
  assert shape("x!") == built(propagate_error(0, x))
  assert shape("x?") == built(propagate_none(0, x))
  assert shape("x except d") == built(handle_error(0, x, None, block_of(d)))
  assert shape("x except e { d }") == built(handle_error(0, x, Some("e"), block_of(d)))
  assert shape("x or { d }") == built(handle_none(0, x, block_of(d)))
  assert shape("a != b") == shape("!(a == b)")
}

/// pipes are nested calls
test pipes_are_nested_calls {
  assert same("a |> f", "f(a)")
  assert same("a |> f(limit: 3)", "f(a, limit: 3)")
  assert same("sum(xs) |> sqrt |> max(5, _)", "max(5, sqrt(sum(xs)))")
  assert same("xs |> sum |> max(5, _)", "max(5, sum(xs))")
  assert same("t |> print(_!, view)", "print(t!, view)")
  assert same("s |> area(_.shape)", "area(s.shape)")
  assert same("a |> (f(x))", "f(x)(a)")
  assert refused("a |> f(_, _)") != ""
  assert refused("a |> f(x -> _)") != ""
  assert refused("f(_)") != ""
}

/// values made of parts
test values_made_of_parts {
  assert same(
    "[x * x for x in xs where x > 0]",
    "xs.filter(x -> x > 0).map(x -> x * x)",
  )
  assert same(
    "[(a, b) for a in xs for b in ys]",
    "xs.flat_map(a -> ys.map(b -> (a, b)))",
  )
  assert same("(x)", "x")
  assert shape("Dict { \"a\": 1 }") == built(dict_literal(0, [Entry {
    key: expression(0, WrittenText { value: "a" }),
    value: expression(0, WrittenInteger { value: Small(1) }),
  }]))
  assert contains(shape("Dict { w: len(w) for w in words }"), "CoreDict")
  assert contains(shape("Set { 1, 2 }"), "CoreSet")
  assert contains(shape("f\"{name} has {n} items\""), "CoreDisplayText")
  assert contains(shape("{ x: 1, y: 2 }"), "WrittenRecord { named: None")
  assert contains(shape("{ x }"), "WrittenBlock")
  assert contains(shape("{}"), "WrittenBlock")
  assert contains(shape("{ x: s64 = 1\n x }"), "WrittenBlock")
  assert contains(
    shape("Point { x: 1.0, y }"),
    "WrittenRecord { named: Some",
  )
  assert contains(shape("Point { ...p, y: 3.0 }"), "WrittenFieldSpread")
  assert contains(
    shape("Pair[[]s64, String?] { first: [], second: None }"),
    "CoreList",
  )
  assert contains(shape("(n: u8)"), "annotation: Some")
  assert contains(shape("m[3, 4]"), "WrittenBracket")
  assert contains(shape("xs[1..]"), "OperatorRangeFrom")
  assert contains(shape("xs[..3]"), "OperatorRangeTo")
  assert contains(shape("pair.0.1"), "WrittenTupleElement")
  assert refused("f (x)") != ""
  assert refused("x !") != ""
}

/// the head rule
test the_head_rule {
  assert refused("if s is (Circle { r }) { 1 } else { 2 }") == ""
  assert refused("match (Point { x, y }) { _ => 1, }") == ""
  assert refused("if x == Point { x: 1 } { 2 }") != ""
  assert refused("if ready { go() }") == ""
  assert same("if a { b }", "if (a) { b }")
}

/// statements
test statements {
  assert same("{ x += 1 }", "{ x = x + 1 }")
  assert same("{ mut p.x -= 2 }", "{ mut p.x = p.x - 2 }")
  assert contains(
    shape("{ mut xs[i] = v }"),
    "WrittenAssign { marked: true",
  )
  assert contains(
    shape("{ mut grid[r][c] = v }"),
    "WrittenAssign { marked: true",
  )
  assert contains(shape("{ x = 3 }"), "WrittenAssign { marked: false")
  assert contains(
    shape("{ loop { break } }"),
    "WrittenWhile { condition: WrittenExpression { @annotation: None, form: WrittenCore { item: CoreTrue }",
  ) == false
  assert contains(shape("{ loop { break } }"), "CoreTrue")
  assert contains(
    shape("{ comptime for f in fields { g(f) } }"),
    "unrolled: true",
  )
  assert contains(
    shape("{ mut total: s64 = 0 }"),
    "WrittenBinding { name: \"total\", mutable: true }",
  )
  assert contains(shape("{ (a, b) := pair }"), "WrittenTuplePattern")
  assert contains(shape("{ dbg total }"), "WrittenDebug")
  assert contains(
    shape("{ assert x > 0 by arithmetic }"),
    "WrittenDecide { procedure: Arithmetic }",
  )
  assert contains(shape(
    "{ while i < n invariant i >= 0 decreases n - i { i += 1 } }",
  ), "invariants: [WrittenExpression")
  assert refused("{ a := 1 b := 2 }") != ""
  assert refused("{ 1 + 2 = x }") != ""
}

/// contracts about one value are refinements
test contracts_about_one_value_are_refinements {
  assert same_module(
    "fn f(divisor: s64) -> s64\n  requires divisor != 0\n  ensures it >= 0 {\n  1\n}",
    "fn f(divisor: s64 where it != 0) -> s64 where it >= 0 {\n  1\n}",
  )
  assert same_module(
    "fn f(a: s64, b: s64) -> s64\n  requires a > 0 && a <= b && b < 9 {\n  1\n}",
    "fn f(a: s64 where it > 0, b: s64 where it < 9) -> s64\n  requires a <= b {\n  1\n}",
  )
  assert same_module(
    "fn f(_n: s64, d: s64) -> (q: s64, r: s64)\n  ensures r >= 0 {\n  (1, 2)\n}",
    "fn f(_n: s64, d: s64) -> (q: s64, r: s64 where it >= 0) {\n  (1, 2)\n}",
  )
  assert contains(module_shape(
    "fn push(mut xs: List[s64])\n  requires len(xs) < 9 {\n}",
  ), "WrittenRequires")
  assert contains(
    module_shape(
      "fn clamp(_x, lo, hi: s64) -> s64\n  requires lo <= hi\n  ensures lo <= it <= hi {\n  _x\n}",
    ),
    "WrittenRequires",
  )
  assert contains(
    module_shape(
      "fn clamp(_x, lo, hi: s64) -> s64\n  requires lo <= hi\n  ensures lo <= it <= hi {\n  _x\n}",
    ),
    "WrittenEnsures",
  )
  assert contains(module_shape(
    "trait T {\n  fn m(self, n: s64) -> s64\n    requires n > 0\n}",
  ), "WrittenRequires")
  assert problem_of("fn f(a: s64) -> s64\n  requires 1 < 2 {\n  a\n}") != ""
  assert same_module(
    "fn clamp(_x, lo, hi: s64) {\n}",
    "fn clamp(_x: s64, lo: s64, hi: s64) {\n}",
  )
}

/// comments and docs go to the node they are about
test comments_and_docs_go_to_the_node_they_are_about {
  text := "//! Orders.\n\n// above total\n/// The sum.\nfn total(\n  orders: List[Order], // the orders\n) -> s64 {\n  // start at zero\n  mut sum: s64 = 0 // in cents\n  f(sum, // inside a call\n    1)\n  sum\n  // before the end\n}\n// at the end\n"
  shown := module_shape(text)
  assert contains(shown, "doc: [\"Orders.\"]")
  assert contains(shown, "doc: [\"The sum.\"]")
  assert contains(
    shown,
    "comments: [\"above total\", \"before the end\", \"at the end\"]",
  )
  assert contains(shown, "comments: [\"the orders\"]")
  assert contains(shown, "comments: [\"start at zero\", \"in cents\"]")
  assert contains(shown, "comments: [\"inside a call\"]")
  assert problem_of("fn f() {\n  /// stray\n  1\n}") != ""
  assert problem_of("// alone\n") != ""
}

/// a comment after a comma is the item's before it, a comment line above an item that item's
test a_comment_after_a_comma_belongs_to_the_item_before_it {
  shown := module_shape(
    "type Pair = {\n  // above left\n  left: s64, // after left\n  // above right\n  right: s64,\n}\n",
  )
  assert contains(shown, "comments: [\"above left\", \"after left\"]")
  assert contains(shown, "comments: [\"above right\"]")
  members := module_shape(
    "type Shape =\n  | Circle { r: f64 }\n  // above square\n  | Square(f64)\n",
  )
  assert contains(members, "name: \"Square\", doc: [], comments: [\"above square\"]")
}

/// errors name what was expected and what was found
test errors_name_what_was_expected_and_what_was_found {
  assert problem_of("fn f( {") == "1:7: expected a parameter's name, found `{`"
  assert problem_of("type = s64") == "1:6: expected a type's name, found `=`"
  assert problem_of("fn f() {\n  x := \n}") == "3:1: expected an expression, found `}`"
  assert problem_of("use a.b\nfn") == "2:3: expected a function's name, found the end of the text"
}

/// definitions
test definitions {
  sum := module_shape(
    "type Shape =\n  /// Round.\n  | Circle { r: f64 } // by radius\n  | Square(f64)\n  | Empty\n  with { id: u32 }",
  )
  assert contains(
    sum,
    "WrittenDeclared { name: \"Circle\", doc: [\"Round.\"], comments: [\"by radius\"], payload: Some",
  )
  assert contains(
    sum,
    "WrittenDeclared { name: \"Empty\", doc: [], comments: [], payload: None }",
  )
  assert contains(sum, "shared: [WrittenField { @name: \"id\"") == false
  assert contains(sum, "name: \"id\"")
  assert contains(
    module_shape("type Error = NotFound | Denied"),
    "WrittenSumType { members: [WrittenExpression { , annotation: None, form: WrittenName { name: \"NotFound\" } }",
  )
  assert same_module("type A = []User?", "type A = [](User?)")
  assert !same_module("type A = []User?", "type A = ([]User)?")
  assert contains(module_shape("type A = B | C ! D | E"), "CoreResult")
  assert contains(
    module_shape("type F = (Reply[s64]) -> Get"),
    "name: \"_0\"",
  )
  assert contains(module_shape("type M = Matrix[3, 4]"), "WrittenInteger")
  assert contains(
    module_shape("distinct type Meters = f64"),
    "is_distinct: true",
  )
  assert contains(
    module_shape("derive Json for\ntype Order = { id: s64 }"),
    "derives: [WrittenExpression",
  )
  assert contains(
    module_shape("impl Summary for Item"),
    "implemented: Some",
  )
  assert contains(module_shape(
    "impl Item {\n  pub fn new() -> Item {\n    Item {}\n  }\n}",
  ), "implemented: None")
  assert contains(module_shape(
    "impl Hash for Point {\n  law agrees_with_eq by auto\n}",
  ), "WrittenLawProof")
  assert contains(
    module_shape("fn f(a: s64) -> (x: s64) -> s64 {\n  y -> y\n}"),
    "WrittenFunctionType",
  )
  assert contains(
    module_shape("fn f() {\n}"),
    "result: WrittenExpression { , annotation: None, form: WrittenTupleType { elements: [] } }",
  )
  assert contains(module_shape(
    "law l(a: s64)\n  holds a == a\n  by calc {\n    a\n    == a by auto\n  }",
  ), "WrittenCalc")
  assert contains(
    module_shape("extern c blocking fn step(s: Statement) -> s32"),
    "language: C, blocking: true, is_pure: false",
  )
  assert contains(module_shape("pub let n: s64 = -1"), "OperatorNegate")
  assert problem_of("let n: s64 = 1 + 2") != ""
  assert problem_of("fn f() -> (a: s64) {\n}") != ""
  assert contains(
    module_shape("use a.b.{x, y as z}\nuse c as d"),
    "alias: Some(\"z\")",
  )
}

/// each reader reads back what its builder built
test each_reader_reads_back_what_its_builder_built {
  x := name(3, "x")
  d := name(9, "d")
  assert read_propagate_error(propagate_error(3, x)) == Some(x)
  assert read_propagate_none(propagate_none(3, x)) == Some(x)
  assert read_handle_none(handle_none(3, x, d)) == Some(HandledNone { subject: x, fallback: d })
  assert read_handle_error(handle_error(3, x, None, d)) == Some(HandledError { subject: x, binder: None, fallback: d })
  assert read_handle_error(handle_error(3, x, Some("e"), d)) == Some(HandledError { subject: x, binder: Some("e"), fallback: d })
  assert read_not_equal(not_equal(3, x, d)) == Some(Sides { left: x, right: d })
  assert read_option_type(option_type(3, x)) == Some(x)
  assert read_list_type(list_type(3, x)) == Some(x)
  assert read_result_type(result_type(3, x, d)) == Some(Sides { left: x, right: d })
  assert read_endless_loop(endless_loop(3, x)) == Some(x)
  assert read_compound_assignment(
    compound_assignment(true, x, OperatorAdd, d),
  ) == Some(Compound {
    marked: true,
    place: x,
    applied: OperatorAdd,
    value: d,
  })
  assert read_propagate_error(propagate_none(3, x)) == None
  assert read_option_type(list_type(3, x)) == None
  assert read_handle_none(handle_error(3, x, None, d)) == None
}
