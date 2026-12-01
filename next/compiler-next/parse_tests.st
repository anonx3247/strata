//! Tests of the parser over the sample texts of `next/examples` and the examples of SPEC.md section 2.

use core.interim.{list_folder, read_file}
use lex.{lex, line_column}
use parse.{parse_module, parse_expression}
use written.{
  WrittenModule,
  WrittenDefinition,
  WrittenDefinitionForm,
  WrittenTypeDefinition,
  WrittenFunction,
  WrittenExtern,
  WrittenImpl,
  WrittenSumType,
  WrittenDeclared,
  WrittenName,
  WrittenFunctionType,
  WrittenTupleType,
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
use tree.{Small, C}

/// The first definition a text writes, when it parses and has one.
fn first_definition(_text: String) -> Option[WrittenDefinition] {
  match read_module(_text) {
    Ok(module) => module.definitions.get(0),
    Err(_) => None,
  }
}

/// The form of the first definition a text writes.
fn first_form(_text: String) -> Option[WrittenDefinitionForm] {
  Some(first_definition(_text)?.form)
}

/// The value of the first definition a text writes, a type definition.
fn first_value(_text: String) -> Option[WrittenExpression] {
  match first_form(_text)? {
    WrittenTypeDefinition { value, .. } => Some(value),
    _ => None,
  }
}

/// The members of the sum the first definition of a text writes, then its
/// shared fields, each as a line: a declared member with its docs, its
/// comments and whether it has a payload, a member that is a type by its
/// name.
fn sum_parts(_text: String) -> List[String] {
  mut lines: List[String] = []
  match first_value(_text) {
    Some(value) => match value.form {
      WrittenSumType { members, shared } => {
        for member in members {
          match member.form {
            WrittenDeclared { name: declared, doc, comments, payload } => {
              held := if payload is Some(_) {
                "with a payload"
              } else {
                "alone"
              }
              mut lines.push(
                f"{declared} docs {doc.debug()} comments {comments.debug()} {held}",
              )
            },
            WrittenName { name: named } => mut lines.push("the type " + named),
            _ => mut lines.push("another form"),
          }
        }
        for field in shared {
          mut lines.push("shared " + field.name)
        }
      },
      _ => (),
    },
    None => (),
  }
  lines
}

/// What is wrong with a text as a module, as `line:column: message`; empty
/// when it parses.
pub fn problem_of(_text: String) -> String {
  match read_module(_text) {
    Ok(_) => "",
    Err(e) => {
      place := line_column(text: _text, position: e.position)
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
pub fn same(left, right: String) -> Bool {
  read_expression(left) is Ok(_) && shape(left) == shape(right)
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
  without_positions(read_expression(_text).debug())
}

/// A value's debug text with every byte offset left out, so two trees compare
/// by shape.
pub fn without_positions(_text: String) -> String {
  pieces := _text.split("position: ")
  mut kept: List[String] = []
  for piece in pieces {
    if kept.len() == 0 {
      mut kept.push(piece)
    } else {
      mut index := 0
      while index < piece.byte_len()
        && Int(piece.byte_at(index)) >= 48
        && Int(piece.byte_at(index)) <= 57 {
        index += 1
      }
      mut kept.push(piece.slice(from: index, to: piece.byte_len()))
    }
  }
  join(parts: kept, separator: "")
}

/// Whether two texts write the same module, and it parses.
pub fn same_module(left, right: String) -> Bool {
  read_module(left) is Ok(_) && module_shape(left) == module_shape(right)
}

/// The shape of the module a text writes.
pub fn module_shape(_text: String) -> String {
  without_positions(read_module(_text).debug())
}

/// The shape of a built expression.
pub fn built(_written: WrittenExpression) -> String {
  wrapped: Result[WrittenExpression, ParseError] = _written
  without_positions(wrapped.debug())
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
  expression(position: 0, form: WrittenBlock { statements: [], result: _value })
}

/// every sample of next/examples parses
test every_sample_of_next_examples_parses {
  names := list_folder("../examples") except []
  assert names.len() >= 6
  mut problems: List[String] = []
  for sample in names {
    if sample.ends_with(".st") {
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
  assert same(left: "-x ** 2", right: "-(x ** 2)")
  assert same(left: "2 ** 3 ** 2", right: "2 ** (3 ** 2)")
  assert same(left: "x or d.f", right: "x or (d.f)")
  assert !same(left: "x or d.f", right: "(x or d).f")
  assert same(left: "-x or d", right: "-(x or d)")
  assert same(left: "a < b <= c", right: "a < b && b <= c")
  assert same(
    left: "comptime m.name or \"\"",
    right: "comptime (m.name or \"\")",
  )
  assert same(left: "old len(x)", right: "old (len(x))")
  assert same(left: "a + b * c", right: "a + (b * c)")
  assert same(left: "a - b - c", right: "(a - b) - c")
  assert same(
    left: "a | b ^ c & d << e + f",
    right: "a | (b ^ (c & (d << (e + f))))",
  )
  assert same(left: "a..b + 1", right: "a..(b + 1)")
  assert same(left: "a |> f == b", right: "(a |> f) == b")
  assert same(
    left: "a == b && c || d ==> e <=> f",
    right: "((((a == b) && c) || d) ==> e) <=> f",
  )
  assert same(left: "a ==> b ==> c", right: "a ==> (b ==> c)")
  assert same(left: "!a.b(c)", right: "!(a.b(c))")
  assert shape("gcd(p1, q1) == gcd(p2, q2) == 1").contains("0middle1")
  assert !shape("0 <= it < n").contains("0middle1")
  assert same(left: "mut q.pop() except ()", right: "(mut q.pop()) except ()")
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
  assert same(left: "x except d", right: "x except { d }")
  assert same(left: "x or d", right: "x or { d }")
  assert same(
    left: "setting(\"port\") or 8080",
    right: "setting(\"port\") or { 8080 }",
  )
  assert same(left: "x or -1", right: "x or { -1 }")
  assert same(
    left: "tx.send(v) except return",
    right: "tx.send(v) except { return }",
  )
  assert same(left: "next() or break", right: "next() or { break }")
  assert same(
    left: "x except Header { module, entries: [] }",
    right: "x except { Header { module, entries: [] } }",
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
  x := name(position: 0, text: "x")
  d := name(position: 0, text: "d")
  assert shape("x!") == built(propagate_error(position: 0, subject: x))
  assert shape("x?") == built(propagate_none(position: 0, subject: x))
  assert shape("x except d")
    == built(
      handle_error(position: 0, subject: x, binder: None, fallback: block_of(d)),
    )
  assert shape("x except e { d }")
    == built(
      handle_error(position: 0, subject: x, binder: "e", fallback: block_of(d)),
    )
  assert shape("x or { d }")
    == built(handle_none(position: 0, subject: x, fallback: block_of(d)))
  assert shape("a != b") == shape("!(a == b)")
}

/// pipes are nested calls
test pipes_are_nested_calls {
  assert same(left: "a |> f", right: "f(a)")
  assert same(left: "a |> f(limit: 3)", right: "f(a, limit: 3)")
  assert same(
    left: "sum(xs) |> sqrt |> max(5, _)",
    right: "max(5, sqrt(sum(xs)))",
  )
  assert same(left: "xs |> sum |> max(5, _)", right: "max(5, sum(xs))")
  assert same(left: "t |> print(_!, view)", right: "print(t!, view)")
  assert same(left: "s |> area(_.shape)", right: "area(s.shape)")
  assert same(left: "a |> (f(x))", right: "f(x)(a)")
  assert refused("a |> f(_, _)") != ""
  assert refused("a |> f(x -> _)") != ""
  assert refused("f(_)") != ""
}

/// values made of parts
test values_made_of_parts {
  assert same(
    left: "[x * x for x in xs where x > 0]",
    right: "xs.filter(x -> x > 0).map(x -> x * x)",
  )
  assert same(
    left: "[(a, b) for a in xs for b in ys]",
    right: "xs.flat_map(a -> ys.map(b -> (a, b)))",
  )
  assert same(left: "(x)", right: "x")
  assert shape("Dict { \"a\": 1 }")
    == built(
      dict_literal(
        position: 0,
        entries: [
          Entry {
            key: expression(position: 0, form: WrittenText { value: "a" }),
            value: expression(
              position: 0,
              form: WrittenInteger { value: Small(1) },
            ),
          },
        ],
      ),
    )
  assert shape("Dict { w: len(w) for w in words }").contains("CoreDict")
  assert shape("Set { 1, 2 }").contains("CoreSet")
  assert shape("f\"{name} has {n} items\"").contains("CoreDisplayText")
  assert shape("{ x: 1, y: 2 }").contains("WrittenRecord { named: None")
  assert shape("{ x }").contains("WrittenBlock")
  assert shape("{}").contains("WrittenBlock")
  assert shape("{ x: s64 = 1\n x }").contains("WrittenBlock")
  assert shape("Point { x: 1.0, y }").contains("WrittenRecord { named: Some")
  assert shape("Point { ...p, y: 3.0 }").contains("WrittenFieldSpread")
  assert shape("Pair[[]s64, String?] { first: [], second: None }").contains(
    "CoreList",
  )
  assert shape("(n: u8)").contains("annotation: Some")
  assert shape("m[3, 4]").contains("WrittenBracket")
  assert shape("xs[1..]").contains("OperatorRangeFrom")
  assert shape("xs[..3]").contains("OperatorRangeTo")
  assert shape("pair.0.1").contains("WrittenTupleElement")
  assert refused("f (x)") != ""
  assert refused("x !") != ""
}

/// the head rule
test the_head_rule {
  assert refused("if s is (Circle { r }) { 1 } else { 2 }") == ""
  assert refused("match (Point { x, y }) { _ => 1, }") == ""
  assert refused("if x == Point { x: 1 } { 2 }") != ""
  assert refused("if ready { go() }") == ""
  assert same(left: "if a { b }", right: "if (a) { b }")
}

/// statements
test statements {
  assert same(left: "{ x += 1 }", right: "{ x = x + 1 }")
  assert same(left: "{ mut p.x -= 2 }", right: "{ mut p.x = p.x - 2 }")
  assert shape("{ mut xs[i] = v }").contains("WrittenAssign { marked: true")
  assert shape("{ mut grid[r][c] = v }").contains(
    "WrittenAssign { marked: true",
  )
  assert shape("{ x = 3 }").contains("WrittenAssign { marked: false")
  assert shape("{ loop { break } }").contains(
    "WrittenWhile { condition: WrittenExpression { @annotation: None, form: WrittenCore { item: CoreTrue }",
  )
    == false
  assert shape("{ loop { break } }").contains("CoreTrue")
  assert shape("{ comptime for f in fields { g(f) } }").contains(
    "unrolled: true",
  )
  assert shape("{ mut total: s64 = 0 }").contains(
    "WrittenBinding { name: \"total\", mutable: true }",
  )
  assert shape("{ (a, b) := pair }").contains("WrittenTuplePattern")
  assert shape("{ dbg total }").contains("WrittenDebug")
  assert shape("{ assert x > 0 by arithmetic }").contains(
    "WrittenDecide { procedure: Arithmetic }",
  )
  assert shape(
    "{ while i < n invariant i >= 0 decreases n - i { i += 1 } }",
  ).contains("invariants: [WrittenExpression")
  assert refused("{ a := 1 b := 2 }") != ""
  assert refused("{ 1 + 2 = x }") != ""
}

/// contracts about one value are refinements
test contracts_about_one_value_are_refinements {
  assert same_module(
    left: "fn f(divisor: s64) -> s64\n  requires divisor != 0\n  ensures it >= 0 {\n  1\n}",
    right: "fn f(divisor: s64 where it != 0) -> s64 where it >= 0 {\n  1\n}",
  )
  assert same_module(
    left: "fn f(a: s64, b: s64) -> s64\n  requires a > 0 && a <= b && b < 9 {\n  1\n}",
    right: "fn f(a: s64 where it > 0, b: s64 where it < 9) -> s64\n  requires a <= b {\n  1\n}",
  )
  assert same_module(
    left: "fn f(_n: s64, d: s64) -> (q: s64, r: s64)\n  ensures r >= 0 {\n  (1, 2)\n}",
    right: "fn f(_n: s64, d: s64) -> (q: s64, r: s64 where it >= 0) {\n  (1, 2)\n}",
  )
  assert module_shape(
    "fn push(mut xs: List[s64])\n  requires len(xs) < 9 {\n}",
  ).contains("WrittenRequires")
  assert module_shape(
    "fn clamp(_x, lo, hi: s64) -> s64\n  requires lo <= hi\n  ensures lo <= it <= hi {\n  _x\n}",
  ).contains("WrittenRequires")
  assert module_shape(
    "fn clamp(_x, lo, hi: s64) -> s64\n  requires lo <= hi\n  ensures lo <= it <= hi {\n  _x\n}",
  ).contains("WrittenEnsures")
  assert module_shape(
    "trait T {\n  fn m(self, n: s64) -> s64\n    requires n > 0\n}",
  ).contains("WrittenRequires")
  assert problem_of("fn f(a: s64) -> s64\n  requires 1 < 2 {\n  a\n}") != ""
  assert same_module(
    left: "fn clamp(_x, lo, hi: s64) {\n}",
    right: "fn clamp(_x: s64, lo: s64, hi: s64) {\n}",
  )
}

/// comments and docs go to the node they are about
test comments_and_docs_go_to_the_node_they_are_about {
  text := "//! Orders.\n\n// above total\n/// The sum.\nfn total(\n  orders: List[Order], // the orders\n) -> s64 {\n  // start at zero\n  mut sum: s64 = 0 // in cents\n  f(sum, // inside a call\n    1)\n  sum\n  // before the end\n}\n// at the end\n"
  shown := module_shape(text)
  assert shown.contains("doc: [\"Orders.\"]")
  assert shown.contains("doc: [\"The sum.\"]")
  assert shown.contains(
    "comments: [\"above total\", \"before the end\", \"at the end\"]",
  )
  assert shown.contains("comments: [\"the orders\"]")
  assert shown.contains("comments: [\"start at zero\", \"in cents\"]")
  assert shown.contains("comments: [\"inside a call\"]")
  assert problem_of("fn f() {\n  /// stray\n  1\n}") != ""
  assert problem_of("// alone\n") != ""
}

/// a comment after a comma is the item's before it, a comment line above an item that item's
test a_comment_after_a_comma_belongs_to_the_item_before_it {
  shown := module_shape(
    "type Pair = {\n  // above left\n  left: s64, // after left\n  // above right\n  right: s64,\n}\n",
  )
  assert shown.contains("comments: [\"above left\", \"after left\"]")
  assert shown.contains("comments: [\"above right\"]")
  members := module_shape(
    "type Shape =\n  | Circle { r: f64 }\n  // above square\n  | Square(f64)\n",
  )
  assert members.contains(
    "name: \"Square\", doc: [], comments: [\"above square\"]",
  )
}

/// errors name what was expected and what was found
test errors_name_what_was_expected_and_what_was_found {
  assert problem_of("fn f( {") == "1:7: expected a parameter's name, found `{`"
  assert problem_of("type = s64") == "1:6: expected a type's name, found `=`"
  assert problem_of("fn f() {\n  x := \n}")
    == "3:1: expected an expression, found `}`"
  assert problem_of("use a.b\nfn")
    == "2:3: expected a function's name, found the end of the text"
}

/// definitions
test definitions {
  assert sum_parts(
    "type Shape =\n  /// Round.\n  | Circle { r: f64 } // by radius\n  | Square(f64)\n  | Empty\n  with { id: u32 }",
  ) == [
    "Circle docs [\"Round.\"] comments [\"by radius\"] with a payload",
    "Square docs [] comments [] with a payload",
    "Empty docs [] comments [] alone",
    "shared id",
  ]
  assert sum_parts("type Error = NotFound | Denied") == [
    "the type NotFound",
    "the type Denied",
  ]
  assert same_module(left: "type A = []User?", right: "type A = [](User?)")
  assert !same_module(left: "type A = []User?", right: "type A = ([]User)?")
  assert module_shape("type A = B | C ! D | E").contains("CoreResult")
  assert first_value("type F = (Reply[s64]) -> Get") is Some(unnamed)
    && unnamed.form is (WrittenFunctionType { parameters, .. })
    && parameters.len() == 1
    && parameters[0].name == "_0"
  assert module_shape("type M = Matrix[3, 4]").contains("WrittenInteger")
  assert first_form("distinct type Meters = f64") is Some(meters)
    && meters is (WrittenTypeDefinition { distinct_, .. })
    && distinct_
  assert first_form("type Meters = f64") is Some(plain)
    && plain is (WrittenTypeDefinition { distinct_: marked, .. })
    && !marked
  assert first_definition(
    "derive Json for\ntype Order = { id: s64 }",
  ) is Some(order) && order.derives.len() == 1
  assert first_form("impl Summary for Item") is Some(summary)
    && summary is (WrittenImpl { trait_, .. })
    && trait_ is Some(_)
  assert first_form(
    "impl Item {\n  pub fn new() -> Item {\n    Item {}\n  }\n}",
  ) is Some(own) && own is (WrittenImpl { trait_: none, methods, .. })
    && none is None
    && methods.len() == 1
  assert module_shape(
    "impl Hash for Point {\n  law agrees_with_eq by auto\n}",
  ).contains("WrittenLawProof")
  assert module_shape(
    "fn f(a: s64) -> (x: s64) -> s64 {\n  y -> y\n}",
  ).contains("WrittenFunctionType")
  assert first_form("fn f() {\n}") is Some(unit)
    && unit is (WrittenFunction { result, .. })
    && result.form is (WrittenTupleType { elements })
    && elements.len() == 0
  assert module_shape(
    "law l(a: s64)\n  holds a == a\n  by calc {\n    a\n    == a by auto\n  }",
  ).contains("WrittenCalc")
  assert first_form(
    "extern c blocking fn step(s: Statement) -> s32",
  ) is Some(step) && step is (WrittenExtern { language, blocking_, pure_, .. })
    && language is C
    && blocking_
    && !pure_
  assert module_shape("pub let n: s64 = -1").contains("OperatorNegate")
  assert problem_of("let n: s64 = 1 + 2") != ""
  assert problem_of("fn f() -> (a: s64) {\n}") != ""
  assert read_module("use a.b.{x, y as z}\nuse c as d") is Ok(imports)
    && imports.imports.len() == 2
    && imports.imports[0].names is Some(names)
    && names.len() == 2
    && names[1].name == "y"
    && names[1].alias == Some("z")
    && imports.imports[1].alias == Some("d")
}

/// each reader reads back what its builder built
test each_reader_reads_back_what_its_builder_built {
  x := name(position: 3, text: "x")
  d := name(position: 9, text: "d")
  assert read_propagate_error(propagate_error(position: 3, subject: x))
    == Some(x)
  assert read_propagate_none(propagate_none(position: 3, subject: x)) == Some(x)
  assert read_handle_none(handle_none(position: 3, subject: x, fallback: d))
    == Some(HandledNone { subject: x, fallback: d })
  assert read_handle_error(
    handle_error(position: 3, subject: x, binder: None, fallback: d),
  )
    == Some(HandledError { subject: x, binder: None, fallback: d })
  assert read_handle_error(
    handle_error(position: 3, subject: x, binder: "e", fallback: d),
  )
    == Some(HandledError { subject: x, binder: "e", fallback: d })
  assert read_not_equal(not_equal(position: 3, left: x, right: d))
    == Some(Sides { left: x, right: d })
  assert read_option_type(option_type(position: 3, inner: x)) == Some(x)
  assert read_list_type(list_type(position: 3, inner: x)) == Some(x)
  assert read_result_type(result_type(position: 3, value: x, error: d))
    == Some(Sides { left: x, right: d })
  assert read_endless_loop(endless_loop(position: 3, body: x)) == Some(x)
  assert read_compound_assignment(
    compound_assignment(marked: true, place: x, applied: OperatorAdd, value: d),
  )
    == Some(Compound { marked: true, place: x, applied: OperatorAdd, value: d })
  assert read_propagate_error(propagate_none(position: 3, subject: x)) == None
  assert read_option_type(list_type(position: 3, inner: x)) == None
  assert read_handle_none(
    handle_error(position: 3, subject: x, binder: None, fallback: d),
  )
    == None
}
