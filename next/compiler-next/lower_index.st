//! What each key of a program names, for lowering: where each function is, each type's and member's tag, the impls of each trait, and core's definitions the backend itself calls, found by name once, here.

use tree.{
  Module,
  ModulePath,
  Key,
  Definition,
  Expression,
  Parameter,
  Function,
  Extern,
  TypeDefinition,
  Trait,
  Impl,
  Constant,
  Test,
  Global,
  TypeApplication,
  Named,
  Atom,
  SumType,
  Hole,
  Block,
  Refinement,
}
use program.Package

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
  | TraitMethodEntry {
    pub implemented: Key,
    pub name: String,
    pub home: Home,
    pub has_body: Bool,
  }
  /// A type definition. Its values hold `tag` when it is a record, a tuple or `distinct`.
  | TypeEntry {
    pub module: ModulePath,
    pub definition: Definition,
    pub tag: Int,
  }
  /// A member a sum declares over `inner`.
  | MemberEntry {
    pub module: ModulePath,
    pub owner: Definition,
    pub inner: Expression,
    pub tag: Int,
  }
  | AtomEntry { pub tag: Int }
  | ConstantEntry { pub home: Home }

/// An impl of a trait: the type it is for and its methods by name.
pub type ImplEntry = {
  pub home: Home,
  pub target: Expression,
  pub methods: Dict[String, Key],
}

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
  _path.package + ":" + join(parts: _path.path, separator: ".")
}

pub fn key_text(_key: Key) -> String {
  f"{module_text(_key.module)}#{_key.id}"
}

/// Tags below this are atoms held as the tag itself; a value at or above it is the address of a block whose first word is its tag.
pub fn tag_limit() -> Int {
  1048576
}

/// The key of the type or trait an expression starts with: `List` for `List[T]`.
pub fn head_key(_type: Expression) -> Option[Key] {
  match _type.form {
    Global { key } => key,
    TypeApplication { generic, .. } => head_key(generic),
    Refinement { base, .. } => head_key(base),
    _ => None,
  }
}

fn hole_body(_body: Option[Expression]) -> Bool {
  match _body {
    Some(expression) => match expression.form {
      Hole { .. } => true,
      Block { statements, result } => statements.len() == 0
        && result.form is Hole,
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
fn member_tag(mut tags: Tags, core: Bool, name: String) -> Int {
  if core && name == "False" {
    0
  } else if core && name == "True" {
    1
  } else {
    next_tag(mut tags)
  }
}

fn add_function(
  mut index: Index,
  path: ModulePath,
  key: Key,
  name: String,
  parameters: List[Parameter],
  body: Option[Expression],
  home: Home,
) {
  entry := if !hole_body(body) {
    FunctionEntry { home }
  } else {
    PrimitiveEntry { name }
  }
  mut index.entries.insert(key: key_text(key), value: entry)
}

fn add_definition(
  mut index: Index,
  mut tags: Tags,
  path: ModulePath,
  source: Module,
  definition: Definition,
) {
  name := source.names.get(definition.id) or ""
  key := Key { module: path, id: definition.id }
  qualified := module_text(path) + "." + name
  core := path.package == "core"
  mut index.names.insert(key: key_text(key), value: name)
  match definition.form {
    Function { parameters, body, .. } => {
      mut index.named.insert(key: qualified, value: key)
      add_function(
        mut index,
        path,
        key,
        name,
        parameters,
        body,
        home: Home { module: path, top: definition, method: 0 },
      )
    },
    Test { parameters, body } => {
      add_function(
        mut index,
        path,
        key,
        name,
        parameters,
        body: body,
        home: Home { module: path, top: definition, method: 0 },
      )
    },
    Extern { parameters, blocking_: is_blocking, .. } => {
      mut index.named.insert(key: qualified, value: key)
      mut index.entries.insert(
        key: key_text(key),
        value: ForeignEntry {
          symbol: name,
          parameters: parameters.len(),
          waits: is_blocking,
        },
      )
    },
    TypeDefinition { value, .. } => {
      mut index.named.insert(key: qualified, value: key)
      mut index.entries.insert(
        key: key_text(key),
        value: TypeEntry { module: path, definition, tag: next_tag(mut tags) },
      )
      match value.form {
        SumType { members } => {
          for member in members {
            match member.form {
              Named { id, inner } => {
                member_name := source.names.get(id) or ""
                member_key := Key { module: path, id }
                mut index.named.insert(
                  key: module_text(path) + "." + member_name,
                  value: member_key,
                )
                mut index.names.insert(
                  key: key_text(member_key),
                  value: member_name,
                )
                mut index.entries.insert(
                  key: key_text(member_key),
                  value: MemberEntry {
                    module: path,
                    owner: definition,
                    inner,
                    tag: member_tag(mut tags, core, name: member_name),
                  },
                )
              },
              Atom { id } => {
                member_name := source.names.get(id) or ""
                member_key := Key { module: path, id }
                mut index.named.insert(
                  key: module_text(path) + "." + member_name,
                  value: member_key,
                )
                mut index.names.insert(
                  key: key_text(member_key),
                  value: member_name,
                )
                mut index.entries.insert(
                  key: key_text(member_key),
                  value: AtomEntry {
                    tag: member_tag(mut tags, core, name: member_name),
                  },
                )
              },
              _ => {},
            }
          }
        },
        _ => {},
      }
    },
    Trait { methods, .. } => {
      mut index.named.insert(key: qualified, value: key)
      mut position := 0
      for method in methods {
        method_name := source.names.get(method.id) or ""
        method_key := Key { module: path, id: method.id }
        mut index.names.insert(key: key_text(method_key), value: method_name)
        match method.form {
          Function { body, .. } => {
            mut index.entries.insert(
              key: key_text(method_key),
              value: TraitMethodEntry {
                implemented: key,
                name: method_name,
                home: Home { module: path, top: definition, method: position },
                has_body: !hole_body(body),
              },
            )
            position += 1
          },
          _ => {},
        }
      }
    },
    Impl { trait_: _trait, target, methods, .. } => {
      mut by_name: Dict[String, Key] = Dict {}
      target_name := match head_key(target) {
        Some(found) => index.names.get(key_text(found)) or "",
        None => "",
      }
      mut prefix := "." + target_name + "."
      match _trait {
        Some(implemented) => {
          trait_name := match head_key(implemented) {
            Some(found) => index.names.get(key_text(found)) or "",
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
                      mut heads.push(index.names.get(key_text(found)) or "")
                    },
                    None => {},
                  }
                }
                prefix = "Conversion."
                  + (heads.get(0) or "")
                  + "."
                  + target_name
                  + "."
                  + (heads.get(1) or "")
                  + "."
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
            method_name := source.names.get(method.id) or ""
            method_key := Key { module: path, id: method.id }
            mut by_name.insert(key: method_name, value: method_key)
            mut index.names.insert(
              key: key_text(method_key),
              value: method_name,
            )
            if _trait is None {
              mut index.named.insert(
                key: module_text(path) + "." + target_name + "." + method_name,
                value: method_key,
              )
            }
            add_function(
              mut index,
              path,
              key: method_key,
              name: prefix + method_name,
              parameters,
              body,
              home: Home { module: path, top: definition, method: position },
            )
            position += 1
          },
          _ => {},
        }
      }
      match _trait {
        Some(implemented) => match head_key(implemented) {
          Some(trait_key) => {
            mut known := index.impls.get(key_text(trait_key)) or []
            mut known.push(
              ImplEntry {
                home: Home { module: path, top: definition, method: 0 },
                target,
                methods: by_name,
              },
            )
            mut index.impls.insert(key: key_text(trait_key), value: known)
          },
          None => {},
        },
        None => {},
      }
    },
    Constant { .. } => {
      mut index.named.insert(key: qualified, value: key)
      mut index.entries.insert(
        key: key_text(key),
        value: ConstantEntry {
          home: Home { module: path, top: definition, method: 0 },
        },
      )
    },
    _ => {},
  }
}

/// The index of a program's packages.
pub fn build_index(_packages: List[Package]) -> Index {
  mut index := Index {
    entries: Dict {},
    modules: Dict {},
    impls: Dict {},
    named: Dict {},
    names: Dict {},
  }
  mut tags := Tags { next: 2 }
  for package in _packages {
    for item in package.modules {
      mut index.modules.insert(key: module_text(item.path), value: item.module)
    }
  }
  for package in _packages {
    for item in package.modules {
      for definition in item.module.definitions {
        match definition.form {
          Impl { .. } => {},
          _ => add_definition(
            mut index,
            mut tags,
            path: item.path,
            source: item.module,
            definition,
          ),
        }
      }
    }
  }
  for package in _packages {
    for item in package.modules {
      for definition in item.module.definitions {
        match definition.form {
          Impl { .. } => add_definition(
            mut index,
            mut tags,
            path: item.path,
            source: item.module,
            definition,
          ),
          _ => {},
        }
      }
    }
  }
  index
}

/// The key core declares `name` with in its module `module`: `core_key(index, "collections", "List.push")`.
pub fn core_key(index: Index, module, name: String) -> Option[Key] {
  index.named.get("core:" + module + "." + name)
}

pub fn entry_of(index: Index, key: Key) -> Option[Entry] {
  index.entries.get(key_text(key))
}

pub fn name_of(index: Index, key: Key) -> String {
  index.names.get(key_text(key)) or key_text(key)
}
