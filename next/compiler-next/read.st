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
  all_binders: List[
    Int,
  ], // every type parameter of the definition, with its node index
  all_parameters: List[TypeParameter],
}

/// Puts a module's names in the world.
pub fn read_names(mut world: World, path: ModulePath, module: Module) {
  if !world.modules.contains(path) {
    mut world.modules.push(path)
  }
  mut world.module_names.insert(key: path, value: entries_of(path, module))
  for id in module.names.keys() {
    mut world.names.insert(
      key: Key { module: path, id },
      value: module.names.get(id) or "",
    )
  }
}

/// The entry of each name a module defines: its definitions and the types and
/// atoms its sums declare.
pub fn entries_of(path: ModulePath, module: Module) -> Dict[String, Entry] {
  mut entries: Dict[String, Entry] = Dict {}
  for definition in module.definitions {
    key := Key { module: path, id: definition.id }
    name := module.names.get(definition.id) or ""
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
                  key: module.names.get(id) or "",
                  value: Entry {
                    key: Key { module: path, id },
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
        key: name,
        value: Entry { key, public: definition.public, kind: known },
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
  mut world: World,
  path: ModulePath,
  module: Module,
) -> List[String] {
  mut kept: List[ImplInfo] = []
  for implementation in world.impls {
    if implementation.module != path {
      mut kept.push(implementation)
    }
  }
  mut world.impls = kept
  mut problems: List[String] = []
  for definition in module.definitions {
    match read_definition(mut world, path, module, definition) {
      Ok(_) => (),
      Err(message) => mut problems.push(
        f"{module.names.get(definition.id) or "an impl"}: {message}",
      ),
    }
  }
  problems
}

fn read_definition(
  mut world: World,
  path: ModulePath,
  module: Module,
  definition: Definition,
) -> Result[(), String] {
  all_binders := type_parameter_indices(nodes(definition))
  key := Key { module: path, id: definition.id }
  name := module.names.get(definition.id) or ""
  base := ReadContext {
    module: path,
    names: module.names,
    binders: all_binders,
    self_type: None,
    all_binders,
    all_parameters: type_parameters_in(nodes(definition)),
  }
  match definition.form {
    Function { .. } => match function_info(
      context: base,
      definition,
      home: FreeFunction,
    )! {
      Some(info) => mut world.functions.insert(key, value: info),
      None => (),
    },
    TypeDefinition { distinct_: is_distinct, type_parameters, value } => {
      generics := type_parameters.len()
      shape: TypeShape = match value.form {
        Hole { .. } => PrimitiveShape,
        RecordType { fields, .. } => RecordShape {
          fields: stored_fields(context: base, fields)!,
        },
        TupleType { elements } => TupleShape {
          elements: stored_types(context: base, expressions: elements)!,
        },
        SumType { members } => {
          mut read: List[Type] = []
          for member in members {
            match member.form {
              Named { id, inner } => {
                payload: Payload = match inner.form {
                  RecordType { fields, .. } => RecordPayload {
                    fields: stored_fields(context: base, fields)!,
                  },
                  TupleType { elements } => TuplePayload {
                    elements: stored_types(
                      context: base,
                      expressions: elements,
                    )!,
                  },
                  _ => WrapperPayload {
                    inner: stored_type(context: base, expression: inner)!,
                  },
                }
                member_key := Key { module: path, id }
                mut world.members.insert(
                  key: member_key,
                  value: MemberInfo {
                    key: member_key,
                    name: module.names.get(id) or "",
                    public: definition.public,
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
                member_key := Key { module: path, id }
                mut world.members.insert(
                  key: member_key,
                  value: MemberInfo {
                    key: member_key,
                    name: module.names.get(id) or "",
                    public: definition.public,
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
              _ => mut read.push(
                stored_type(context: base, expression: member)!,
              ),
            }
          }
          SumShape { members: read }
        },
        Refinement { base: refined, .. } => match refined.form {
          RecordType { fields, .. } => RecordShape {
            fields: stored_fields(context: base, fields)!,
          },
          _ => RefinementShape {
            base: stored_type(context: base, expression: refined)!,
          },
        },
        _ => if is_distinct {
          DistinctShape {
            underlying: stored_type(context: base, expression: value)!,
          }
        } else {
          RefinementShape {
            base: stored_type(context: base, expression: value)!,
          }
        },
      }
      mut variances: List[tree.Variance] = []
      for parameter in type_parameters {
        mut variances.push(parameter.variance)
      }
      mut world.types.insert(
        key,
        value: TypeInfo {
          key,
          name,
          public: definition.public,
          generics,
          variances,
          bounds: bounds_of(
            ReadContext {
              ...base,
              binders: all_binders.slice(from: 0, to: generics),
            },
          )!,
          distinct_: is_distinct,
          shape,
        },
      )
    },
    Trait { type_parameters, supertraits, models, laws, methods, .. } => {
      generics := type_parameters.len()
      context := ReadContext {
        ...base,
        binders: all_binders.slice(from: 0, to: generics),
        self_type: TypeGeneric { index: 0 },
      }
      mut defaults: List[Option[Type]] = []
      for type_parameter in type_parameters {
        match type_parameter.default {
          Some(default) => mut defaults.push(
            Some(stored_type(context, expression: default)!),
          ),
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
            name: name_in(context, id: model_declaration.id),
            key: key_in(context, id: model_declaration.id),
            type_: stored_type(context, expression: model_declaration.type_)!,
          },
        )
      }
      mut start := generics
      mut stated_laws: List[MethodName] = []
      for stated in laws {
        own := type_parameter_count(stated)
        match function_info(
          context: ReadContext {
            ...context,
            binders: all_binders.slice(from: 0, to: generics)
              + all_binders.slice(from: start, to: start + own),
          },
          definition: stated,
          home: FreeFunction,
        )! {
          Some(info) => {
            mut world.functions.insert(key: info.key, value: info)
            mut stated_laws.push(MethodName { name: info.name, key: info.key })
          },
          None => (),
        }
        start += own
      }
      read := read_methods(
        mut world,
        context,
        all_binders,
        outer: generics,
        start,
        methods,
        home: TraitMethod { trait_: key },
      )!
      mut world.traits.insert(
        key,
        value: TraitInfo {
          key,
          name,
          public: definition.public,
          generics,
          defaults,
          supertraits: parents,
          methods: read,
          laws: stated_laws,
          models: stored_models,
        },
      )
    },
    Impl { type_parameters, trait_: implemented, target, methods, .. } => {
      generics := type_parameters.len()
      outer := ReadContext {
        ...base,
        binders: all_binders.slice(from: 0, to: generics),
      }
      target_type := stored_type(context: outer, expression: target)!
      context := ReadContext { ...outer, self_type: target_type }
      mut implemented_key: Option[Key] = None
      mut arguments: List[Type] = []
      match implemented {
        Some(applied) => match applied.form {
          Global { key: trait_key } => {
            implemented_key = Some(trait_key)
          },
          TypeApplication { generic, arguments: written } => match generic.form {
            Global { key: trait_key } => {
              implemented_key = Some(trait_key)
              arguments = stored_types(context, expressions: written)!
            },
            _ => return "an impl of something other than a trait",
          },
          _ => return "an impl of something other than a trait",
        },
        None => (),
      }
      read := read_methods(
        mut world,
        context,
        all_binders,
        outer: generics,
        start: generics,
        methods,
        home: ImplMethod { implementation: key },
      )!
      mut world.impls.push(
        ImplInfo {
          key,
          module: path,
          generics,
          bounds: bounds_of(outer)!,
          trait_: implemented_key,
          arguments,
          target: target_type,
          methods: read,
        },
      )
    },
    Constant { type_: declared, .. } => mut world.constants.insert(
      key,
      value: ConstantInfo {
        key,
        name,
        public: definition.public,
        type_: stored_type(context: base, expression: declared)!,
      },
    ),
    Extern { .. } => match function_info(
      context: base,
      definition,
      home: FreeFunction,
    )! {
      Some(info) => mut world.functions.insert(key, value: info),
      None => (),
    },
    Law { .. } => match function_info(
      context: base,
      definition,
      home: FreeFunction,
    )! {
      Some(info) => mut world.functions.insert(key, value: info),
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
  context: ReadContext,
  definition: Definition,
  home: FunctionHome,
) -> Result[Option[FunctionInfo], String] {
  match definition.form {
    Extern { parameters, result, .. } => Ok(
      Some(
        signature_info(
          context,
          definition,
          parameters,
          result: stored_type(context, expression: result)!,
        )!,
      ),
    ),
    Law { parameters, .. } => Ok(
      Some(
        signature_info(
          context,
          definition,
          parameters,
          result: TypeTuple { elements: [] },
        )!,
      ),
    ),
    Function { parameters, result, body, .. } => {
      mut read: List[ParameterInfo] = []
      for parameter in parameters {
        id := parameter.id or 1
        mut read.push(
          ParameterInfo {
            key: key_in(context, id),
            name: name_in(context, id),
            type_: stored_type(context, expression: parameter.type_)!,
            mode: parameter.mode,
            has_default: parameter.default is Some(_),
          },
        )
      }
      has_self := match read.get(0) {
        Some(first) => first.name == "self",
        None => false,
      }
      Ok(
        Some(
          FunctionInfo {
            key: key_in(context, id: definition.id),
            name: name_in(context, id: definition.id),
            public: definition.public,
            generics: context.binders.len(),
            bounds: bounds_of(context)!,
            parameters: read,
            result: stored_type(context, expression: result)!,
            has_self,
            has_body: body is Some(_),
            home,
          },
        ),
      )
    },
    _ => Ok(None),
  }
}

/// What a call needs of a law or an extern: its parameters. A law gives `()`.
fn signature_info(
  context: ReadContext,
  definition: Definition,
  parameters: List[Parameter],
  result: Type,
) -> Result[FunctionInfo, String] {
  mut read: List[ParameterInfo] = []
  for parameter in parameters {
    id := parameter.id or 1
    mut read.push(
      ParameterInfo {
        key: key_in(context, id),
        name: name_in(context, id),
        type_: stored_type(context, expression: parameter.type_)!,
        mode: parameter.mode,
        has_default: parameter.default is Some(_),
      },
    )
  }
  FunctionInfo {
    key: key_in(context, id: definition.id),
    name: name_in(context, id: definition.id),
    public: definition.public,
    generics: context.binders.len(),
    bounds: bounds_of(context)!,
    parameters: read,
    result,
    has_self: false,
    has_body: true,
    home: FreeFunction,
  }
}

fn key_in(context: ReadContext, id: Id) -> Key {
  Key { module: context.module, id }
}

fn name_in(context: ReadContext, id: Id) -> String {
  context.names.get(id) or ""
}

/// The type a stored type expression stands for.
fn stored_type(
  context: ReadContext,
  expression: Expression,
) -> Result[Type, String] {
  match expression.form {
    Global { key } => TypeNamed { key, arguments: [] },
    TypeApplication { generic, arguments } => match generic.form {
      Global { key } => TypeNamed {
        key,
        arguments: stored_types(context, expressions: arguments)!,
      },
      _ => "a type application of something other than a named type",
    },
    Local { binder } => {
      mut index := 0
      for candidate in context.binders {
        if candidate == binder {
          return TypeGeneric { index }
        }
        index += 1
      }
      "a type that names a local which is no type parameter"
    },
    SelfType => match context.self_type {
      Some(declared) => declared,
      None => "`Self` outside a trait or an impl",
    },
    RecordType { fields, open } => {
      mut read: List[RecordField] = []
      for field in fields {
        mut read.push(
          RecordField {
            name: name_in(context, id: field.id),
            type_: stored_type(context, expression: field.type_)!,
          },
        )
      }
      TypeRecord { fields: read, open }
    },
    TupleType { elements } => TypeTuple {
      elements: stored_types(context, expressions: elements)!,
    },
    SumType { members } => TypeSum {
      members: stored_types(context, expressions: members)!,
    },
    FunctionType { parameters, result } => {
      mut read: List[FunctionParameter] = []
      mut position := 0
      for parameter in parameters {
        name := match parameter.id {
          Some(id) => context.names.get(id) or f"_{position}",
          None => f"_{position}",
        }
        mut read.push(
          FunctionParameter {
            name,
            type_: stored_type(context, expression: parameter.type_)!,
            mode: parameter.mode,
          },
        )
        position += 1
      }
      TypeFunction {
        parameters: read,
        result: stored_type(context, expression: result)!,
      }
    },
    Refinement { base, .. } => TypeRefined {
      base: stored_type(context, expression: base)!,
      source: expression,
    },
    _ => "an expression that is no type (type functions and value arguments are not built yet)",
  }
}

fn stored_types(
  context: ReadContext,
  expressions: List[Expression],
) -> Result[List[Type], String] {
  mut read: List[Type] = []
  for expression in expressions {
    mut read.push(stored_type(context, expression)!)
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
        match _context.all_parameters.get(place) {
          Some(parameter) => {
            for bound in parameter.bounds {
              match bound.form {
                Global { key } => mut bounds.push(
                  TraitBound { trait_: key, arguments: [] },
                ),
                TypeApplication { generic, arguments } => match generic.form {
                  Global { key } => mut bounds.push(
                    TraitBound {
                      trait_: key,
                      arguments: stored_types(
                        context: _context,
                        expressions: arguments,
                      )!,
                    },
                  ),
                  _ => return "a bound that is no trait",
                },
                RecordType { .. } => mut bounds.push(
                  RecordBound {
                    type_: stored_type(context: _context, expression: bound)!,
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
  context: ReadContext,
  fields: List[Field],
) -> Result[List[FieldInfo], String] {
  mut read: List[FieldInfo] = []
  for field in fields {
    mut read.push(
      FieldInfo {
        key: key_in(context, id: field.id),
        name: name_in(context, id: field.id),
        public: field.public,
        type_: stored_type(context, expression: field.type_)!,
        has_default: field.default is Some(_),
      },
    )
  }
  read
}

fn type_parameter_count(_definition: Definition) -> Int {
  match _definition.form {
    Function { type_parameters, .. } => type_parameters.len(),
    Law { type_parameters, .. } => type_parameters.len(),
    _ => 0,
  }
}

/// Reads the methods of a trait or an impl. `cursor` is how many of the
/// definition's type parameters come before the first method's own.
fn read_methods(
  mut world: World,
  context: ReadContext,
  all_binders: List[Int],
  outer, start: Int,
  methods: List[Definition],
  home: FunctionHome,
) -> Result[List[MethodName], String] {
  mut cursor := start
  mut read: List[MethodName] = []
  for method in methods {
    own := type_parameter_count(method)
    binders := all_binders.slice(from: 0, to: outer)
      + all_binders.slice(from: cursor, to: cursor + own)
    cursor += own
    match function_info(
      context: ReadContext { ...context, binders },
      definition: method,
      home,
    )! {
      Some(info) => {
        mut world.functions.insert(key: info.key, value: info)
        mut read.push(MethodName { name: info.name, key: info.key })
      },
      None => (),
    }
  }
  read
}
