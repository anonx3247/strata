//! Temporary: a package's names converted to the naming rules of 2026-12-01, by changing entries of `names` in its stored modules. A leading `_` stays on a parameter only where it is meant to be positional; no field keeps one. `next rename-parameters` prints the modules back to their files; this module leaves once the sources are converted.

use tree.{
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
}

use program.{Package, PackageModule}

use lex.{is_keyword}

/// How many names a conversion changed, and the parameters whose plain name
/// was taken by a variable of their function.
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
/// is a keyword or a variable of its function has that name already.
///
/// A field a type definition declares loses a leading `_`: `name`, or
/// `name_` when `name` is a keyword. `is_distinct` becomes `distinct_`.
pub fn converted(_package: Package) -> Converted {
  mut modules: List[PackageModule] = []
  mut parameters := 0
  mut fields := 0
  mut clashes: List[String] = []
  for module in _package.modules {
    mut names := module.module.names
    for definition in module.module.definitions {
      taken := local_names_of(module.module, definition.id)
      parameters += convert_definition(
        _package.name,
        definition,
        taken,
        join(module.path.path, "."),
        mut names,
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
          local_names: module.module.local_names,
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
fn local_names_of(_module: Module, _definition: Id) -> List[String] {
  mut found: List[String] = []
  for (key, name) in _module.local_names {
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
  _taken: List[String],
  _module: String,
  mut _names: Dict[Id, String],
  mut _clashes: List[String],
) -> Int {
  name := _names.get(_definition.id) or ""
  keeps_all := _package == "core" && contains(positional_in_core(), name)
  match _definition.form {
    Function { parameters, .. } => convert_parameters(parameters, keeps_all, _taken, _module + "." + name, mut _names, mut _clashes),
    Extern { parameters, .. } => convert_parameters(parameters, keeps_all, _taken, _module + "." + name, mut _names, mut _clashes),
    Test { parameters, .. } => convert_parameters(parameters, false, _taken, _module + "." + name, mut _names, mut _clashes),
    Law { parameters, .. } => convert_parameters(parameters, false, _taken, _module + "." + name, mut _names, mut _clashes),
    Trait { laws, methods, .. } => {
      mut renamed := 0
      for inner in laws + methods {
        renamed += convert_definition(_package, inner, _taken, _module + "." + name, mut _names, mut _clashes)
      }
      renamed
    },
    Impl { methods, .. } => {
      mut renamed := 0
      for inner in methods {
        renamed += convert_definition(_package, inner, _taken, _module, mut _names, mut _clashes)
      }
      renamed
    },
    Conflict { ours, theirs } => convert_definition(_package, ours, _taken, _module, mut _names, mut _clashes)
      + convert_definition(_package, theirs, _taken, _module, mut _names, mut _clashes),
    _ => 0,
  }
}

/// Renames a function's parameters by the rule of `converted`; the number
/// renamed.
fn convert_parameters(
  _parameters: List[Parameter],
  _keeps_all: Bool,
  _taken: List[String],
  _function: String,
  mut _names: Dict[Id, String],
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
          chosen := if contains(_taken, plain) || contains(used, plain) {
            mut _clashes.push(_function + ": " + name + " -> " + plain + "_")
            plain + "_"
          } else {
            plain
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
