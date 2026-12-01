//! Temporary: a package's names converted to the naming rules of 2026-12-01, by changing entries of `names` in its stored modules. A leading `_` stays on a parameter only where it is meant to be positional; no field keeps one. `next rename-parameters` prints the modules back to their files; this module leaves once the sources are converted.

use tree.{
  ImportedDefinition,
  ImportedModule,
  Global,
  Construct,
  Call,
  Static,
  NamedPattern,
  Module,
  Id,
  Definition,
  Function,
  Extern,
  TypeDefinition,
  Trait,
  Impl,
  Test,
  Conflict,
  Law,
  Parameter,
  Expression,
  RecordType,
  Named,
  SumType,
  Refinement,
  NodeKey,
  WholeModule,
  Names,
  Key,
}
use program.{Package, PackageModule}
use number.nodes
use walk.{ExpressionNode, PatternNode}
use lex.is_keyword

/// How many names a conversion changed, and the variables renamed because a
/// parameter took their name.
pub type Converted = {
  pub package: Package,
  pub parameters: Int,
  pub fields: Int,
  pub clashes: List[String],
}

/// The package with its parameters and fields renamed.
///
/// A parameter whose name starts with `_` keeps it, and stays positional,
/// when it is its function's only parameter after `self`; when it is the
/// first parameter after `self` and every parameter after it has a default
/// (the others are options of an operation on that one value); and in
/// core's `min`, `max`, `range` and `range_inclusive`. Any
/// other loses the `_` and is passed by name: `name`, or `name_` when `name`
/// is a keyword, another parameter's name, a name the module imports or
/// the name of a definition its function uses. A variable of the definition
/// with that name is renamed instead, with `_`s added until its name is
/// free, so that a method's parameters keep the names of the trait's.
///
/// A field a type definition declares loses a leading `_`: `name`, or
/// `name_` when `name` is a keyword. `is_distinct` becomes `distinct_`.
pub fn converted(package: Package, dependencies: List[Package]) -> Converted {
  mut modules: List[PackageModule] = []
  mut parameters := 0
  mut fields := 0
  mut clashes: List[String] = []
  for module in package.modules {
    mut names := module.module.names
    mut locals := module.module.local_names
    for definition in module.module.definitions {
      in_scope := names_written_in(
        module: module.module,
        definition,
        program: [package] + dependencies,
      )
      parameters += convert_definition(
        package: package.name,
        definition,
        top: definition.id,
        scope_: in_scope,
        module: join(parts: module.path.path, separator: "."),
        mut names,
        mut locals,
        mut clashes,
      )
      fields += convert_fields(definition, mut names)
    }
    mut modules.push(
      PackageModule {
        path: module.path,
        module: Module {
          doc: module.module.doc,
          imports: module.module.imports,
          definitions: module.module.definitions,
          names,
          local_names: locals,
          docs: module.module.docs,
          comments: module.module.comments,
        },
      },
    )
  }
  Converted {
    package: Package { name: package.name, modules },
    parameters,
    fields,
    clashes,
  }
}

/// Core's functions whose parameters all stay positional: `min` and `max`,
/// as SPEC.md section 12 writes them, and the functions a range is a call
/// of, which `a..b` gives its two sides in order.
fn positional_in_core() -> List[String] {
  ["min", "max", "range", "range_inclusive"]
}

/// The names of the variables of a top-level definition.
fn local_names_of(
  locals: Dict[NodeKey, String],
  definition: Id,
) -> List[String] {
  mut found: List[String] = []
  for (key, name) in locals {
    if key.definition == definition {
      mut found.push(name)
    }
  }
  found
}

/// Renames the parameters of a definition and of the definitions inside it;
/// the number renamed.
fn convert_definition(
  package: String,
  definition: Definition,
  top: Id,
  scope_: List[String],
  module: String,
  mut names: Dict[Id, String],
  mut locals: Dict[NodeKey, String],
  mut clashes: List[String],
) -> Int {
  name := names.get(definition.id) or ""
  keeps_all := package == "core" && positional_in_core().contains(name)
  match definition.form {
    Function { parameters, .. } => convert_parameters(
      parameters,
      keeps_all,
      top,
      scope_,
      function: module + "." + name,
      mut names,
      mut locals,
      mut clashes,
    ),
    Extern { parameters, .. } => convert_parameters(
      parameters,
      keeps_all,
      top,
      scope_,
      function: module + "." + name,
      mut names,
      mut locals,
      mut clashes,
    ),
    Test { parameters, .. } => convert_parameters(
      parameters,
      keeps_all: false,
      top,
      scope_,
      function: module + "." + name,
      mut names,
      mut locals,
      mut clashes,
    ),
    Law { parameters, .. } => convert_parameters(
      parameters,
      keeps_all: false,
      top,
      scope_,
      function: module + "." + name,
      mut names,
      mut locals,
      mut clashes,
    ),
    Trait { laws, methods, .. } => {
      mut renamed := 0
      for inner in laws + methods {
        renamed += convert_definition(
          package,
          definition: inner,
          top,
          scope_,
          module: module + "." + name,
          mut names,
          mut locals,
          mut clashes,
        )
      }
      renamed
    },
    Impl { methods, .. } => {
      mut renamed := 0
      for inner in methods {
        renamed += convert_definition(
          package,
          definition: inner,
          top,
          scope_,
          module,
          mut names,
          mut locals,
          mut clashes,
        )
      }
      renamed
    },
    Conflict { ours, theirs } => convert_definition(
      package,
      definition: ours,
      top,
      scope_,
      module,
      mut names,
      mut locals,
      mut clashes,
    )
      + convert_definition(
        package,
        definition: theirs,
        top,
        scope_,
        module,
        mut names,
        mut locals,
        mut clashes,
      ),
    _ => 0,
  }
}

/// Renames a function's parameters by the rule of `converted`; the number
/// renamed.
fn convert_parameters(
  parameters: List[Parameter],
  keeps_all: Bool,
  top: Id,
  scope_: List[String],
  function: String,
  mut names: Dict[Id, String],
  mut locals: Dict[NodeKey, String],
  mut clashes: List[String],
) -> Int {
  mut listed: List[Parameter] = []
  for parameter in parameters {
    match parameter.id {
      Some(id) => if (names.get(id) or "") != "self" {
        mut listed.push(parameter)
      },
      None => (),
    }
  }
  mut later_have_defaults := true
  mut position := 0
  for parameter in listed {
    if position > 0 && parameter.default is None {
      later_have_defaults = false
    }
    position += 1
  }
  mut used: List[String] = []
  for parameter in parameters {
    match parameter.id {
      Some(id) => mut used.push(names.get(id) or ""),
      None => (),
    }
  }
  mut renamed := 0
  mut index := 0
  for parameter in listed {
    match parameter.id {
      Some(id) => {
        name := names.get(id) or ""
        positional := keeps_all
          || listed.len() == 1
          || index == 0 && later_have_defaults
        if has_leading_underscore(name) && !positional {
          plain := escaped(without_leading_underscores(name))
          mut chosen := plain
          while used.contains(chosen) || scope_.contains(chosen) {
            chosen += "_"
          }
          if chosen != plain {
            mut clashes.push(function + ": parameter " + name + " -> " + chosen)
          }
          taken := local_names_of(locals, definition: top)
          if taken.contains(chosen) {
            mut fresh := chosen + "_"
            while taken.contains(fresh) || used.contains(fresh) {
              fresh += "_"
            }
            mut clashes.push(function + ": variable " + chosen + " -> " + fresh)
            rename_locals(mut locals, top, from: chosen, to: fresh)
          }
          mut names.insert(key: id, value: chosen)
          mut used.push(chosen)
          renamed += 1
        }
      },
      None => (),
    }
    index += 1
  }
  renamed
}

/// The names a parameter of a definition can't take: every name the module
/// imports, which no variable may take, and the name of each definition the
/// definition's text writes, which the parameter would hide.
fn names_written_in(
  module: Module,
  definition: Definition,
  program: List[Package],
) -> List[String] {
  mut keys: List[Key] = []
  for node in nodes(definition) {
    match node {
      ExpressionNode(written) => match written.form {
        Global { key } => mut keys.push(key),
        Construct { named, .. } => mut keys.push(named),
        Call { target, .. } => match target {
          Static { definition: definition_, written_as } => {
            mut keys.push(definition_)
            match written_as {
              Some(method) => mut keys.push(method),
              None => (),
            }
          },
          _ => (),
        },
        _ => (),
      },
      PatternNode(pattern) => match pattern.form {
        NamedPattern { named, .. } => mut keys.push(named),
        _ => (),
      },
      _ => (),
    }
  }
  mut found: List[String] = []
  for imported in module.imports {
    match imported {
      WholeModule { module: module_, alias } => mut found.push(
        alias or { module_.path.get(module_.path.len() - 1) or module_.package },
      ),
      Names { names, .. } => {
        for entry in names {
          match entry {
            ImportedDefinition { key, alias } => mut found.push(
              alias or key_name(program, key),
            ),
            ImportedModule { name: module_name, alias } => mut found.push(
              alias or module_name,
            ),
          }
        }
      },
    }
  }
  for key in keys {
    mut name := key_name(program, key)
    for imported in module.imports {
      match imported {
        WholeModule { module: module_, alias } => if module_ == key.module {
          mut found.push(
            alias or {
              module_.path.get(module_.path.len() - 1) or module_.package
            },
          )
        },
        Names { names, .. } => {
          for entry in names {
            match entry {
              ImportedDefinition { key: imported_key, alias } => if imported_key
                == key {
                name = alias or name
              },
              ImportedModule { .. } => (),
            }
          }
        },
      }
    }
    mut found.push(name)
  }
  found
}

/// The name of the definition a key names.
fn key_name(program: List[Package], key: Key) -> String {
  for package in program {
    if package.name == key.module.package {
      for module in package.modules {
        if module.path == key.module {
          return module.module.names.get(key.id) or ""
        }
      }
    }
  }
  ""
}

/// Renames every variable of a top-level definition that has a name.
fn rename_locals(mut locals: Dict[NodeKey, String], top: Id, from, to: String) {
  mut found: List[NodeKey] = []
  for (key, name) in locals {
    if key.definition == top && name == from {
      mut found.push(key)
    }
  }
  for key in found {
    mut locals.insert(key, value: to)
  }
}

/// Renames the fields a type definition declares; the number renamed.
fn convert_fields(definition: Definition, mut names: Dict[Id, String]) -> Int {
  match definition.form {
    TypeDefinition { value, .. } => convert_fields_of(
      declared: value,
      mut names,
    ),
    _ => 0,
  }
}

/// Renames the fields of a declared record: the type's value, the record
/// under its refinement, the record of each member its sum declares.
fn convert_fields_of(declared: Expression, mut names: Dict[Id, String]) -> Int {
  match declared.form {
    RecordType { fields, .. } => {
      mut renamed := 0
      for field in fields {
        name := names.get(field.id) or ""
        if has_leading_underscore(name) {
          mut names.insert(
            key: field.id,
            value: escaped(without_leading_underscores(name)),
          )
          renamed += 1
        } else if name == "is_distinct" {
          mut names.insert(key: field.id, value: "distinct_")
          renamed += 1
        }
      }
      renamed
    },
    Refinement { base, .. } => convert_fields_of(declared: base, mut names),
    Named { inner, .. } => convert_fields_of(declared: inner, mut names),
    SumType { members } => {
      mut renamed := 0
      for member in members {
        renamed += convert_fields_of(declared: member, mut names)
      }
      renamed
    },
    _ => 0,
  }
}

fn has_leading_underscore(_name: String) -> Bool {
  _name.byte_len() > 1 && Int(_name.byte_at(0)) == 95
}

/// A name without the `_`s it starts with.
fn without_leading_underscores(_name: String) -> String {
  mut start := 0
  while start < _name.byte_len() && Int(_name.byte_at(start)) == 95 {
    start += 1
  }
  _name.slice(from: start, to: _name.byte_len())
}

/// A name a program can write: after a keyword, a `_`.
fn escaped(_name: String) -> String {
  if is_keyword(_name) || _name == "" {
    _name + "_"
  } else {
    _name
  }
}
