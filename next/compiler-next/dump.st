//! A stored definition as lines, one for each node at its index: what tests of `elaborate` read.

use tree
use tree.{
  Module,
  ModulePath,
  Key,
  NodeKey,
  Definition,
  Function,
  Extern,
  TypeDefinition,
  Trait,
  Impl,
  Test,
  Conflict,
  Constant,
  Law,
  Expression,
  Pattern,
  Statement,
  Static,
  Bound,
  Dynamic,
  Value,
  LiteralNumber,
  Small,
  Large,
  Assert,
  Assign,
  Bind,
  Debug,
  Evaluate,
  For,
  While,
}
use program.Package
use walk.{
  DefinitionNode,
  ExpressionNode,
  PatternNode,
  StatementNode,
  ParameterNode,
  TypeParameterNode,
  FieldNode,
  ArmNode,
  SelectArmNode,
  RaceArmNode,
  ContractNode,
}
use number.nodes

/// The lines of the definition named `name` in a stored package's module, or
/// none when it has no such definition.
pub fn lines_of(
  packages: List[Package],
  stored: Package,
  name: String,
) -> List[String] {
  names := names_of(packages + [stored])
  for module in stored.modules {
    for definition in module.module.definitions {
      if module.module.names.get(definition.id) == Some(name) {
        return definition_lines(
          names,
          path: module.path,
          module: module.module,
          definition,
        )
      }
    }
  }
  []
}

/// The name of every key of some packages.
pub fn names_of(_packages: List[Package]) -> Dict[Key, String] {
  mut names: Dict[Key, String] = Dict {}
  for package in _packages {
    for module in package.modules {
      for id in module.module.names.keys() {
        mut names.insert(
          key: Key { module: module.path, id },
          value: module.module.names.get(id) or "",
        )
        mut names.insert(
          key: Key { module: ModulePath { package: "core", path: [] }, id },
          value: module.module.names.get(id) or "",
        )
      }
    }
  }
  names
}

/// A definition's nodes as lines: `index what : type`, with ` "name"` after a
/// node that `local_names` names.
pub fn definition_lines(
  names: Dict[Key, String],
  path: ModulePath,
  module: Module,
  definition: Definition,
) -> List[String] {
  mut lines: List[String] = []
  mut index := 0
  for node in nodes(definition) {
    what := match node {
      DefinitionNode(inner) => definition_text(
        names,
        module: path,
        definition: inner,
      ),
      ExpressionNode(expression) => f"{expression_text(names, expression)} : {typed_text(names, typed: expression.type_)}",
      PatternNode(pattern) => f"{pattern_text(names, pattern)} : {typed_text(names, typed: pattern.type_)}",
      StatementNode(statement) => statement_text(statement),
      ParameterNode(parameter) => match parameter.id {
        Some(id) => f"Parameter {key_text(names, key: Key { module: path, id })}",
        None => "Parameter",
      },
      TypeParameterNode(parameter) => match parameter.variance {
        tree.Covariant => "TypeParameter covariant",
        tree.Contravariant => "TypeParameter contravariant",
        tree.Invariant => "TypeParameter invariant",
      },
      FieldNode(field) => f"Field {key_text(names, key: Key { module: path, id: field.id })}",
      ArmNode(_) => "Arm",
      SelectArmNode(_) => "SelectArm",
      RaceArmNode(_) => "RaceArm",
      ContractNode(_) => "Contract",
    }
    named := if index >= 0 && index < 4294967296 {
      match module.local_names.get(
        NodeKey { definition: definition.id, node: index },
      ) {
        Some(name) => " " + name.debug(),
        None => "",
      }
    } else {
      ""
    }
    mut lines.push(f"{index} {what}{named}")
    index += 1
  }
  lines
}

fn definition_text(
  names: Dict[Key, String],
  module: ModulePath,
  definition: Definition,
) -> String {
  name := key_text(names, key: Key { module, id: definition.id })
  match definition.form {
    Function { .. } => f"Function {name}",
    Extern { .. } => f"Extern {name}",
    TypeDefinition { distinct_: is_distinct, .. } => if is_distinct {
      f"TypeDefinition distinct {name}"
    } else {
      f"TypeDefinition {name}"
    },
    Trait { .. } => f"Trait {name}",
    Impl { .. } => "Impl",
    Test { .. } => f"Test {name}",
    Conflict { .. } => "Conflict",
    Constant { .. } => f"Constant {name}",
    Law { .. } => f"Law {name}",
  }
}

fn key_text(names: Dict[Key, String], key: Key) -> String {
  names.get(key) or f"?{key.id}"
}

fn expression_text(names: Dict[Key, String], expression: Expression) -> String {
  match expression.form {
    tree.Integer { value } => f"Integer {number_text(value)}",
    tree.Decimal { .. } => "Decimal",
    tree.Text { value } => f"Text {value.debug()}",
    tree.Local { binder } => f"Local #{binder}",
    tree.Global { key } => f"Global {key_text(names, key)}",
    tree.SelfType => "SelfType",
    tree.Call { target, arguments } => {
      mut parts: List[String] = []
      for argument in arguments {
        mut parts.push(key_text(names, key: argument.parameter))
      }
      called := match target {
        Static { definition, written_as } => match written_as {
          Some(written) => f"Static {key_text(names, key: definition)} written_as {key_text(names, key: written)}",
          None => f"Static {key_text(names, key: definition)}",
        },
        Bound { type_parameter, method } => f"Bound #{type_parameter} {key_text(names, key: method)}",
        Dynamic { method } => f"Dynamic {key_text(names, key: method)}",
        Value { .. } => "Value",
      }
      f"Call {called} ({join(parts, separator: ", ")})"
    },
    tree.Lambda { parameters, .. } => f"Lambda of {parameters.len()}",
    tree.Construct { named, .. } => f"Construct {key_text(names, key: named)}",
    tree.RecordLiteral { base, fields } => {
      mut parts: List[String] = []
      for field in fields {
        mut parts.push(key_text(names, key: field.field))
      }
      based := if base is Some(_) {
        " with base"
      } else {
        ""
      }
      "RecordLiteral { " + join(parts, separator: ", ") + " }" + based
    },
    tree.Tuple { elements } => f"Tuple of {elements.len()}",
    tree.ListLiteral { elements } => f"ListLiteral of {elements.len()}",
    tree.FieldAccess { field, .. } => f"FieldAccess {key_text(names, key: field)}",
    tree.TupleElement { index, .. } => f"TupleElement {index}",
    tree.Block { statements, .. } => f"Block of {statements.len()}",
    tree.If { .. } => "If",
    tree.Match { arms, .. } => f"Match of {arms.len()}",
    tree.Return { .. } => "Return",
    tree.Break { loops } => f"Break {loops}",
    tree.Continue => "Continue",
    tree.And { .. } => "And",
    tree.Or { .. } => "Or",
    tree.Implies { .. } => "Implies",
    tree.Iff { .. } => "Iff",
    tree.Not { .. } => "Not",
    tree.Is { .. } => "Is",
    tree.It => "It",
    tree.Old { .. } => "Old",
    tree.RecordType { fields, .. } => f"RecordType of {fields.len()}",
    tree.TupleType { elements } => f"TupleType of {elements.len()}",
    tree.Named { id, .. } => f"Named {id}",
    tree.Atom { id } => f"Atom {id}",
    tree.SumType { members } => f"SumType of {members.len()}",
    tree.FunctionType { parameters, .. } => f"FunctionType of {parameters.len()}",
    tree.Refinement { .. } => "Refinement",
    tree.TypeApplication { arguments, .. } => f"TypeApplication of {arguments.len()}",
    tree.Hole { .. } => "Hole",
    _ => "(a form not built)",
  }
}

fn number_text(_value: LiteralNumber) -> String {
  match _value {
    Small(number) => f"{number}",
    Large(_) => "large",
  }
}

fn typed_text(names: Dict[Key, String], typed: Option[Expression]) -> String {
  match typed {
    Some(declared) => type_text(names, declared),
    None => "(none)",
  }
}

/// A type as text.
pub fn type_text(names: Dict[Key, String], declared: Expression) -> String {
  match declared.form {
    tree.Global { key } => key_text(names, key),
    tree.TypeApplication { generic, arguments } => f"{type_text(names, declared: generic)}[{types_text(names, items: arguments)}]",
    tree.Local { binder } => f"#{binder}",
    tree.SelfType => "Self",
    tree.TupleType { elements } => f"({types_text(names, items: elements)})",
    tree.SumType { members } => {
      mut parts: List[String] = []
      for member in members {
        mut parts.push(type_text(names, declared: member))
      }
      join(parts, separator: " | ")
    },
    tree.RecordType { fields, open } => {
      mut parts: List[String] = []
      for field in fields {
        mut parts.push(
          f"{key_text(names, key: Key { module: ModulePath { package: "core", path: [] }, id: field.id })}: {type_text(names, declared: field.type_)}",
        )
      }
      if open {
        mut parts.push("..")
      }
      "{ " + join(parts, separator: ", ") + " }"
    },
    tree.FunctionType { parameters, result } => {
      mut parts: List[String] = []
      for parameter in parameters {
        mut parts.push(type_text(names, declared: parameter.type_))
      }
      f"({join(parts, separator: ", ")}) -> {type_text(names, declared: result)}"
    },
    tree.Refinement { base, .. } => f"{type_text(names, declared: base)} where …",
    tree.Atom { id } => f"<slot {id}>",
    tree.Hole { .. } => "<unknown>",
    _ => "<no type>",
  }
}

fn types_text(names: Dict[Key, String], items: List[Expression]) -> String {
  mut parts: List[String] = []
  for item in items {
    mut parts.push(type_text(names, declared: item))
  }
  join(parts, separator: ", ")
}

fn pattern_text(names: Dict[Key, String], pattern: Pattern) -> String {
  match pattern.form {
    tree.Wildcard => "Wildcard",
    tree.Binding { mutable } => if mutable {
      "Binding mut"
    } else {
      "Binding"
    },
    tree.LiteralPattern { .. } => "LiteralPattern",
    tree.NamedPattern { named, .. } => f"NamedPattern {key_text(names, key: named)}",
    tree.RecordPattern { fields, rest } => {
      mut parts: List[String] = []
      for field in fields {
        mut parts.push(key_text(names, key: field.field))
      }
      if rest {
        mut parts.push("..")
      }
      "RecordPattern { " + join(parts, separator: ", ") + " }"
    },
    tree.ListPattern { elements, .. } => f"ListPattern of {elements.len()}",
    tree.TuplePattern { elements } => f"TuplePattern of {elements.len()}",
    tree.TypeTest { binding, .. } => if binding is Some(_) {
      "TypeTest binding"
    } else {
      "TypeTest"
    },
    tree.Alternatives { patterns } => f"Alternatives of {patterns.len()}",
  }
}

fn statement_text(_statement: Statement) -> String {
  match _statement {
    Bind { .. } => "Bind",
    Assign { .. } => "Assign",
    While { .. } => "While",
    For { .. } => "For",
    Assert { .. } => "Assert",
    Debug { .. } => "Debug",
    Evaluate { .. } => "Evaluate",
    _ => "(a proof statement)",
  }
}
