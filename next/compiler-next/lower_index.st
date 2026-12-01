//! What each key of a program names, for lowering: where each function is, each type's and member's tag, the impls of each trait, and core's definitions the backend itself calls, found by name once, here.

use tree.{Module, ModulePath, Key, Definition, Expression, Parameter, Function, Extern, TypeDefinition, Trait, Impl, Constant, Test, Global, TypeApplication, Named, Atom, SumType, Hole, Block, Refinement}
use program.{Package}

/// Where a function is: its module, the top-level definition holding it, and its place among an impl's methods (0 for a function of its own).
pub type Home = { pub module: ModulePath, pub top: Definition, pub method: Int }

pub type Entry =
  /// A function or a method with a body.
  | FunctionEntry { pub home: Home }
  /// A function the backend gives the code of, by the name core declares it with: `word_of`, or `Add.s64.add` for an impl's method (trait, type, method; a conversion's is `Conversion.u8.s8.Result`: from, to, and what it gives).
  | PrimitiveEntry { pub name: String }
  /// A C function of the runtime, by its symbol.
  | ForeignEntry { pub symbol: String, pub parameters: Int, pub waits: Bool }
  /// A trait's own method: a call of it is settled by the receiver's type when the function is compiled for its types.
  | TraitMethodEntry { pub implemented: Key, pub name: String, pub home: Home, pub has_body: Bool }
  /// A type definition. Its values hold `tag` when it is a record, a tuple or `distinct`.
  | TypeEntry { pub module: ModulePath, pub definition: Definition, pub tag: Int }
  /// A member a sum declares over `inner`.
  | MemberEntry { pub module: ModulePath, pub owner: Definition, pub inner: Expression, pub tag: Int }
  | AtomEntry { pub tag: Int }
  | ConstantEntry { pub home: Home }

/// An impl of a trait: the type it is for and its methods by name.
pub type ImplEntry = { pub home: Home, pub target: Expression, pub methods: Dict[String, Key] }

pub type Index = {
  pub entries: Dict[String, Entry],
  pub modules: Dict[String, Module],
  /// The impls of each trait, by the trait's key.
  pub impls: Dict[String, List[ImplEntry]],
  /// The key of each named definition, member and inherent method: `core:types.True`, `core:collections.List.push`.
  pub named: Dict[String, Key],
  /// The name each key was declared with.
  pub names: Dict[String, String],
}

pub fn module_text(_path: ModulePath) -> String {
  _path.package + ":" + join(_path.path, ".")
}

pub fn key_text(_key: Key) -> String {
  f"{module_text(_key.module)}#{_key.id}"
}

/// Tags below this are atoms held as the tag itself; a value at or above it is the address of a block whose first word is its tag.
pub fn tag_limit() -> Int {
  1048576
}

/// The key of the type or trait an expression starts with: `List` for `List[T]`.
pub fn head_key(_type: Expression) -> Key? {
  match _type.form {
    Global { key } => Some(key),
    TypeApplication { generic, .. } => head_key(generic),
    Refinement { base, .. } => head_key(base),
    _ => None,
  }
}

fn hole_body(_body: Expression?) -> Bool {
  match _body {
    Some(expression) => match expression.form {
      Hole { .. } => true,
      Block { statements, result } => statements.len() == 0 && result.form is Hole,
      _ => false,
    },
    None => true,
  }
}

type Tags = { next: Int }

fn next_tag(mut _tags: Tags) -> Int {
  tag := _tags.next
  mut _tags.next = tag + 1
  tag
}

/// The tag of a member or an atom: core's `False` is 0 and `True` is 1, so a truth value is a C `bool`.
fn member_tag(mut _tags: Tags, _core: Bool, _name: String) -> Int {
  if _core && _name == "False" {
    0
  } else if _core && _name == "True" {
    1
  } else {
    next_tag(mut _tags)
  }
}

fn add_function(mut _index: Index, _path: ModulePath, _key: Key, _name: String, _parameters: List[Parameter], _body: Expression?, _home: Home) {
  entry := if !hole_body(_body) {
    FunctionEntry { home: _home }
  } else {
    PrimitiveEntry { name: _name }
  }
  mut _index.entries.insert(key_text(_key), entry)
}

fn add_definition(mut _index: Index, mut _tags: Tags, _path: ModulePath, _source: Module, _definition: Definition) {
  name := _source.names.get(_definition.id) or ""
  key := Key { module: _path, id: _definition.id }
  qualified := module_text(_path) + "." + name
  core := _path.package == "core"
  mut _index.names.insert(key_text(key), name)
  match _definition.form {
    Function { parameters, body, .. } => {
      mut _index.named.insert(qualified, key)
      add_function(mut _index, _path, key, name, parameters, body, Home { module: _path, top: _definition, method: 0 })
    },
    Test { parameters, body } => {
      add_function(mut _index, _path, key, name, parameters, Some(body), Home { module: _path, top: _definition, method: 0 })
    },
    Extern { parameters, _blocking: is_blocking, .. } => {
      mut _index.named.insert(qualified, key)
      mut _index.entries.insert(key_text(key), ForeignEntry { symbol: name, parameters: parameters.len(), waits: is_blocking })
    },
    TypeDefinition { value, .. } => {
      mut _index.named.insert(qualified, key)
      mut _index.entries.insert(key_text(key), TypeEntry { module: _path, definition: _definition, tag: next_tag(mut _tags) })
      match value.form {
        SumType { members } => {
          for member in members {
            match member.form {
              Named { id, inner } => {
                member_name := _source.names.get(id) or ""
                member_key := Key { module: _path, id }
                mut _index.named.insert(module_text(_path) + "." + member_name, member_key)
                mut _index.names.insert(key_text(member_key), member_name)
                mut _index.entries.insert(key_text(member_key), MemberEntry { module: _path, owner: _definition, inner, tag: member_tag(mut _tags, core, member_name) })
              },
              Atom { id } => {
                member_name := _source.names.get(id) or ""
                member_key := Key { module: _path, id }
                mut _index.named.insert(module_text(_path) + "." + member_name, member_key)
                mut _index.names.insert(key_text(member_key), member_name)
                mut _index.entries.insert(key_text(member_key), AtomEntry { tag: member_tag(mut _tags, core, member_name) })
              },
              _ => {},
            }
          }
        },
        _ => {},
      }
    },
    Trait { methods, .. } => {
      mut _index.named.insert(qualified, key)
      mut position := 0
      for method in methods {
        method_name := _source.names.get(method.id) or ""
        method_key := Key { module: _path, id: method.id }
        mut _index.names.insert(key_text(method_key), method_name)
        match method.form {
          Function { body, .. } => {
            mut _index.entries.insert(key_text(method_key), TraitMethodEntry {
              implemented: key,
              name: method_name,
              home: Home { module: _path, top: _definition, method: position },
              has_body: !hole_body(body),
            })
            position += 1
          },
          _ => {},
        }
      }
    },
    Impl { _trait, target, methods, .. } => {
      mut by_name: Dict[String, Key] = Dict {}
      target_name := match head_key(target) {
        Some(found) => _index.names.get(key_text(found)) or "",
        None => "",
      }
      mut prefix := "." + target_name + "."
      match _trait {
        Some(implemented) => {
          trait_name := match head_key(implemented) {
            Some(found) => _index.names.get(key_text(found)) or "",
            None => "",
          }
          prefix = trait_name + "." + target_name + "."
          if trait_name == "Conversion" {
            match implemented.form {
              TypeApplication { arguments, .. } => {
                mut heads: List[String] = []
                for argument in arguments {
                  match head_key(argument) {
                    Some(found) => {
                      mut heads.push(_index.names.get(key_text(found)) or "")
                    },
                    None => {},
                  }
                }
                prefix = "Conversion." + (heads.get(0) or "") + "." + target_name + "." + (heads.get(1) or "") + "."
              },
              _ => {},
            }
          }
        },
        None => {},
      }
      mut position := 0
      for method in methods {
        match method.form {
          Function { parameters, body, .. } => {
            method_name := _source.names.get(method.id) or ""
            method_key := Key { module: _path, id: method.id }
            mut by_name.insert(method_name, method_key)
            mut _index.names.insert(key_text(method_key), method_name)
            if _trait is None {
              mut _index.named.insert(module_text(_path) + "." + target_name + "." + method_name, method_key)
            }
            add_function(mut _index, _path, method_key, prefix + method_name, parameters, body, Home { module: _path, top: _definition, method: position })
            position += 1
          },
          _ => {},
        }
      }
      match _trait {
        Some(implemented) => match head_key(implemented) {
          Some(trait_key) => {
            mut known := _index.impls.get(key_text(trait_key)) or []
            mut known.push(ImplEntry { home: Home { module: _path, top: _definition, method: 0 }, target, methods: by_name })
            mut _index.impls.insert(key_text(trait_key), known)
          },
          None => {},
        },
        None => {},
      }
    },
    Constant { .. } => {
      mut _index.named.insert(qualified, key)
      mut _index.entries.insert(key_text(key), ConstantEntry { home: Home { module: _path, top: _definition, method: 0 } })
    },
    _ => {},
  }
}

/// The index of a program's packages.
pub fn build_index(_packages: List[Package]) -> Index {
  mut index := Index { entries: Dict {}, modules: Dict {}, impls: Dict {}, named: Dict {}, names: Dict {} }
  mut tags := Tags { next: 2 }
  for package in _packages {
    for item in package.modules {
      mut index.modules.insert(module_text(item.path), item.module)
    }
  }
  for package in _packages {
    for item in package.modules {
      for definition in item.module.definitions {
        match definition.form {
          Impl { .. } => {},
          _ => add_definition(mut index, mut tags, item.path, item.module, definition),
        }
      }
    }
  }
  for package in _packages {
    for item in package.modules {
      for definition in item.module.definitions {
        match definition.form {
          Impl { .. } => add_definition(mut index, mut tags, item.path, item.module, definition),
          _ => {},
        }
      }
    }
  }
  index
}

/// The key core declares `name` with in its module `module`: `core_key(index, "collections", "List.push")`.
pub fn core_key(_index: Index, _module: String, _name: String) -> Key? {
  _index.named.get("core:" + _module + "." + _name)
}

pub fn entry_of(_index: Index, _key: Key) -> Entry? {
  _index.entries.get(key_text(_key))
}

pub fn name_of(_index: Index, _key: Key) -> String {
  _index.names.get(key_text(_key)) or key_text(_key)
}
