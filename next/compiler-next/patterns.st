//! Exhaustiveness (SPEC.md 6.5), in one place: whether the arms of a `match` cover every value of its subject's type, a value they miss, and whether an arm can be reached.

use world
use tree.Key
use world.{
  World,
  Type,
  TypeNamed,
  TypeRecord,
  TypeTuple,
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
}
use builtin_keys.CoreKeys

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
  world_: World,
  core: CoreKeys,
  arms: List[Shape],
  subject: Type,
) -> Option[String] {
  mut rows: List[List[Shape]] = []
  for arm in arms {
    mut rows.push([arm])
  }
  match missed(world_, core, rows, vector: [ShapeAny], types: [subject]) {
    Some(found) => Some(found.get(0) or "_"),
    None => None,
  }
}

/// A list of values, one for each of `types`, that `vector` matches and no
/// row does: None when the rows cover everything `vector` matches. Each row
/// and `vector` have one shape for each type.
pub fn missed(
  world_: World,
  core: CoreKeys,
  rows: List[List[Shape]],
  vector: List[Shape],
  types: List[Type],
) -> Option[List[String]] {
  subject := types.get(0) or {
    return if rows.len() == 0 {
      Some([])
    } else {
      None
    }
  }
  if rows.len() == 0 {
    mut any_value: List[String] = []
    for _ in types {
      mut any_value.push("_")
    }
    return any_value
  }
  flat := expanded(rows)
  rest_types := types.drop(1)
  rest_vector := vector.drop(1)
  match vector.get(0) or ShapeAny {
    ShapeEither { options } => {
      for option in options {
        match missed(
          world_,
          core,
          rows: flat,
          vector: [option] + rest_vector,
          types,
        ) {
          Some(found) => return found,
          None => (),
        }
      }
      None
    },
    ShapeFields { fields } => {
      parts := parts_under(
        world_,
        subject,
        constructor: RecordConstructor,
        arity: (fields_of(world: world_, declared: subject) or []).len(),
        shape: ShapeFields { fields },
      ) or []
      missed_under(
        world_,
        core,
        rows: flat,
        subject,
        constructor: RecordConstructor,
        parts,
        rest_vector,
        rest_types,
      )
    },
    ShapeNode { constructor, parts } => missed_under(
      world_,
      core,
      rows: flat,
      subject,
      constructor,
      parts,
      rest_vector,
      rest_types,
    ),
    ShapeAny => {
      mut heads: List[Constructor] = []
      for row in flat {
        match row.get(0) {
          Some(ShapeNode { constructor, .. }) => if !heads.contains(
            constructor,
          ) {
            mut heads.push(constructor)
          },
          Some(ShapeFields { .. }) => if !heads.contains(RecordConstructor) {
            mut heads.push(RecordConstructor)
          },
          _ => (),
        }
      }
      complete: Option[List[Constructor]] = match signature(
        world_,
        core,
        subject,
        heads,
      ) {
        Some(constructors) => if heads.len() == 0 && constructors.len() != 1 {
          None
        } else {
          constructors
        },
        None => None,
      }
      match complete {
        Some(constructors) => {
          if constructors.all(constructor -> covered_head(heads, constructor))
            || constructors.len() == 1 {
            for constructor in constructors {
              arity := part_types(world_, core, subject, constructor).len()
              match missed_under(
                world_,
                core,
                rows: flat,
                subject,
                constructor,
                parts: wildcards(arity),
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
            match row.get(0) {
              Some(ShapeAny) => mut defaults.push(row.drop(1)),
              _ => (),
            }
          }
          match missed(
            world_,
            core,
            rows: defaults,
            vector: rest_vector,
            types: rest_types,
          ) {
            Some(found) => {
              mut example := "_"
              for constructor in constructors {
                if example == "_" && !covered_head(heads, constructor) {
                  mut parts: List[String] = []
                  for _ in part_types(world_, core, subject, constructor) {
                    mut parts.push("_")
                  }
                  example = constructor_text(world_, constructor, parts)
                }
              }
              [example] + found
            },
            None => None,
          }
        },
        None => {
          mut defaults: List[List[Shape]] = []
          for row in flat {
            match row.get(0) {
              Some(ShapeAny) => mut defaults.push(row.drop(1)),
              _ => (),
            }
          }
          match missed(
            world_,
            core,
            rows: defaults,
            vector: rest_vector,
            types: rest_types,
          ) {
            Some(found) => ["_"] + found,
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
    match row.get(0) {
      Some(ShapeEither { options }) => {
        mut each: List[List[Shape]] = []
        for option in options {
          mut each.push([option] + row.drop(1))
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
  world_: World,
  subject: Type,
  constructor: Constructor,
  arity: Int,
  shape: Shape,
) -> Option[List[Shape]] {
  match shape {
    ShapeAny => wildcards(arity),
    ShapeEither { .. } => None,
    ShapeFields { fields } => match constructor {
      RecordConstructor => {
        mut parts: List[Shape] = []
        for field in fields_of(world: world_, declared: subject) or [] {
          mut part := ShapeAny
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
    ShapeNode { constructor: own, parts } => match constructor {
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
      _ => if own == constructor && parts.len() == arity {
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
  world_: World,
  core: CoreKeys,
  rows: List[List[Shape]],
  subject: Type,
  constructor: Constructor,
  parts, rest_vector: List[Shape],
  rest_types: List[Type],
) -> Option[List[String]] {
  declared := part_types(world_, core, subject, constructor)
  arity := declared.len()
  given := if parts.len() == arity {
    parts
  } else {
    wildcards(arity)
  }
  match missed(
    world_,
    core,
    rows: specialized(world_, subject, constructor, arity, rows),
    vector: given + rest_vector,
    types: declared + rest_types,
  ) {
    Some(found) => [
      constructor_text(world_, constructor, parts: found.take(arity)),
    ]
      + found.drop(arity),
    None => None,
  }
}

/// The types of the parts a constructor holds, for a value of type `subject`.
fn part_types(
  world_: World,
  core: CoreKeys,
  subject: Type,
  constructor: Constructor,
) -> List[Type] {
  match constructor {
    MemberConstructor { key } => {
      member_type := member_with_key(world_, subject, key)
      match member_type {
        Some(TypeNamed { arguments, .. }) => match world_.members.get(key) {
          Some(member) => match member.payload {
            AtomPayload => [],
            WrapperPayload { inner } => [
              substitute(declared: inner, arguments),
            ],
            TuplePayload { elements } => [
              TypeTuple {
                elements: substitute_all(declared: elements, arguments),
              },
            ],
            RecordPayload { fields } => {
              mut record: List[RecordField] = []
              for field in fields {
                mut record.push(
                  RecordField {
                    name: field.name,
                    type_: substitute(declared: field.type_, arguments),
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
    TupleConstructor => match unrefined(world: world_, declared: subject) {
      TypeTuple { elements } => elements,
      TypeNamed { .. } => tuple_elements(world_, subject) or [],
      _ => [],
    },
    RecordConstructor => match fields_of(world: world_, declared: subject) {
      Some(fields) => {
        mut declared: List[Type] = []
        for field in fields {
          mut declared.push(field.type_)
        }
        declared
      },
      None => [],
    },
    LiteralConstructor { .. } => [],
    ListConstructor { length, .. } => {
      element := match unrefined(world: world_, declared: subject) {
        TypeNamed { arguments, .. } => arguments.get(0) or subject,
        _ => subject,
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
fn member_with_key(world_: World, subject: Type, key: Key) -> Option[Type] {
  plain := unrefined(world: world_, declared: subject)
  if head_key(plain) == Some(key) {
    return plain
  }
  match flattened_members(world: world_, declared: plain) {
    Some(members) => {
      for member in members {
        if head_key(unrefined(world: world_, declared: member)) == Some(key) {
          return unrefined(world: world_, declared: member)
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

fn tuple_elements(world_: World, subject: Type) -> Option[List[Type]] {
  match unrefined(world: world_, declared: subject) {
    TypeNamed { key, arguments } => match world_.types.get(key) {
      Some(info) => match info.shape {
        world.TupleShape { elements } => substitute_all(
          declared: elements,
          arguments,
        ),
        _ => None,
      },
      None => None,
    },
    _ => None,
  }
}

fn specialized(
  world_: World,
  subject: Type,
  constructor: Constructor,
  arity: Int,
  rows: List[List[Shape]],
) -> List[List[Shape]] {
  mut kept: List[List[Shape]] = []
  for row in rows {
    match row.get(0) {
      Some(shape) => match parts_under(
        world_,
        subject,
        constructor,
        arity,
        shape,
      ) {
        Some(parts) => mut kept.push(parts + row.drop(1)),
        None => (),
      },
      None => (),
    }
  }
  kept
}

fn constructor_text(
  world_: World,
  constructor: Constructor,
  parts: List[String],
) -> String {
  match constructor {
    MemberConstructor { key } => {
      name := world_.names.get(key) or "?"
      if parts.len() == 0 {
        name
      } else {
        f"{name}({join(parts, separator: ", ")})"
      }
    },
    TupleConstructor => f"({join(parts, separator: ", ")})",
    RecordConstructor => "{ " + join(parts, separator: ", ") + " }",
    LiteralConstructor { text } => text,
    ListConstructor { more, .. } => if more {
      f"[{join(parts: parts + [".."], separator: ", ")}]"
    } else {
      f"[{join(parts, separator: ", ")}]"
    },
  }
}

/// The constructors that together build every value of `subject`, when they
/// can be listed: a sum's members, a member's own, a tuple's, a record's, and
/// for a list those the rows tell apart. None for a type with too many values
/// to list.
fn signature(
  world_: World,
  core: CoreKeys,
  subject: Type,
  heads: List[Constructor],
) -> Option[List[Constructor]] {
  plain := unrefined(world: world_, declared: subject)
  match flattened_members(world: world_, declared: plain) {
    Some(members) => {
      mut constructors: List[Constructor] = []
      for member in members {
        match head_key(unrefined(world: world_, declared: member)) {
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
      if world_.members.contains(key) {
        return Some([MemberConstructor { key }])
      }
      if key == core.list {
        mut longest := 0
        mut any_list := false
        for constructor in heads {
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
      if tuple_elements(world_, subject: plain) is Some(_) {
        return Some([TupleConstructor])
      }
      if fields_of(world: world_, declared: plain) is Some(_) {
        return Some([RecordConstructor])
      }
      None
    },
    _ => None,
  }
}

fn covered_head(heads: List[Constructor], constructor: Constructor) -> Bool {
  match constructor {
    ListConstructor { .. } => true,
    _ => heads.contains(constructor),
  }
}

/// Whether some value of `subject` reaches `arm` past the arms before it.
pub fn reachable(
  world_: World,
  core: CoreKeys,
  before: List[Shape],
  arm: Shape,
  subject: Type,
) -> Bool {
  mut rows: List[List[Shape]] = []
  for earlier in before {
    mut rows.push([earlier])
  }
  missed(world_, core, rows, vector: [arm], types: [subject]) is Some(_)
}
