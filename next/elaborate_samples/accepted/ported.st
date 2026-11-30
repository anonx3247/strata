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
  if byte_len(_name) == 0 {
    return false
  }
  mut index := 0
  while index < byte_len(_name) {
    byte := byte_at(_name, index)
    if !(is_lower(byte) || byte == 95 || (index > 0 && byte >= 48 && byte <= 57)) {
      return false
    }
    index = index + 1
  }
  true
}

pub fn to_snake_case(_name: String) -> String {
  mut text := ""
  mut index := 0
  while index < byte_len(_name) {
    byte := byte_at(_name, index)
    if byte >= 65 && byte <= 90 {
      if index > 0 {
        text = text + "_"
      }
      text = text + (String.from_code_point(Int(byte) + 32) or "")
    } else {
      text = text + slice(_name, index, index + 1)
    }
    index = index + 1
  }
  if text == "" {
    "name"
  } else {
    text
  }
}

pub fn report(mut _state: State, _position: Int, _message: String) {
  mut _state.problems.push(Problem { position: _position, message: _message })
}

pub fn draw_id(mut _state: State, _name: String) -> Int {
  drawn := _state.next_id
  mut _state.next_id = drawn + 1
  if _name != "" {
    mut _state.names.insert(_name, Entry { key: Key { module: [], id: drawn }, public: false, kind: FunctionEntry })
  }
  drawn
}

pub fn find(_state: State, _name: String) -> Result[Entry, Problem] {
  match _state.names.get(_name) {
    Some(entry) => entry,
    None => Problem { position: 0, message: f"no `{_name}` is in scope" },
  }
}

pub fn resolve(_state: State, _kind: Kind) -> Kind {
  match _kind {
    Variable { index } => match _state.bindings.get(index) {
      Some(Some(bound)) => resolve(_state, bound),
      _ => _kind,
    },
    _ => _kind,
  }
}

pub fn occurs(_state: State, _index: Int, _kind: Kind) -> Bool {
  match resolve(_state, _kind) {
    Named { arguments, .. } => arguments.any(argument -> occurs(_state, _index, argument)),
    Tuple { elements } => elements.any(element -> occurs(_state, _index, element)),
    Variable { index } => index == _index,
  }
}

pub fn bind(mut _state: State, _index: Int, _kind: Kind) -> Bool {
  if occurs(_state, _index, _kind) {
    return false
  }
  if _index >= 0 && _index < len(_state.bindings) {
    mut _state.bindings[_index] = Some(_kind)
    true
  } else {
    false
  }
}

pub fn kind_text(_names: Dict[Key, String], _kind: Kind) -> String {
  match _kind {
    Named { key, arguments } => {
      name := _names.get(key) or "?"
      if len(arguments) == 0 {
        name
      } else {
        mut parts: List[String] = []
        for argument in arguments {
          mut parts.push(kind_text(_names, argument))
        }
        f"{name}[{join(parts, ", ")}]"
      }
    },
    Tuple { elements } => f"({join(elements.map(element -> kind_text(_names, element)), ", ")})",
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
