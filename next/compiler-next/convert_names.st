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

use number.{nodes}

use walk.{ExpressionNode, PatternNode}

use lex.{is_keyword}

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
pub fn converted(_package: Package, _dependencies: List[Package]) -> Converted {
  mut modules: List[PackageModule] = []
  mut parameters := 0
  mut fields := 0
  mut clashes: List[String] = []
  for module in _package.modules {
    mut names := module.module.names
    mut locals := module.module.local_names
    for definition in module.module.definitions {
      in_scope := names_written_in(
        module.module,
        definition,
        [_package] + _dependencies,
      )
      parameters += convert_definition(
        _package.name,
        definition,
        definition.id,
        in_scope,
        join(module.path.path, "."),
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
    package: Package { name: _package.name, modules },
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
fn local_names_of(_locals: Dict[NodeKey, String], _definition: Id) -> List[String] {
  mut found: List[String] = []
  for (key, name) in _locals {
    if key.definition == _definition {
      mut found.push(name)
    }
  }
  found
}

/// Renames the parameters of a definition and of the definitions inside it;
/// the number renamed.
fn convert_definition(
  _package: String,
  _definition: Definition,
  _top: Id,
  _scope: List[String],
  _module: String,
  mut _names: Dict[Id, String],
  mut _locals: Dict[NodeKey, String],
  mut _clashes: List[String],
) -> Int {
  name := _names.get(_definition.id) or ""
  keeps_all := _package == "core" && contains(positional_in_core(), name)
  match _definition.form {
    Function { parameters, .. } => convert_parameters(parameters, keeps_all, _top, _scope, _module + "." + name, mut _names, mut _locals, mut _clashes),
    Extern { parameters, .. } => convert_parameters(parameters, keeps_all, _top, _scope, _module + "." + name, mut _names, mut _locals, mut _clashes),
    Test { parameters, .. } => convert_parameters(parameters, false, _top, _scope, _module + "." + name, mut _names, mut _locals, mut _clashes),
    Law { parameters, .. } => convert_parameters(parameters, false, _top, _scope, _module + "." + name, mut _names, mut _locals, mut _clashes),
    Trait { laws, methods, .. } => {
      mut renamed := 0
      for inner in laws + methods {
        renamed += convert_definition(_package, inner, _top, _scope, _module + "." + name, mut _names, mut _locals, mut _clashes)
      }
      renamed
    },
    Impl { methods, .. } => {
      mut renamed := 0
      for inner in methods {
        renamed += convert_definition(_package, inner, _top, _scope, _module, mut _names, mut _locals, mut _clashes)
      }
      renamed
    },
    Conflict { ours, theirs } => convert_definition(_package, ours, _top, _scope, _module, mut _names, mut _locals, mut _clashes)
      + convert_definition(_package, theirs, _top, _scope, _module, mut _names, mut _locals, mut _clashes),
    _ => 0,
  }
}

/// Renames a function's parameters by the rule of `converted`; the number
/// renamed.
fn convert_parameters(
  _parameters: List[Parameter],
  _keeps_all: Bool,
  _top: Id,
  _scope: List[String],
  _function: String,
  mut _names: Dict[Id, String],
  mut _locals: Dict[NodeKey, String],
  mut _clashes: List[String],
) -> Int {
  mut listed: List[Parameter] = []
  for parameter in _parameters {
    match parameter.id {
      Some(id) => if (_names.get(id) or "") != "self" {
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
  for parameter in _parameters {
    match parameter.id {
      Some(id) => mut used.push(_names.get(id) or ""),
      None => (),
    }
  }
  mut renamed := 0
  mut index := 0
  for parameter in listed {
    match parameter.id {
      Some(id) => {
        name := _names.get(id) or ""
        positional := _keeps_all || len(listed) == 1 || (index == 0 && later_have_defaults)
        if has_leading_underscore(name) && !positional {
          plain := escaped(without_leading_underscores(name))
          mut chosen := plain
          while contains(used, chosen) || contains(_scope, chosen) {
            chosen = chosen + "_"
          }
          if chosen != plain {
            mut _clashes.push(_function + ": parameter " + name + " -> " + chosen)
          }
          taken := local_names_of(_locals, _top)
          if contains(taken, chosen) {
            mut fresh := chosen + "_"
            while contains(taken, fresh) || contains(used, fresh) {
              fresh = fresh + "_"
            }
            mut _clashes.push(_function + ": variable " + chosen + " -> " + fresh)
            rename_locals(mut _locals, _top, chosen, fresh)
          }
          mut _names.insert(id, chosen)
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
  _module: Module,
  _definition: Definition,
  _program: List[Package],
) -> List[String] {
  mut keys: List[Key] = []
  for node in nodes(_definition) {
    match node {
      ExpressionNode(written) => match written.form {
        Global { key } => mut keys.push(key),
        Construct { named, .. } => mut keys.push(named),
        Call { target, .. } => match target {
          Static { definition, written_as } => {
            mut keys.push(definition)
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
  for imported in _module.imports {
    match imported {
      WholeModule { module, alias } => mut found.push(alias or {
        get(module.path, len(module.path) - 1) or module.package
      }),
      Names { names, .. } => {
        for entry in names {
          match entry {
            ImportedDefinition { key, alias } => mut found.push(alias or { key_name(_program, key) }),
            ImportedModule { name: module_name, alias } => mut found.push(alias or module_name),
          }
        }
      },
    }
  }
  for key in keys {
    mut name := key_name(_program, key)
    for imported in _module.imports {
      match imported {
        WholeModule { module, alias } => if module == key.module {
          mut found.push(alias or {
            get(module.path, len(module.path) - 1) or module.package
          })
        },
        Names { names, .. } => {
          for entry in names {
            match entry {
              ImportedDefinition { key: imported_key, alias } => if imported_key == key {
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
fn key_name(_program: List[Package], _key: Key) -> String {
  for package in _program {
    if package.name == _key.module.package {
      for module in package.modules {
        if module.path == _key.module {
          return module.module.names.get(_key.id) or ""
        }
      }
    }
  }
  ""
}

/// Renames every variable of a top-level definition that has a name.
fn rename_locals(
  mut _locals: Dict[NodeKey, String],
  _top: Id,
  _from: String,
  _to: String,
) {
  mut found: List[NodeKey] = []
  for (key, name) in _locals {
    if key.definition == _top && name == _from {
      mut found.push(key)
    }
  }
  for key in found {
    mut _locals.insert(key, _to)
  }
}

/// Renames the fields a type definition declares; the number renamed.
fn convert_fields(_definition: Definition, mut _names: Dict[Id, String]) -> Int {
  match _definition.form {
    TypeDefinition { value, .. } => convert_fields_of(value, mut _names),
    _ => 0,
  }
}

/// Renames the fields of a declared record: the type's value, the record
/// under its refinement, the record of each member its sum declares.
fn convert_fields_of(_declared: Expression, mut _names: Dict[Id, String]) -> Int {
  match _declared.form {
    RecordType { fields, .. } => {
      mut renamed := 0
      for field in fields {
        name := _names.get(field.id) or ""
        if has_leading_underscore(name) {
          mut _names.insert(field.id, escaped(without_leading_underscores(name)))
          renamed += 1
        } else if name == "is_distinct" {
          mut _names.insert(field.id, "distinct_")
          renamed += 1
        }
      }
      renamed
    },
    Refinement { base, .. } => convert_fields_of(base, mut _names),
    Named { inner, .. } => convert_fields_of(inner, mut _names),
    SumType { members } => {
      mut renamed := 0
      for member in members {
        renamed += convert_fields_of(member, mut _names)
      }
      renamed
    },
    _ => 0,
  }
}

fn has_leading_underscore(_name: String) -> Bool {
  byte_len(_name) > 1 && Int(byte_at(_name, 0)) == 95
}

/// A name without the `_`s it starts with.
fn without_leading_underscores(_name: String) -> String {
  mut start := 0
  while start < byte_len(_name) && Int(byte_at(_name, start)) == 95 {
    start += 1
  }
  slice(_name, start, byte_len(_name))
}

/// A name a program can write: after a keyword, a `_`.
fn escaped(_name: String) -> String {
  if is_keyword(_name) || _name == "" {
    _name + "_"
  } else {
    _name
  }
}
