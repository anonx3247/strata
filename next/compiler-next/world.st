//! What elaboration knows of every module it can see: the types it computes with, and what each key names. All of it is read from stored trees (`read`), so a dependency and the package being elaborated are known the same way.

use tree.{Key, ModulePath, Id, Expression, ParameterMode}

pub type World = {
  modules: List[ModulePath],
  module_names: Dict[ModulePath, Dict[String, Entry]],
  types: Dict[Key, TypeInfo],
  members: Dict[Key, MemberInfo],
  functions: Dict[Key, FunctionInfo],
  traits: Dict[Key, TraitInfo],
  constants: Dict[Key, ConstantInfo],
  impls: List[ImplInfo],
  names: Dict[Key, String],
  own_methods: Dict[String, List[OwnMethod]],
  trait_methods: Dict[String, List[TraitMethodName]],
  impls_of: Dict[Key, List[Int]],
}

/// What a name of a module refers to.
pub type Entry = { key: Key, public: Bool, kind: EntryKind }

pub type EntryKind =
  | TypeEntry
  | MemberEntry
  | FunctionEntry
  | TraitEntry
  | ConstantEntry
  | TestEntry
  | LawEntry

pub type TypeInfo = {
  key: Key,
  name: String,
  public: Bool,
  generics: Int,
  is_distinct: Bool,
  shape: TypeShape,
}

pub type TypeShape =
  // declared `?primitive`: the backend gives it
  | PrimitiveShape
  | RecordShape { fields: List[FieldInfo] }
  | TupleShape { elements: List[Type] }
  | SumShape { members: List[Type] }
  // the name of a refinement: no new type
  | RefinementShape { base: Type }
  | DistinctShape { underlying: Type }

pub type FieldInfo = {
  key: Key,
  name: String,
  public: Bool,
  _type: Type,
  has_default: Bool,
}

/// A type as elaboration computes with it. A stored type is an expression;
/// `read` turns one into this and `types.type_expression` turns it back.
pub type Type =
  // a type definition, or a type or atom declared in a sum, with its type arguments
  | TypeNamed { key: Key, arguments: List[Type] }
  // a structural record, its fields in name order
  | TypeRecord { fields: List[RecordField], open: Bool }
  | TypeTuple { elements: List[Type] }
  // a sum written in place: `NotFound | Denied`
  | TypeSum { members: List[Type] }
  | TypeFunction { parameters: List[FunctionParameter], result: Type }
  // `base where predicate`; `source` is the stored expression of the whole refinement
  | TypeRefined { base: Type, source: Expression }
  // the type parameter at `index` among those of the definition being read: an impl's or trait's first, then the method's own
  | TypeGeneric { index: Int }
  // a type still to be found by unification
  | TypeVariable { index: Int }

pub type RecordField = { name: String, _type: Type }

pub type FunctionParameter = { name: String, _type: Type, mode: ParameterMode }

/// A type or an atom declared in a sum. Its type arguments are its sum's.
pub type MemberInfo = {
  key: Key,
  name: String,
  public: Bool,
  sum: Key,
  generics: Int,
  payload: Payload,
}

pub type Payload =
  | AtomPayload
  | RecordPayload { fields: List[FieldInfo] }
  | TuplePayload { elements: List[Type] }
  | WrapperPayload { inner: Type }

pub type FunctionInfo = {
  key: Key,
  name: String,
  public: Bool,
  generics: Int,
  parameters: List[ParameterInfo],
  result: Type,
  has_self: Bool,
  has_body: Bool,
  home: FunctionHome,
}

pub type ParameterInfo = {
  key: Key,
  name: String,
  _type: Type,
  mode: ParameterMode,
  has_default: Bool,
}

pub type FunctionHome =
  | FreeFunction
  | TraitMethod { _trait: Key }
  | ImplMethod { implementation: Key }

/// A trait. Its first type parameter is `Self`; `defaults` has one entry for
/// each type parameter.
pub type TraitInfo = {
  key: Key,
  name: String,
  public: Bool,
  generics: Int,
  defaults: List[Option[Type]],
  supertraits: List[Key],
  methods: List[MethodName],
}

pub type MethodName = { name: String, key: Key }

pub type ConstantInfo = { key: Key, name: String, public: Bool, _type: Type }

/// An impl. `arguments` are the trait's type arguments after `Self`.
pub type ImplInfo = {
  key: Key,
  module: ModulePath,
  generics: Int,
  _trait: Option[Key],
  arguments: List[Type],
  target: Type,
  methods: List[MethodName],
}

/// A method of a type's own impl, by its name.
pub type OwnMethod = { implementation: Int, method: Key }

/// A trait's method, by its name.
pub type TraitMethodName = { _trait: Key, method: Key }

pub fn empty_world() -> World {
  World {
    modules: [],
    module_names: Dict[ModulePath, Dict[String, Entry]] {},
    types: Dict[Key, TypeInfo] {},
    members: Dict[Key, MemberInfo] {},
    functions: Dict[Key, FunctionInfo] {},
    traits: Dict[Key, TraitInfo] {},
    constants: Dict[Key, ConstantInfo] {},
    impls: [],
    names: Dict[Key, String] {},
    own_methods: Dict[String, List[OwnMethod]] {},
    trait_methods: Dict[String, List[TraitMethodName]] {},
    impls_of: Dict[Key, List[Int]] {},
  }
}

/// Rebuilds the tables that find methods and impls by name and by trait.
pub fn index_methods(mut _world: World) {
  mut own := Dict[String, List[OwnMethod]] {}
  mut of_trait := Dict[Key, List[Int]] {}
  mut position := 0
  for implementation in _world.impls {
    match implementation._trait {
      Some(implemented) => {
        mut known := of_trait.get(implemented) or []
        mut known.push(position)
        mut of_trait.insert(implemented, known)
      },
      None => {
        for method in implementation.methods {
          mut known := own.get(method.name) or []
          mut known.push(
            OwnMethod {
              implementation: position,
              method: method.key,
            },
          )
          mut own.insert(method.name, known)
        }
      },
    }
    position += 1
  }
  mut by_name := Dict[String, List[TraitMethodName]] {}
  for implemented in values(_world.traits) {
    for method in implemented.methods {
      mut known := by_name.get(method.name) or []
      mut known.push(
        TraitMethodName {
          _trait: implemented.key,
          method: method.key,
        },
      )
      mut by_name.insert(method.name, known)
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
pub fn flattened_members(_world: World, _declared: Type) -> Option[List[Type]] {
  flattened_within(_world, _declared, [])
}

fn flattened_within(
  _world: World,
  _declared: Type,
  _inside: List[Key],
) -> Option[List[Type]] {
  members := match unrefined(_world, _declared) {
    TypeSum { members } => members,
    TypeNamed { key, arguments } => {
      if contains(_inside, key) {
        return None
      }
      match _world.types.get(key) {
        Some(info) => match info.shape {
          SumShape { members } => {
            mut flat: List[Type] = []
            for member in substitute_all(members, arguments) {
              match flattened_within(_world, member, _inside + [key]) {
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
    match flattened_within(_world, member, _inside) {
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
pub fn unrefined(_world: World, _declared: Type) -> Type {
  match _declared {
    TypeRefined { base, .. } => unrefined(_world, base),
    TypeNamed { key, arguments } => match _world.types.get(key) {
      Some(info) => match info.shape {
        RefinementShape { base } => unrefined(_world, substitute(base, arguments)),
        _ => _declared,
      },
      None => _declared,
    },
    _ => _declared,
  }
}

/// `type` with each type parameter replaced by the argument at its index. A
/// parameter with no argument stays.
pub fn substitute(_declared: Type, _arguments: List[Type]) -> Type {
  match _declared {
    TypeNamed { key, arguments: inner } => TypeNamed { key, arguments: substitute_all(inner, _arguments) },
    TypeRecord { fields, open } => {
      mut changed: List[RecordField] = []
      for field in fields {
        mut changed.push(
          RecordField {
            name: field.name,
            _type: substitute(field._type, _arguments),
          },
        )
      }
      TypeRecord { fields: changed, open }
    },
    TypeTuple { elements } => TypeTuple { elements: substitute_all(elements, _arguments) },
    TypeSum { members } => TypeSum { members: substitute_all(members, _arguments) },
    TypeFunction { parameters, result } => {
      mut changed: List[FunctionParameter] = []
      for parameter in parameters {
        mut changed.push(
          FunctionParameter {
            name: parameter.name,
            _type: substitute(parameter._type, _arguments),
            mode: parameter.mode,
          },
        )
      }
      TypeFunction {
        parameters: changed,
        result: substitute(result, _arguments),
      }
    },
    TypeRefined { base, source } => TypeRefined { base: substitute(base, _arguments), source },
    TypeGeneric { index } => get(_arguments, index) or _declared,
    TypeVariable { .. } => _declared,
  }
}

pub fn substitute_all(_declared: List[Type], _arguments: List[Type]) -> List[Type] {
  mut changed: List[Type] = []
  for item in _declared {
    mut changed.push(substitute(item, _arguments))
  }
  changed
}

/// The sum a member type was declared in, with the member's type arguments:
/// None for any other type.
pub fn declaring_sum(_world: World, _declared: Type) -> Option[Type] {
  match _declared {
    TypeNamed { key, arguments } => match _world.members.get(key) {
      Some(member) => TypeNamed { key: member.sum, arguments },
      None => None,
    },
    _ => None,
  }
}

/// The fields a value of this type has: a nominal record's, a record
/// member's, a structural record's. None for a type with no fields.
pub fn fields_of(_world: World, _declared: Type) -> Option[List[FieldInfo]] {
  match unrefined(_world, _declared) {
    TypeNamed { key, arguments } => match _world.types.get(key) {
      Some(info) => match info.shape {
        RecordShape { fields } => substitute_fields(fields, arguments),
        _ => None,
      },
      None => match _world.members.get(key) {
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
            key: structural_key(...field),
            name: field.name,
            public: true,
            _type: field._type,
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
  _fields: List[FieldInfo],
  _arguments: List[Type],
) -> List[FieldInfo] {
  mut changed: List[FieldInfo] = []
  for field in _fields {
    mut changed.push(
      FieldInfo {
        ...field,
        _type: substitute(field._type, _arguments),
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
  while index < byte_len(_name) {
    hash = bit_xor_small(hash, byte_at(_name, index))
    hash = hash * 16777619 % 4294967296
    index += 1
  }
  2147483648 + hash % 2147483648
}

/// Exclusive or of a number below 2^32 and a byte.
fn bit_xor_small(_value: Int, _byte: Int) -> Int {
  low := _value % 256
  mut mixed := 0
  mut bit := 1
  mut left := low
  mut right := _byte % 256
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
  _value - low + mixed
}

/// Whether two modules are the same.
pub fn same_module(_left: ModulePath, _right: ModulePath) -> Bool {
  _left == _right
}

/// A module's path as text: `shop.billing.invoice`.
pub fn module_text(_path: ModulePath) -> String {
  join([_path.package] + _path.path, ".")
}
