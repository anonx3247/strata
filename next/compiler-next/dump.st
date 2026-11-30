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

use program.{Package}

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

use number.{nodes}

/// The lines of the definition named `name` in a stored package's module, or
/// none when it has no such definition.
pub fn lines_of(
  _packages: List[Package],
  _stored: Package,
  _name: String,
) -> List[String] {
  names := names_of(_packages + [_stored])
  for module in _stored.modules {
    for definition in module.module.definitions {
      if module.module.names.get(definition.id) == Some(_name) {
        return definition_lines(
          names,
          module.path,
          module.module,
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
      for id in keys(module.module.names) {
        mut names.insert(
          Key { module: module.path, id },
          module.module.names.get(id) or "",
        )
        mut names.insert(
          Key {
            module: ModulePath { package: "core", path: [] },
            id,
          },
          module.module.names.get(id) or "",
        )
      }
    }
  }
  names
}

/// A definition's nodes as lines: `index what : type`, with ` "name"` after a
/// node that `local_names` names.
pub fn definition_lines(
  _names: Dict[Key, String],
  _path: ModulePath,
  _module: Module,
  _definition: Definition,
) -> List[String] {
  mut lines: List[String] = []
  mut index := 0
  for node in nodes(_definition) {
    what := match node {
      DefinitionNode(inner) => definition_text(_names, _path, inner),
      ExpressionNode(expression) => f"{expression_text(_names, expression)} : {typed_text(_names, expression._type)}",
      PatternNode(pattern) => f"{pattern_text(_names, pattern)} : {typed_text(_names, pattern._type)}",
      StatementNode(statement) => statement_text(statement),
      ParameterNode(parameter) => match parameter.id {
        Some(id) => f"Parameter {key_text(_names, Key { module: _path, id })}",
        None => "Parameter",
      },
      TypeParameterNode(parameter) => match parameter.variance {
        tree.Covariant => "TypeParameter covariant",
        tree.Contravariant => "TypeParameter contravariant",
        tree.Invariant => "TypeParameter invariant",
      },
      FieldNode(field) => f"Field {key_text(_names, Key { module: _path, id: field.id })}",
      ArmNode(_) => "Arm",
      SelectArmNode(_) => "SelectArm",
      RaceArmNode(_) => "RaceArm",
      ContractNode(_) => "Contract",
    }
    named := if index >= 0 && index < 4294967296 {
      match _module.local_names.get(
        NodeKey { definition: _definition.id, node: index },
      ) {
        Some(name) => " " + debug(name),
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
  _names: Dict[Key, String],
  _module: ModulePath,
  _definition: Definition,
) -> String {
  name := key_text(_names, Key { module: _module, id: _definition.id })
  match _definition.form {
    Function { .. } => f"Function {name}",
    Extern { .. } => f"Extern {name}",
    TypeDefinition { is_distinct, .. } => if is_distinct {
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

fn key_text(_names: Dict[Key, String], _key: Key) -> String {
  _names.get(_key) or f"?{_key.id}"
}

fn expression_text(_names: Dict[Key, String], _expression: Expression) -> String {
  match _expression.form {
    tree.Integer { value } => f"Integer {number_text(value)}",
    tree.Decimal { .. } => "Decimal",
    tree.Text { value } => f"Text {debug(value)}",
    tree.Local { binder } => f"Local #{binder}",
    tree.Global { key } => f"Global {key_text(_names, key)}",
    tree.SelfType => "SelfType",
    tree.Call { target, arguments } => {
      mut parts: List[String] = []
      for argument in arguments {
        mut parts.push(key_text(_names, argument.parameter))
      }
      called := match target {
        Static { definition, written_as } => match written_as {
          Some(written) => f"Static {key_text(_names, definition)} written_as {key_text(_names, written)}",
          None => f"Static {key_text(_names, definition)}",
        },
        Bound { type_parameter, method } => f"Bound #{type_parameter} {key_text(_names, method)}",
        Dynamic { method } => f"Dynamic {key_text(_names, method)}",
        Value { .. } => "Value",
      }
      f"Call {called} ({join(parts, ", ")})"
    },
    tree.Lambda { parameters, .. } => f"Lambda of {len(parameters)}",
    tree.Construct { named, .. } => f"Construct {key_text(_names, named)}",
    tree.RecordLiteral { base, fields } => {
      mut parts: List[String] = []
      for field in fields {
        mut parts.push(key_text(_names, field.field))
      }
      based := if base is Some(_) {
        " with base"
      } else {
        ""
      }
      "RecordLiteral { " + join(parts, ", ") + " }" + based
    },
    tree.Tuple { elements } => f"Tuple of {len(elements)}",
    tree.ListLiteral { elements } => f"ListLiteral of {len(elements)}",
    tree.FieldAccess { field, .. } => f"FieldAccess {key_text(_names, field)}",
    tree.TupleElement { index, .. } => f"TupleElement {index}",
    tree.Block { statements, .. } => f"Block of {len(statements)}",
    tree.If { .. } => "If",
    tree.Match { arms, .. } => f"Match of {len(arms)}",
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
    tree.RecordType { fields, .. } => f"RecordType of {len(fields)}",
    tree.TupleType { elements } => f"TupleType of {len(elements)}",
    tree.Named { id, .. } => f"Named {id}",
    tree.Atom { id } => f"Atom {id}",
    tree.SumType { members } => f"SumType of {len(members)}",
    tree.FunctionType { parameters, .. } => f"FunctionType of {len(parameters)}",
    tree.Refinement { .. } => "Refinement",
    tree.TypeApplication { arguments, .. } => f"TypeApplication of {len(arguments)}",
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

fn typed_text(_names: Dict[Key, String], _typed: Option[Expression]) -> String {
  match _typed {
    Some(declared) => type_text(_names, declared),
    None => "(none)",
  }
}

/// A type as text.
pub fn type_text(_names: Dict[Key, String], _declared: Expression) -> String {
  match _declared.form {
    tree.Global { key } => key_text(_names, key),
    tree.TypeApplication { generic, arguments } => f"{type_text(_names, generic)}[{types_text(_names, arguments)}]",
    tree.Local { binder } => f"#{binder}",
    tree.SelfType => "Self",
    tree.TupleType { elements } => f"({types_text(_names, elements)})",
    tree.SumType { members } => {
      mut parts: List[String] = []
      for member in members {
        mut parts.push(type_text(_names, member))
      }
      join(parts, " | ")
    },
    tree.RecordType { fields, open } => {
      mut parts: List[String] = []
      for field in fields {
        mut parts.push(
          f"{key_text(_names, Key {module: ModulePath { package: "core", path: [] }, id: field.id})}: {type_text(_names, field._type)}",
        )
      }
      if open {
        mut parts.push("..")
      }
      "{ " + join(parts, ", ") + " }"
    },
    tree.FunctionType { parameters, result } => {
      mut parts: List[String] = []
      for parameter in parameters {
        mut parts.push(type_text(_names, parameter._type))
      }
      f"({join(parts, ", ")}) -> {type_text(_names, result)}"
    },
    tree.Refinement { base, .. } => f"{type_text(_names, base)} where …",
    tree.Atom { id } => f"<slot {id}>",
    tree.Hole { .. } => "<unknown>",
    _ => "<no type>",
  }
}

fn types_text(_names: Dict[Key, String], _items: List[Expression]) -> String {
  mut parts: List[String] = []
  for item in _items {
    mut parts.push(type_text(_names, item))
  }
  join(parts, ", ")
}

fn pattern_text(_names: Dict[Key, String], _pattern: Pattern) -> String {
  match _pattern.form {
    tree.Wildcard => "Wildcard",
    tree.Binding { mutable } => if mutable {
      "Binding mut"
    } else {
      "Binding"
    },
    tree.LiteralPattern { .. } => "LiteralPattern",
    tree.NamedPattern { named, .. } => f"NamedPattern {key_text(_names, named)}",
    tree.RecordPattern { fields, rest } => {
      mut parts: List[String] = []
      for field in fields {
        mut parts.push(key_text(_names, field.field))
      }
      if rest {
        mut parts.push("..")
      }
      "RecordPattern { " + join(parts, ", ") + " }"
    },
    tree.ListPattern { elements, .. } => f"ListPattern of {len(elements)}",
    tree.TuplePattern { elements } => f"TuplePattern of {len(elements)}",
    tree.TypeTest { binding, .. } => if binding is Some(_) {
      "TypeTest binding"
    } else {
      "TypeTest"
    },
    tree.Alternatives { patterns } => f"Alternatives of {len(patterns)}",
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
