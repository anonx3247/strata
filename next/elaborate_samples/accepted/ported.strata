//! Code shaped like the compiler's own, as its port to this language writes it.

pub type Key = { pub module: List[String], pub id: Int }

pub type Entry = { pub key: Key, pub public: Bool, pub kind: EntryKind }

pub type EntryKind =
  | TypeEntry
  | FunctionEntry

pub type Problem = { pub position: Int, pub message: String }

pub type Kind =
  | Named { key: Key, arguments: List[Kind] }
  | Tuple { elements: List[Kind] }
  | Variable { index: Int }

pub type State = {
  names: Dict[String, Entry],
  problems: List[Problem],
  next_id: Int,
  bindings: List[Option[Kind]],
}

fn is_lower(_byte: u8) -> Bool {
  _byte >= 97 && _byte <= 122
}

pub fn is_snake_case(_name: String) -> Bool {
  if _name.byte_len() == 0 {
    return false
  }
  mut index := 0
  while index < _name.byte_len().to_int() {
    byte := _name.byte_at(index)
    if !(is_lower(byte)
      || byte == 95
      || index > 0 && byte >= 48 && byte <= 57) {
      return false
    }
    index += 1
  }
  true
}

pub fn to_snake_case(_name: String) -> String {
  mut text := ""
  mut index := 0
  while index < _name.byte_len().to_int() {
    byte := _name.byte_at(index)
    if byte >= 65 && byte <= 90 {
      if index > 0 {
        text += "_"
      }
      text += String.from_code_point(Int(byte) + 32) or ""
    } else {
      text += _name.slice(from: index, to: index + 1)
    }
    index += 1
  }
  if text == "" {
    "name"
  } else {
    text
  }
}

pub fn report(mut state: State, position: Int, message: String) {
  mut state.problems.push(Problem { position, message })
}

pub fn draw_id(mut state: State, name: String) -> Int {
  drawn := state.next_id
  state.next_id = drawn + 1
  if name != "" {
    mut state.names.insert(
      key: name,
      value: Entry {
        key: Key { module: [], id: drawn },
        public: false,
        kind: FunctionEntry,
      },
    )
  }
  drawn
}

pub fn find(state: State, name: String) -> Result[Entry, Problem] {
  match state.names.get(name) {
    Some(entry) => entry,
    None => Problem { position: 0, message: f"no `{name}` is in scope" },
  }
}

pub fn resolve(state: State, kind: Kind) -> Kind {
  match kind {
    Variable { index } => match state.bindings.get(index) {
      Some(Some(bound)) => resolve(state, kind: bound),
      _ => kind,
    },
    _ => kind,
  }
}

pub fn occurs(state: State, index: Int, kind: Kind) -> Bool {
  match resolve(state, kind) {
    Named { arguments, .. } => arguments.any(
      argument -> occurs(state, index, kind: argument),
    ),
    Tuple { elements } => elements.any(
      element -> occurs(state, index, kind: element),
    ),
    Variable { index: index_ } => index_ == index,
  }
}

pub fn bind(mut state: State, index: Int, kind: Kind) -> Bool {
  if occurs(state, index, kind) {
    return false
  }
  if index >= 0 && index < state.bindings.len().to_int() {
    state.bindings[index] = Some(kind)
    true
  } else {
    false
  }
}

pub fn kind_text(names: Dict[Key, String], kind: Kind) -> String {
  match kind {
    Named { key, arguments } => {
      name := names.get(key) or "?"
      if arguments.len() == 0 {
        name
      } else {
        mut parts: List[String] = []
        for argument in arguments {
          mut parts.push(kind_text(names, kind: argument))
        }
        f"{name}[{join(parts, separator: ", ")}]"
      }
    },
    Tuple { elements } => f"({join(parts: [kind_text(names, kind: element) for element in elements], separator: ", ")})",
    Variable { .. } => "_",
  }
}

pub fn public_names(_state: State) -> List[String] {
  mut found: List[String] = []
  for (name, entry) in _state.names {
    if entry.public && entry.kind == TypeEntry {
      mut found.push(name)
    }
  }
  found.sorted()
}

/// A name in snake_case stays as it is.
test snake_case_is_kept {
  assert is_snake_case("unit_price")
  assert to_snake_case("unitPrice") == "unit_price"
}
