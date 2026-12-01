//! What the logic means for each type (SPEC.md 8.3): the sort of a stored type, with a datatype declared for each record, sum and tuple it reaches. Machine integers and `Int` are integers (a machine type's range is a fact), `Bool` is Boolean, a `List` is a sequence, a `String` the sequence of its bytes; what the logic does not read is a sort of its own.

use tree.{Key, Definition, Expression, TypeDefinition, Global, TypeApplication, TupleType, RecordType, SumType, Named, Atom, Hole}

use lower_index.{Index, TypeEntry, MemberEntry, AtomEntry, entry_of, key_text, core_key, name_of, head_key}

use lower_types.{unrefined, substituted, type_key, type_arguments}

use lower_layout.{type_definition_parameters}

use lower_numbers.{IntegerKind, integer_kind}

use smt_terms.{
  Terms, Sort, IntegerSort, BooleanSort, SequenceSort, DatatypeSort, UninterpretedSort,
  DatatypeDeclaration, ConstructorDeclaration, FieldDeclaration,
  declare_datatype, datatype_named, is_symbol_text,
}

/// Core's keys the logic gives a meaning of its own, found once.
pub type LogicKeys = {
  pub bool: Option[Key],
  pub true_atom: Option[Key],
  pub false_atom: Option[Key],
  pub int: Option[Key],
  pub string: Option[Key],
  pub list: Option[Key],
  pub list_len: Option[Key],
  pub list_item: Option[Key],
  pub list_push: Option[Key],
  pub byte_len: Option[Key],
  pub panic: Option[Key],
  pub eq_trait: Option[Key],
  pub index_trait: Option[Key],
}

/// What the encoder of types works on: the program's index, core's keys, and the terms, where it declares datatypes.
pub type Logic = {
  pub index: Index,
  pub keys: LogicKeys,
  pub terms: Terms,
  pub range_name: String,
  pub range_inclusive_name: String,
  /// The type definitions whose shape or refinement a sort was made from, by key text.
  pub touched: Dict[String, Key],
}

/// The start of the name of each datatype made from core's generic type of a name: its key and the bracket that opens its arguments. A text no name starts with when core has no such type.
pub fn generic_name_start(_index: Index, _module: String, _name: String) -> String {
  match core_key(_index, _module, _name) {
    Some(key) => type_key(Expression { _type: None, form: Global { key } }) + "<",
    None => "no such type",
  }
}

/// The keys, read from a program's index.
pub fn find_logic_keys(_index: Index) -> LogicKeys {
  LogicKeys {
    bool: core_key(_index, "types", "Bool"),
    true_atom: core_key(_index, "types", "True"),
    false_atom: core_key(_index, "types", "False"),
    int: core_key(_index, "numbers", "Int"),
    string: core_key(_index, "text", "String"),
    list: core_key(_index, "collections", "List"),
    list_len: core_key(_index, "collections", "List.len"),
    list_item: core_key(_index, "collections", "List.item"),
    list_push: core_key(_index, "collections", "List.push"),
    byte_len: core_key(_index, "text", "String.byte_len"),
    panic: core_key(_index, "errors", "panic"),
    eq_trait: core_key(_index, "ops", "Eq"),
    index_trait: core_key(_index, "ops", "Index"),
  }
}

/// The machine integer type a key names, when it names one.
pub fn machine_integer(_index: Index, _key: Key) -> Option[IntegerKind] {
  if _key.module.package != "core" {
    return None
  }
  integer_kind(name_of(_index, _key))
}

/// The least and the greatest value of a machine integer type.
pub fn integer_range(_kind: IntegerKind) -> (Int, Int) {
  mut size := 1
  for bit in 0.._kind.width {
    size = size * 2
  }
  if _kind.signed == 1 {
    (0 - size / 2, size / 2 - 1)
  } else {
    (0, size - 1)
  }
}

/// The name of the constructor a record or a tuple has.
pub fn whole_constructor() -> String {
  "of"
}

/// The constructor of a sum's member: a declared member's id, or the key of a type declared elsewhere.
pub fn member_constructor(_member: Expression) -> String {
  match _member.form {
    Named { id, .. } => f"{id}",
    Atom { id } => f"{id}",
    _ => "is " + type_key(_member),
  }
}

/// The fields of a constructor over a payload: a record's by their ids, a tuple's by their places, any other type as one field `0`.
fn payload_fields(mut _logic: Logic, _payload: Expression) -> List[FieldDeclaration] {
  mut fields: List[FieldDeclaration] = []
  match _payload.form {
    RecordType { fields: declared, .. } => {
      for field in declared {
        mut fields.push(FieldDeclaration { name: f"{field.id}", sort: sort_of(mut _logic, field._type) })
      }
    },
    TupleType { elements } => {
      mut place := 0
      for element in elements {
        mut fields.push(FieldDeclaration { name: f"{place}", sort: sort_of(mut _logic, element) })
        place += 1
      }
    },
    _ => mut fields.push(FieldDeclaration { name: "0", sort: sort_of(mut _logic, _payload) }),
  }
  fields
}

/// Declares the datatype of a record, a sum or a tuple under `name`, unless it is declared. Its fields' sorts are declared after its name is taken, so a type that holds itself ends.
fn declare_shape(mut _logic: Logic, _name: String, _shape: Expression) -> Sort {
  if !is_symbol_text(_name) {
    return UninterpretedSort { name: "unreadable type" }
  }
  if datatype_named(_logic.terms, _name) is Some(_) {
    return DatatypeSort { name: _name }
  }
  _ := declare_datatype(mut _logic.terms, DatatypeDeclaration { name: _name, constructors: [ConstructorDeclaration { name: "pending", fields: [] }] })
  mut constructors: List[ConstructorDeclaration] = []
  match _shape.form {
    SumType { members } => {
      for member in members {
        fields := match member.form {
          Named { inner, .. } => payload_fields(mut _logic, inner),
          Atom { .. } => [],
          _ => [FieldDeclaration { name: "0", sort: sort_of(mut _logic, member) }],
        }
        mut constructors.push(ConstructorDeclaration { name: member_constructor(member), fields })
      }
    },
    _ => mut constructors.push(ConstructorDeclaration { name: whole_constructor(), fields: payload_fields(mut _logic, _shape) }),
  }
  mut declared: List[DatatypeDeclaration] = []
  for datatype in _logic.terms.datatypes {
    if datatype.name == _name {
      mut declared.push(DatatypeDeclaration { name: _name, constructors })
    } else {
      mut declared.push(datatype)
    }
  }
  mut _logic.terms.datatypes = declared
  DatatypeSort { name: _name }
}

/// The sort of the values of a type named by a key, with its type arguments.
fn named_sort(mut _logic: Logic, _key: Key, _arguments: List[Expression], _whole: Expression) -> Sort {
  if Some(_key) == _logic.keys.bool {
    return BooleanSort
  }
  if Some(_key) == _logic.keys.int || machine_integer(_logic.index, _key) is Some(_) {
    return IntegerSort
  }
  if Some(_key) == _logic.keys.string {
    return SequenceSort { element: IntegerSort }
  }
  if Some(_key) == _logic.keys.list {
    return match _arguments.first() {
      Some(element) => SequenceSort { element: sort_of(mut _logic, element) },
      None => UninterpretedSort { name: "type " + type_key(_whole) },
    }
  }
  match entry_of(_logic.index, _key) {
    Some(TypeEntry { definition, .. }) => match definition.form {
      TypeDefinition { value, .. } => {
        mut _logic.touched.insert(key_text(_key), _key)
        mut bindings: Dict[Int, Expression] = Dict {}
        mut place := 0
        for parameter in type_definition_parameters(definition) {
          match _arguments.get(place) {
            Some(argument) => mut bindings.insert(parameter, argument),
            None => (),
          }
          place += 1
        }
        match value.form {
          Hole { .. } => UninterpretedSort { name: "type " + type_key(_whole) },
          RecordType { .. } => declare_shape(mut _logic, type_key(_whole), substituted(bindings, value)),
          SumType { .. } => declare_shape(mut _logic, type_key(_whole), substituted(bindings, value)),
          TupleType { .. } => declare_shape(mut _logic, type_key(_whole), substituted(bindings, value)),
          _ => sort_of(mut _logic, substituted(bindings, value)),
        }
      },
      _ => UninterpretedSort { name: "type " + type_key(_whole) },
    },
    Some(MemberEntry { module, owner, .. }) => {
      sum := Expression { _type: None, form: Global { key: Key { module, id: owner.id } } }
      if _arguments.len() == 0 {
        sort_of(mut _logic, sum)
      } else {
        sort_of(mut _logic, Expression { _type: None, form: TypeApplication { generic: sum, arguments: _arguments } })
      }
    },
    _ => UninterpretedSort { name: "type " + type_key(_whole) },
  }
}

/// The sort of the values of a stored type.
pub fn sort_of(mut _logic: Logic, _type: Expression) -> Sort {
  plain := unrefined(_type)
  found := match plain.form {
    Global { key } => named_sort(mut _logic, key, [], plain),
    TypeApplication { .. } => match head_key(plain) {
      Some(key) => named_sort(mut _logic, key, type_arguments(plain), plain),
      None => UninterpretedSort { name: "type " + type_key(plain) },
    },
    TupleType { elements } => if elements.len() == 0 {
      BooleanSort
    } else {
      declare_shape(mut _logic, type_key(plain), plain)
    },
    RecordType { .. } => declare_shape(mut _logic, type_key(plain), plain),
    SumType { .. } => declare_shape(mut _logic, type_key(plain), plain),
    _ => UninterpretedSort { name: "type " + type_key(plain) },
  }
  match found {
    UninterpretedSort { name } => if is_symbol_text(name) { found } else { UninterpretedSort { name: "unreadable type" } },
    _ => found,
  }
}

/// The definition of the type a key names, when it is a type definition.
pub fn type_definition_of(_index: Index, _key: Key) -> Option[Definition] {
  match entry_of(_index, _key) {
    Some(TypeEntry { definition, .. }) => Some(definition),
    _ => None,
  }
}

/// Whether a key names an atom of a sum.
pub fn is_atom(_index: Index, _key: Key) -> Bool {
  entry_of(_index, _key) is Some(AtomEntry { .. })
}

/// The key text a definition's constants have in the logic.
pub fn logic_name(_key: Key) -> String {
  key_text(_key)
}
