//! Tests of `elaborate` over the interim core (`next/core`) and the samples of `next/elaborate_samples`.

use core.interim.{list_folder, print_line, read_file, is_folder}

use program

use builtin_keys

use tree

use lex.{lex, line_column}

use parse.{parse_module}

use tree.{ModulePath}

use program.{WrittenPackage, WrittenPackageModule, Package, Problem, module_place}

use elaborate.{elaborate_package, unused_members}

use dump.{lines_of}

use purity.{pure_functions}

use laws.{violations}

use walk.{
  Node,
  DefinitionNode,
  ExpressionNode,
  PatternNode,
  children,
  map_children,
  size,
  kind,
}

use number.{nodes}

use world.{
  World,
  empty_world,
  index_methods,
  Type,
  TypeNamed,
  TypeTuple,
  TypeSum,
}

use read.{read_names, read_module}

use builtin_keys.{CoreKeys, find_builtin_keys}

use types.{empty_solver, fresh, fits_without_change, unified, settled}

use patterns.{
  Shape,
  ShapeAny,
  ShapeNode,
  MemberConstructor,
  TupleConstructor,
  uncovered,
  reachable,
}

/// A module's text, at the path of its file in its package (folders, then the file's name without `.st`).
pub type Source = { pub path: List[String], pub text: String }

/// What stops each sample of a folder from elaborating as a one-module
/// package against core.
pub fn sample_failures(_folder: String) -> List[String] {
  core := stored_core() except { return ["core does not elaborate"] }
  mut failures: List[String] = []
  for source in sources_in(_folder) {
    match elaborate_sources("sample", [source], [core]) {
      Ok(stored) => {
        for line in take(violations([core], stored), 40) {
          mut failures.push(line)
        }
      },
      Err(lines) => {
        for line in take(lines, 40) {
          mut failures.push(line)
        }
      },
    }
  }
  failures
}

/// The interim core, stored: or the problems found in it.
pub fn stored_core() -> Result[Package, List[String]] {
  elaborate_sources("core", sources_in("../core"), [])
}

/// Elaborates a package's texts against stored dependencies: the stored
/// package, or the problems as lines.
pub fn elaborate_sources(
  _name: String,
  _sources: List[Source],
  _dependencies: List[Package],
) -> Result[Package, List[String]] {
  written := written_package(_name, _sources) except e {
    return problem_lines(_name, _sources, e)
  }
  stored := elaborate_package(written, _dependencies) except e {
    return problem_lines(_name, _sources, e)
  }
  stored
}

/// The package these texts write, or the first error of the lexer or the
/// parser in each.
pub fn written_package(
  _name: String,
  _sources: List[Source],
) -> Result[WrittenPackage, List[Problem]] {
  mut modules: List[WrittenPackageModule] = []
  mut problems: List[Problem] = []
  for source in _sources {
    place := module_place(source.path)
    path := ModulePath { package: _name, path: place.path }
    match lex(source.text) {
      Err(e) => mut problems.push(
        Problem {
          module: path,
          position: e.position,
          message: e.message,
        },
      ),
      Ok(tokens) => match parse_module(tokens) {
        Err(e) => mut problems.push(
          Problem {
            module: path,
            position: e.position,
            message: e.message,
          },
        ),
        Ok(module) => mut modules.push(
          WrittenPackageModule {
            path,
            folder: place.folder,
            text: source.text,
            module,
          },
        ),
      },
    }
  }
  if len(problems) > 0 {
    problems
  } else {
    WrittenPackage { name: _name, modules }
  }
}

/// Each problem as `module:line:column: message`.
pub fn problem_lines(
  _name: String,
  _sources: List[Source],
  _problems: List[Problem],
) -> List[String] {
  mut lines: List[String] = []
  for problem in _problems {
    mut text := ""
    for source in _sources {
      if problem.module.package == _name
        && problem.module.path == module_place(source.path).path {
        text = source.text
      }
    }
    place := line_column(text, problem.position)
    mut lines.push(
      f"{join(problem.module.path, ".")}:{place.line}:{place.column}: {problem.message}",
    )
  }
  lines
}

/// The texts of the `.st` files of a folder, each a module named after its
/// file.
pub fn sources_in(_folder: String) -> List[Source] {
  mut sources: List[Source] = []
  for name in list_folder(_folder) except [] {
    if ends_with(name, ".st") {
      text := read_file(_folder + "/" + name) except ""
      mut sources.push(
        Source {
          path: [slice(name, 0, byte_len(name) - 3)],
          text,
        },
      )
    }
  }
  sources
}

/// The texts of the `.st` files under a folder and its folders, each at the
/// path of its file.
pub fn sources_under(_folder: String, _inside: List[String]) -> List[Source] {
  mut sources: List[Source] = []
  for name in list_folder(_folder) except [] {
    file := _folder + "/" + name
    if is_folder(file) {
      if len(_inside) < 8 {
        for source in sources_under(file, _inside + [name]) {
          mut sources.push(source)
        }
      }
    } else if ends_with(name, ".st") {
      text := read_file(file) except ""
      mut sources.push(
        Source {
          path: _inside + [slice(name, 0, byte_len(name) - 3)],
          text,
        },
      )
    }
  }
  sources
}

/// What stops each package sample (a folder of a folder) from elaborating
/// against core; with `refused`, each must instead be refused with the
/// problem its `expected.txt` names.
pub fn package_sample_failures(_folder: String, _refused: Bool) -> List[String] {
  core := stored_core() except { return ["core does not elaborate"] }
  mut failures: List[String] = []
  for name in list_folder(_folder) except [] {
    sample := _folder + "/" + name
    if !is_folder(sample) {
      continue
    }
    sources := sources_under(sample, [])
    result := elaborate_sources("sample", sources, [core])
    if _refused {
      expected := trimmed_line(read_file(sample + "/expected.txt") except "")
      if expected == "" {
        mut failures.push(f"{name}: no expected.txt")
      } else {
        match result {
          Ok(_) => mut failures.push(
            f"{name}: elaborates, and `{expected}` was expected",
          ),
          Err(lines) => if !any(lines, line -> contains(line, expected)) {
            mut failures.push(
              f"{name}: `{expected}` was expected, found: {join(take(lines, 4), " ;; ")}",
            )
          },
        }
      }
    } else {
      match result {
        Ok(stored) => {
          for line in take(violations([core], stored), 20) {
            mut failures.push(f"{name}: {line}")
          }
        },
        Err(lines) => {
          for line in take(lines, 20) {
            mut failures.push(f"{name}: {line}")
          }
        },
      }
    }
  }
  failures
}

/// The first line of a text.
fn trimmed_line(_text: String) -> String {
  get(split(_text, "\n"), 0) or ""
}

/// For each sample of a folder whose first line is `// expect: text`: a line
/// when the sample elaborates, or when no problem found in it holds that
/// text.
pub fn refusal_failures(_folder: String) -> List[String] {
  core := stored_core() except { return ["core does not elaborate"] }
  mut failures: List[String] = []
  for source in sources_in(_folder) {
    first_line := get(split(source.text, "\n"), 0) or ""
    expected := if starts_with(first_line, "// expect: ") {
      slice(first_line, 11, byte_len(first_line))
    } else {
      ""
    }
    if expected == "" {
      mut failures.push(
        f"{join(source.path, ".")}: no `// expect: ` line",
      )
    } else {
      match elaborate_sources("sample", [source], [core]) {
        Ok(_) => mut failures.push(
          f"{join(source.path, ".")}: elaborates, and `{expected}` was expected",
        ),
        Err(lines) => if !any(lines, line -> contains(line, expected)) {
          mut failures.push(
            f"{join(source.path, ".")}: `{expected}` was expected, found: {join(take(lines, 4), " ;; ")}",
          )
        },
      }
    }
  }
  failures
}

/// The node lines of one definition of a one-module program elaborated
/// against core.
pub fn lines_for(_text: String, _name: String) -> List[String] {
  core := stored_core() except { return ["core does not elaborate"] }
  match elaborate_sources(
    "sample",
    [Source { path: ["main"], text: _text }],
    [core],
  ) {
    Ok(stored) => lines_of([core], stored, _name),
    Err(lines) => lines,
  }
}

/// The problems of a package of several modules against core, as lines; empty
/// when it elaborates and keeps the laws.
pub fn package_lines(_sources: List[Source]) -> List[String] {
  core := stored_core() except { return ["core does not elaborate"] }
  match elaborate_sources("shop", _sources, [core]) {
    Ok(stored) => violations([core], stored),
    Err(lines) => lines,
  }
}

fn money_text() -> String {
  "//! Money.\n\npub type Money = { pub cents: s64, secret: s64 = 0 }\n\npub fn free() -> Money {\n  Money { cents: 0 }\n}\n\nfn hidden() -> s64 {\n  1\n}\n\nimpl Money {\n  pub fn doubled(self) -> Money {\n    Money { cents: self.cents * 2 }\n  }\n}\n\nimpl Add for Money {\n  fn add(self, other: Money) -> Money {\n    Money { cents: self.cents + other.cents }\n  }\n}\n"
}

/// Where the laws of SPEC.md 3.1 about `children` and `map_children` fail on
/// the nodes of a package: `map_identity`, `map_children_maps` for a change
/// that drops types, `children_smaller`.
pub fn walk_failures(_stored: Package) -> List[String] {
  mut failures: List[String] = []
  for module in _stored.modules {
    for definition in module.module.definitions {
      for node in nodes(definition) {
        if map_children(node, child -> child) != node {
          mut failures.push("map_identity")
        }
        if children(map_children(node, child -> without_type(child))) != map(children(node), child -> without_type(child)) {
          mut failures.push("map_children_maps")
        }
        if any(
          children(node),
          child -> kind(without_type(child)) != kind(child),
        ) {
          mut failures.push("the change keeps kinds")
        }
        if any(children(node), child -> size(child) >= size(node)) {
          mut failures.push("children_smaller")
        }
      }
    }
  }
  failures
}

/// An expression or a pattern without its type; any other node as it is. It
/// keeps each node's kind.
fn without_type(_node: Node) -> Node {
  match _node {
    ExpressionNode(expression) => ExpressionNode(
      tree.Expression { _type: None, form: expression.form },
    ),
    PatternNode(pattern) => PatternNode(tree.Pattern { _type: None, form: pattern.form }),
    other => other,
  }
}

/// The world that holds stored core, and core's keys.
pub fn core_world(_core: Package) -> World {
  mut world := empty_world()
  for module in _core.modules {
    read_names(mut world, module.path, module.module)
  }
  for module in _core.modules {
    _ := read_module(mut world, module.path, module.module)
  }
  index_methods(mut world)
  world
}

/// Types over core to test subtyping on: integers, `Never`, `Bool` and its
/// atoms, options and results with their members, a list, a tuple, a sum
/// written in place.
fn sample_types(_keys: CoreKeys) -> List[Type] {
  s64 := plain((get(_keys.integers, 6) or {
    builtin_keys.IntegerType {
      key: _keys.bool,
      signed: true,
      width: 64,
    }
  }).key)
  text := plain(_keys.string)
  [
    s64,
    text,
    plain(_keys.never),
    plain(_keys.bool),
    plain(_keys.true_atom),
    plain(_keys.false_atom),
    TypeNamed { key: _keys.option, arguments: [s64] },
    TypeNamed { key: _keys.some, arguments: [s64] },
    TypeNamed { key: _keys.none, arguments: [s64] },
    TypeNamed { key: _keys.option, arguments: [text] },
    TypeNamed { key: _keys.result, arguments: [s64, text] },
    TypeNamed { key: _keys.ok, arguments: [s64, text] },
    TypeNamed { key: _keys.err, arguments: [s64, text] },
    TypeNamed { key: _keys.list, arguments: [s64] },
    TypeTuple { elements: [s64, text] },
    TypeTuple { elements: [] },
    TypeSum { members: [
      plain(_keys.true_atom),
      TypeNamed { key: _keys.none, arguments: [s64] },
    ] },
    TypeSum {
      members: [plain(_keys.true_atom), plain(_keys.false_atom)],
    },
  ]
}

fn plain(_key: tree.Key) -> Type {
  TypeNamed { key: _key, arguments: [] }
}

fn member(_key: tree.Key, _parts: List[Shape]) -> Shape {
  ShapeNode { constructor: MemberConstructor { key: _key }, parts: _parts }
}

/// A node with every use of a local pointed at node 0, and every expression's
/// type dropped.
fn broken(_node: Node) -> Node {
  match map_children(_node, child -> broken(child)) {
    ExpressionNode(expression) => match expression.form {
      tree.Local { .. } => ExpressionNode(tree.Expression {
        _type: None,
        form: tree.Local { binder: 0 },
      }),
      _ => ExpressionNode(expression),
    },
    other => other,
  }
}

/// The first modules of std, stored against core: or the problems found in
/// them.
pub fn stored_std(_core: Package) -> Result[Package, List[String]] {
  elaborate_sources("std", sources_in("../std"), [_core])
}

/// the interim core elaborates
test the_interim_core_elaborates {
  sources := sources_in("../core")
  assert len(sources) >= 6
  problems := match elaborate_sources("core", sources, []) {
    Ok(stored) => violations([], stored),
    Err(lines) => lines,
  }
  for line in take(problems, 60) {
    print_line(line)
  }
  assert len(problems) == 0
}

/// the accepted samples elaborate
test the_accepted_samples_elaborate {
  failures := sample_failures("../elaborate_samples/accepted")
  for line in failures {
    print_line(line)
  }
  assert len(failures) == 0
}

/// the refused samples are refused with the problem each expects
test the_refused_samples_are_refused_with_the_problem_each_expects {
  failures := refusal_failures("../elaborate_samples/refused")
  for line in failures {
    print_line(line)
  }
  assert len(failures) == 0
}

/// the accepted package samples elaborate: folders, their own modules, prefixes, submodule imports
test the_accepted_package_samples_elaborate {
  failures := package_sample_failures("../elaborate_samples/packages_accepted", false)
  for line in failures {
    print_line(line)
  }
  assert len(failures) == 0
}

/// the refused package samples are refused with the problem each expects
test the_refused_package_samples_are_refused_with_the_problem_each_expects {
  failures := package_sample_failures("../elaborate_samples/packages_refused", true)
  for line in failures {
    print_line(line)
  }
  assert len(failures) == 0
}

/// a package of several modules: imports in every form, methods and operators across modules
test a_package_of_several_modules_imports_in_every_form_methods_and_operators_across_modules {
  orders := "use money.{Money, free as nothing}\nuse money as m\nuse shop.money.free\n\npub fn total(prices: List[Money]) -> Money {\n  mut sum := nothing()\n  for price in prices {\n    sum = sum + price.doubled()\n  }\n  sum + m.free() + free()\n}\n\nfn cents(price: m.Money) -> s64 {\n  price.cents\n}\n"
  lines := package_lines([
    Source { path: ["orders"], text: orders },
    Source { path: ["money"], text: money_text() },
  ])
  for line in lines {
    print_line(line)
  }
  assert len(lines) == 0
}

/// a private definition, a private field and a missing module are refused
test a_private_definition_a_private_field_and_a_missing_module_are_refused {
  orders := "use money\nuse money.{hidden}\nuse nowhere\n\nfn f(price: money.Money) -> s64 {\n  money.hidden() + price.secret\n}\n\nfn g() -> money.Money {\n  money.Money { cents: 1, secret: 2 }\n}\n"
  lines := package_lines([
    Source { path: ["orders"], text: orders },
    Source { path: ["money"], text: money_text() },
  ])
  assert any(lines, line -> contains(
    line,
    "orders:2:12: `hidden` is private to module `shop.money`",
  ))
  assert any(
    lines,
    line -> contains(line, "orders:3:1: no module `nowhere`"),
  )
  assert any(lines, line -> contains(
    line,
    "orders:6:3: `hidden` is private to module `shop.money`",
  ))
  assert any(lines, line -> contains(
    line,
    "the field `secret` is private to module `shop.money`",
  ))
  assert any(lines, line -> contains(line, "orders:10:")
    && contains(
      line,
      "the field `secret` is private to module `shop.money`",
    ))
}

/// the modules of one package may import each other
test the_modules_of_one_package_may_import_each_other {
  first := "use second\nuse second.{Even}\n\npub type Odd =\n  | One\n  | After(Even)\n\npub fn f(_n: s64) -> s64 {\n  if _n <= 0 {\n    0\n  } else {\n    second.g(_n - 1)\n  }\n}\n"
  second := "use first\nuse first.{Odd}\n\npub type Even =\n  | Zero\n  | Next(Odd)\n\npub fn g(_n: s64) -> s64 {\n  if _n <= 0 {\n    0\n  } else {\n    first.f(_n - 1)\n  }\n}\n"
  lines := package_lines([
    Source { path: ["first"], text: first },
    Source { path: ["second"], text: second },
  ])
  for line in lines {
    print_line(line)
  }
  assert len(lines) == 0
}

/// an import that brings in a name the module defines is refused
test an_import_that_brings_in_a_name_the_module_defines_is_refused {
  orders := "use money.{free}\n\nfn free() -> s64 {\n  1\n}\n"
  lines := package_lines([
    Source { path: ["orders"], text: orders },
    Source { path: ["money"], text: money_text() },
  ])
  assert any(lines, line -> contains(
    line,
    "`free` is defined in this module and brought in by this import",
  ))
}

/// a module's own definition takes a name of core's, and core gives way
test a_modules_own_definition_takes_a_name_of_cores_and_core_gives_way {
  text := "type Option =\n  | Some(s64)\n  | Missing\n\nfn concat(left: s64, right: s64) -> s64 {\n  left + right\n}\n\nfn f(value: Option) -> s64 {\n  match value {\n    Some(number) => concat(left: number, right: 1),\n    Missing => 0,\n  }\n}\n"
  lines := package_lines([Source { path: ["main"], text }])
  for line in lines {
    print_line(line)
  }
  assert len(lines) == 0
}

/// how a method call, an operator, an index, a constructor and a closure are stored
test how_a_method_call_an_operator_an_index_a_constructor_and_a_closure_are_stored {
  text := "fn first(numbers: List[Int]) -> Option[Int] {\n  mut copy := numbers\n  mut copy.push(-1)\n  mut copy[0] = 5\n  squares := copy.map(number -> number * number + len(copy))\n  squares[0]\n}\n"
  assert lines_for(text, "first") == [
    "0 Global List : Type",
    "1 Global Int : Type",
    "2 TypeApplication of 1 : Type",
    "3 Parameter numbers",
    "4 Global Option : Type",
    "5 Global Int : Type",
    "6 TypeApplication of 1 : Type",
    "7 Function first",
    "8 Binding mut : List[Int] \"copy\"",
    "9 Local #3 : List[Int]",
    "10 Bind",
    "11 Local #8 : List[Int]",
    "12 Integer 1 : Int",
    "13 Call Static neg written_as neg (self) : Int",
    "14 Call Static push (self, _item) : ()",
    "15 Evaluate",
    "16 Local #8 : List[Int]",
    "17 Integer 0 : Int",
    "18 Integer 5 : Int",
    "19 Call Static set written_as set (self, key, value) : ()",
    "20 Evaluate",
    "21 Binding : List[Int] \"squares\"",
    "22 Local #8 : List[Int]",
    "23 Global Int : Type",
    "24 Parameter \"number\"",
    "25 Local #24 : Int",
    "26 Local #24 : Int",
    "27 Call Static mul written_as mul (self, other) : Int",
    "28 Local #8 : List[Int]",
    "29 Call Static len (self) : Natural",
    "30 Call Static add written_as add (self, other) : Int",
    "31 Lambda of 1 : (Int) -> Int",
    "32 Call Static map (self, _change) : List[Int]",
    "33 Bind",
    "34 Local #21 : List[Int]",
    "35 Integer 0 : Int",
    "36 Call Static at written_as at (self, key) : Int",
    "37 Construct Some : Some[Int]",
    "38 Block of 4 : Option[Int]",
  ]
}

/// a sum's declared members, a record literal and a match are stored with their keys
test a_sums_declared_members_a_record_literal_and_a_match_are_stored_with_their_keys {
  text := "type Shape =\n  | Circle { r: Int }\n  | Square(Int)\n  | Empty\n\nfn unit_circle() -> Shape {\n  Circle { r: 1 }\n}\n\nfn area(shape: Shape) -> Int {\n  match shape {\n    Circle { r } => 3 * r * r,\n    Square(side) => side * side,\n    Empty => 0,\n  }\n}\n"
  assert lines_for(text, "Shape") == [
    "0 Global Int : Type",
    "1 Field r",
    "2 RecordType of 1 : Type",
    "3 Named 4 : Type",
    "4 Global Int : Type",
    "5 Named 5 : Type",
    "6 Atom 6 : Type",
    "7 SumType of 3 : Type",
    "8 TypeDefinition Shape",
  ]
  assert lines_for(text, "unit_circle") == [
    "0 Global Shape : Type",
    "1 Function unit_circle",
    "2 Integer 1 : Int",
    "3 RecordLiteral { r } : Circle",
    "4 Construct Circle : Circle",
    "5 Block of 0 : Shape",
  ]
  assert lines_for(text, "area") == [
    "0 Global Shape : Type",
    "1 Parameter shape",
    "2 Global Int : Type",
    "3 Function area",
    "4 Local #1 : Shape",
    "5 Binding : Int \"r\"",
    "6 RecordPattern { r } : Circle",
    "7 NamedPattern Circle : Circle",
    "8 Integer 3 : Int",
    "9 Local #5 : Int",
    "10 Call Static mul written_as mul (self, other) : Int",
    "11 Local #5 : Int",
    "12 Call Static mul written_as mul (self, other) : Int",
    "13 Arm",
    "14 Binding : Int \"side\"",
    "15 NamedPattern Square : Square",
    "16 Local #14 : Int",
    "17 Local #14 : Int",
    "18 Call Static mul written_as mul (self, other) : Int",
    "19 Arm",
    "20 Global Empty : Empty",
    "21 LiteralPattern : Empty",
    "22 Integer 0 : Int",
    "23 Arm",
    "24 Match of 3 : Int",
    "25 Block of 0 : Int",
  ]
}

/// structural equality, a trait's default method and a conversion are stored as calls
test structural_equality_a_traits_default_method_and_a_conversion_are_stored_as_calls {
  text := "trait Priced {\n  fn price(self) -> s64\n  fn doubled(self) -> s64 {\n    self.price() + self.price()\n  }\n}\n\nfn same(left: String, right: String) -> Bool {\n  left == right\n}\n\nfn small(value: s64) -> u8 ! OutOfRange {\n  u8(value)\n}\n\nfn wide(value: u8) -> s64 {\n  s64(value)\n}\n"
  assert lines_for(text, "same") == [
    "0 Global String : Type",
    "1 Parameter left",
    "2 Global String : Type",
    "3 Parameter right",
    "4 Global Bool : Type",
    "5 Function same",
    "6 Local #1 : String",
    "7 Local #3 : String",
    "8 Call Static eq written_as eq (self, other) : Bool",
    "9 Block of 0 : Bool",
  ]
  assert lines_for(text, "Priced") == [
    "0 Global Type : (none)",
    "1 TypeParameter invariant",
    "2 SelfType : Type",
    "3 Parameter self",
    "4 Global s64 : Type",
    "5 Function price",
    "6 SelfType : Type",
    "7 Parameter self",
    "8 Global s64 : Type",
    "9 Function doubled",
    "10 Trait Priced",
    "11 Local #7 : Self",
    "12 Call Bound #1 price (self) : s64",
    "13 Local #7 : Self",
    "14 Call Bound #1 price (self) : s64",
    "15 Call Static add written_as add (self, other) : s64",
    "16 Block of 0 : s64",
  ]
  assert lines_for(text, "small") == [
    "0 Global s64 : Type",
    "1 Parameter value",
    "2 Global Result : Type",
    "3 Global u8 : Type",
    "4 Global OutOfRange : Type",
    "5 TypeApplication of 2 : Type",
    "6 Function small",
    "7 Local #1 : s64",
    "8 Call Static convert written_as convert (_value) : Result[u8, OutOfRange]",
    "9 Block of 0 : Result[u8, OutOfRange]",
  ]
  assert lines_for(text, "wide") == [
    "0 Global u8 : Type",
    "1 Parameter value",
    "2 Global s64 : Type",
    "3 Function wide",
    "4 Local #1 : u8",
    "5 Call Static convert written_as convert (_value) : s64",
    "6 Block of 0 : s64",
  ]
}

/// the laws of children and map_children hold on every node of core and of the samples
test the_laws_of_children_and_map_children_hold_on_every_node_of_core_and_of_the_samples {
  core := stored_core() except panic("core does not elaborate")
  assert walk_failures(core) == []
  for source in sources_in("../elaborate_samples/accepted") {
    match elaborate_sources("sample", [source], [core]) {
      Ok(stored) => {
        assert walk_failures(stored) == []
      },
      Err(_) => {
        assert false
      },
    }
  }
}

/// subtyping is reflexive and transitive on types over core (SPEC.md 6.12)
test subtyping_is_reflexive_and_transitive_on_types_over_core_spec_md_6_12 {
  core := stored_core() except panic("core does not elaborate")
  world := core_world(core)
  keys := find_builtin_keys(world)
  assert keys.missing == []
  solver := empty_solver()
  samples := sample_types(keys)
  mut pairs := 0
  for low in samples {
    assert fits_without_change(solver, world, keys, low, low)
    for middle in samples {
      if fits_without_change(solver, world, keys, low, middle) {
        pairs += 1
        for high in samples {
          if fits_without_change(solver, world, keys, middle, high) {
            assert fits_without_change(solver, world, keys, low, high)
          }
        }
      }
    }
  }
  assert pairs > len(samples)
  option := TypeNamed {
    key: keys.option,
    arguments: [get(samples, 0) or plain(keys.bool)],
  }
  assert fits_without_change(
    solver,
    world,
    keys,
    get(samples, 7) or option,
    option,
  )
  assert !fits_without_change(
    solver,
    world,
    keys,
    option,
    get(samples, 7) or option,
  )
  assert fits_without_change(
    solver,
    world,
    keys,
    plain(keys.true_atom),
    plain(keys.bool),
  )
  assert !fits_without_change(
    solver,
    world,
    keys,
    plain(keys.bool),
    plain(keys.true_atom),
  )
  assert fits_without_change(
    solver,
    world,
    keys,
    get(samples, 17) or option,
    plain(keys.bool),
  )
  assert fits_without_change(
    solver,
    world,
    keys,
    plain(keys.bool),
    get(samples, 17) or option,
  )
}

/// a unifier unifies, and the occurs check refuses a type that holds itself
test a_unifier_unifies_and_the_occurs_check_refuses_a_type_that_holds_itself {
  core := stored_core() except panic("core does not elaborate")
  world := core_world(core)
  keys := find_builtin_keys(world)
  mut solver := empty_solver()
  first := fresh(mut solver, false)
  second := fresh(mut solver, false)
  number := fresh(mut solver, true)
  s64 := get(sample_types(keys), 0) or plain(keys.bool)
  text := plain(keys.string)
  list_of_first := TypeNamed { key: keys.list, arguments: [first] }
  pair := TypeTuple {
    elements: [first, TypeNamed { key: keys.option, arguments: [second] }],
  }
  wanted := TypeTuple {
    elements: [s64, TypeNamed { key: keys.option, arguments: [text] }],
  }
  match unified(solver, world, keys, pair, wanted) {
    Some(after) => {
      assert settled(after, pair) == settled(after, wanted)
      assert settled(after, first) == s64
      assert settled(after, second) == text
    },
    None => {
      assert false
    },
  }
  assert unified(solver, world, keys, first, list_of_first) is None
  assert unified(
    solver,
    world,
    keys,
    list_of_first,
    TypeNamed { key: keys.list, arguments: [list_of_first] },
  ) is None
  assert unified(solver, world, keys, s64, text) is None
  assert unified(solver, world, keys, number, text) is None
  assert unified(solver, world, keys, number, s64) is Some(_)
  match unified(solver, world, keys, number, first) {
    Some(after) => {
      assert unified(after, world, keys, first, text) is None
    },
    None => {
      assert false
    },
  }
}

/// exhaustiveness is exact on small sums (SPEC.md 6.5)
test exhaustiveness_is_exact_on_small_sums_spec_md_6_5 {
  core := stored_core() except panic("core does not elaborate")
  world := core_world(core)
  keys := find_builtin_keys(world)
  truth := plain(keys.bool)
  yes := member(keys.true_atom, [])
  no := member(keys.false_atom, [])
  assert uncovered(world, keys, [yes, no], truth) is None
  assert uncovered(world, keys, [yes], truth) == Some("False")
  assert uncovered(world, keys, [], truth) is Some(_)
  assert uncovered(world, keys, [ShapeAny], truth) is None
  assert !reachable(world, keys, [yes, no], ShapeAny, truth)
  assert !reachable(world, keys, [yes], yes, truth)
  assert reachable(world, keys, [yes], no, truth)
  option := TypeNamed { key: keys.option, arguments: [truth] }
  some_yes := member(keys.some, [yes])
  some_no := member(keys.some, [no])
  none := member(keys.none, [])
  assert uncovered(world, keys, [some_yes, some_no, none], option) is None
  assert uncovered(world, keys, [some_yes, none], option) == Some("Some(False)")
  assert uncovered(world, keys, [some_yes, some_no], option) == Some("None")
  assert uncovered(world, keys, [member(keys.some, [ShapeAny])], option) == Some("None")
  both := TypeTuple { elements: [truth, truth] }
  pair_of := (_left: Shape, _right: Shape) ->
    ShapeNode {
      constructor: TupleConstructor,
      parts: [_left, _right],
    }
  assert uncovered(
    world,
    keys,
    [pair_of(yes, ShapeAny), pair_of(no, yes), pair_of(no, no)],
    both,
  ) is None
  assert uncovered(
    world,
    keys,
    [pair_of(yes, ShapeAny), pair_of(ShapeAny, yes)],
    both,
  ) == Some("(False, False)")
  assert uncovered(world, keys, [pair_of(yes, yes), pair_of(no, no)], both) is Some(_)
}

/// the checks of the laws find a tree that breaks them
test the_checks_of_the_laws_find_a_tree_that_breaks_them {
  core := stored_core() except panic("core does not elaborate")
  text := "fn double(value: s64) -> s64 {\n  value + value\n}\n"
  stored := elaborate_sources(
    "sample",
    [Source { path: ["main"], text }],
    [core],
  ) except panic("the sample does not elaborate")
  assert violations([core], stored) == []
  mut modules: List[program.PackageModule] = []
  for module in stored.modules {
    mut definitions: List[tree.Definition] = []
    for definition in module.module.definitions {
      match broken(DefinitionNode(definition)) {
        DefinitionNode(changed) => mut definitions.push(changed),
        _ => (),
      }
    }
    mut modules.push(
      program.PackageModule {
        path: module.path,
        module: tree.Module { ...module.module, definitions },
      },
    )
  }
  found := violations([core], Package { name: stored.name, modules })
  assert any(found, line -> contains(line, "binder_in_scope"))
  assert any(found, line -> contains(line, "types_end"))
}

/// R4: a member of a private sum that nothing uses is found
test r4_a_member_of_a_private_sum_that_nothing_uses_is_found {
  core := stored_core() except panic("core does not elaborate")
  text := "type Colour =\n  | Red\n  | Green\n  | Blue\n\npub type Open =\n  | Left\n  | Right\n\nfn pick(flag: Bool) -> Colour {\n  if flag {\n    Red\n  } else {\n    Green\n  }\n}\n"
  sources := [Source { path: ["main"], text }]
  written := written_package("sample", sources) except {
    panic("the sample does not parse")
  }
  stored := elaborate_package(written, [core]) except {
    panic("the sample does not elaborate")
  }
  assert problem_lines("sample", sources, unused_members(written, stored)) == ["main:4:5: `Blue` is a member of `Colour` that nothing uses"]
}

/// variance is found for each type parameter and stored (SPEC.md 6.3)
test variance_is_found_for_each_type_parameter_and_stored_spec_md_6_3 {
  text := "type Box[T] = { held: T }\n\ntype Sink[T] = { put: (T) -> () }\n\ntype Cell[T] = { get: () -> T, set: (T) -> () }\n\ntype Unused[T] = { count: Int }\n\ntype Nested[T] = { boxes: List[Box[T]], sinks: Sink[Sink[T]] }\n\ntype Tree[T] =\n  | Leaf\n  | Node { left: Tree[T], value: T, right: Tree[T] }\n\ntype Changer[T] = { change: (mut T) -> () }\n"
  variance_of := (_name: String) -> get(lines_for(text, _name), 1) or ""
  assert variance_of("Box") == "1 TypeParameter covariant \"T\""
  assert variance_of("Sink") == "1 TypeParameter contravariant \"T\""
  assert variance_of("Cell") == "1 TypeParameter invariant \"T\""
  assert variance_of("Unused") == "1 TypeParameter invariant \"T\""
  assert variance_of("Nested") == "1 TypeParameter covariant \"T\""
  assert variance_of("Tree") == "1 TypeParameter covariant \"T\""
  assert variance_of("Changer") == "1 TypeParameter invariant \"T\""
}

/// a call through a bound and a call through a trait value are stored as Bound and Dynamic
test a_call_through_a_bound_and_a_call_through_a_trait_value_are_stored_as_bound_and_dynamic {
  text := "trait Priced {\n  fn price(self) -> Int\n}\n\nfn total[T: Priced](item: T) -> Int {\n  item.price()\n}\n\nfn cost(item: Priced) -> Int {\n  item.price()\n}\n"
  assert lines_for(text, "total") == [
    "0 Global Type : (none)",
    "1 Global Priced : Type",
    "2 TypeParameter invariant \"T\"",
    "3 Local #2 : Type",
    "4 Parameter item",
    "5 Global Int : Type",
    "6 Function total",
    "7 Local #4 : #2",
    "8 Call Bound #2 price (self) : Int",
    "9 Block of 0 : Int",
  ]
  assert lines_for(text, "cost") == [
    "0 Global Priced : Type",
    "1 Parameter item",
    "2 Global Int : Type",
    "3 Function cost",
    "4 Local #1 : Priced",
    "5 Call Dynamic price (self) : Int",
    "6 Block of 0 : Int",
  ]
}

/// std's first modules elaborate, and the samples that use them
test stds_first_modules_elaborate_and_the_samples_that_use_them {
  core := stored_core() except panic("core does not elaborate")
  std := stored_std(core) except lines {
    for line in lines {
      print_line(line)
    }
    panic("std does not elaborate")
  }
  assert violations([core], std) == []
  mut failures: List[String] = []
  for source in sources_in("../elaborate_samples/with_std") {
    first_line := get(split(source.text, "\n"), 0) or ""
    expected := if starts_with(first_line, "// expect: ") {
      slice(first_line, 11, byte_len(first_line))
    } else {
      ""
    }
    match elaborate_sources("sample", [source], [core, std]) {
      Ok(stored) => {
        if expected != "" {
          mut failures.push(
            f"{join(source.path, ".")}: elaborates, and `{expected}` was expected",
          )
        }
        for line in violations([core, std], stored) {
          mut failures.push(line)
        }
      },
      Err(lines) => if expected == ""
        || !any(lines, line -> contains(line, expected)) {
        for line in take(lines, 6) {
          mut failures.push(line)
        }
      },
    }
  }
  for line in failures {
    print_line(line)
  }
  assert len(failures) == 0
}

/// purity follows the stored calls (SPEC.md 6.9)
test purity_follows_the_stored_calls_spec_md_6_9 {
  core := stored_core() except panic("core does not elaborate")
  std := stored_std(core) except panic("std does not elaborate")
  text := "use std.io.{Console}\n\nextern c pure fn cbrt(_x: f64) -> f64\n\nextern c fn poke(_x: s32) -> s32\n\nfn double(_x: Int) -> Int {\n  _x + _x\n}\n\nfn quadruple(_x: Int) -> Int {\n  double(double(_x))\n}\n\nfn root(_x: f64) -> f64 {\n  cbrt(_x)\n}\n\nfn poked() -> s32 {\n  poke(1)\n}\n\nfn through() -> s32 {\n  poked()\n}\n\nfn say(cap console: Console) {\n  console.print(\"hi\")\n}\n"
  stored := elaborate_sources(
    "sample",
    [Source { path: ["main"], text }],
    [core, std],
  ) except lines {
    for line in lines {
      print_line(line)
    }
    panic("the sample does not elaborate")
  }
  mut names: List[String] = []
  for key in pure_functions([core, std, stored]) {
    if key.module.package == "sample" {
      for module in stored.modules {
        mut names.push(module.module.names.get(key.id) or "")
      }
    }
  }
  assert sorted(names) == ["double", "quadruple", "root"]
}
