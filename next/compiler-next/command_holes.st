//! `holes` (SPEC.md 14.4 and 3.4): every hole left in a package, each with
//! what is needed to fill it: its goal (the type its place expects), the
//! names in scope there with their types, and its definition's interface.

use std.io.Console
use std.fs.Files
use std.process.Process
use tree.{
  Key,
  NodeKey,
  Definition,
  Expression,
  Hole,
  Conflict,
  Binding,
  Bind,
}
use program.{Package, PackageModule}
use walk.{
  Node,
  children,
  size,
  ExpressionNode,
  PatternNode,
  StatementNode,
  ParameterNode,
}
use number.nodes
use lower_layout.{interfaces, function_layouts}
use dump.type_text
use print.print_definition
use print_scope.Settings
use renumber.definition_place
use loading.names_world
use command_edit.{json_text, dotted}
use command_view.interface_of
use command_line.{Options, load, failed, settings_of}

/// A name a hole may use, with its type as text.
pub type InScope = { pub name: String, pub type_: String }

/// A hole of a package: where it is, its name (`?body`; empty for a
/// conflict), how many choices it holds (those of a merge conflict), its
/// goal, the names in scope at it, and its definition's interface as text.
pub type FoundHole = {
  pub module: String,
  pub definition: String,
  pub name: String,
  pub choices: Int,
  pub goal: String,
  pub in_scope: List[InScope],
  pub interface: String,
}

/// A binder met on the way to a place: its node, its type, and its name
/// when it is a parameter's (a parameter is named by its id, a local by its
/// node).
type Binder = { node: Int, type_: Option[Expression], named: Option[Int] }

/// A hole met in a body: its node, and the binders in scope there.
type Met = { node: Int, in_scope: List[Binder] }

/// The binders a node gives the nodes after it in the same parent: a
/// parameter, the names a pattern binds, the names a `Bind` binds. `first`
/// is the node's first index.
fn binders_of(node: Node, first: Int, mut found: List[Binder]) {
  match node {
    ParameterNode(parameter) => mut found.push(
      Binder {
        node: first + size(node) - 1,
        type_: Some(parameter.type_),
        named: parameter.id,
      },
    ),
    PatternNode(pattern) => {
      match pattern.form {
        Binding { .. } => mut found.push(
          Binder { node: first + size(node) - 1, type_: pattern.type_, named: None },
        ),
        _ => (),
      }
      mut next := first
      for child in children(node) {
        match child {
          PatternNode(_) => binders_of(node: child, first: next, mut found),
          _ => (),
        }
        next += size(child)
      }
    },
    StatementNode(statement) => match statement {
      Bind { pattern, .. } => binders_of(
        node: PatternNode(pattern),
        first,
        mut found,
      ),
      _ => (),
    },
    _ => (),
  }
}

/// Walks a node whose first index is `first` with the binders in scope at
/// it, and adds each hole under it with the binders in scope there. A
/// child sees the binders of the children before it: a block's later
/// statements see a `Bind`'s names, an arm's value its pattern's, a
/// lambda's body its parameters, a `for`'s body its pattern's.
fn walk_scope(node: Node, first: Int, in_scope: List[Binder], mut met: List[Met]) {
  match node {
    ExpressionNode(expression) => match expression.form {
      Hole { .. } => mut met.push(
        Met { node: first + size(node) - 1, in_scope },
      ),
      _ => (),
    },
    _ => (),
  }
  // a `Bind`'s value does not see the names the `Bind` gives
  binds := match node {
    StatementNode(statement) => statement is (Bind { .. }),
    _ => false,
  }
  mut visible := in_scope
  mut next := first
  for child in children(node) {
    walk_scope(node: child, first: next, in_scope: visible, mut met)
    if !binds {
      binders_of(node: child, first: next, found: mut visible)
    }
    next += size(child)
  }
}

/// A type as text, or `_` where none is stored.
fn shown_type(world: Dict[Key, String], type_: Option[Expression]) -> String {
  match type_ {
    Some(declared) => type_text(names: world, declared),
    None => "_",
  }
}

/// The holes of one top-level definition of a module.
fn holes_of(
  program: List[Package],
  member: PackageModule,
  world: Dict[Key, String],
  settings: Settings,
  definition: Definition,
) -> List[FoundHole] {
  place := definition_place(
    path: member.path,
    module: member.module,
    world,
    definition,
  )
  mut found: List[FoundHole] = []
  match definition.form {
    Conflict { .. } => {
      mut found.push(
        FoundHole {
          module: dotted(member.path),
          definition: place,
          name: "",
          choices: 2,
          goal: "a definition: the two sides of a merge",
          in_scope: [],
          interface: "",
        },
      )
      return found
    },
    _ => (),
  }
  ordered := nodes(definition)
  mut any := false
  for node in ordered {
    match node {
      ExpressionNode(expression) => match expression.form {
        Hole { .. } => {
          any = true
        },
        _ => (),
      },
      _ => (),
    }
  }
  if !any {
    return found
  }
  // the holes of function and test bodies, with what is in scope at each
  mut met: List[Met] = []
  layouts := function_layouts(definition)
  mut position := 0
  for interface in interfaces(definition) {
    match layouts.get(position) {
      Some(layout) => {
        mut in_scope: List[Binder] = []
        mut at := 0
        for parameter in interface.parameters {
          mut in_scope.push(
            Binder {
              node: layout.parameters.get(at) or 0,
              type_: Some(parameter.type_),
              named: parameter.id,
            },
          )
          at += 1
        }
        match interface.body {
          Some(body) => walk_scope(
            node: ExpressionNode(body),
            first: layout.body,
            in_scope,
            mut met,
          ),
          None => (),
        }
      },
      None => (),
    }
    position += 1
  }
  interface_text := print_definition(
    module: member,
    program,
    settings,
    definition: interface_of(definition),
  )
  mut index := 0
  for node in ordered {
    match node {
      ExpressionNode(expression) => match expression.form {
        Hole { choices } => {
          mut in_scope: List[InScope] = []
          for seen in met {
            if seen.node == index {
              for binder in seen.in_scope {
                name := match binder.named {
                  Some(id) => member.module.names.get(id) or "",
                  None => member.module.local_names.get(
                    NodeKey { definition: definition.id, node: binder.node },
                  ) or "",
                }
                if name != "" {
                  mut in_scope.push(
                    InScope { name, type_: shown_type(world, type_: binder.type_) },
                  )
                }
              }
            }
          }
          mut found.push(
            FoundHole {
              module: dotted(member.path),
              definition: place,
              name: member.module.local_names.get(
                NodeKey { definition: definition.id, node: index },
              ) or "",
              choices: choices.len(),
              goal: shown_type(world, type_: expression.type_),
              in_scope,
              interface: interface_text,
            },
          )
        },
        _ => (),
      },
      _ => (),
    }
    index += 1
  }
  found
}

/// Every hole of the program's own package (the last of `program`), those
/// of the definitions a selector names when one is given: a module's path,
/// or a definition's name with or without its module's.
pub fn holes_in(
  program: List[Package],
  selector: Option[String],
  settings: Settings,
) -> List[FoundHole] {
  mut own := Package { name: "", modules: [] }
  for package in program {
    own = package
  }
  world := names_world(program)
  mut found: List[FoundHole] = []
  for member in own.modules {
    for definition in member.module.definitions {
      for hole in holes_of(program, member, world, settings, definition) {
        wanted := match selector {
          Some(selector_) => hole.module == selector_
            || hole.definition == selector_
            || hole.module + "." + hole.definition == selector_,
          None => true,
        }
        if wanted {
          mut found.push(hole)
        }
      }
    }
  }
  found
}

/// A hole as its lines: where and what, its goal, what is in scope, and
/// its definition's interface.
pub fn hole_lines(hole: FoundHole) -> List[String] {
  what := if hole.choices > 0 && hole.name == "" {
    f"a conflict of {hole.choices} choices"
  } else if hole.choices > 0 {
    f"?{hole.name}, a conflict of {hole.choices} choices"
  } else {
    "?" + hole.name
  }
  mut lines := [f"{hole.module}.{hole.definition}: {what}", "  goal: " + hole.goal]
  if hole.in_scope.len() > 0 {
    mut names: List[String] = []
    for seen in hole.in_scope {
      mut names.push(seen.name + ": " + seen.type_)
    }
    mut lines.push("  in scope: " + join(parts: names, separator: ", "))
  }
  for line in hole.interface.split("\n") {
    if line != "" {
      mut lines.push("  | " + line)
    }
  }
  lines
}

/// A hole as one JSON object.
pub fn hole_json(hole: FoundHole) -> String {
  mut in_scope: List[String] = []
  for seen in hole.in_scope {
    mut in_scope.push(
      "{\"name\": " + json_text(seen.name) + ", \"type\": " + json_text(seen.type_) + "}",
    )
  }
  "{\"module\": "
    + json_text(hole.module)
    + ", \"definition\": "
    + json_text(hole.definition)
    + ", \"hole\": "
    + json_text(hole.name)
    + ", \"choices\": "
    + Display.text(hole.choices)
    + ", \"goal\": "
    + json_text(hole.goal)
    + ", \"scope\": ["
    + join(parts: in_scope, separator: ", ")
    + "], \"interface\": "
    + json_text(hole.interface)
    + "}"
}

/// `next holes FOLDER [SELECTOR] [--json]`: the holes left in the package,
/// then their count. The exit code is 0, with holes or without: a package
/// with holes checks.
pub fn command(
  options: Options,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  loaded := load(options, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  json := options.flags.contains("--json")
  found := holes_in(
    program: loaded.packages,
    selector: options.extras.get(0),
    settings: settings_of(options),
  )
  for hole in found {
    if json {
      console.print(hole_json(hole))
    } else {
      for line in hole_lines(hole) {
        console.print(line)
      }
    }
  }
  if !json {
    console.print(if found.len() == 1 {
      "1 hole"
    } else {
      f"{found.len()} holes"
    })
  }
  0
}
