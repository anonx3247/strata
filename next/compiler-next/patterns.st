//! Exhaustiveness (SPEC.md 6.5), in one place: whether the arms of a `match` cover every value of its subject's type, a value they miss, and whether an arm can be reached.

use world

use tree.{Key}

use world.{
  World,
  Type,
  TypeNamed,
  TypeRecord,
  TypeTuple,
  TypeSum,
  TypeFunction,
  TypeRefined,
  TypeGeneric,
  TypeVariable,
  RecordField,
  flattened_members,
  unrefined,
  fields_of,
  substitute,
  substitute_all,
  AtomPayload,
  RecordPayload,
  TuplePayload,
  WrapperPayload,
  FieldInfo,
}

use builtin_keys.{CoreKeys}

/// What a pattern matches, as far as coverage is concerned.
pub type Shape =
  // every value
  | ShapeAny
  // the values built by one constructor, their parts matched in turn
  | ShapeNode { pub constructor: Constructor, pub parts: List[Shape] }
  // the records whose named fields match; the fields not named match anything
  | ShapeFields { pub fields: List[ShapeField] }
  // the values any of the options matches
  | ShapeEither { pub options: List[Shape] }

pub type Constructor =
  // a type or atom declared in a sum, or any other type that is a member of a sum, by its key
  | MemberConstructor { pub key: Key }
  | TupleConstructor
  | RecordConstructor
  // one value of a type with too many to list, by its text
  | LiteralConstructor { pub text: String }
  // the lists of exactly `length` elements, or with `more` of at least that many
  | ListConstructor { pub length: Int, pub more: Bool }

pub type ShapeField = { pub name: String, pub shape: Shape }

/// A value of `subject` that no arm matches: None when the arms cover the
/// type.
pub fn uncovered(
  _world: World,
  _core: CoreKeys,
  _arms: List[Shape],
  _subject: Type,
) -> Option[String] {
  mut rows: List[List[Shape]] = []
  for arm in _arms {
    mut rows.push([arm])
  }
  match missed(_world, _core, rows, [ShapeAny], [_subject]) {
    Some(found) => Some(get(found, 0) or "_"),
    None => None,
  }
}

/// A list of values, one for each of `types`, that `vector` matches and no
/// row does: None when the rows cover everything `vector` matches. Each row
/// and `vector` have one shape for each type.
pub fn missed(
  _world: World,
  _core: CoreKeys,
  _rows: List[List[Shape]],
  _vector: List[Shape],
  _types: List[Type],
) -> Option[List[String]] {
  subject := get(_types, 0) or {
    return if len(_rows) == 0 {
      Some([])
    } else {
      None
    }
  }
  if len(_rows) == 0 {
    mut any_value: List[String] = []
    for _ in _types {
      mut any_value.push("_")
    }
    return any_value
  }
  flat := expanded(_rows)
  rest_types := drop(_types, 1)
  rest_vector := drop(_vector, 1)
  match get(_vector, 0) or ShapeAny {
    ShapeEither { options } => {
      for option in options {
        match missed(_world, _core, flat, [option] + rest_vector, _types) {
          Some(found) => return found,
          None => (),
        }
      }
      None
    },
    ShapeFields { fields } => {
      parts := parts_under(
        _world,
        subject,
        RecordConstructor,
        len(fields_of(_world, subject) or []),
        ShapeFields { fields },
      ) or []
      missed_under(
        _world,
        _core,
        flat,
        subject,
        RecordConstructor,
        parts,
        rest_vector,
        rest_types,
      )
    },
    ShapeNode { constructor, parts } => missed_under(
      _world,
      _core,
      flat,
      subject,
      constructor,
      parts,
      rest_vector,
      rest_types,
    ),
    ShapeAny => {
      mut heads: List[Constructor] = []
      for row in flat {
        match get(row, 0) {
          Some(ShapeNode { constructor, .. }) => if !contains(heads, constructor) {
            mut heads.push(constructor)
          },
          Some(ShapeFields { .. }) => if !contains(heads, RecordConstructor) {
            mut heads.push(RecordConstructor)
          },
          _ => (),
        }
      }
      complete := match signature(_world, _core, subject, heads) {
        Some(constructors) => if len(heads) == 0 && len(constructors) != 1 {
          None
        } else {
          Some(constructors)
        },
        None => None,
      }
      match complete {
        Some(constructors) => {
          if all(
              constructors,
              constructor -> covered_head(heads, constructor),
            )
            || len(constructors) == 1 {
            for constructor in constructors {
              arity := len(part_types(_world, _core, subject, constructor))
              match missed_under(
                _world,
                _core,
                flat,
                subject,
                constructor,
                wildcards(arity),
                rest_vector,
                rest_types,
              ) {
                Some(found) => return found,
                None => (),
              }
            }
            return None
          }
          mut defaults: List[List[Shape]] = []
          for row in flat {
            match get(row, 0) {
              Some(ShapeAny) => mut defaults.push(drop(row, 1)),
              _ => (),
            }
          }
          match missed(_world, _core, defaults, rest_vector, rest_types) {
            Some(found) => {
              mut example := "_"
              for constructor in constructors {
                if example == "_" && !covered_head(heads, constructor) {
                  mut parts: List[String] = []
                  for _ in part_types(_world, _core, subject, constructor) {
                    mut parts.push("_")
                  }
                  example = constructor_text(_world, constructor, parts)
                }
              }
              Some([example] + found)
            },
            None => None,
          }
        },
        None => {
          mut defaults: List[List[Shape]] = []
          for row in flat {
            match get(row, 0) {
              Some(ShapeAny) => mut defaults.push(drop(row, 1)),
              _ => (),
            }
          }
          match missed(_world, _core, defaults, rest_vector, rest_types) {
            Some(found) => Some(["_"] + found),
            None => None,
          }
        },
      }
    },
  }
}

/// A row with an `Either` at its head, as one row for each option.
fn expanded(_rows: List[List[Shape]]) -> List[List[Shape]] {
  mut flat: List[List[Shape]] = []
  for row in _rows {
    match get(row, 0) {
      Some(ShapeEither { options }) => {
        mut each: List[List[Shape]] = []
        for option in options {
          mut each.push([option] + drop(row, 1))
        }
        for item in expanded(each) {
          mut flat.push(item)
        }
      },
      _ => mut flat.push(row),
    }
  }
  flat
}

/// The parts of a head pattern under a constructor, when the pattern matches
/// values it builds: None when it matches none of them.
fn parts_under(
  _world: World,
  _subject: Type,
  _constructor: Constructor,
  _arity: Int,
  _shape: Shape,
) -> Option[List[Shape]] {
  match _shape {
    ShapeAny => wildcards(_arity),
    ShapeEither { .. } => None,
    ShapeFields { fields } => match _constructor {
      RecordConstructor => {
        mut parts: List[Shape] = []
        for field in fields_of(_world, _subject) or [] {
          mut part: Shape = ShapeAny
          for given in fields {
            if given.name == field.name {
              part = given.shape
            }
          }
          mut parts.push(part)
        }
        parts
      },
      _ => None,
    },
    ShapeNode { constructor: own, parts } => match _constructor {
      ListConstructor { length, more } => match own {
        ListConstructor { length: own_length, more: own_more } => if own_more {
          if own_length <= length {
            parts + wildcards(length - own_length)
          } else {
            None
          }
        } else if !more && own_length == length {
          parts
        } else {
          None
        },
        _ => None,
      },
      _ => if own == _constructor && len(parts) == _arity {
        parts
      } else {
        None
      },
    },
  }
}

fn wildcards(_count: Int) -> List[Shape] {
  mut shapes: List[Shape] = []
  mut index := 0
  while index < _count {
    mut shapes.push(ShapeAny)
    index += 1
  }
  shapes
}

fn missed_under(
  _world: World,
  _core: CoreKeys,
  _rows: List[List[Shape]],
  _subject: Type,
  _constructor: Constructor,
  _parts: List[Shape],
  _rest_vector: List[Shape],
  _rest_types: List[Type],
) -> Option[List[String]] {
  declared := part_types(_world, _core, _subject, _constructor)
  arity := len(declared)
  given := if len(_parts) == arity {
    _parts
  } else {
    wildcards(arity)
  }
  match missed(
    _world,
    _core,
    specialized(_world, _subject, _constructor, arity, _rows),
    given + _rest_vector,
    declared + _rest_types,
  ) {
    Some(found) => Some([constructor_text(_world, _constructor, take(found, arity))]
      + drop(found, arity)),
    None => None,
  }
}

/// The types of the parts a constructor holds, for a value of type `subject`.
fn part_types(
  _world: World,
  _core: CoreKeys,
  _subject: Type,
  _constructor: Constructor,
) -> List[Type] {
  match _constructor {
    MemberConstructor { key } => {
      member_type := member_with_key(_world, _subject, key)
      match member_type {
        Some(TypeNamed { arguments, .. }) => match _world.members.get(key) {
          Some(member) => match member.payload {
            AtomPayload => [],
            WrapperPayload { inner } => [substitute(inner, arguments)],
            TuplePayload { elements } => [TypeTuple {
              elements: substitute_all(elements, arguments),
            }],
            RecordPayload { fields } => {
              mut record: List[RecordField] = []
              for field in fields {
                mut record.push(
                  RecordField {
                    name: field.name,
                    _type: substitute(field._type, arguments),
                  },
                )
              }
              [TypeRecord { fields: record, open: false }]
            },
          },
          None => [],
        },
        _ => [],
      }
    },
    TupleConstructor => match unrefined(_world, _subject) {
      TypeTuple { elements } => elements,
      TypeNamed { .. } => tuple_elements(_world, _subject) or [],
      _ => [],
    },
    RecordConstructor => match fields_of(_world, _subject) {
      Some(fields) => {
        mut declared: List[Type] = []
        for field in fields {
          mut declared.push(field._type)
        }
        declared
      },
      None => [],
    },
    LiteralConstructor { .. } => [],
    ListConstructor { length, .. } => {
      element := match unrefined(_world, _subject) {
        TypeNamed { arguments, .. } => get(arguments, 0) or _subject,
        _ => _subject,
      }
      mut declared: List[Type] = []
      mut index := 0
      while index < length {
        mut declared.push(element)
        index += 1
      }
      declared
    },
  }
}

/// The member of `subject` with this key: `subject` itself when it is that
/// type, else the one among its sum's members.
fn member_with_key(_world: World, _subject: Type, _key: Key) -> Option[Type] {
  plain := unrefined(_world, _subject)
  if head_key(plain) == Some(_key) {
    return plain
  }
  match flattened_members(_world, plain) {
    Some(members) => {
      for member in members {
        if head_key(unrefined(_world, member)) == Some(_key) {
          return unrefined(_world, member)
        }
      }
      None
    },
    None => None,
  }
}

fn head_key(_declared: Type) -> Option[Key] {
  match _declared {
    TypeNamed { key, .. } => key,
    _ => None,
  }
}

fn tuple_elements(_world: World, _subject: Type) -> Option[List[Type]] {
  match unrefined(_world, _subject) {
    TypeNamed { key, arguments } => match _world.types.get(key) {
      Some(info) => match info.shape {
        world.TupleShape { elements } => substitute_all(elements, arguments),
        _ => None,
      },
      None => None,
    },
    _ => None,
  }
}

fn specialized(
  _world: World,
  _subject: Type,
  _constructor: Constructor,
  _arity: Int,
  _rows: List[List[Shape]],
) -> List[List[Shape]] {
  mut kept: List[List[Shape]] = []
  for row in _rows {
    match get(row, 0) {
      Some(shape) => match parts_under(_world, _subject, _constructor, _arity, shape) {
        Some(parts) => mut kept.push(parts + drop(row, 1)),
        None => (),
      },
      None => (),
    }
  }
  kept
}

fn constructor_text(
  _world: World,
  _constructor: Constructor,
  _parts: List[String],
) -> String {
  match _constructor {
    MemberConstructor { key } => {
      name := _world.names.get(key) or "?"
      if len(_parts) == 0 {
        name
      } else {
        f"{name}({join(_parts, ", ")})"
      }
    },
    TupleConstructor => f"({join(_parts, ", ")})",
    RecordConstructor => "{ " + join(_parts, ", ") + " }",
    LiteralConstructor { text } => text,
    ListConstructor { more, .. } => if more {
      f"[{join(_parts + [".."], ", ")}]"
    } else {
      f"[{join(_parts, ", ")}]"
    },
  }
}

/// The constructors that together build every value of `subject`, when they
/// can be listed: a sum's members, a member's own, a tuple's, a record's, and
/// for a list those the rows tell apart. None for a type with too many values
/// to list.
fn signature(
  _world: World,
  _core: CoreKeys,
  _subject: Type,
  _heads: List[Constructor],
) -> Option[List[Constructor]] {
  plain := unrefined(_world, _subject)
  match flattened_members(_world, plain) {
    Some(members) => {
      mut constructors: List[Constructor] = []
      for member in members {
        match head_key(unrefined(_world, member)) {
          Some(key) => mut constructors.push(MemberConstructor { key }),
          None => return None,
        }
      }
      return constructors
    },
    None => (),
  }
  match plain {
    TypeTuple { .. } => Some([TupleConstructor]),
    TypeRecord { .. } => Some([RecordConstructor]),
    TypeNamed { key, .. } => {
      if _world.members.contains(key) {
        return Some([MemberConstructor { key }])
      }
      if key == _core.list {
        mut longest := 0
        mut any_list := false
        for constructor in _heads {
          match constructor {
            ListConstructor { length, .. } => {
              any_list = true
              if length > longest {
                longest = length
              }
            },
            _ => (),
          }
        }
        if !any_list {
          return None
        }
        mut constructors: List[Constructor] = []
        mut length := 0
        while length <= longest {
          mut constructors.push(ListConstructor { length, more: false })
          length += 1
        }
        mut constructors.push(
          ListConstructor { length: longest + 1, more: true },
        )
        return constructors
      }
      if tuple_elements(_world, plain) is Some(_) {
        return Some([TupleConstructor])
      }
      if fields_of(_world, plain) is Some(_) {
        return Some([RecordConstructor])
      }
      None
    },
    _ => None,
  }
}

fn covered_head(_heads: List[Constructor], _constructor: Constructor) -> Bool {
  match _constructor {
    ListConstructor { .. } => true,
    _ => contains(_heads, _constructor),
  }
}

/// Whether some value of `subject` reaches `arm` past the arms before it.
pub fn reachable(
  _world: World,
  _core: CoreKeys,
  _before: List[Shape],
  _arm: Shape,
  _subject: Type,
) -> Bool {
  mut rows: List[List[Shape]] = []
  for earlier in _before {
    mut rows.push([earlier])
  }
  missed(_world, _core, rows, [_arm], [_subject]) is Some(_)
}
