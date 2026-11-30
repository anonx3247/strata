//! Types as lowering reads them: a type with its parameters put in, a type's text in a function's name, the fields of a record's block, the tags a type's values hold, and the type arguments a call gives.

use tree.{
  Module, ModulePath, Key, Id, Definition, Expression, Parameter, Field,
  TypeDefinition,
  Local, Global, TypeApplication, TupleType, FunctionType, Refinement, RecordType, SumType, Named, Atom, Hole,
}
use lower_index.{Index, Entry, TypeEntry, MemberEntry, AtomEntry, key_text, module_text, entry_of, head_key}
use lower_layout.{type_definition_parameters}

/// A type without the refinements around it.
pub fn unrefined(_type: Expression) -> Expression {
  match _type.form {
    Refinement { base, .. } => unrefined(base),
    _ => _type,
  }
}

/// The type of what lowering could not find the type of.
pub fn unknown_type() -> Expression {
  Expression { _type: None, form: Hole { choices: [] } }
}

fn substituted_all(_bindings: Dict[Int, Expression], _types: List[Expression]) -> List[Expression] {
  mut changed: List[Expression] = []
  for item in _types {
    mut changed.push(substituted(_bindings, item))
  }
  changed
}

/// `type` with each type parameter replaced by what `bindings` gives its node, and each refinement by its base.
pub fn substituted(_bindings: Dict[Int, Expression], _type: Expression) -> Expression {
  match _type.form {
    Local { binder } => _bindings.get(binder) or unknown_type(),
    TypeApplication { generic, arguments } => Expression { _type: _type._type, form: TypeApplication { generic, arguments: substituted_all(_bindings, arguments) } },
    TupleType { elements } => Expression { _type: _type._type, form: TupleType { elements: substituted_all(_bindings, elements) } },
    SumType { members } => Expression { _type: _type._type, form: SumType { members: substituted_all(_bindings, members) } },
    FunctionType { parameters, result } => {
      mut changed: List[Parameter] = []
      for parameter in parameters {
        mut changed.push(Parameter { id: parameter.id, _type: substituted(_bindings, parameter._type), mode: parameter.mode, default: parameter.default })
      }
      Expression { _type: _type._type, form: FunctionType { parameters: changed, result: substituted(_bindings, result) } }
    },
    RecordType { fields, open } => {
      mut changed: List[Field] = []
      for field in fields {
        mut changed.push(Field { id: field.id, public: field.public, _type: substituted(_bindings, field._type), default: field.default })
      }
      Expression { _type: _type._type, form: RecordType { fields: changed, open } }
    },
    Refinement { base, .. } => substituted(_bindings, base),
    _ => _type,
  }
}

fn joined_keys(_types: List[Expression]) -> String {
  mut parts: List[String] = []
  for item in _types {
    mut parts.push(type_key(item))
  }
  join(parts, ",")
}

/// A type as text, the same for the same type: part of the name of a function compiled for it.
pub fn type_key(_type: Expression) -> String {
  match _type.form {
    Global { key } => key_text(key),
    TypeApplication { generic, arguments } => type_key(generic) + "<" + joined_keys(arguments) + ">",
    TupleType { elements } => "(" + joined_keys(elements) + ")",
    SumType { members } => "sum(" + joined_keys(members) + ")",
    FunctionType { parameters, result } => {
      mut taken: List[Expression] = []
      for parameter in parameters {
        mut taken.push(parameter._type)
      }
      "fn(" + joined_keys(taken) + ")" + type_key(result)
    },
    RecordType { fields, .. } => {
      mut parts: List[String] = []
      for field in fields {
        mut parts.push(f"{field.id}=" + type_key(field._type))
      }
      "record(" + join(parts, ",") + ")"
    },
    Refinement { base, .. } => type_key(base),
    Local { binder } => f"parameter{binder}",
    _ => "unknown",
  }
}

/// The arguments a type gives its generic: `[s64]` for `List[s64]`.
pub fn type_arguments(_type: Expression) -> List[Expression] {
  match _type.form {
    TypeApplication { arguments, .. } => arguments,
    Refinement { base, .. } => type_arguments(base),
    _ => [],
  }
}

/// What `bindings` of a definition's type parameters a type's arguments give.
fn bindings_of(_nodes: List[Int], _arguments: List[Expression]) -> Dict[Int, Expression] {
  mut bindings: Dict[Int, Expression] = Dict {}
  mut position := 0
  for node in _nodes {
    match _arguments.get(position) {
      Some(argument) => {
        mut bindings.insert(node, argument)
      },
      None => {},
    }
    position += 1
  }
  bindings
}

/// A field of a record's block: the word after the block's first holds the first field.
pub type RecordField = { pub id: Id, pub name: String, pub declared: Expression }

fn fields_of(_names: Dict[Id, String], _bindings: Dict[Int, Expression], _fields: List[Field]) -> List[RecordField] {
  mut found: List[RecordField] = []
  for field in _fields {
    mut found.push(RecordField { id: field.id, name: _names.get(field.id) or "", declared: substituted(_bindings, field._type) })
  }
  found
}

/// `fields` in the order of their names.
fn by_name(_fields: List[RecordField]) -> List[RecordField] {
  mut sorted: List[RecordField] = []
  for field in _fields {
    mut placed: List[RecordField] = []
    mut inserted := false
    for other in sorted {
      if !inserted && field.name.compare(other.name) < 0 {
        mut placed.push(field)
        inserted = true
      }
      mut placed.push(other)
    }
    if !inserted {
      mut placed.push(field)
    }
    sorted = placed
  }
  sorted
}

fn names_of(_index: Index, _module: ModulePath) -> Dict[Id, String] {
  match _index.modules.get(module_text(_module)) {
    Some(found) => found.names,
    None => Dict {},
  }
}

/// The fields of the record a type's values are, in the order their block holds them. A sum gives the fields of its first record member, where its shared fields sit as in every member. `source` is the module the type is read in, which names a structural record's fields.
pub fn record_fields(_index: Index, _source: Module, _type: Expression) -> List[RecordField]? {
  match _type.form {
    Refinement { base, .. } => record_fields(_index, _source, base),
    RecordType { fields, .. } => Some(by_name(fields_of(_source.names, Dict {}, fields))),
    _ => match head_key(_type) {
      Some(key) => match entry_of(_index, key) {
        Some(entry) => match entry {
          TypeEntry { module, definition, .. } => match definition.form {
            TypeDefinition { value, .. } => {
              bindings := bindings_of(type_definition_parameters(definition), type_arguments(_type))
              names := names_of(_index, module)
              match unrefined(value).form {
                RecordType { fields, .. } => Some(fields_of(names, bindings, fields)),
                SumType { members } => {
                  for member in members {
                    match member.form {
                      Named { inner, .. } => match inner.form {
                        RecordType { fields, .. } => {
                          return Some(fields_of(names, bindings, fields))
                        },
                        _ => {},
                      },
                      _ => {},
                    }
                  }
                  None
                },
                _ => None,
              }
            },
            _ => None,
          },
          MemberEntry { module, owner, inner, .. } => match inner.form {
            RecordType { fields, .. } => Some(fields_of(names_of(_index, module), bindings_of(type_definition_parameters(owner), type_arguments(_type)), fields)),
            _ => None,
          },
          _ => None,
        },
        None => None,
      },
      None => None,
    },
  }
}

/// The word of a record's block that holds the field `field`, counted from the block's first word.
pub fn field_offset(_index: Index, _source: Module, _type: Expression, _field: Key) -> Int? {
  fields := record_fields(_index, _source, _type)?
  mut position := 1
  for field in fields {
    if field.id == _field.id {
      return Some(position)
    }
    position += 1
  }
  None
}

/// What a member's or a type's values hold after their tag, with the type's own arguments put in: the type a wrapper wraps, a tuple's elements, a record's fields.
pub fn payload_type(_index: Index, _type: Expression, _key: Key) -> Expression? {
  match entry_of(_index, _key) {
    Some(entry) => match entry {
      MemberEntry { owner, inner, .. } => Some(substituted(bindings_of(type_definition_parameters(owner), type_arguments(_type)), inner)),
      TypeEntry { definition, .. } => match definition.form {
        TypeDefinition { value, .. } => Some(substituted(bindings_of(type_definition_parameters(definition), type_arguments(_type)), value)),
        _ => None,
      },
      _ => None,
    },
    None => None,
  }
}

/// The tags the values of a type hold: a member's or an atom's own, a record's, or those of each member of a sum. None for a type whose values hold no tag.
pub fn tags_of(_index: Index, _type: Expression) -> List[Int] {
  match _type.form {
    Refinement { base, .. } => tags_of(_index, base),
    SumType { members } => {
      mut tags: List[Int] = []
      for member in members {
        tags = tags + tags_of(_index, member)
      }
      tags
    },
    _ => match head_key(_type) {
      Some(key) => match entry_of(_index, key) {
        Some(entry) => match entry {
          MemberEntry { tag, .. } => [tag],
          AtomEntry { tag } => [tag],
          TypeEntry { module, definition, tag } => match definition.form {
            TypeDefinition { is_distinct, value, .. } => {
              if is_distinct {
                return [tag]
              }
              match value.form {
                RecordType { .. } => [tag],
                TupleType { .. } => [tag],
                Refinement { base, .. } => match base.form {
                  RecordType { .. } => [tag],
                  TupleType { .. } => [tag],
                  _ => tags_of(_index, base),
                },
                SumType { members } => {
                  mut tags: List[Int] = []
                  for member in members {
                    match member.form {
                      Named { id, .. } => {
                        tags = tags + tags_of(_index, Expression { _type: None, form: Global { key: Key { module, id } } })
                      },
                      Atom { id } => {
                        tags = tags + tags_of(_index, Expression { _type: None, form: Global { key: Key { module, id } } })
                      },
                      _ => {
                        tags = tags + tags_of(_index, member)
                      },
                    }
                  }
                  tags
                },
                _ => [],
              }
            },
            _ => [],
          },
          _ => [],
        },
        None => [],
      },
      None => [],
    },
  }
}

/// Adds to `found` what the type parameters `nodes` of a callee must be for its `declared` type to take a value of the type `actual`.
pub fn bind_type_parameters(_nodes: List[Int], _declared: Expression, _actual: Expression, mut _found: Dict[Int, Expression]) {
  match _declared.form {
    Local { binder } => {
      if _nodes.contains(binder) && !_found.contains(binder) && !(_actual.form is Hole) {
        mut _found.insert(binder, _actual)
      }
    },
    Refinement { base, .. } => bind_type_parameters(_nodes, base, _actual, mut _found),
    TypeApplication { generic, arguments } => match _actual.form {
      TypeApplication { generic: given, arguments: given_arguments } => {
        if type_key(generic) == type_key(given) {
          mut position := 0
          for argument in arguments {
            match given_arguments.get(position) {
              Some(other) => bind_type_parameters(_nodes, argument, other, mut _found),
              None => {},
            }
            position += 1
          }
        }
      },
      Refinement { base, .. } => bind_type_parameters(_nodes, _declared, base, mut _found),
      _ => {},
    },
    TupleType { elements } => match _actual.form {
      TupleType { elements: given } => {
        mut position := 0
        for element in elements {
          match given.get(position) {
            Some(other) => bind_type_parameters(_nodes, element, other, mut _found),
            None => {},
          }
          position += 1
        }
      },
      _ => {},
    },
    FunctionType { parameters, result } => match _actual.form {
      FunctionType { parameters: given, result: given_result } => {
        mut position := 0
        for parameter in parameters {
          match given.get(position) {
            Some(other) => bind_type_parameters(_nodes, parameter._type, other._type, mut _found),
            None => {},
          }
          position += 1
        }
        bind_type_parameters(_nodes, result, given_result, mut _found)
      },
      _ => {},
    },
    _ => {},
  }
}

/// A type with the names of refinements at its top replaced by what they refine: `Int` for `Natural`, `List[T]` for a `NonEmpty[T]`. A record or a tuple declared with a `where` is a type of its own and stays.
pub fn without_names(_index: Index, _type: Expression) -> Expression {
  plain := unrefined(_type)
  match head_key(plain) {
    Some(key) => match entry_of(_index, key) {
      Some(entry) => match entry {
        TypeEntry { definition, .. } => match definition.form {
          TypeDefinition { is_distinct, value, .. } => {
            if is_distinct || !(value.form is Refinement) {
              return plain
            }
            base := unrefined(value)
            match base.form {
              RecordType { .. } => plain,
              TupleType { .. } => plain,
              SumType { .. } => plain,
              _ => without_names(_index, substituted(bindings_of(type_definition_parameters(definition), type_arguments(plain)), base)),
            }
          },
          _ => plain,
        },
        _ => plain,
      },
      None => plain,
    },
    None => plain,
  }
}
