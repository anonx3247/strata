//! Reads stored modules into the world: the names of a module, and what each of its definitions is.

use tree

use tree.{
  Module,
  ModulePath,
  Key,
  Id,
  Definition,
  Function,
  Extern,
  TypeDefinition,
  Trait,
  Impl,
  Test,
  Conflict,
  Constant,
  Law,
  Expression,
  Global,
  Local,
  SelfType,
  RecordType,
  TupleType,
  Named,
  Atom,
  SumType,
  FunctionType,
  Refinement,
  TypeApplication,
  Hole,
  Parameter,
  Field,
  TypeParameter,
}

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
  RecordField,
  FunctionParameter,
  Entry,
  EntryKind,
  TypeEntry,
  MemberEntry,
  FunctionEntry,
  TraitEntry,
  ConstantEntry,
  TestEntry,
  LawEntry,
  TypeInfo,
  TypeShape,
  PrimitiveShape,
  RecordShape,
  TupleShape,
  SumShape,
  RefinementShape,
  DistinctShape,
  FieldInfo,
  MemberInfo,
  Payload,
  AtomPayload,
  RecordPayload,
  TuplePayload,
  WrapperPayload,
  ParameterInfo,
  FunctionInfo,
  FunctionHome,
  FreeFunction,
  TraitMethod,
  ImplMethod,
  TraitInfo,
  MethodName,
  ImplInfo,
  ConstantInfo,
  generic_arguments,
  Bound,
  TraitBound,
  RecordBound,
  ModelInfo,
}

use walk

use number.{nodes, type_parameter_indices}

/// What reading a type needs: its module, the module's names, the node index
/// of each type parameter in scope, and what `Self` is.
type ReadContext = {
  module: ModulePath,
  names: Dict[Id, String],
  binders: List[Int],
  self_type: Option[Type],
  // every type parameter of the definition, with its node index
  all_binders: List[Int],
  all_parameters: List[TypeParameter],
}

/// Puts a module's names in the world.
pub fn read_names(mut _world: World, _path: ModulePath, _module: Module) {
  if !contains(_world.modules, _path) {
    mut _world.modules.push(_path)
  }
  mut _world.module_names.insert(_path, entries_of(_path, _module))
  for id in keys(_module.names) {
    mut _world.names.insert(
      Key { module: _path, id },
      _module.names.get(id) or "",
    )
  }
}

/// The entry of each name a module defines: its definitions and the types and
/// atoms its sums declare.
pub fn entries_of(_path: ModulePath, _module: Module) -> Dict[String, Entry] {
  mut entries: Dict[String, Entry] = Dict {}
  for definition in _module.definitions {
    key := Key { module: _path, id: definition.id }
    name := _module.names.get(definition.id) or ""
    kind: Option[EntryKind] = match definition.form {
      Function { .. } => FunctionEntry,
      Extern { .. } => FunctionEntry,
      TypeDefinition { value, .. } => {
        match value.form {
          SumType { members } => {
            for member in members {
              declared: Option[Id] = match member.form {
                Named { id, .. } => id,
                Atom { id } => id,
                _ => None,
              }
              match declared {
                Some(id) => mut entries.insert(
                  _module.names.get(id) or "",
                  Entry {
                    key: Key { module: _path, id },
                    public: definition.public,
                    kind: MemberEntry,
                  },
                ),
                None => (),
              }
            }
          },
          _ => (),
        }
        TypeEntry
      },
      Trait { .. } => TraitEntry,
      Impl { .. } => None,
      Test { .. } => TestEntry,
      Conflict { .. } => None,
      Constant { .. } => ConstantEntry,
      Law { .. } => LawEntry,
    }
    match kind {
      Some(known) => mut entries.insert(
        name,
        Entry { key, public: definition.public, kind: known },
      ),
      None => (),
    }
  }
  entries
}

/// Puts what each definition of a module is in the world, in place of what
/// was read of the module before. Gives what could not be read, each with its
/// definition's name.
pub fn read_module(
  mut _world: World,
  _path: ModulePath,
  _module: Module,
) -> List[String] {
  mut kept: List[ImplInfo] = []
  for implementation in _world.impls {
    if implementation.module != _path {
      mut kept.push(implementation)
    }
  }
  mut _world.impls = kept
  mut problems: List[String] = []
  for definition in _module.definitions {
    match read_definition(mut _world, _path, _module, definition) {
      Ok(_) => (),
      Err(message) => mut problems.push(
        f"{_module.names.get(definition.id) or "an impl"}: {message}",
      ),
    }
  }
  problems
}

fn read_definition(
  mut _world: World,
  _path: ModulePath,
  _module: Module,
  _definition: Definition,
) -> Result[(), String] {
  all_binders := type_parameter_indices(nodes(_definition))
  key := Key { module: _path, id: _definition.id }
  name := _module.names.get(_definition.id) or ""
  base := ReadContext {
    module: _path,
    names: _module.names,
    binders: all_binders,
    self_type: None,
    all_binders,
    all_parameters: type_parameters_in(nodes(_definition)),
  }
  match _definition.form {
    Function { .. } => match function_info(base, _definition, FreeFunction)! {
      Some(info) => mut _world.functions.insert(key, info),
      None => (),
    },
    TypeDefinition { is_distinct, type_parameters, value } => {
      generics := len(type_parameters)
      shape: TypeShape = match value.form {
        Hole { .. } => PrimitiveShape,
        RecordType { fields, .. } => RecordShape { fields: stored_fields(base, fields)! },
        TupleType { elements } => TupleShape { elements: stored_types(base, elements)! },
        SumType { members } => {
          mut read: List[Type] = []
          for member in members {
            match member.form {
              Named { id, inner } => {
                payload: Payload = match inner.form {
                  RecordType { fields, .. } => RecordPayload {
                    fields: stored_fields(base, fields)!,
                  },
                  TupleType { elements } => TuplePayload {
                    elements: stored_types(base, elements)!,
                  },
                  _ => WrapperPayload {
                    inner: stored_type(base, inner)!,
                  },
                }
                member_key := Key { module: _path, id }
                mut _world.members.insert(
                  member_key,
                  MemberInfo {
                    key: member_key,
                    name: _module.names.get(id) or "",
                    public: _definition.public,
                    sum: key,
                    generics,
                    payload,
                  },
                )
                mut read.push(
                  TypeNamed {
                    key: member_key,
                    arguments: generic_arguments(generics),
                  },
                )
              },
              Atom { id } => {
                member_key := Key { module: _path, id }
                mut _world.members.insert(
                  member_key,
                  MemberInfo {
                    key: member_key,
                    name: _module.names.get(id) or "",
                    public: _definition.public,
                    sum: key,
                    generics,
                    payload: AtomPayload,
                  },
                )
                mut read.push(
                  TypeNamed {
                    key: member_key,
                    arguments: generic_arguments(generics),
                  },
                )
              },
              _ => mut read.push(stored_type(base, member)!),
            }
          }
          SumShape { members: read }
        },
        Refinement { base: refined, .. } => match refined.form {
          RecordType { fields, .. } => RecordShape { fields: stored_fields(base, fields)! },
          _ => RefinementShape { base: stored_type(base, refined)! },
        },
        _ => if is_distinct {
          DistinctShape { underlying: stored_type(base, value)! }
        } else {
          RefinementShape { base: stored_type(base, value)! }
        },
      }
      mut variances: List[tree.Variance] = []
      for parameter in type_parameters {
        mut variances.push(parameter.variance)
      }
      mut _world.types.insert(
        key,
        TypeInfo {
          key,
          name,
          public: _definition.public,
          generics,
          variances,
          bounds: bounds_of(ReadContext {
            ...base,
            binders: slice(all_binders, 0, generics),
          })!,
          is_distinct,
          shape,
        },
      )
    },
    Trait { type_parameters, supertraits, models, laws, methods, .. } => {
      generics := len(type_parameters)
      context := ReadContext {
        ...base,
        binders: slice(all_binders, 0, generics),
        self_type: TypeGeneric { index: 0 },
      }
      mut defaults: List[Option[Type]] = []
      for type_parameter in type_parameters {
        match type_parameter.default {
          Some(default) => mut defaults.push(Some(stored_type(context, default)!)),
          None => mut defaults.push(None),
        }
      }
      mut parents: List[Key] = []
      for supertrait in supertraits {
        match supertrait.form {
          Global { key: parent } => mut parents.push(parent),
          TypeApplication { generic, .. } => match generic.form {
            Global { key: parent } => mut parents.push(parent),
            _ => (),
          },
          _ => (),
        }
      }
      mut stored_models: List[ModelInfo] = []
      for model_declaration in models {
        mut stored_models.push(
          ModelInfo {
            name: name_in(context, model_declaration.id),
            key: key_in(context, model_declaration.id),
            _type: stored_type(context, model_declaration._type)!,
          },
        )
      }
      mut start := generics
      mut stated_laws: List[MethodName] = []
      for stated in laws {
        own := type_parameter_count(stated)
        match function_info(ReadContext {
          ...context,
          binders: slice(all_binders, 0, generics)
            + slice(all_binders, start, start + own),
        }, stated, FreeFunction)! {
          Some(info) => {
            mut _world.functions.insert(info.key, info)
            mut stated_laws.push(
              MethodName { name: info.name, key: info.key },
            )
          },
          None => (),
        }
        start += own
      }
      read := read_methods(
        mut _world,
        context,
        all_binders,
        generics,
        start,
        methods,
        TraitMethod { _trait: key },
      )!
      mut _world.traits.insert(
        key,
        TraitInfo {
          key,
          name,
          public: _definition.public,
          generics,
          defaults,
          supertraits: parents,
          methods: read,
          laws: stated_laws,
          models: stored_models,
        },
      )
    },
    Impl { type_parameters, _trait: implemented, target, methods, .. } => {
      generics := len(type_parameters)
      outer := ReadContext {
        ...base,
        binders: slice(all_binders, 0, generics),
      }
      target_type := stored_type(outer, target)!
      context := ReadContext { ...outer, self_type: target_type }
      mut implemented_key: Option[Key] = None
      mut arguments: List[Type] = []
      match implemented {
        Some(applied) => match applied.form {
          Global { key: trait_key } => {
            implemented_key = trait_key
          },
          TypeApplication { generic, arguments: written } => match generic.form {
            Global { key: trait_key } => {
              implemented_key = trait_key
              arguments = stored_types(context, written)!
            },
            _ => return "an impl of something other than a trait",
          },
          _ => return "an impl of something other than a trait",
        },
        None => (),
      }
      read := read_methods(
        mut _world,
        context,
        all_binders,
        generics,
        generics,
        methods,
        ImplMethod { implementation: key },
      )!
      mut _world.impls.push(
        ImplInfo {
          key,
          module: _path,
          generics,
          bounds: bounds_of(outer)!,
          _trait: implemented_key,
          arguments,
          target: target_type,
          methods: read,
        },
      )
    },
    Constant { _type: declared, .. } => mut _world.constants.insert(
      key,
      ConstantInfo {
        key,
        name,
        public: _definition.public,
        _type: stored_type(base, declared)!,
      },
    ),
    Extern { .. } => match function_info(base, _definition, FreeFunction)! {
      Some(info) => mut _world.functions.insert(key, info),
      None => (),
    },
    Law { .. } => match function_info(base, _definition, FreeFunction)! {
      Some(info) => mut _world.functions.insert(key, info),
      None => (),
    },
    Test { .. } => (),
    Conflict { .. } => (),
  }
  ()
}

/// The type parameters among a definition's nodes, in order.
fn type_parameters_in(_ordered: List[walk.Node]) -> List[TypeParameter] {
  mut found: List[TypeParameter] = []
  for node in _ordered {
    match node {
      walk.TypeParameterNode(parameter) => mut found.push(parameter),
      _ => (),
    }
  }
  found
}

fn function_info(
  _context: ReadContext,
  _definition: Definition,
  _home: FunctionHome,
) -> Result[Option[FunctionInfo], String] {
  match _definition.form {
    Extern { parameters, result, .. } => Ok(Some(signature_info(
      _context,
      _definition,
      parameters,
      stored_type(_context, result)!,
    )!)),
    Law { parameters, .. } => Ok(Some(signature_info(
      _context,
      _definition,
      parameters,
      TypeTuple { elements: [] },
    )!)),
    Function { parameters, result, body, .. } => {
      mut read: List[ParameterInfo] = []
      for parameter in parameters {
        id := parameter.id or 1
        mut read.push(
          ParameterInfo {
            key: key_in(_context, id),
            name: name_in(_context, id),
            _type: stored_type(_context, parameter._type)!,
            mode: parameter.mode,
            has_default: parameter.default is Some(_),
          },
        )
      }
      has_self := match get(read, 0) {
        Some(first) => first.name == "self",
        None => false,
      }
      Ok(FunctionInfo {
        key: key_in(_context, _definition.id),
        name: name_in(_context, _definition.id),
        public: _definition.public,
        generics: len(_context.binders),
        bounds: bounds_of(_context)!,
        parameters: read,
        result: stored_type(_context, result)!,
        has_self,
        has_body: body is Some(_),
        home: _home,
      })
    },
    _ => Ok(None),
  }
}

/// What a call needs of a law or an extern: its parameters. A law gives `()`.
fn signature_info(
  _context: ReadContext,
  _definition: Definition,
  _parameters: List[Parameter],
  _result: Type,
) -> Result[FunctionInfo, String] {
  mut read: List[ParameterInfo] = []
  for parameter in _parameters {
    id := parameter.id or 1
    mut read.push(
      ParameterInfo {
        key: key_in(_context, id),
        name: name_in(_context, id),
        _type: stored_type(_context, parameter._type)!,
        mode: parameter.mode,
        has_default: parameter.default is Some(_),
      },
    )
  }
  FunctionInfo {
    key: key_in(_context, _definition.id),
    name: name_in(_context, _definition.id),
    public: _definition.public,
    generics: len(_context.binders),
    bounds: bounds_of(_context)!,
    parameters: read,
    result: _result,
    has_self: false,
    has_body: true,
    home: FreeFunction,
  }
}

fn key_in(_context: ReadContext, _id: Id) -> Key {
  Key { module: _context.module, id: _id }
}

fn name_in(_context: ReadContext, _id: Id) -> String {
  _context.names.get(_id) or ""
}

/// The type a stored type expression stands for.
fn stored_type(
  _context: ReadContext,
  _expression: Expression,
) -> Result[Type, String] {
  match _expression.form {
    Global { key } => TypeNamed { key, arguments: [] },
    TypeApplication { generic, arguments } => match generic.form {
      Global { key } => TypeNamed {
        key,
        arguments: stored_types(_context, arguments)!,
      },
      _ => "a type application of something other than a named type",
    },
    Local { binder } => {
      mut index := 0
      for candidate in _context.binders {
        if candidate == binder {
          return TypeGeneric { index }
        }
        index += 1
      }
      "a type that names a local which is no type parameter"
    },
    SelfType => match _context.self_type {
      Some(declared) => Ok(declared),
      None => Err("`Self` outside a trait or an impl"),
    },
    RecordType { fields, open } => {
      mut read: List[RecordField] = []
      for field in fields {
        mut read.push(
          RecordField {
            name: name_in(_context, field.id),
            _type: stored_type(_context, field._type)!,
          },
        )
      }
      TypeRecord { fields: read, open }
    },
    TupleType { elements } => TypeTuple { elements: stored_types(_context, elements)! },
    SumType { members } => TypeSum { members: stored_types(_context, members)! },
    FunctionType { parameters, result } => {
      mut read: List[FunctionParameter] = []
      mut position := 0
      for parameter in parameters {
        name := match parameter.id {
          Some(id) => _context.names.get(id) or f"_{position}",
          None => f"_{position}",
        }
        mut read.push(
          FunctionParameter {
            name,
            _type: stored_type(_context, parameter._type)!,
            mode: parameter.mode,
          },
        )
        position += 1
      }
      TypeFunction {
        parameters: read,
        result: stored_type(_context, result)!,
      }
    },
    Refinement { base, .. } => TypeRefined {
      base: stored_type(_context, base)!,
      source: _expression,
    },
    _ => "an expression that is no type (type functions and value arguments are not built yet)",
  }
}

fn stored_types(
  _context: ReadContext,
  _expressions: List[Expression],
) -> Result[List[Type], String] {
  mut read: List[Type] = []
  for expression in _expressions {
    mut read.push(stored_type(_context, expression)!)
  }
  read
}

/// The bounds of each type parameter in scope.
fn bounds_of(_context: ReadContext) -> Result[List[List[Bound]], String] {
  mut all: List[List[Bound]] = []
  for binder in _context.binders {
    mut bounds: List[Bound] = []
    mut place := 0
    for candidate in _context.all_binders {
      if candidate == binder {
        match get(_context.all_parameters, place) {
          Some(parameter) => {
            for bound in parameter.bounds {
              match bound.form {
                Global { key } => mut bounds.push(
                  TraitBound { _trait: key, arguments: [] },
                ),
                TypeApplication { generic, arguments } => match generic.form {
                  Global { key } => mut bounds.push(
                    TraitBound {
                      _trait: key,
                      arguments: stored_types(_context, arguments)!,
                    },
                  ),
                  _ => return "a bound that is no trait",
                },
                RecordType { .. } => mut bounds.push(
                  RecordBound {
                    _type: stored_type(_context, bound)!,
                  },
                ),
                _ => return "a bound that is neither a trait nor a record",
              }
            }
          },
          None => (),
        }
      }
      place += 1
    }
    mut all.push(bounds)
  }
  all
}

fn stored_fields(
  _context: ReadContext,
  _fields: List[Field],
) -> Result[List[FieldInfo], String] {
  mut read: List[FieldInfo] = []
  for field in _fields {
    mut read.push(
      FieldInfo {
        key: key_in(_context, field.id),
        name: name_in(_context, field.id),
        public: field.public,
        _type: stored_type(_context, field._type)!,
        has_default: field.default is Some(_),
      },
    )
  }
  read
}

fn type_parameter_count(_definition: Definition) -> Int {
  match _definition.form {
    Function { type_parameters, .. } => len(type_parameters),
    Law { type_parameters, .. } => len(type_parameters),
    _ => 0,
  }
}

/// Reads the methods of a trait or an impl. `cursor` is how many of the
/// definition's type parameters come before the first method's own.
fn read_methods(
  mut _world: World,
  _context: ReadContext,
  _all_binders: List[Int],
  _outer: Int,
  _start: Int,
  _methods: List[Definition],
  _home: FunctionHome,
) -> Result[List[MethodName], String] {
  mut cursor := _start
  mut read: List[MethodName] = []
  for method in _methods {
    own := type_parameter_count(method)
    binders := slice(_all_binders, 0, _outer)
      + slice(_all_binders, cursor, cursor + own)
    cursor += own
    match function_info(ReadContext { ..._context, binders }, method, _home)! {
      Some(info) => {
        mut _world.functions.insert(info.key, info)
        mut read.push(MethodName { name: info.name, key: info.key })
      },
      None => (),
    }
  }
  read
}
