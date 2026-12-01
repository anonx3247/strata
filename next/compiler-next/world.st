//! What elaboration knows of every module it can see: the types it computes with, and what each key names. All of it is read from stored trees (`read`), so a dependency and the package being elaborated are known the same way.

use tree
use tree.{Key, ModulePath, Id, Expression, ParameterMode}

pub type World = {
  pub modules: List[ModulePath],
  pub module_names: Dict[ModulePath, Dict[String, Entry]],
  pub types: Dict[Key, TypeInfo],
  pub members: Dict[Key, MemberInfo],
  pub functions: Dict[Key, FunctionInfo],
  pub traits: Dict[Key, TraitInfo],
  pub constants: Dict[Key, ConstantInfo],
  pub impls: List[ImplInfo],
  pub names: Dict[Key, String],
  pub own_methods: Dict[String, List[OwnMethod]],
  pub trait_methods: Dict[String, List[TraitMethodName]],
  pub impls_of: Dict[Key, List[Int]],
}

/// What a name of a module refers to.
pub type Entry = { pub key: Key, pub public: Bool, pub kind: EntryKind }

pub type EntryKind =
  | TypeEntry
  | MemberEntry
  | FunctionEntry
  | TraitEntry
  | ConstantEntry
  | TestEntry
  | LawEntry

pub type TypeInfo = {
  pub key: Key,
  pub name: String,
  pub public: Bool,
  pub generics: Int,
  pub variances: List[tree.Variance],
  pub bounds: List[List[Bound]],
  pub distinct_: Bool,
  pub shape: TypeShape,
}

/// What a type parameter's type must be: one that implements a trait with
/// these type arguments, or a record with these fields (SPEC.md 6.7).
pub type Bound =
  | TraitBound { pub trait_: Key, pub arguments: List[Type] }
  | RecordBound { pub type_: Type }

/// A type as elaboration computes with it. A stored type is an expression;
/// `read` turns one into this and `types.type_expression` turns it back.
pub type Type =
  // a type definition, or a type or atom declared in a sum, with its type arguments
  | TypeNamed { pub key: Key, pub arguments: List[Type] }
  // a structural record, its fields in name order
  | TypeRecord { pub fields: List[RecordField], pub open: Bool }
  | TypeTuple { pub elements: List[Type] }
  // a sum written in place: `NotFound | Denied`
  | TypeSum { pub members: List[Type] }
  | TypeFunction { pub parameters: List[FunctionParameter], pub result: Type }
  // `base where predicate`; `source` is the stored expression of the whole refinement
  | TypeRefined { pub base: Type, pub source: Expression }
  // the type parameter at `index` among those of the definition being read: an impl's or trait's first, then the method's own
  | TypeGeneric { pub index: Int }
  // a type still to be found by unification
  | TypeVariable { pub index: Int }

pub type RecordField = { pub name: String, pub type_: Type }

pub type FunctionParameter = {
  pub name: String,
  pub type_: Type,
  pub mode: ParameterMode,
}

pub type TypeShape =
  // declared `?primitive`: the backend gives it
  | PrimitiveShape
  | RecordShape { pub fields: List[FieldInfo] }
  | TupleShape { pub elements: List[Type] }
  | SumShape { pub members: List[Type] }
  // the name of a refinement: no new type
  | RefinementShape { pub base: Type }
  | DistinctShape { pub underlying: Type }

pub type FieldInfo = {
  pub key: Key,
  pub name: String,
  pub public: Bool,
  pub type_: Type,
  pub has_default: Bool,
}

/// A type or an atom declared in a sum. Its type arguments are its sum's.
pub type MemberInfo = {
  pub key: Key,
  pub name: String,
  pub public: Bool,
  pub sum: Key,
  pub generics: Int,
  pub payload: Payload,
}

pub type Payload =
  | AtomPayload
  | RecordPayload { pub fields: List[FieldInfo] }
  | TuplePayload { pub elements: List[Type] }
  | WrapperPayload { pub inner: Type }

pub type FunctionInfo = {
  pub key: Key,
  pub name: String,
  pub public: Bool,
  pub generics: Int,
  pub bounds: List[List[Bound]], // the bounds of each type parameter
  pub parameters: List[ParameterInfo],
  pub result: Type,
  pub has_self: Bool,
  pub has_body: Bool,
  pub home: FunctionHome,
}

pub type ParameterInfo = {
  pub key: Key,
  pub name: String,
  pub type_: Type,
  pub mode: ParameterMode,
  pub has_default: Bool,
}

pub type FunctionHome =
  | FreeFunction
  | TraitMethod { pub trait_: Key }
  | ImplMethod { pub implementation: Key }

/// A trait. Its first type parameter is `Self`; `defaults` has one entry for
/// each type parameter.
pub type TraitInfo = {
  pub key: Key,
  pub name: String,
  pub public: Bool,
  pub generics: Int,
  pub defaults: List[Option[Type]],
  pub supertraits: List[Key],
  pub methods: List[MethodName],
  pub laws: List[MethodName],
  pub models: List[ModelInfo], // the ghost state the trait declares
}

pub type MethodName = { pub name: String, pub key: Key }

/// A trait's ghost state: `ghost name: T`.
pub type ModelInfo = { pub name: String, pub key: Key, pub type_: Type }

pub type ConstantInfo = {
  pub key: Key,
  pub name: String,
  pub public: Bool,
  pub type_: Type,
}

/// An impl. `arguments` are the trait's type arguments after `Self`.
pub type ImplInfo = {
  pub key: Key,
  pub module: ModulePath,
  pub generics: Int,
  pub bounds: List[List[Bound]],
  pub trait_: Option[Key],
  pub arguments: List[Type],
  pub target: Type,
  pub methods: List[MethodName],
}

/// A method of a type's own impl, by its name.
pub type OwnMethod = { pub implementation: Int, pub method: Key }

/// A trait's method, by its name.
pub type TraitMethodName = { pub trait_: Key, pub method: Key }

pub fn empty_world() -> World {
  World {
    modules: [],
    module_names: Dict {},
    types: Dict {},
    members: Dict {},
    functions: Dict {},
    traits: Dict {},
    constants: Dict {},
    impls: [],
    names: Dict {},
    own_methods: Dict {},
    trait_methods: Dict {},
    impls_of: Dict {},
  }
}

/// Rebuilds the tables that find methods and impls by name and by trait.
pub fn index_methods(mut _world: World) {
  mut own: Dict[String, List[OwnMethod]] = Dict {}
  mut of_trait: Dict[Key, List[Int]] = Dict {}
  mut position := 0
  for implementation in _world.impls {
    match implementation.trait_ {
      Some(implemented) => {
        mut known := of_trait.get(implemented) or []
        mut known.push(position)
        mut of_trait.insert(key: implemented, value: known)
      },
      None => {
        for method in implementation.methods {
          mut known := own.get(method.name) or []
          mut known.push(
            OwnMethod { implementation: position, method: method.key },
          )
          mut own.insert(key: method.name, value: known)
        }
      },
    }
    position += 1
  }
  mut by_name: Dict[String, List[TraitMethodName]] = Dict {}
  for implemented in _world.traits.values() {
    for method in implemented.methods {
      mut known := by_name.get(method.name) or []
      mut known.push(
        TraitMethodName { trait_: implemented.key, method: method.key },
      )
      mut by_name.insert(key: method.name, value: known)
    }
  }
  mut _world.own_methods = own
  mut _world.impls_of = of_trait
  mut _world.trait_methods = by_name
}

/// The key that stands for nothing: no module has it.
pub fn no_key() -> Key {
  Key { module: ModulePath { package: "", path: [] }, id: 1 }
}

/// The type parameters `0` to `count - 1`, as types.
pub fn generic_arguments(_count: Int) -> List[Type] {
  mut arguments: List[Type] = []
  mut index := 0
  while index < _count {
    mut arguments.push(TypeGeneric { index })
    index += 1
  }
  arguments
}

/// The members of a sum, each sum among them replaced by its own members:
/// None for a type that is no sum.
pub fn flattened_members(world: World, declared: Type) -> Option[List[Type]] {
  flattened_within(world, declared, inside: [])
}

fn flattened_within(
  world: World,
  declared: Type,
  inside: List[Key],
) -> Option[List[Type]] {
  members := match unrefined(world, declared) {
    TypeSum { members } => members,
    TypeNamed { key, arguments } => {
      if inside.contains(key) {
        return None
      }
      match world.types.get(key) {
        Some(info) => match info.shape {
          SumShape { members } => {
            mut flat: List[Type] = []
            for member in substitute_all(declared: members, arguments) {
              match flattened_within(
                world,
                declared: member,
                inside: inside + [key],
              ) {
                Some(inner) => {
                  for item in inner {
                    mut flat.push(item)
                  }
                },
                None => mut flat.push(member),
              }
            }
            return flat
          },
          _ => return None,
        },
        None => return None,
      }
    },
    _ => return None,
  }
  mut flat: List[Type] = []
  for member in members {
    match flattened_within(world, declared: member, inside) {
      Some(inner) => {
        for item in inner {
          mut flat.push(item)
        }
      },
      None => mut flat.push(member),
    }
  }
  flat
}

/// A type without its refinements: a refinement gives its base, and the name
/// of a refinement the base it names.
pub fn unrefined(world: World, declared: Type) -> Type {
  match declared {
    TypeRefined { base, .. } => unrefined(world, declared: base),
    TypeNamed { key, arguments } => match world.types.get(key) {
      Some(info) => match info.shape {
        RefinementShape { base } => unrefined(
          world,
          declared: substitute(declared: base, arguments),
        ),
        _ => declared,
      },
      None => declared,
    },
    _ => declared,
  }
}

/// `type` with each type parameter replaced by the argument at its index. A
/// parameter with no argument stays.
pub fn substitute(declared: Type, arguments: List[Type]) -> Type {
  match declared {
    TypeNamed { key, arguments: inner } => TypeNamed {
      key,
      arguments: substitute_all(declared: inner, arguments),
    },
    TypeRecord { fields, open } => {
      mut changed: List[RecordField] = []
      for field in fields {
        mut changed.push(
          RecordField {
            name: field.name,
            type_: substitute(declared: field.type_, arguments),
          },
        )
      }
      TypeRecord { fields: changed, open }
    },
    TypeTuple { elements } => TypeTuple {
      elements: substitute_all(declared: elements, arguments),
    },
    TypeSum { members } => TypeSum {
      members: substitute_all(declared: members, arguments),
    },
    TypeFunction { parameters, result } => {
      mut changed: List[FunctionParameter] = []
      for parameter in parameters {
        mut changed.push(
          FunctionParameter {
            name: parameter.name,
            type_: substitute(declared: parameter.type_, arguments),
            mode: parameter.mode,
          },
        )
      }
      TypeFunction {
        parameters: changed,
        result: substitute(declared: result, arguments),
      }
    },
    TypeRefined { base, source } => TypeRefined {
      base: substitute(declared: base, arguments),
      source,
    },
    TypeGeneric { index } => arguments.get(index) or declared,
    TypeVariable { .. } => declared,
  }
}

pub fn substitute_all(declared, arguments: List[Type]) -> List[Type] {
  mut changed: List[Type] = []
  for item in declared {
    mut changed.push(substitute(declared: item, arguments))
  }
  changed
}

/// The sum a member type was declared in, with the member's type arguments:
/// None for any other type.
pub fn declaring_sum(world: World, declared: Type) -> Option[Type] {
  match declared {
    TypeNamed { key, arguments } => match world.members.get(key) {
      Some(member) => TypeNamed { key: member.sum, arguments },
      None => None,
    },
    _ => None,
  }
}

/// The fields a value of this type has: a nominal record's, a record
/// member's, a structural record's. None for a type with no fields.
pub fn fields_of(world: World, declared: Type) -> Option[List[FieldInfo]] {
  match unrefined(world, declared) {
    TypeNamed { key, arguments } => match world.types.get(key) {
      Some(info) => match info.shape {
        RecordShape { fields } => substitute_fields(fields, arguments),
        _ => None,
      },
      None => match world.members.get(key) {
        Some(member) => match member.payload {
          RecordPayload { fields } => substitute_fields(fields, arguments),
          _ => None,
        },
        None => None,
      },
    },
    TypeRecord { fields, .. } => {
      mut infos: List[FieldInfo] = []
      for field in fields {
        mut infos.push(
          FieldInfo {
            key: structural_key(field.name),
            name: field.name,
            public: true,
            type_: field.type_,
            has_default: false,
          },
        )
      }
      infos
    },
    _ => None,
  }
}

fn substitute_fields(
  fields: List[FieldInfo],
  arguments: List[Type],
) -> List[FieldInfo] {
  mut changed: List[FieldInfo] = []
  for field in fields {
    mut changed.push(
      FieldInfo {
        ...field,
        type_: substitute(declared: field.type_, arguments),
      },
    )
  }
  changed
}

/// The key of a structural record's field or a function type's parameter:
/// core's module and a number made from the name alone, the same in every
/// module. SPEC.md 3.4 asks for the first 4 bytes of the name's SHA-256;
/// until core has SHA-256 this is FNV-1a over the name's bytes, with the top
/// bit set so that it is never an id drawn by counting.
pub fn structural_key(_name: String) -> Key {
  Key {
    module: ModulePath { package: "core", path: [] },
    id: structural_id(_name),
  }
}

pub fn structural_id(_name: String) -> Id {
  mut hash := 2166136261
  mut index := 0
  while index < _name.byte_len() {
    hash = bit_xor_small(value: hash, byte: Int(_name.byte_at(index)))
    hash = hash * 16777619 % 4294967296
    index += 1
  }
  2147483648 + hash % 2147483648
}

/// Exclusive or of a number below 2^32 and a byte.
fn bit_xor_small(value, byte: Int) -> Int {
  low := value % 256
  mut mixed := 0
  mut bit := 1
  mut left := low
  mut right := byte % 256
  mut count := 0
  while count < 8 {
    if left % 2 != right % 2 {
      mixed += bit
    }
    left /= 2
    right /= 2
    bit *= 2
    count += 1
  }
  value - low + mixed
}

/// Whether two modules are the same.
pub fn same_module(left, right: ModulePath) -> Bool {
  left == right
}

/// A module's path as text: `shop.billing.invoice`.
pub fn module_text(_path: ModulePath) -> String {
  join(parts: [_path.package] + _path.path, separator: ".")
}

/// Whether a path is a module, or a prefix of one: a folder that holds
/// modules.
pub fn module_or_prefix(known: List[ModulePath], path: ModulePath) -> Bool {
  if known.contains(path) {
    return true
  }
  for module in known {
    if module.package == path.package
      && module.path.len() > path.path.len()
      && module.path.take(path.path.len()) == path.path {
      return true
    }
  }
  false
}
