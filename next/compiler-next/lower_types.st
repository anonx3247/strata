//! Types as lowering reads them: a type with its parameters put in, a type's text in a function's name, the fields of a record's block, the tags a type's values hold, and the type arguments a call gives.

use tree.{
  Module,
  ModulePath,
  Key,
  Id,
  Expression,
  Parameter,
  Field,
  TypeDefinition,
  Local,
  Global,
  TypeApplication,
  TupleType,
  FunctionType,
  Refinement,
  RecordType,
  SumType,
  Named,
  Atom,
  Hole,
}
use lower_index.{
  Index,
  TypeEntry,
  MemberEntry,
  AtomEntry,
  key_text,
  module_text,
  entry_of,
  head_key,
}
use lower_layout.type_definition_parameters

/// A type without the refinements around it.
pub fn unrefined(_type: Expression) -> Expression {
  match _type.form {
    Refinement { base, .. } => unrefined(base),
    _ => _type,
  }
}

/// The type of what lowering could not find the type of.
pub fn unknown_type() -> Expression {
  Expression { type_: None, form: Hole { choices: [] } }
}

fn substituted_all(
  bindings: Dict[Int, Expression],
  types: List[Expression],
) -> List[Expression] {
  mut changed: List[Expression] = []
  for item in types {
    mut changed.push(substituted(bindings, type_: item))
  }
  changed
}

/// `type` with each type parameter replaced by what `bindings` gives its node, and each refinement by its base.
pub fn substituted(
  bindings: Dict[Int, Expression],
  type_: Expression,
) -> Expression {
  match type_.form {
    Local { binder } => bindings.get(binder) or unknown_type(),
    TypeApplication { generic, arguments } => Expression {
      type_: type_.type_,
      form: TypeApplication {
        generic,
        arguments: substituted_all(bindings, types: arguments),
      },
    },
    TupleType { elements } => Expression {
      type_: type_.type_,
      form: TupleType { elements: substituted_all(bindings, types: elements) },
    },
    SumType { members } => Expression {
      type_: type_.type_,
      form: SumType { members: substituted_all(bindings, types: members) },
    },
    FunctionType { parameters, result } => {
      mut changed: List[Parameter] = []
      for parameter in parameters {
        mut changed.push(
          Parameter {
            id: parameter.id,
            type_: substituted(bindings, type_: parameter.type_),
            mode: parameter.mode,
            default: parameter.default,
          },
        )
      }
      Expression {
        type_: type_.type_,
        form: FunctionType {
          parameters: changed,
          result: substituted(bindings, type_: result),
        },
      }
    },
    RecordType { fields, open } => {
      mut changed: List[Field] = []
      for field in fields {
        mut changed.push(
          Field {
            id: field.id,
            public: field.public,
            type_: substituted(bindings, type_: field.type_),
            default: field.default,
          },
        )
      }
      Expression {
        type_: type_.type_,
        form: RecordType { fields: changed, open },
      }
    },
    Refinement { base, .. } => substituted(bindings, type_: base),
    _ => type_,
  }
}

fn joined_keys(_types: List[Expression]) -> String {
  mut parts: List[String] = []
  for item in _types {
    mut parts.push(type_key(item))
  }
  join(parts, separator: ",")
}

/// A type as text, the same for the same type: part of the name of a function compiled for it.
pub fn type_key(_type: Expression) -> String {
  match _type.form {
    Global { key } => key_text(key),
    TypeApplication { generic, arguments } => type_key(generic)
      + "<"
      + joined_keys(arguments)
      + ">",
    TupleType { elements } => "(" + joined_keys(elements) + ")",
    SumType { members } => "sum(" + joined_keys(members) + ")",
    FunctionType { parameters, result } => {
      mut taken: List[Expression] = []
      for parameter in parameters {
        mut taken.push(parameter.type_)
      }
      "fn(" + joined_keys(taken) + ")" + type_key(result)
    },
    RecordType { fields, .. } => {
      mut parts: List[String] = []
      for field in fields {
        mut parts.push(f"{field.id}=" + type_key(field.type_))
      }
      "record(" + join(parts, separator: ",") + ")"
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
fn bindings_of(
  nodes: List[Int],
  arguments: List[Expression],
) -> Dict[Int, Expression] {
  mut bindings: Dict[Int, Expression] = Dict {}
  mut position := 0
  for node in nodes {
    match arguments.get(position) {
      Some(argument) => {
        mut bindings.insert(key: node, value: argument)
      },
      None => {},
    }
    position += 1
  }
  bindings
}

/// A field of a record's block: the word after the block's first holds the first field.
pub type RecordField = {
  pub id: Id,
  pub name: String,
  pub declared: Expression,
}

fn fields_of(
  names: Dict[Id, String],
  bindings: Dict[Int, Expression],
  fields: List[Field],
) -> List[RecordField] {
  mut found: List[RecordField] = []
  for field in fields {
    mut found.push(
      RecordField {
        id: field.id,
        name: names.get(field.id) or "",
        declared: substituted(bindings, type_: field.type_),
      },
    )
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

fn names_of(index: Index, module: ModulePath) -> Dict[Id, String] {
  match index.modules.get(module_text(module)) {
    Some(found) => found.names,
    None => Dict {},
  }
}

/// The fields of the record a type's values are, in the order their block holds them. A sum gives the fields of its first record member, where its shared fields sit as in every member. `source` is the module the type is read in, which names a structural record's fields.
pub fn record_fields(
  index: Index,
  source: Module,
  type_: Expression,
) -> Option[List[RecordField]] {
  match type_.form {
    Refinement { base, .. } => record_fields(index, source, type_: base),
    RecordType { fields, .. } => by_name(
      fields_of(names: source.names, bindings: Dict {}, fields),
    ),
    _ => match head_key(type_) {
      Some(key) => match entry_of(index, key) {
        Some(entry) => match entry {
          TypeEntry { module, definition, .. } => match definition.form {
            TypeDefinition { value, .. } => {
              bindings := bindings_of(
                nodes: type_definition_parameters(definition),
                arguments: type_arguments(type_),
              )
              names := names_of(index, module)
              match unrefined(value).form {
                RecordType { fields, .. } => fields_of(names, bindings, fields),
                SumType { members } => {
                  for member in members {
                    match member.form {
                      Named { inner, .. } => match inner.form {
                        RecordType { fields, .. } => {
                          return fields_of(names, bindings, fields)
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
            RecordType { fields, .. } => fields_of(
              names: names_of(index, module),
              bindings: bindings_of(
                nodes: type_definition_parameters(owner),
                arguments: type_arguments(type_),
              ),
              fields,
            ),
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
pub fn field_offset(
  index: Index,
  source: Module,
  type_: Expression,
  field: Key,
) -> Option[Int] {
  fields := record_fields(index, source, type_)?
  mut position := 1
  for field_ in fields {
    if field_.id == field.id {
      return position
    }
    position += 1
  }
  None
}

/// What a member's or a type's values hold after their tag, with the type's own arguments put in: the type a wrapper wraps, a tuple's elements, a record's fields.
pub fn payload_type(
  index: Index,
  type_: Expression,
  key: Key,
) -> Option[Expression] {
  match entry_of(index, key) {
    Some(entry) => match entry {
      MemberEntry { owner, inner, .. } => substituted(
        bindings: bindings_of(
          nodes: type_definition_parameters(owner),
          arguments: type_arguments(type_),
        ),
        type_: inner,
      ),
      TypeEntry { definition, .. } => match definition.form {
        TypeDefinition { value, .. } => substituted(
          bindings: bindings_of(
            nodes: type_definition_parameters(definition),
            arguments: type_arguments(type_),
          ),
          type_: value,
        ),
        _ => None,
      },
      _ => None,
    },
    None => None,
  }
}

/// The tags the values of a type hold: a member's or an atom's own, a record's, or those of each member of a sum. None for a type whose values hold no tag.
pub fn tags_of(index: Index, type_: Expression) -> List[Int] {
  match type_.form {
    Refinement { base, .. } => tags_of(index, type_: base),
    SumType { members } => {
      mut tags: List[Int] = []
      for member in members {
        tags += tags_of(index, type_: member)
      }
      tags
    },
    _ => match head_key(type_) {
      Some(key) => match entry_of(index, key) {
        Some(entry) => match entry {
          MemberEntry { tag, .. } => [tag],
          AtomEntry { tag } => [tag],
          TypeEntry { module, definition, tag } => match definition.form {
            TypeDefinition { distinct_: is_distinct, value, .. } => {
              if is_distinct {
                return [tag]
              }
              match value.form {
                RecordType { .. } => [tag],
                TupleType { .. } => [tag],
                Refinement { base, .. } => match base.form {
                  RecordType { .. } => [tag],
                  TupleType { .. } => [tag],
                  _ => tags_of(index, type_: base),
                },
                SumType { members } => {
                  mut tags: List[Int] = []
                  for member in members {
                    match member.form {
                      Named { id, .. } => {
                        tags += tags_of(
                          index,
                          type_: Expression {
                            type_: None,
                            form: Global { key: Key { module, id } },
                          },
                        )
                      },
                      Atom { id } => {
                        tags += tags_of(
                          index,
                          type_: Expression {
                            type_: None,
                            form: Global { key: Key { module, id } },
                          },
                        )
                      },
                      _ => {
                        tags += tags_of(index, type_: member)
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
pub fn bind_type_parameters(
  nodes: List[Int],
  declared, actual: Expression,
  mut found: Dict[Int, Expression],
) {
  match declared.form {
    Local { binder } => {
      if nodes.contains(binder)
        && !found.contains(binder)
        && !(actual.form is Hole) {
        mut found.insert(key: binder, value: actual)
      }
    },
    Refinement { base, .. } => bind_type_parameters(
      nodes,
      declared: base,
      actual,
      mut found,
    ),
    TypeApplication { generic, arguments } => match actual.form {
      TypeApplication { generic: given, arguments: given_arguments } => {
        if type_key(generic) == type_key(given) {
          mut position := 0
          for argument in arguments {
            match given_arguments.get(position) {
              Some(other) => bind_type_parameters(
                nodes,
                declared: argument,
                actual: other,
                mut found,
              ),
              None => {},
            }
            position += 1
          }
        }
      },
      Refinement { base, .. } => bind_type_parameters(
        nodes,
        declared,
        actual: base,
        mut found,
      ),
      _ => {},
    },
    TupleType { elements } => match actual.form {
      TupleType { elements: given } => {
        mut position := 0
        for element in elements {
          match given.get(position) {
            Some(other) => bind_type_parameters(
              nodes,
              declared: element,
              actual: other,
              mut found,
            ),
            None => {},
          }
          position += 1
        }
      },
      _ => {},
    },
    FunctionType { parameters, result } => match actual.form {
      FunctionType { parameters: given, result: given_result } => {
        mut position := 0
        for parameter in parameters {
          match given.get(position) {
            Some(other) => bind_type_parameters(
              nodes,
              declared: parameter.type_,
              actual: other.type_,
              mut found,
            ),
            None => {},
          }
          position += 1
        }
        bind_type_parameters(
          nodes,
          declared: result,
          actual: given_result,
          mut found,
        )
      },
      _ => {},
    },
    _ => {},
  }
}

/// A type with the names of refinements at its top replaced by what they refine: `Int` for `Natural`, `List[T]` for a `NonEmpty[T]`. A record or a tuple declared with a `where` is a type of its own and stays.
pub fn without_names(index: Index, type_: Expression) -> Expression {
  plain := unrefined(type_)
  match head_key(plain) {
    Some(key) => match entry_of(index, key) {
      Some(entry) => match entry {
        TypeEntry { definition, .. } => match definition.form {
          TypeDefinition { distinct_: is_distinct, value, .. } => {
            if is_distinct || !(value.form is Refinement) {
              return plain
            }
            base := unrefined(value)
            match base.form {
              RecordType { .. } => plain,
              TupleType { .. } => plain,
              SumType { .. } => plain,
              _ => without_names(
                index,
                type_: substituted(
                  bindings: bindings_of(
                    nodes: type_definition_parameters(definition),
                    arguments: type_arguments(plain),
                  ),
                  type_: base,
                ),
              ),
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
