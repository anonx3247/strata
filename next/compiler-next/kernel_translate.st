//! The translation from the stored tree to the kernel (SPEC.md section 8.5): type definitions to inductive types, terminating functions to definitions through recursors, laws to statements, written proofs to the kernel's steps. Untrusted: every type, definition and proof it makes is checked by `kernel_core` as it is added, and a law is proven only when `kernel_core.prove` gives its theorem.

use tree.{SelfValue, Move, Module, ModulePath, Key, Id, NodeKey, Definition, Expression, Pattern, Statement, Arm, Parameter, TypeParameter, Argument, Function, TypeDefinition, Trait, Law, Integer, Small, Local, Global, SelfType, Call, Lambda, Construct, RecordLiteral, Tuple, ListLiteral, FieldAccess, TupleElement, Text, Large, Block, If, Match, And, Or, Implies, Iff, Not, It, RecordType, TupleType, Named, Atom, SumType, FunctionType, Refinement, TypeApplication, Static, Bound, Value, Bind, Evaluate, Assign, Simplify, Fact, Unfold, Witness, Assume, Lemma, Calc, Decide, Arithmetic, Nonlinear, Bits, Compute, Auto, Wildcard, Binding, LiteralPattern, NamedPattern, RecordPattern, ListPattern, TuplePattern, For}

use program.{Package}

use verdict.{Verdict, Proven, FailedProof, Unknown, NotEncoded, Kernel}

use walk.{Node, ExpressionNode, PatternNode, StatementNode, ParameterNode, TypeParameterNode, ContractNode, children, size}

use lower_index.{Index, FunctionEntry, build_index, entry_of, name_of, key_text, module_text, head_key, core_key}

use lower_layout.{function_layouts}

use kernel_core.{Theorem, basis_of, check, statement_of, proof_of, default_fuel}

use kernel_names.{
  NamedTerm, Name, Number, Applied, FunctionOf, MatchOn, NamedArm, Library, ProofError, call, for_all,
  function_of, implies, equals, with_definition, with_admitted, with_declaration, with_inductive, with_inductive_group,
}

use kernel_decisions.{decision_library, at_most_value}

use kernel_steps.{
  Step, CalcLink, ProofArm, proven, step_simplify, step_fact, step_unfold, step_witness, step_assume, step_lemma,
  step_calc, calc_link, step_decide, step_match, step_match_value, step_arm, step_cases,
}

/// A constructor as the translation knows it: its name in the library, its fields' names, and which fields are of the type itself.
type ConstructorInfo = { name: String, fields: List[String], recursive: List[Bool] }

/// An inductive type made from a type definition.
type TypeInfo = { name: String, constructors: List[ConstructorInfo] }

/// A member of a sum: its type's key text and its place among the constructors.
type MemberInfo = { owner: String, position: Int }

/// What has been translated so far: the library, and what each key became.
pub type Translator = {
  pub library: Library,
  index: Index,
  types: Dict[String, TypeInfo],
  members: Dict[String, MemberInfo],
  functions: Dict[String, String],
  laws: Dict[String, Theorem],
  busy: List[String],
  /// The types being made, the innermost last.
  making: List[String],
  /// The types being made together, as one group.
  together: List[String],
  /// The library name of each container at a type of its own group: `List<key>` for a `List[T]` held inside `T`'s group.
  specialized: Dict[String, String],
  /// The `Bool`-valued equality of each type it was asked at: the type's text, and the library name of the function.
  sames: Dict[String, String],
}

/// Where the translation is in one definition: the next node's index (SPEC.md 3.1), the kernel name of each binder passed, the induction hypothesis each matched field brings, the function or law that may call itself, and what `it` and `Self` stand for.
type Frame = {
  module: Module,
  path: ModulePath,
  definition: Id,
  next: Int,
  binders: Dict[Int, String],
  again: Dict[Int, String],
  own: String,
  subject: Int,
  it_name: String,
  self_name: String,
}


fn unsupported(_what: String) -> ProofError {
  ProofError { step: "translate", goal: "", reason: f"{_what} is not translated to the kernel yet" }
}

fn frame_of(_module: Module, _path: ModulePath, _definition: Id) -> Frame {
  Frame {
    module: _module,
    path: _path,
    definition: _definition,
    next: 0,
    binders: Dict {},
    again: Dict {},
    own: "",
    subject: -1,
    it_name: "it",
    self_name: "Self",
  }
}

/// The translator for some stored packages, core among them, starting from the base library.
pub fn translator_for(_packages: List[Package]) -> Result[Translator, ProofError] {
  library := decision_library()!
  index := build_index(_packages)
  mut types: Dict[String, TypeInfo] = Dict {}
  mut members: Dict[String, MemberInfo] = Dict {}
  match core_key(index, "types", "Bool") {
    Some(key) => {
      mut types.insert(
        key_text(key),
        TypeInfo {
          name: "Bool",
          constructors: [
            ConstructorInfo { name: "true", fields: [], recursive: [] },
            ConstructorInfo { name: "false", fields: [], recursive: [] },
          ],
        },
      )
      match core_key(index, "types", "True") {
        Some(member) => {
          mut members.insert(key_text(member), MemberInfo { owner: key_text(key), position: 0 })
        },
        None => {},
      }
      match core_key(index, "types", "False") {
        Some(member) => {
          mut members.insert(key_text(member), MemberInfo { owner: key_text(key), position: 1 })
        },
        None => {},
      }
    },
    None => {},
  }
  match core_key(index, "collections", "List") {
    Some(key) => {
      mut types.insert(
        key_text(key),
        TypeInfo {
          name: "List",
          constructors: [
            ConstructorInfo { name: "empty", fields: [], recursive: [] },
            ConstructorInfo { name: "prepend", fields: ["head", "tail"], recursive: [false, true] },
          ],
        },
      )
    },
    None => {},
  }
  Ok(Translator { library, index, types, members, functions: Dict {}, laws: Dict {}, busy: [], making: [], together: [], specialized: Dict {}, sames: Dict {} })
}

fn qualified(_t: Translator, _key: Key) -> String {
  module_text(_key.module) + "." + name_of(_t.index, _key)
}

fn top_definition(_t: Translator, _key: Key) -> Option[(Module, Definition)] {
  module := _t.index.modules.get(module_text(_key.module))?
  for definition in module.definitions {
    if definition.id == _key.id {
      return Some((module, definition))
    }
  }
  None
}

/// The name a field was declared with.
fn field_name(_t: Translator, _field: Key) -> String {
  match _t.index.modules.get(module_text(_field.module)) {
    Some(module) => module.names.get(_field.id) or name_of(_t.index, _field),
    None => name_of(_t.index, _field),
  }
}

fn local_name(_frame: Frame, _index: Int) -> String {
  _frame.module.local_names.get(NodeKey { definition: _frame.definition, node: _index }) or f"local{_index}"
}

fn bound_name(_frame: Frame, _binder: Int) -> String {
  _frame.binders.get(_binder) or f"local{_binder}"
}

fn parameter_name(_frame: Frame, _parameter: Parameter, _index: Int) -> String {
  match _parameter.id {
    Some(id) => _frame.module.names.get(id) or local_name(_frame, _index),
    None => local_name(_frame, _index),
  }
}

/// The range of a machine integer type of core, by its qualified name.
fn machine_range(_name: String) -> Option[(Int, Int)] {
  if _name == "core:numbers.u8" {
    Some((0, 255))
  } else if _name == "core:numbers.u16" {
    Some((0, 65535))
  } else if _name == "core:numbers.u32" {
    Some((0, 4294967295))
  } else if _name == "core:numbers.u64" {
    Some((0, 18446744073709551615))
  } else if _name == "core:numbers.s8" {
    Some((-128, 127))
  } else if _name == "core:numbers.s16" {
    Some((-32768, 32767))
  } else if _name == "core:numbers.s32" {
    Some((-2147483648, 2147483647))
  } else if _name == "core:numbers.s64" {
    Some((-9223372036854775808, 9223372036854775807))
  } else {
    None
  }
}

/// The kernel type a named type stands for, made on the way when it is new. A type that can't be made is a type about which nothing is known.
fn named_type(mut _t: Translator, _key: Key) -> Result[NamedTerm, ProofError] {
  match named_type_made(mut _t, _key) {
    Ok(term) => Ok(term),
    Err(error) => {
      if contains(error.reason, "refers to itself") {
        return Err(error)
      }
      name := qualified(_t, _key)
      mut statement := Name("Type")
      match top_definition(_t, _key) {
        Some(found) => match found.1.form {
          TypeDefinition { type_parameters, .. } => {
            for parameter in type_parameters {
              statement = implies(Name("Type"), statement)
            }
          },
          _ => {
            return Err(error)
          },
        },
        None => {
          return Err(error)
        },
      }
      library := with_declaration(_t.library, name, statement)!
      mut _t.library = library
      mut _t.types.insert(key_text(_key), TypeInfo { name, constructors: [] })
      Ok(Name(name))
    },
  }
}

fn named_type_made(mut _t: Translator, _key: Key) -> Result[NamedTerm, ProofError] {
  name := qualified(_t, _key)
  if name == "core:numbers.Int" || machine_range(name) is Some(_) {
    return Ok(Name("Integer"))
  }
  if name == "core:types.Type" {
    return Ok(Name("Type"))
  }
  text := key_text(_key)
  for family in [("Dict", 2), ("Set", 1)] {
    if name == f"core:collections.{family.0}" || name == f"core:collections.{family.0}Of" {
      opaque := f"core:collections.{family.0}"
      if !_t.types.contains(opaque) {
        mut statement := Name("Type")
        for position in 0..family.1 {
          statement = implies(Name("Type"), statement)
        }
        library := with_declaration(_t.library, opaque, statement)!
        mut _t.library = library
        mut _t.types.insert(opaque, TypeInfo { name: opaque, constructors: [] })
      }
      return Ok(Name(opaque))
    }
  }
  match _t.members.get(text) {
    Some(member) => match _t.types.get(member.owner) {
      Some(info) => {
        return Ok(Name(info.name))
      },
      None => {},
    },
    None => {},
  }
  match _t.types.get(text) {
    Some(info) => {
      if _t.making.contains(text) && _t.making.last() != Some(text) && !_t.together.contains(text) {
        return Err(unsupported(f"`{name}`, a type that refers to itself through another type,"))
      }
      return Ok(Name(info.name))
    },
    None => {},
  }
  if name == "core:text.String" {
    library := with_inductive(_t.library, "String", [], 0, [("String.of", [("bytes", call("List", [Name("Integer")]))])])!
    mut _t.library = library
    mut _t.types.insert(text, TypeInfo { name: "String", constructors: [ConstructorInfo { name: "String.of", fields: ["bytes"], recursive: [false] }] })
    return Ok(Name("String"))
  }
  looked := top_definition(_t, _key)
  match looked {
    Some(found) => match found.1.form {
      TypeDefinition { type_parameters, value, .. } => match value.form {
        SumType { members } => {
          plan := group_for(_t, _key)
          if len(plan.0) > 1 || len(plan.1) > 0 {
            added_group(mut _t, plan.0, plan.1)!
          } else {
            added_type(mut _t, found.0, _key, found.1.id, type_parameters, members)!
          }
          Ok(Name(name))
        },
        RecordType { .. } => {
          plan := group_for(_t, _key)
          if len(plan.0) > 1 || len(plan.1) > 0 {
            added_group(mut _t, plan.0, plan.1)!
          } else {
            added_type(mut _t, found.0, _key, found.1.id, type_parameters, [value])!
          }
          Ok(Name(name))
        },
        _ => {
          if len(type_parameters) > 0 {
            return Err(unsupported(f"the generic alias `{name}`"))
          }
          type_term(mut _t, frame_of(found.0, _key.module, found.1.id), value)
        },
      },
      _ => Err(unsupported(f"`{name}` as a type")),
    },
    None => Err(unsupported(f"the type `{name}`, a member declared by another sum or a definition not found,")),
  }
}

/// Adds the inductive type of a sum or a record: one constructor per member, a member's record or tuple as its fields. A type that can't be made leaves no trace.
fn added_type(
  mut _t: Translator,
  _module: Module,
  _key: Key,
  _definition: Id,
  _type_parameters: List[TypeParameter],
  _members: List[Expression],
) -> Result[(), ProofError] {
  text := key_text(_key)
  mut _t.types.insert(text, TypeInfo { name: qualified(_t, _key), constructors: [] })
  mut _t.making.push(text)
  result := added_type_inside(mut _t, _module, _key, _definition, _type_parameters, _members)
  _ := mut _t.making.pop()
  if result is Err(_) {
    mut _t.types.remove(text)
  }
  result
}

fn added_type_inside(
  mut _t: Translator,
  _module: Module,
  _key: Key,
  _definition: Id,
  _type_parameters: List[TypeParameter],
  _members: List[Expression],
) -> Result[(), ProofError] {
  name := qualified(_t, _key)
  text := key_text(_key)
  mut frame := frame_of(_module, _key.module, _definition)
  mut parameters: List[(String, NamedTerm)] = []
  for type_parameter in _type_parameters {
    index := frame.next + size(TypeParameterNode(type_parameter)) - 1
    parameter := local_name(frame, index)
    mut frame.binders.insert(index, parameter)
    mut parameters.push((parameter, Name("Type")))
    mut frame.next = index + 1
  }
  made := constructors_of(mut _t, _module, _key, frame, _members, [name])!
  constructors := made.0
  infos := made.1
  library := with_inductive(_t.library, name, parameters, 0, constructors)!
  mut _t.library = library
  mut _t.types.insert(text, TypeInfo { name, constructors: infos })
  Ok(())
}

/// The constructors of a type definition's members: for the library, and as the translation knows them. A field is recursive when its type is one of `group`, the library names of the types being made together.
fn constructors_of(
  mut _t: Translator,
  _module: Module,
  _key: Key,
  _frame: Frame,
  _members: List[Expression],
  _group: List[String],
) -> Result[(List[(String, List[(String, NamedTerm)])], List[ConstructorInfo]), ProofError] {
  frame := _frame
  name := qualified(_t, _key)
  text := key_text(_key)
  mut constructors: List[(String, List[(String, NamedTerm)])] = []
  mut infos: List[ConstructorInfo] = []
  mut position := 0
  for member in _members {
    mut constructor := name + ".make"
    mut declared: List[(String, Expression)] = []
    match member.form {
      Named { id, inner } => {
        member_key := Key { module: _key.module, id }
        constructor = qualified(_t, member_key)
        mut _t.members.insert(key_text(member_key), MemberInfo { owner: text, position })
        match inner.form {
          RecordType { fields, .. } => {
            for field in fields {
              place := len(declared)
              mut declared.push((_module.names.get(field.id) or f"field{place}", field._type))
            }
          },
          TupleType { elements } => {
            for element in elements {
              place := len(declared)
              mut declared.push((f"item{place}", element))
            }
          },
          _ => {
            mut declared.push(("value", inner))
          },
        }
      },
      Atom { id } => {
        member_key := Key { module: _key.module, id }
        constructor = qualified(_t, member_key)
        mut _t.members.insert(key_text(member_key), MemberInfo { owner: text, position })
      },
      RecordType { fields, .. } => {
        mut _t.members.insert(text, MemberInfo { owner: text, position })
        for field in fields {
          place := len(declared)
              mut declared.push((_module.names.get(field.id) or f"field{place}", field._type))
        }
      },
      _ => {
        return Err(unsupported(f"a member of `{name}` that is a type declared elsewhere"))
      },
    }
    mut fields: List[(String, NamedTerm)] = []
    mut field_names: List[String] = []
    mut recursive: List[Bool] = []
    for field in declared {
      field_type := type_term(mut _t, frame, field.1)!
      mut fields.push((field.0, field_type))
      mut field_names.push(field.0)
      mut recursive.push(
        match field_type {
          Name(head) => _group.contains(head),
          Applied { function, .. } => match function {
            Name(head) => _group.contains(head),
            _ => false,
          },
          _ => false,
        },
      )
    }
    mut constructors.push((constructor, fields))
    mut infos.push(ConstructorInfo { name: constructor, fields: field_names, recursive })
    position += 1
  }
  Ok((constructors, infos))
}

/// Core's container a type is, at one named type: `List` or `Option`, and that type's key.
fn container_of(_t: Translator, _type: Expression) -> Option[(String, Key)] {
  given := stripped(_type)
  match given.form {
    TypeApplication { generic, arguments } => {
      if len(arguments) != 1 {
        return None
      }
      head := head_key(generic)?
      name := qualified(_t, head)
      mut container := ""
      if name == "core:collections.List" {
        container = "List"
      }
      if name == "core:types.Option" || name == "core:types.Some" || name == "core:types.None" {
        container = "Option"
      }
      if container == "" {
        return None
      }
      match stripped(arguments[0]).form {
        Global { key } => Some((container, key)),
        _ => None,
      }
    },
    _ => None,
  }
}

fn special_key(_container: String, _key: Key) -> String {
  f"{_container}<{key_text(_key)}>"
}

/// Whether a type is a container held inside its own type's group, made as a member of that group.
fn is_specialized(_t: Translator, _type: Expression) -> Bool {
  match container_of(_t, _type) {
    Some(usage) => _t.specialized.contains(special_key(usage.0, usage.1)),
    None => false,
  }
}

/// The members of a sum or record type definition with no type parameters.
fn plain_members(_t: Translator, _key: Key) -> Option[(Module, Definition, List[Expression])] {
  found := top_definition(_t, _key)?
  match found.1.form {
    TypeDefinition { type_parameters, value, .. } => {
      if len(type_parameters) > 0 {
        return None
      }
      match value.form {
        SumType { members } => Some((found.0, found.1, members)),
        RecordType { .. } => Some((found.0, found.1, [value])),
        _ => None,
      }
    },
    _ => None,
  }
}

/// The types of a type definition's fields.
fn field_types(_members: List[Expression]) -> List[Expression] {
  mut found: List[Expression] = []
  for member in _members {
    inner := match member.form {
      Named { inner: held, .. } => held,
      _ => member,
    }
    match inner.form {
      RecordType { fields, .. } => {
        for field in fields {
          mut found.push(field._type)
        }
      },
      TupleType { elements } => {
        found += elements
      },
      Atom { .. } => {},
      _ => {
        mut found.push(inner)
      },
    }
  }
  found
}

/// The sum and record types a type names, and core's containers it holds them in.
fn references(_t: Translator, _type: Expression, mut _types: List[Key], mut _uses: List[(String, Key)]) {
  given := stripped(_type)
  match container_of(_t, given) {
    Some(usage) => {
      if plain_members(_t, usage.1) is Some(_) {
        mut _uses.push(usage)
        mut _types.push(usage.1)
      }
      return ()
    },
    None => {},
  }
  match given.form {
    Global { key } => {
      if plain_members(_t, key) is Some(_) {
        mut _types.push(key)
      }
    },
    TypeApplication { generic, arguments } => {
      references(_t, generic, mut _types, mut _uses)
      for argument in arguments {
        references(_t, argument, mut _types, mut _uses)
      }
    },
    _ => {},
  }
}

/// Every type the fields of `key`'s type reach, through any number of types.
fn reached(_t: Translator, _key: Key) -> List[Key] {
  mut found: List[Key] = []
  mut texts: List[String] = []
  mut waiting: List[Key] = [_key]
  mut first := true
  while len(waiting) > 0 {
    next := (mut waiting.pop()) or _key
    text := key_text(next)
    if first || !texts.contains(text) {
      if !first {
        mut texts.push(text)
        mut found.push(next)
      }
      first = false
      match plain_members(_t, next) {
        Some(definition) => {
          mut uses: List[(String, Key)] = []
          for field in field_types(definition.2) {
            references(_t, field, mut waiting, mut uses)
          }
        },
        None => {},
      }
    }
  }
  found
}

/// The types that must be made together with `key`'s: those it reaches that reach it back, itself first, and the containers that hold one of them inside another. A type that only holds itself directly is alone, with no containers.
fn group_for(_t: Translator, _key: Key) -> (List[Key], List[(String, Key)]) {
  own := key_text(_key)
  mut members: List[Key] = [_key]
  mut texts: List[String] = [own]
  for candidate in reached(_t, _key) {
    text := key_text(candidate)
    if !texts.contains(text) && reached(_t, candidate).map(back -> key_text(back)).contains(own) {
      mut members.push(candidate)
      mut texts.push(text)
    }
  }
  mut uses: List[(String, Key)] = []
  mut seen: List[String] = []
  for member in members {
    match plain_members(_t, member) {
      Some(definition) => {
        mut named: List[Key] = []
        mut held: List[(String, Key)] = []
        for field in field_types(definition.2) {
          references(_t, field, mut named, mut held)
        }
        for usage in held {
          special := special_key(usage.0, usage.1)
          if texts.contains(key_text(usage.1)) && !seen.contains(special) {
            mut seen.push(special)
            mut uses.push(usage)
          }
        }
      },
      None => {},
    }
  }
  (members, uses)
}

/// Adds the types of a group as inductive types made together, each container at one of them as a member of its own. A group that can't be made leaves no trace.
fn added_group(mut _t: Translator, _members: List[Key], _uses: List[(String, Key)]) -> Result[(), ProofError] {
  before := _t.together
  for member in _members {
    text := key_text(member)
    mut _t.types.insert(text, TypeInfo { name: qualified(_t, member), constructors: [] })
    mut _t.making.push(text)
    mut _t.together.push(text)
  }
  for usage in _uses {
    mut _t.specialized.insert(special_key(usage.0, usage.1), f"{usage.0}<{qualified(_t, usage.1)}>")
  }
  result := added_group_inside(mut _t, _members, _uses)
  for member in _members {
    _ := mut _t.making.pop()
    if result is Err(_) {
      mut _t.types.remove(key_text(member))
    }
  }
  if result is Err(_) {
    for usage in _uses {
      mut _t.specialized.remove(special_key(usage.0, usage.1))
      mut _t.types.remove(special_key(usage.0, usage.1))
    }
  }
  mut _t.together = before
  result
}

fn added_group_inside(mut _t: Translator, _members: List[Key], _uses: List[(String, Key)]) -> Result[(), ProofError] {
  mut names: List[String] = []
  for member in _members {
    mut names.push(qualified(_t, member))
  }
  for usage in _uses {
    mut names.push(f"{usage.0}<{qualified(_t, usage.1)}>")
  }
  mut declared: List[(String, List[(String, List[(String, NamedTerm)])])] = []
  mut infos: List[(String, TypeInfo)] = []
  for member in _members {
    definition := plain_members(_t, member) or {
      return Err(unsupported(f"`{qualified(_t, member)}`, a generic type that refers to itself through another type,"))
    }
    made := constructors_of(
      mut _t,
      definition.0,
      member,
      frame_of(definition.0, member.module, definition.1.id),
      definition.2,
      names,
    )!
    name := qualified(_t, member)
    mut declared.push((name, made.0))
    mut infos.push((key_text(member), TypeInfo { name, constructors: made.1 }))
  }
  for usage in _uses {
    name := f"{usage.0}<{qualified(_t, usage.1)}>"
    held := Name(qualified(_t, usage.1))
    if usage.0 == "List" {
      mut declared.push((name, [(f"{name}.empty", []), (f"{name}.prepend", [("head", held), ("tail", Name(name))])]))
      mut infos.push(
        (
          special_key(usage.0, usage.1),
          TypeInfo {
            name,
            constructors: [
              ConstructorInfo { name: f"{name}.empty", fields: [], recursive: [] },
              ConstructorInfo { name: f"{name}.prepend", fields: ["head", "tail"], recursive: [true, true] },
            ],
          },
        ),
      )
    } else {
      mut declared.push((name, [(f"{name}.Some", [("value", held)]), (f"{name}.None", [])]))
      mut infos.push(
        (
          special_key(usage.0, usage.1),
          TypeInfo {
            name,
            constructors: [
              ConstructorInfo { name: f"{name}.Some", fields: ["value"], recursive: [true] },
              ConstructorInfo { name: f"{name}.None", fields: [], recursive: [] },
            ],
          },
        ),
      )
    }
  }
  library := with_inductive_group(_t.library, declared)!
  mut _t.library = library
  for info in infos {
    mut _t.types.insert(info.0, info.1)
  }
  Ok(())
}

/// The kernel type of a stored type.
fn type_term(mut _t: Translator, _frame: Frame, _type: Expression) -> Result[NamedTerm, ProofError] {
  match _type.form {
    Global { key } => named_type(mut _t, key),
    TypeApplication { generic, arguments } => {
      match container_of(_t, _type) {
        Some(usage) => {
          _ := named_type(mut _t, usage.1)!
          match _t.specialized.get(special_key(usage.0, usage.1)) {
            Some(name) => {
              return Ok(Name(name))
            },
            None => {},
          }
        },
        None => {},
      }
      head := type_term(mut _t, _frame, generic)!
      mut resolved: List[NamedTerm] = []
      for argument in arguments {
        resolved_argument := type_term(mut _t, _frame, argument)!
        mut resolved.push(resolved_argument)
      }
      Ok(Applied { function: head, arguments: resolved })
    },
    Local { binder } => Ok(Name(bound_name(_frame, binder))),
    SelfType => Ok(Name(_frame.self_name)),
    Refinement { base, .. } => type_term(mut _t, _frame, base),
    FunctionType { parameters, result } => {
      mut built := type_term(mut _t, _frame, result)!
      for parameter in parameters.reversed() {
        domain := type_term(mut _t, _frame, parameter._type)!
        built = implies(domain, built)
      }
      Ok(built)
    },
    TupleType { elements } => if len(elements) == 0 {
      Ok(Name("True"))
    } else {
      info := tuple_info(mut _t, len(elements))!
      mut resolved: List[NamedTerm] = []
      for element in elements {
        one := type_term(mut _t, _frame, element)!
        mut resolved.push(one)
      }
      Ok(Applied { function: Name(info.name), arguments: resolved })
    },
    _ => Err(unsupported("this form of type")),
  }
}

/// The tuples of `count` elements as an inductive type with one constructor, made when first asked for.
fn tuple_info(mut _t: Translator, _count: Int) -> Result[TypeInfo, ProofError] {
  name := f"Tuple{_count}"
  match _t.types.get(name) {
    Some(info) => {
      return Ok(info)
    },
    None => {},
  }
  mut parameters: List[(String, NamedTerm)] = []
  mut fields: List[(String, NamedTerm)] = []
  mut names: List[String] = []
  mut recursive: List[Bool] = []
  for position in 0.._count {
    mut parameters.push((f"type{position}", Name("Type")))
    mut fields.push((f"item{position}", Name(f"type{position}")))
    mut names.push(f"item{position}")
    mut recursive.push(false)
  }
  library := with_inductive(_t.library, name, parameters, 0, [(f"{name}.make", fields)])!
  mut _t.library = library
  info := TypeInfo { name, constructors: [ConstructorInfo { name: f"{name}.make", fields: names, recursive }] }
  mut _t.types.insert(name, info)
  Ok(info)
}

/// The `Bool`-valued `==` of a type: the integers' own, or a function taken on the word of the compiler's structural equality, which decides equality (named in the basis of every theorem that uses it).
fn same_at(mut _t: Translator, _frame: Frame, _type: Expression) -> Result[NamedTerm, ProofError] {
  carrier := type_term(mut _t, _frame, _type)!
  if carrier == Name("Integer") {
    return Ok(Name("Integer.same_value"))
  }
  text := term_text(carrier) or {
    return Err(unsupported("`==` as a value on this type"))
  }
  match _t.sames.get(text) {
    Some(name) => {
      return Ok(Name(name))
    },
    None => {},
  }
  name := f"{text}.same"
  oracle := "structural equality"
  a := Name("a")
  b := Name("b")
  first := with_admitted(_t.library, oracle, name, implies(carrier, implies(carrier, Name("Bool")))) except error {
    return Err(unsupported("`==` as a value on a type that is not closed"))
  }
  second := with_admitted(
    first,
    oracle,
    f"{name}_reflexive",
    for_all([("a", carrier)], equals(Name("Bool"), call(name, [a, a]), Name("true"))),
  )!
  third := with_admitted(
    second,
    oracle,
    f"{name}_gives",
    for_all([("a", carrier), ("b", carrier)], implies(equals(Name("Bool"), call(name, [a, b]), Name("true")), equals(carrier, a, b))),
  )!
  mut _t.library = third
  mut _t.sames.insert(text, name)
  Ok(Name(name))
}

/// A type's kernel term as text, when it is a name or a name applied to such types.
fn term_text(_term: NamedTerm) -> Option[String] {
  match _term {
    Name(name) => Some(name),
    Applied { function, arguments } => {
      mut text := term_text(function)? + "["
      for position in 0..len(arguments) {
        if position > 0 {
          text += ", "
        }
        text += term_text(arguments[position])?
      }
      Some(text + "]")
    },
    _ => None,
  }
}

/// The rewrites every `simplify` knows: each `Bool`-valued equality of a value with itself is `true`.
fn known_rewrites(_t: Translator) -> List[NamedTerm] {
  mut found: List[NamedTerm] = [Name("Integer.same_value_reflexive")]
  for name in _t.sames.values() {
    mut found.push(Name(f"{name}_reflexive"))
  }
  found
}

/// The type arguments a stored type is applied to.
fn type_arguments(mut _t: Translator, _frame: Frame, _type: Option[Expression]) -> Result[List[NamedTerm], ProofError] {
  match _type {
    Some(given) => match given.form {
      TypeApplication { arguments, .. } => {
        if is_specialized(_t, given) {
          return Ok([])
        }
        mut resolved: List[NamedTerm] = []
        for argument in arguments {
          resolved_argument := type_term(mut _t, _frame, argument)!
          mut resolved.push(resolved_argument)
        }
        Ok(resolved)
      },
      Refinement { base, .. } => type_arguments(mut _t, _frame, Some(base)),
      TupleType { elements } => {
        mut resolved: List[NamedTerm] = []
        for element in elements {
          one := type_term(mut _t, _frame, element)!
          mut resolved.push(one)
        }
        Ok(resolved)
      },
      _ => Ok([]),
    },
    None => Ok([]),
  }
}

/// What is known of the inductive type a stored type names.
fn type_info(mut _t: Translator, _frame: Frame, _type: Option[Expression]) -> Result[TypeInfo, ProofError] {
  given := _type or {
    return Err(unsupported("a value with no type"))
  }
  _ := type_term(mut _t, _frame, given)!
  match stripped(given).form {
    TupleType { elements } => {
      if len(elements) > 0 {
        return tuple_info(mut _t, len(elements))
      }
    },
    _ => {},
  }
  match container_of(_t, given) {
    Some(usage) => match _t.types.get(special_key(usage.0, usage.1)) {
      Some(info) => {
        return Ok(info)
      },
      None => {},
    },
    None => {},
  }
  head := head_key(given) or {
    return Err(unsupported("a match on a value of this type"))
  }
  text := key_text(head)
  match _t.members.get(text) {
    Some(member) => match _t.types.get(member.owner) {
      Some(info) => Ok(info),
      None => Err(unsupported("a match on a value of this type")),
    },
    None => match _t.types.get(text) {
      Some(info) => Ok(info),
      None => Err(unsupported(f"a match on a `{qualified(_t, head)}`")),
    },
  }
}

/// The constructor at `position` of a type, when the type is made and has it.
fn constructor_of(_info: TypeInfo, _position: Int) -> Result[ConstructorInfo, ProofError] {
  if _position < 0 || _position >= len(_info.constructors) {
    return Err(unsupported(f"a member of `{_info.name}` used before the type is made, or of another type,"))
  }
  Ok(_info.constructors[_position])
}

fn stripped(_type: Expression) -> Expression {
  match _type.form {
    Refinement { base, .. } => stripped(base),
    _ => _type,
  }
}

/// Finds what each type parameter of a declared type stands for in an actual type.
fn bind_types(_declared: Expression, _actual: Expression, mut _found: Dict[Int, Expression]) {
  actual := stripped(_actual)
  match _declared.form {
    Local { binder } => {
      if !_found.contains(binder) {
        mut _found.insert(binder, actual)
      }
    },
    Refinement { base, .. } => bind_types(base, actual, mut _found),
    TypeApplication { arguments, .. } => match actual.form {
      TypeApplication { arguments: given, .. } => {
        for position in 0..len(arguments) {
          if position < len(given) {
            bind_types(arguments[position], given[position], mut _found)
          }
        }
      },
      _ => {},
    },
    FunctionType { parameters, result } => match actual.form {
      FunctionType { parameters: given, result: given_result } => {
        for position in 0..len(parameters) {
          if position < len(given) {
            bind_types(parameters[position]._type, given[position]._type, mut _found)
          }
        }
        bind_types(result, given_result, mut _found)
      },
      _ => {},
    },
    _ => {},
  }
}

/// The type arguments of a call: each type parameter of the callee (the nodes `type_parameters`), found by matching its parameters' declared types against the arguments' types.
fn call_type_arguments(
  mut _t: Translator,
  _frame: Frame,
  _type_parameters: List[Int],
  _parameters: List[Parameter],
  _arguments: List[Argument],
  _result: Option[Expression],
  _call_type: Option[Expression],
) -> Result[List[NamedTerm], ProofError] {
  mut found: Dict[Int, Expression] = Dict {}
  for argument in _arguments {
    for parameter in _parameters {
      if parameter.id == Some(argument.parameter.id) {
        match argument.value._type {
          Some(actual) => bind_types(parameter._type, actual, mut found),
          None => {},
        }
      }
    }
  }
  match _result {
    Some(declared) => match _call_type {
      Some(actual) => bind_types(declared, actual, mut found),
      None => {},
    },
    None => {},
  }
  mut resolved: List[NamedTerm] = []
  for type_parameter in _type_parameters {
    match found.get(type_parameter) {
      Some(actual) => {
        argument := type_term(mut _t, _frame, actual)!
        mut resolved.push(argument)
      },
      None => {
        return Err(unsupported("a call whose type arguments its arguments don't give"))
      },
    }
  }
  Ok(resolved)
}

/// The name of core's operator a call is written with, or "" when it is none.
fn operator_of(_t: Translator, _key: Key) -> String {
  if module_text(_key.module) != "core:ops" {
    return ""
  }
  name := name_of(_t.index, _key)
  if ["add", "sub", "mul", "neg", "eq", "lt", "le", "gt", "ge"].contains(name) {
    name
  } else {
    ""
  }
}

fn is_integer(mut _t: Translator, _frame: Frame, _type: Option[Expression]) -> Bool {
  match _type {
    Some(given) => match type_term(mut _t, _frame, given) {
      Ok(term) => term == Name("Integer"),
      Err(_) => false,
    },
    None => false,
  }
}

fn is_list(_t: Translator, _type: Option[Expression]) -> Bool {
  match _type {
    Some(given) => match head_key(given) {
      Some(head) => qualified(_t, head) == "core:collections.List",
      None => false,
    },
    None => false,
  }
}

fn plus(_left: NamedTerm, _right: NamedTerm) -> NamedTerm {
  call("Integer.add", [_left, _right])
}

fn at_most(_left: NamedTerm, _right: NamedTerm) -> NamedTerm {
  call("Integer.less_equal", [_left, _right])
}

/// Whether a function's body calls the function with the key text `key`.
fn calls(_node: Node, _key: String) -> Bool {
  match _node {
    ExpressionNode(expression) => match expression.form {
      Call { target, .. } => match target {
        Static { definition, .. } => {
          if key_text(definition) == _key {
            return true
          }
        },
        _ => {},
      },
      _ => {},
    },
    _ => {},
  }
  for child in children(_node) {
    if calls(child, _key) {
      return true
    }
  }
  false
}

/// A stored value as a kernel term. The frame moves past the value's nodes.
fn value(mut _t: Translator, mut _f: Frame, _e: Expression) -> Result[NamedTerm, ProofError] {
  end := _f.next + size(ExpressionNode(_e))
  result := value_inside(mut _t, mut _f, _e)
  mut _f.next = end
  result
}

fn values(mut _t: Translator, mut _f: Frame, _arguments: List[Argument]) -> Result[List[NamedTerm], ProofError] {
  mut translated: List[NamedTerm] = []
  for argument in _arguments {
    one := value(mut _t, mut _f, argument.value)!
    mut translated.push(one)
  }
  Ok(translated)
}

fn operation(mut _t: Translator, mut _f: Frame, _operator: String, _arguments: List[Argument], _type: Option[Expression]) -> Result[NamedTerm, ProofError] {
  operands := values(mut _t, mut _f, _arguments)!
  first := if len(_arguments) > 0 {
    _arguments[0].value._type
  } else {
    None
  }
  if is_integer(mut _t, _f, first) {
    if _operator == "add" && len(operands) == 2 {
      return Ok(plus(operands[0], operands[1]))
    }
    if _operator == "sub" && len(operands) == 2 {
      return Ok(plus(operands[0], call("Integer.multiply", [Number(-1), operands[1]])))
    }
    if _operator == "mul" && len(operands) == 2 {
      return Ok(call("Integer.multiply", [operands[0], operands[1]]))
    }
    if _operator == "neg" && len(operands) == 1 {
      return Ok(call("Integer.multiply", [Number(-1), operands[0]]))
    }
  }
  if is_integer(mut _t, _f, first) && len(operands) == 2 {
    if _operator == "le" {
      return Ok(at_most_value(operands[0], operands[1]))
    }
    if _operator == "lt" {
      return Ok(at_most_value(plus(operands[0], Number(1)), operands[1]))
    }
    if _operator == "ge" {
      return Ok(at_most_value(operands[1], operands[0]))
    }
    if _operator == "gt" {
      return Ok(at_most_value(plus(operands[1], Number(1)), operands[0]))
    }
  }
  if _operator == "eq" && len(operands) == 2 {
    same := same_at(mut _t, _f, first or _arguments[0].value)!
    return Ok(Applied { function: same, arguments: operands })
  }
  if is_list(_t, first) && _operator == "add" && len(operands) == 2 {
    if is_specialized(_t, first or _arguments[0].value) {
      return Err(unsupported("`+` on a list held inside its own type"))
    }
    items := type_arguments(mut _t, _f, _type)!
    return Ok(call("List.append", items + operands))
  }
  Err(unsupported(f"the operator `{_operator}` as a value on this type"))
}

/// A match whose patterns each name one constructor and bind its fields: the recursor of the subject's type.
fn flat_match(
  mut _t: Translator,
  mut _f: Frame,
  _subject: Expression,
  _arms: List[Arm],
  _matched: NamedTerm,
  _domain: NamedTerm,
  _result: NamedTerm,
) -> Result[NamedTerm, ProofError] {
  info := type_info(mut _t, _f, _subject._type)!
  items := type_arguments(mut _t, _f, _subject._type)!
  translated := arms_of(mut _t, mut _f, info, _arms, [])!
  Ok(MatchOn { inductive: info.name, parameters: items, motive: function_of([("_", _domain)], _result), subject: _matched, arms: translated })
}

/// The name of core's list method a key is, among those the library has a model of, or "".
fn list_method(_t: Translator, _key: Key) -> String {
  for name in ["get", "map", "all", "any", "contains"] {
    if Some(_key) == core_key(_t.index, "collections", f"List.{name}") {
      return name
    }
  }
  ""
}

/// A call of one of core's list methods, as its model: `map`, `all` and `any` the library's, `contains` an `any` with the items' equality, `get` by recursion on the list with the index counted down.
fn list_call(mut _t: Translator, mut _f: Frame, _method: String, _arguments: List[Argument], _type: Option[Expression]) -> Result[NamedTerm, ProofError] {
  listed := _arguments[0].value._type
  items := type_arguments(mut _t, _f, listed)!
  special := is_specialized(_t, listed or _arguments[0].value)
  operands := values(mut _t, mut _f, _arguments)!
  if _method == "get" && len(operands) == 2 {
    from := type_info(mut _t, _f, listed)!
    into := type_info(mut _t, _f, _type)!
    domain := type_term(mut _t, _f, listed or _arguments[0].value)!
    result := type_term(mut _t, _f, _type or _arguments[0].value)!
    into_items := type_arguments(mut _t, _f, _type)!
    mut some := -1
    mut none := -1
    for position in 0..len(into.constructors) {
      if len(into.constructors[position].fields) == 1 {
        some = position
      } else {
        none = position
      }
    }
    found := constructor_of(into, some)!
    missing := constructor_of(into, none)!
    taken := constructor_of(from, 1)!
    mut names := ["get.head", "_"]
    if len(taken.recursive) > 0 && taken.recursive[0] {
      mut names.push("_")
    }
    mut names.push("get.rest")
    index := Name("get.index")
    nothing := call(missing.name, into_items)
    return Ok(
      Applied {
        function: MatchOn {
          inductive: from.name,
          parameters: items,
          motive: function_of([("_", domain)], implies(Name("Integer"), result)),
          subject: operands[0],
          arms: [
            NamedArm { names: [], body: function_of([("get.index", Name("Integer"))], nothing) },
            NamedArm {
              names,
              body: function_of(
                [("get.index", Name("Integer"))],
                call(
                  "Integer.choose",
                  [
                    result,
                    index,
                    Number(-1),
                    nothing,
                    call(
                      "Integer.choose",
                      [
                        result,
                        index,
                        Number(0),
                        call(found.name, into_items + [Name("get.head")]),
                        call("get.rest", [plus(index, Number(-1))]),
                      ],
                    ),
                  ],
                ),
              ),
            },
          ],
        },
        arguments: [operands[1]],
      },
    )
  }
  if _method == "map" && len(operands) == 2 {
    into_items := type_arguments(mut _t, _f, _type)!
    if !special && !is_specialized(_t, _type or _arguments[0].value) {
      return Ok(call("List.map", items + into_items + operands))
    }
    from := type_info(mut _t, _f, listed)!
    into := type_info(mut _t, _f, _type)!
    domain := type_term(mut _t, _f, listed or _arguments[0].value)!
    result := type_term(mut _t, _f, _type or _arguments[0].value)!
    taken := constructor_of(from, 1)!
    nothing := constructor_of(into, 0)!
    more := constructor_of(into, 1)!
    mut names := ["map.head", "_"]
    if len(taken.recursive) > 0 && taken.recursive[0] {
      mut names.push("_")
    }
    mut names.push("map.rest")
    return Ok(
      MatchOn {
        inductive: from.name,
        parameters: items,
        motive: function_of([("_", domain)], result),
        subject: operands[0],
        arms: [
          NamedArm { names: [], body: call(nothing.name, into_items) },
          NamedArm {
            names,
            body: call(more.name, into_items + [Applied { function: operands[1], arguments: [Name("map.head")] }, Name("map.rest")]),
          },
        ],
      },
    )
  }
  if special {
    return Err(unsupported(f"`{_method}` of a list held inside its own type"))
  }
  if (_method == "all" || _method == "any") && len(operands) == 2 {
    return Ok(call(f"List.{_method}", items + operands))
  }
  if _method == "contains" && len(operands) == 2 && len(items) == 1 {
    item_type := match (listed or _arguments[0].value).form {
      TypeApplication { arguments: given, .. } => if len(given) == 1 {
        given[0]
      } else {
        return Err(unsupported("`contains` of this list"))
      },
      _ => {
        return Err(unsupported("`contains` of this list"))
      },
    }
    same := same_at(mut _t, _f, item_type)!
    return Ok(
      call(
        "List.any",
        items + [operands[0], function_of([("contains.item", items[0])], Applied { function: same, arguments: [Name("contains.item"), operands[1]] })],
      ),
    )
  }
  Err(unsupported(f"the list method `{_method}` with these arguments"))
}

fn value_inside(mut _t: Translator, mut _f: Frame, _e: Expression) -> Result[NamedTerm, ProofError] {
  match _e.form {
    Integer { value: number } => match number {
      Small(small) => Ok(Number(small)),
      Large(bytes) => {
        mut total := 0
        for byte in bytes.reversed() {
          total = total * 256 + byte
        }
        Ok(Number(total))
      },
    },
    Text { value: text } => {
      string_key := core_key(_t.index, "text", "String") or {
        return Err(unsupported("a text with no `String` in core"))
      }
      _ := named_type(mut _t, string_key)!
      mut bytes := call("empty", [Name("Integer")])
      mut position := byte_len(text) - 1
      while position >= 0 {
        bytes = call("prepend", [Name("Integer"), Number(Int(byte_at(text, position))), bytes])
        position -= 1
      }
      Ok(call("String.of", [bytes]))
    },
    Local { binder } => Ok(Name(bound_name(_f, binder))),
    It => Ok(Name(_f.it_name)),
    SelfValue => Err(unsupported("`self` in a trait's own rule or a ghost value")),
    Move { value: moved } => value_inside(mut _t, mut _f, moved),
    Global { key } => {
      match _t.members.get(key_text(key)) {
        Some(member) => {
          info := type_info(mut _t, _f, _e._type)!
          items := type_arguments(mut _t, _f, _e._type)!
          constructor := constructor_of(info, member.position)!
          Ok(call(constructor.name, items))
        },
        None => {
          _ := type_term(mut _t, _f, _e._type or _e)!
          match _t.members.get(key_text(key)) {
            Some(member) => {
              info := type_info(mut _t, _f, _e._type)!
              items := type_arguments(mut _t, _f, _e._type)!
              constructor := constructor_of(info, member.position)!
          Ok(call(constructor.name, items))
            },
            None => Err(unsupported(f"the constant `{qualified(_t, key)}`")),
          }
        },
      }
    },
    Call { target, arguments } => match target {
      Static { definition, written_as } => {
        operator := match written_as {
          Some(written) => operator_of(_t, written),
          None => "",
        }
        if operator != "" {
          return operation(mut _t, mut _f, operator, arguments, _e._type)
        }
        if qualified(_t, definition) == "core:collections.len" || Some(definition) == core_key(_t.index, "collections", "List.len") {
          items := if len(arguments) > 0 {
            type_arguments(mut _t, _f, arguments[0].value._type)!
          } else {
            []
          }
          if len(arguments) > 0 && is_specialized(_t, arguments[0].value._type or arguments[0].value) {
            return Err(unsupported("`len` of a list held inside its own type"))
          }
          operands := values(mut _t, mut _f, arguments)!
          return Ok(call("List.count", items + operands))
        }
        method := list_method(_t, definition)
        if method != "" && len(arguments) > 0 {
          return list_call(mut _t, mut _f, method, arguments, _e._type)
        }
        if key_text(definition) == _f.own && _f.subject >= 0 {
          operands := values(mut _t, mut _f, arguments)!
          if _f.subject < len(arguments) {
            match arguments[_f.subject].value.form {
              Local { binder } => match _f.again.get(binder) {
                Some(hypothesis) => {
                  mut others: List[NamedTerm] = []
                  for position in 0..len(operands) {
                    if position != _f.subject {
                      mut others.push(operands[position])
                    }
                  }
                  return Ok(Applied { function: Name(hypothesis), arguments: others })
                },
                None => {},
              },
              _ => {},
            }
          }
          return Err(unsupported("a recursive call on a value that is no field of the matched one"))
        }
        name := function_added(mut _t, definition)!
        mut items: List[NamedTerm] = []
        match entry_of(_t.index, definition) {
          Some(FunctionEntry { home }) => match home.top.form {
            Function { parameters, result, .. } => {
              layouts := function_layouts(home.top)
              if home.method < len(layouts) {
                items = call_type_arguments(
                  mut _t,
                  _f,
                  layouts[home.method].type_parameters,
                  parameters,
                  arguments,
                  Some(result),
                  _e._type,
                )!
              }
            },
            _ => {},
          },
          _ => {},
        }
        operands := values(mut _t, mut _f, arguments)!
        Ok(Applied { function: Name(name), arguments: items + operands })
      },
      Bound { type_parameter, method } => {
        operator := operator_of(_t, method)
        if operator != "" {
          return operation(mut _t, mut _f, operator, arguments, _e._type)
        }
        operands := values(mut _t, mut _f, arguments)!
        Ok(Applied { function: Name(f"{bound_name(_f, type_parameter)}.{name_of(_t.index, method)}"), arguments: operands })
      },
      Value { function } => {
        applied := value(mut _t, mut _f, function)!
        operands := values(mut _t, mut _f, arguments)!
        Ok(Applied { function: applied, arguments: operands })
      },
      _ => Err(unsupported("a call through a trait value")),
    },
    Lambda { parameters, body } => {
      mut binders: List[(String, NamedTerm)] = []
      for parameter in parameters {
        index := _f.next + size(ParameterNode(parameter)) - 1
        name := parameter_name(_f, parameter, index)
        mut _f.binders.insert(index, name)
        domain := type_term(mut _t, _f, parameter._type)!
        mut binders.push((name, domain))
        mut _f.next = index + 1
      }
      inner := value(mut _t, mut _f, body)!
      Ok(function_of(binders, inner))
    },
    Construct { named, value: payload } => {
      _ := type_term(mut _t, _f, _e._type or _e)!
      member := _t.members.get(key_text(named)) or {
        return Err(unsupported(f"making a `{qualified(_t, named)}`"))
      }
      info := type_info(mut _t, _f, _e._type)!
      items := type_arguments(mut _t, _f, _e._type)!
      mut fields: List[NamedTerm] = []
      match payload.form {
        RecordLiteral { base, fields: given } => {
          match base {
            Some(updated) => {
              constructor := constructor_of(info, member.position)!
              previous := value(mut _t, mut _f, updated)!
              domain := type_term(mut _t, _f, _e._type or _e)!
              mut names: List[String] = []
              mut parts: List[NamedTerm] = []
              for position in 0..len(constructor.fields) {
                mut names.push(f"field{position}")
                mut parts.push(Name(f"field{position}"))
              }
              for field in given {
                one := value(mut _t, mut _f, field.value)!
                wanted := field_name(_t, field.field)
                for position in 0..len(constructor.fields) {
                  if constructor.fields[position] == wanted {
                    mut parts[position] = one
                  }
                }
              }
              return Ok(
                MatchOn {
                  inductive: info.name,
                  parameters: items,
                  motive: function_of([("_", domain)], domain),
                  subject: previous,
                  arms: [NamedArm { names, body: call(constructor.name, items + parts) }],
                },
              )
            },
            None => {},
          }
          for field in given {
            one := value(mut _t, mut _f, field.value)!
            mut fields.push(one)
          }
        },
        Tuple { elements } => {
          for element in elements {
            one := value(mut _t, mut _f, element)!
            mut fields.push(one)
          }
        },
        _ => {
          one := value(mut _t, mut _f, payload)!
          mut fields.push(one)
        },
      }
      made := constructor_of(info, member.position)!
      Ok(call(made.name, items + fields))
    },
    FieldAccess { record, field } => {
      subject := value(mut _t, mut _f, record)!
      info := type_info(mut _t, _f, record._type)!
      wanted := field_name(_t, field)
      domain := type_term(mut _t, _f, record._type or record)!
      result := type_term(mut _t, _f, _e._type or _e)!
      items := type_arguments(mut _t, _f, record._type)!
      mut arms: List[NamedArm] = []
      for constructor in info.constructors {
        mut names: List[String] = []
        mut found := false
        for position in 0..len(constructor.fields) {
          mut names.push(f"field{position}")
          if constructor.fields[position] == wanted {
            found = true
          }
        }
        if !found {
          return Err(unsupported(f"the field `{wanted}`, which a member of the sum doesn't have,"))
        }
        mut chosen := Name("field0")
        for position in 0..len(constructor.fields) {
          if constructor.fields[position] == wanted {
            chosen = Name(f"field{position}")
          }
        }
        mut arms.push(NamedArm { names, body: chosen })
      }
      Ok(MatchOn { inductive: info.name, parameters: items, motive: function_of([("_", domain)], result), subject, arms })
    },
    Block { statements, result } => {
      entries := entries_of(mut _t, mut _f, statements, result)!
      inner := value(mut _t, mut _f, result)!
      whole := if entries.any(entry -> entry.parts is Some(_)) {
        type_term(mut _t, _f, _e._type or result)!
      } else {
        Name("True")
      }
      Ok(wrapped(entries, inner, whole))
    },
    If { condition, then, otherwise } => {
      tested := value(mut _t, mut _f, condition)!
      first := value(mut _t, mut _f, then)!
      second := value(mut _t, mut _f, otherwise)!
      result := type_term(mut _t, _f, _e._type or _e)!
      Ok(
        MatchOn {
          inductive: "Bool",
          parameters: [],
          motive: function_of([("_", Name("Bool"))], result),
          subject: tested,
          arms: [NamedArm { names: [], body: first }, NamedArm { names: [], body: second }],
        },
      )
    },
    Match { subject, name, arms } => {
      if name is Some(_) {
        return Err(unsupported("a named match"))
      }
      matched := value(mut _t, mut _f, subject)!
      domain := type_term(mut _t, _f, subject._type or subject)!
      result := type_term(mut _t, _f, _e._type or _e)!
      saved := _f
      match flat_match(mut _t, mut _f, subject, arms, matched, domain, result) {
        Ok(translated) => Ok(translated),
        Err(_) => {
          _f = saved
          mut read: List[(Tested, NamedTerm)] = []
          for arm in arms {
            if arm.condition is Some(_) {
              return Err(unsupported("an arm with a condition"))
            }
            tested := read_pattern(mut _t, mut _f, arm.pattern)!
            body := value(mut _t, mut _f, arm.body)!
            mut read.push((tested, body))
            mut _f.next = _f.next + 1
          }
          match matched {
            Name(root) => decided(_t, [], root, read, 0, result),
            _ => {
              root := f"matched{_f.next}"
              tree := decided(_t, [], root, read, 0, result)!
              Ok(Applied { function: FunctionOf { name: root, domain, body: tree }, arguments: [matched] })
            },
          }
        },
      }
    },
    Not { value: inner } => {
      one := value(mut _t, mut _f, inner)!
      Ok(call("Bool.not", [one]))
    },
    And { left, right } => {
      first := value(mut _t, mut _f, left)!
      second := value(mut _t, mut _f, right)!
      Ok(call("Bool.and", [first, second]))
    },
    Or { left, right } => {
      first := value(mut _t, mut _f, left)!
      second := value(mut _t, mut _f, right)!
      Ok(call("Bool.or", [first, second]))
    },
    ListLiteral { elements } => {
      items := type_arguments(mut _t, _f, _e._type)!
      mut translated: List[NamedTerm] = []
      for element in elements {
        one := value(mut _t, mut _f, element)!
        mut translated.push(one)
      }
      info := type_info(mut _t, _f, _e._type)!
      nothing := constructor_of(info, 0)!
      more := constructor_of(info, 1)!
      mut built := call(nothing.name, items)
      for element in translated.reversed() {
        built = call(more.name, items + [element, built])
      }
      Ok(built)
    },
    Tuple { elements } => if len(elements) == 0 {
      Ok(Name("trivial"))
    } else {
      info := tuple_info(mut _t, len(elements))!
      items := type_arguments(mut _t, _f, _e._type)!
      mut parts: List[NamedTerm] = []
      for element in elements {
        one := value(mut _t, mut _f, element)!
        mut parts.push(one)
      }
      Ok(call(info.constructors[0].name, items + parts))
    },
    TupleElement { tuple, index } => {
      subject := value(mut _t, mut _f, tuple)!
      info := type_info(mut _t, _f, tuple._type)!
      items := type_arguments(mut _t, _f, tuple._type)!
      domain := type_term(mut _t, _f, tuple._type or tuple)!
      result := type_term(mut _t, _f, _e._type or _e)!
      constructor := constructor_of(info, 0)!
      mut names: List[String] = []
      for position in 0..len(constructor.fields) {
        mut names.push(f"field{position}")
      }
      Ok(
        MatchOn {
          inductive: info.name,
          parameters: items,
          motive: function_of([("_", domain)], result),
          subject,
          arms: [NamedArm { names, body: Name(f"field{index}") }],
        },
      )
    },
    _ => Err(unsupported("this form of expression")),
  }
}

/// What one statement of a block binds for the statements after it: a name and its value, or the names a value taken apart gives.
type Entry = { name: String, domain: NamedTerm, term: NamedTerm, parts: Option[(TypeInfo, List[NamedTerm], List[String])] }

/// `inner` after the bindings of `entries`, the first outermost. `whole` is `inner`'s type, read when a value is taken apart.
fn wrapped(_entries: List[Entry], _inner: NamedTerm, _whole: NamedTerm) -> NamedTerm {
  mut inner := _inner
  mut place := len(_entries) - 1
  while place >= 0 {
    entry := _entries[place]
    inner = match entry.parts {
      Some(parts) => MatchOn {
        inductive: parts.0.name,
        parameters: parts.1,
        motive: function_of([("_", entry.domain)], _whole),
        subject: entry.term,
        arms: [NamedArm { names: parts.2, body: inner }],
      },
      None => Applied { function: FunctionOf { name: entry.name, domain: entry.domain, body: inner }, arguments: [entry.term] },
    }
    place -= 1
  }
  inner
}

/// A variable a statement changes: its binder's node, its name and its type.
type Changed = { binder: Int, name: String, domain: NamedTerm }

/// Whether a key is core's `push` on a list.
fn is_push(_t: Translator, _key: Key) -> Bool {
  Some(_key) == core_key(_t.index, "collections", "List.push")
}

fn note_changed(mut _t: Translator, _f: Frame, _place: Expression, _before: Int, mut _found: List[Changed]) -> Result[(), ProofError] {
  match _place.form {
    Local { binder } => {
      if binder < _before && !_found.any(known -> known.binder == binder) {
        domain := type_term(mut _t, _f, _place._type or _place)!
        mut _found.push(Changed { binder, name: bound_name(_f, binder), domain })
      }
      Ok(())
    },
    _ => Err(unsupported("an assignment to part of a value")),
  }
}

/// The variables declared before the node `before` that an expression in a statement's place changes: those it assigns, and the lists it pushes onto.
fn changed_by(mut _t: Translator, _f: Frame, _e: Expression, _before: Int, mut _found: List[Changed]) -> Result[(), ProofError] {
  match _e.form {
    Block { statements, result } => {
      for statement in statements {
        match statement {
          Assign { place, .. } => {
            note_changed(mut _t, _f, place, _before, mut _found)!
          },
          Evaluate { value: inner } => {
            changed_by(mut _t, _f, inner, _before, mut _found)!
          },
          For { body, .. } => {
            changed_by(mut _t, _f, body, _before, mut _found)!
          },
          _ => {},
        }
      }
      changed_by(mut _t, _f, result, _before, mut _found)
    },
    If { then, otherwise, .. } => {
      changed_by(mut _t, _f, then, _before, mut _found)!
      changed_by(mut _t, _f, otherwise, _before, mut _found)
    },
    Call { target, arguments } => match target {
      Static { definition, .. } => {
        if is_push(_t, definition) && len(arguments) == 2 {
          note_changed(mut _t, _f, arguments[0].value, _before, mut _found)!
        }
        Ok(())
      },
      _ => Ok(()),
    },
    _ => Ok(()),
  }
}

/// The values of some changed variables together: the one, or a tuple of them; with its type.
fn together(mut _t: Translator, _changed: List[Changed]) -> Result[(NamedTerm, NamedTerm), ProofError] {
  if len(_changed) == 1 {
    return Ok((Name(_changed[0].name), _changed[0].domain))
  }
  if len(_changed) == 0 {
    return Ok((Name("trivial"), Name("True")))
  }
  info := tuple_info(mut _t, len(_changed))!
  domains := _changed.map(one -> one.domain)
  Ok((call(info.constructors[0].name, domains + _changed.map(one -> Name(one.name))), Applied { function: Name(info.name), arguments: domains }))
}

/// The entry that gives some changed variables their new values from `term`, their values together.
fn rebound(mut _t: Translator, _changed: List[Changed], _term: NamedTerm) -> Result[List[Entry], ProofError] {
  if len(_changed) == 0 {
    return Ok([])
  }
  state := together(mut _t, _changed)!
  if len(_changed) == 1 {
    return Ok([Entry { name: _changed[0].name, domain: state.1, term: _term, parts: None }])
  }
  info := tuple_info(mut _t, len(_changed))!
  Ok([Entry { name: "_", domain: state.1, term: _term, parts: Some((info, _changed.map(one -> one.domain), _changed.map(one -> one.name))) }])
}

/// A block in a statement's place, run for what it changes: the values of `changed` together after it. The frame moves past the block's nodes.
fn after_block(mut _t: Translator, mut _f: Frame, _body: Expression, _changed: List[Changed]) -> Result[NamedTerm, ProofError] {
  end := _f.next + size(ExpressionNode(_body))
  state := together(mut _t, _changed)!
  result := match _body.form {
    Block { statements, result: last } => {
      mut entries := entries_of(mut _t, mut _f, statements, last)!
      more := effect_of(mut _t, mut _f, last)!
      entries += more
      Ok(wrapped(entries, state.0, state.1))
    },
    _ => {
      entries := effect_of(mut _t, mut _f, _body)!
      Ok(wrapped(entries, state.0, state.1))
    },
  }
  mut _f.next = end
  result
}

/// What an expression in a statement's place binds: a push onto a list rebinds the list, an `if` rebinds what its blocks change. The frame moves past the expression's nodes.
fn effect_of(mut _t: Translator, mut _f: Frame, _e: Expression) -> Result[List[Entry], ProofError] {
  start := _f.next
  end := start + size(ExpressionNode(_e))
  result := effect_inside(mut _t, mut _f, _e, start)
  mut _f.next = end
  result
}

fn effect_inside(mut _t: Translator, mut _f: Frame, _e: Expression, _start: Int) -> Result[List[Entry], ProofError] {
  match _e.form {
    Tuple { elements } => if len(elements) == 0 {
      Ok([])
    } else {
      Err(unsupported("a value thrown away in a function's body"))
    },
    Call { target, arguments } => match target {
      Static { definition, .. } => {
        if !is_push(_t, definition) || len(arguments) != 2 {
          return Err(unsupported("a call in a statement's place that is no push onto a list"))
        }
        listed := arguments[0].value._type
        if is_specialized(_t, listed or arguments[0].value) {
          return Err(unsupported("a push onto a list held inside its own type, outside a loop that maps"))
        }
        items := type_arguments(mut _t, _f, listed)!
        domain := type_term(mut _t, _f, listed or arguments[0].value)!
        operands := values(mut _t, mut _f, arguments)!
        match operands[0] {
          Name(name) => Ok(
            [
              Entry {
                name,
                domain,
                term: call("List.append", items + [operands[0], call("prepend", items + [operands[1], call("empty", items)])]),
                parts: None,
              },
            ],
          ),
          _ => Err(unsupported("a push onto a list that is no variable")),
        }
      },
      _ => Err(unsupported("a call in a statement's place that is no push onto a list")),
    },
    If { condition, then, otherwise } => {
      mut changed: List[Changed] = []
      changed_by(mut _t, _f, then, _start, mut changed)!
      changed_by(mut _t, _f, otherwise, _start, mut changed)!
      tested := value(mut _t, mut _f, condition)!
      first := after_block(mut _t, mut _f, then, changed)!
      second := after_block(mut _t, mut _f, otherwise, changed)!
      state := together(mut _t, changed)!
      rebound(
        mut _t,
        changed,
        MatchOn {
          inductive: "Bool",
          parameters: [],
          motive: function_of([("_", Name("Bool"))], state.1),
          subject: tested,
          arms: [NamedArm { names: [], body: first }, NamedArm { names: [], body: second }],
        },
      )
    },
    _ => Err(unsupported("a statement other than a binding, an assignment, a push, an `if` or a `for` over a list, in a function's body,")),
  }
}

/// A `for` over a list as a fold: the variables its body changes, together, start at their values and take each item in turn.
fn fold_of(mut _t: Translator, mut _f: Frame, _pattern: Pattern, _iterable: Expression, _body: Expression, _start: Int) -> Result[List[Entry], ProofError] {
  match _pattern.form {
    Binding { .. } => {},
    _ => {
      return Err(unsupported("a `for` whose pattern is no name"))
    },
  }
  mut changed: List[Changed] = []
  changed_by(mut _t, _f, _body, _start, mut changed)!
  item := local_name(_f, _start)
  mut _f.binders.insert(_start, item)
  mut _f.next = _start + 1
  items := value(mut _t, mut _f, _iterable)!
  from := type_info(mut _t, _f, _iterable._type)!
  if len(from.constructors) != 2 {
    return Err(unsupported("a `for` over a value that is no list"))
  }
  parameters := type_arguments(mut _t, _f, _iterable._type)!
  domain := type_term(mut _t, _f, _iterable._type or _iterable)!
  state := together(mut _t, changed)!
  after := after_block(mut _t, mut _f, _body, changed)!
  taken := constructor_of(from, 1)!
  mut names := [item, "_"]
  if len(taken.recursive) > 0 && taken.recursive[0] {
    mut names.push("_")
  }
  mut names.push("fold.rest")
  taken_apart := rebound(mut _t, changed, Name("fold.state"))!
  step := wrapped(taken_apart, call("fold.rest", [after]), state.1)
  again := wrapped(taken_apart, state.0, state.1)
  rebound(
    mut _t,
    changed,
    Applied {
      function: MatchOn {
        inductive: from.name,
        parameters,
        motive: function_of([("_", domain)], implies(state.1, state.1)),
        subject: items,
        arms: [
          NamedArm { names: [], body: function_of([("fold.state", state.1)], again) },
          NamedArm { names, body: function_of([("fold.state", state.1)], step) },
        ],
      },
      arguments: [state.0],
    },
  )
}

/// What the statements of a block bind, in order. `result` is the block's last expression, whose type a loop that maps may give its list.
fn entries_of(mut _t: Translator, mut _f: Frame, _statements: List[Statement], _result: Expression) -> Result[List[Entry], ProofError] {
  mut entries: List[Entry] = []
  mut position := 0
  while position < len(_statements) {
    mut taken := false
    start := _f.next
    if position + 1 < len(_statements) {
      after := start + size(StatementNode(_statements[position])) + size(StatementNode(_statements[position + 1]))
      made_type := match _statements[position] {
        Bind { pattern, value: given } => pattern._type or (given._type or given),
        _ => _result,
      }
      match mapping_loop(mut _t, mut _f, _statements[position], _statements[position + 1], Some(made_type)) {
        Some(mapped) => {
          term := mapped!
          name := local_name(_f, start)
          mut _f.binders.insert(start, name)
          domain := type_term(mut _t, _f, made_type)!
          mut entries.push(Entry { name, domain, term, parts: None })
          mut _f.next = after
          position += 2
          taken = true
        },
        None => {
          mut _f.next = start
        },
      }
    }
    if !taken {
      end := start + size(StatementNode(_statements[position]))
      match _statements[position] {
        Bind { pattern, value: given } => match pattern.form {
          Binding { .. } => {
            name := local_name(_f, _f.next)
            mut _f.binders.insert(_f.next, name)
            mut _f.next = _f.next + 1
            domain := type_term(mut _t, _f, pattern._type or (given._type or given))!
            one := value(mut _t, mut _f, given)!
            mut entries.push(Entry { name, domain, term: one, parts: None })
          },
          _ => {
            info := type_info(mut _t, _f, pattern._type)!
            items := type_arguments(mut _t, _f, pattern._type)!
            shape := shape_of(_t, mut _f, info, pattern)!
            domain := type_term(mut _t, _f, pattern._type or (given._type or given))!
            one := value(mut _t, mut _f, given)!
            mut entries.push(Entry { name: "_", domain, term: one, parts: Some((info, items, shape.names)) })
          },
        },
        Assign { place, value: given } => match place.form {
          Local { binder } => {
            domain := type_term(mut _t, _f, place._type or place)!
            mut _f.next = _f.next + 1
            one := value(mut _t, mut _f, given)!
            mut entries.push(Entry { name: bound_name(_f, binder), domain, term: one, parts: None })
          },
          _ => {
            return Err(unsupported("an assignment to part of a value"))
          },
        },
        Evaluate { value: inner } => {
          more := effect_of(mut _t, mut _f, inner)!
          entries += more
        },
        For { pattern, iterable, invariants, _decreases: measures, body, .. } => {
          if len(invariants) > 0 || len(measures) > 0 {
            return Err(unsupported("a `for` with clauses"))
          }
          more := fold_of(mut _t, mut _f, pattern, iterable, body, start)!
          entries += more
        },
        _ => {
          return Err(unsupported("a statement other than a binding, an assignment, a push, an `if` or a `for` over a list, in a function's body,"))
        },
      }
      mut _f.next = end
      position += 1
    }
  }
  Ok(entries)
}

/// A loop read as a map: `mut made: List[U] = []`, then `for item in items { mut made.push(e) }`, makes `made` the list of `e` for each item, built by the recursor of `items`' type. `None` when the three are another shape.
fn mapping_loop(
  mut _t: Translator,
  mut _f: Frame,
  _first: Statement,
  _second: Statement,
  _type: Option[Expression],
) -> Option[Result[NamedTerm, ProofError]] {
  start := _f.next
  match _first {
    Bind { pattern, value: initial } => {
      match pattern.form {
        Binding { .. } => {},
        _ => {
          return None
        },
      }
      match initial.form {
        ListLiteral { elements } => {
          if len(elements) > 0 {
            return None
          }
        },
        _ => {
          return None
        },
      }
    },
    _ => {
      return None
    },
  }
  match _second {
    For { pattern, iterable, invariants, _decreases: measures, body, .. } => {
      if len(invariants) > 0 || len(measures) > 0 {
        return None
      }
      match pattern.form {
        Binding { .. } => {},
        _ => {
          return None
        },
      }
      pushed := match body.form {
        Block { statements, result: last } => if len(statements) == 0 {
          last
        } else {
          return None
        },
        _ => body,
      }
      match pushed.form {
        Call { target, arguments } => {
          match target {
            Static { definition, .. } => {
              if name_of(_t.index, definition) != "push" || len(arguments) != 2 {
                return None
              }
            },
            _ => {
              return None
            },
          }
          match arguments[0].value.form {
            Local { binder } => {
              if binder != start {
                return None
              }
            },
            _ => {
              return None
            },
          }
          Some(mapped_list(mut _t, mut _f, start, iterable, arguments[1].value, _type))
        },
        _ => None,
      }
    },
    _ => None,
  }
}

fn mapped_list(
  mut _t: Translator,
  mut _f: Frame,
  _start: Int,
  _iterable: Expression,
  _element: Expression,
  _type: Option[Expression],
) -> Result[NamedTerm, ProofError] {
  item := local_name(_f, _start + 3)
  mut _f.binders.insert(_start + 3, item)
  mut _f.next = _start + 4
  items := value(mut _t, mut _f, _iterable)!
  from := type_info(mut _t, _f, _iterable._type)!
  into := type_info(mut _t, _f, _type)!
  from_items := type_arguments(mut _t, _f, _iterable._type)!
  into_items := type_arguments(mut _t, _f, _type)!
  domain := type_term(mut _t, _f, _iterable._type or _iterable)!
  result := type_term(mut _t, _f, _type or _iterable)!
  mut _f.next = _f.next + 1
  element := value(mut _t, mut _f, _element)!
  taken := constructor_of(from, 1)!
  nothing := constructor_of(into, 0)!
  more := constructor_of(into, 1)!
  mapped := f"mapped{_start}"
  mut names := [item, "_"]
  if len(taken.recursive) > 0 && taken.recursive[0] {
    mut names.push("_")
  }
  mut names.push(mapped)
  Ok(
    MatchOn {
      inductive: from.name,
      parameters: from_items,
      motive: function_of([("_", domain)], result),
      subject: items,
      arms: [
        NamedArm { names: [], body: call(nothing.name, into_items) },
        NamedArm { names, body: call(more.name, into_items + [element, Name(mapped)]) },
      ],
    },
  )
}

/// What an arm's pattern matches: the constructor's place (-1 for every one), a name for each of its fields, and the node of each field's binding (-1 with none).
type Shape = { position: Int, names: List[String], nodes: List[Int] }

fn bound_field(mut _f: Frame, _pattern: Pattern, _position: Int, mut _shape: Shape) -> Result[(), ProofError] {
  match _pattern.form {
    Binding { .. } => {
      name := local_name(_f, _f.next)
      mut _f.binders.insert(_f.next, name)
      if _position >= 0 && _position < len(_shape.names) {
        mut _shape.names[_position] = name
        mut _shape.nodes[_position] = _f.next
      }
      mut _f.next = _f.next + 1
      Ok(())
    },
    Wildcard => {
      mut _f.next = _f.next + 1
      Ok(())
    },
    _ => Err(unsupported("a pattern inside a pattern")),
  }
}

/// Reads an arm's pattern over the type `info`. The frame moves past the pattern's nodes.
fn shape_of(_t: Translator, mut _f: Frame, _info: TypeInfo, _pattern: Pattern) -> Result[Shape, ProofError] {
  end := _f.next + size(PatternNode(_pattern))
  mut shape := Shape { position: -1, names: [], nodes: [] }
  match _pattern.form {
    Wildcard => {},
    LiteralPattern { value: literal } => match literal.form {
      Global { key } => match _t.members.get(key_text(key)) {
        Some(member) => {
          shape = Shape { position: member.position, names: [], nodes: [] }
        },
        None => {
          return Err(unsupported("a pattern that is a constant"))
        },
      },
      _ => {
        return Err(unsupported("a literal pattern"))
      },
    },
    NamedPattern { named, inner } => {
      member := _t.members.get(key_text(named)) or {
        return Err(unsupported("a pattern of this member"))
      }
      constructor := constructor_of(_info, member.position)!
      shape = Shape { position: member.position, names: constructor.fields.map(field -> "_"), nodes: constructor.fields.map(field -> -1) }
      match inner.form {
        RecordPattern { fields, .. } => {
          for field in fields {
            wanted := field_name(_t, field.field)
            mut position := -1
            for index in 0..len(constructor.fields) {
              if constructor.fields[index] == wanted {
                position = index
              }
            }
            bound_field(mut _f, field.pattern, position, mut shape)!
          }
        },
        TuplePattern { elements } => {
          for index in 0..len(elements) {
            bound_field(mut _f, elements[index], index, mut shape)!
          }
        },
        _ => {
          bound_field(mut _f, inner, 0, mut shape)!
        },
      }
    },
    RecordPattern { fields, .. } => {
      constructor := constructor_of(_info, 0)!
      shape = Shape { position: 0, names: constructor.fields.map(field -> "_"), nodes: constructor.fields.map(field -> -1) }
      for field in fields {
        wanted := field_name(_t, field.field)
        mut position := -1
        for index in 0..len(constructor.fields) {
          if constructor.fields[index] == wanted {
            position = index
          }
        }
        bound_field(mut _f, field.pattern, position, mut shape)!
      }
    },
    TuplePattern { elements } => {
      shape = Shape { position: 0, names: elements.map(element -> "_"), nodes: elements.map(element -> -1) }
      for index in 0..len(elements) {
        bound_field(mut _f, elements[index], index, mut shape)!
      }
    },
    ListPattern { elements, rest } => {
      if len(elements) == 0 && rest is None {
        shape = Shape { position: 0, names: [], nodes: [] }
      } else if len(elements) == 1 {
        shape = Shape { position: 1, names: ["_", "_"], nodes: [-1, -1] }
        bound_field(mut _f, elements[0], 0, mut shape)!
        match rest {
          Some(tail) => {
            bound_field(mut _f, tail, 1, mut shape)!
          },
          None => {
            return Err(unsupported("a list pattern of a fixed length"))
          },
        }
      } else {
        return Err(unsupported("a list pattern of more than a head and the rest"))
      }
    },
    _ => {
      return Err(unsupported("this form of pattern"))
    },
  }
  mut _f.next = end
  Ok(shape)
}

/// A pattern as a test of a value: anything, a name for it, or a constructor with a test for each field.
type Tested =
  | Anything
  | Taken { name: String, domain: NamedTerm }
  | Literal { number: Int }
  | Made { info: TypeInfo, items: List[NamedTerm], domain: NamedTerm, position: Int, parts: List[Tested] }

/// What is known of a variable on one path of a match: its constructor, and the names of its fields.
type Known = { name: String, position: Int, fields: List[String] }

fn made_of(mut _t: Translator, _f: Frame, _pattern: Pattern, _position: Int, _parts: List[Tested]) -> Result[Tested, ProofError] {
  info := type_info(mut _t, _f, _pattern._type)!
  items := type_arguments(mut _t, _f, _pattern._type)!
  given := _pattern._type or {
    return Err(unsupported("a pattern with no type"))
  }
  domain := type_term(mut _t, _f, given)!
  constructor := constructor_of(info, _position)!
  mut parts := _parts
  while len(parts) < len(constructor.fields) {
    mut parts.push(Anything)
  }
  Ok(Made { info, items, domain, position: _position, parts })
}

fn field_place(_constructor: ConstructorInfo, _wanted: String) -> Int {
  mut position := -1
  for index in 0..len(_constructor.fields) {
    if _constructor.fields[index] == _wanted {
      position = index
    }
  }
  position
}

/// Reads a pattern of any depth. The frame moves past the pattern's nodes.
fn read_pattern(mut _t: Translator, mut _f: Frame, _pattern: Pattern) -> Result[Tested, ProofError] {
  end := _f.next + size(PatternNode(_pattern))
  result := read_pattern_inside(mut _t, mut _f, _pattern)
  mut _f.next = end
  result
}

fn read_pattern_inside(mut _t: Translator, mut _f: Frame, _pattern: Pattern) -> Result[Tested, ProofError] {
  match _pattern.form {
    Wildcard => Ok(Anything),
    Binding { .. } => {
      name := local_name(_f, _f.next)
      mut _f.binders.insert(_f.next, name)
      given := _pattern._type or {
        return Err(unsupported("a binding with no type"))
      }
      domain := type_term(mut _t, _f, given)!
      Ok(Taken { name, domain })
    },
    LiteralPattern { value: literal } => match literal.form {
      Global { key } => {
        _ := type_info(mut _t, _f, _pattern._type)!
        member := _t.members.get(key_text(key)) or {
          return Err(unsupported("a pattern that is a constant"))
        }
        made_of(mut _t, _f, _pattern, member.position, [])
      },
      Integer { value: Small(number) } => Ok(Literal { number }),
      _ => Err(unsupported("a literal pattern that is no atom and no natural number")),
    },
    NamedPattern { named, inner } => {
      info := type_info(mut _t, _f, _pattern._type)!
      member := _t.members.get(key_text(named)) or {
        return Err(unsupported("a pattern of this member"))
      }
      constructor := constructor_of(info, member.position)!
      mut parts: List[Tested] = constructor.fields.map(field -> Anything)
      match inner.form {
        RecordPattern { fields, .. } => {
          for field in fields {
            one := read_pattern(mut _t, mut _f, field.pattern)!
            place := field_place(constructor, field_name(_t, field.field))
            if place >= 0 {
              mut parts[place] = one
            }
          }
        },
        TuplePattern { elements } => {
          for index in 0..len(elements) {
            one := read_pattern(mut _t, mut _f, elements[index])!
            if index < len(parts) {
              mut parts[index] = one
            }
          }
        },
        _ => {
          one := read_pattern(mut _t, mut _f, inner)!
          if len(parts) > 0 {
            mut parts[0] = one
          }
        },
      }
      made_of(mut _t, _f, _pattern, member.position, parts)
    },
    RecordPattern { fields, .. } => {
      info := type_info(mut _t, _f, _pattern._type)!
      constructor := constructor_of(info, 0)!
      mut parts: List[Tested] = constructor.fields.map(field -> Anything)
      for field in fields {
        one := read_pattern(mut _t, mut _f, field.pattern)!
        place := field_place(constructor, field_name(_t, field.field))
        if place >= 0 {
          mut parts[place] = one
        }
      }
      made_of(mut _t, _f, _pattern, 0, parts)
    },
    TuplePattern { elements } => {
      mut parts: List[Tested] = []
      for element in elements {
        one := read_pattern(mut _t, mut _f, element)!
        mut parts.push(one)
      }
      made_of(mut _t, _f, _pattern, 0, parts)
    },
    ListPattern { elements, rest } => {
      if len(elements) == 0 && rest is None {
        return made_of(mut _t, _f, _pattern, 0, [])
      }
      if len(elements) != 1 {
        return Err(unsupported("a list pattern of more than a head and the rest"))
      }
      head := read_pattern(mut _t, mut _f, elements[0])!
      match rest {
        Some(tail_pattern) => {
          tail := read_pattern(mut _t, mut _f, tail_pattern)!
          made_of(mut _t, _f, _pattern, 1, [head, tail])
        },
        None => Err(unsupported("a list pattern of a fixed length")),
      }
    },
    _ => Err(unsupported("this form of pattern")),
  }
}

/// The value of a match from its arm `from` on: the first arm whose pattern the variable `root` meets gives its body.
fn decided(_t: Translator, _known: List[Known], _root: String, _arms: List[(Tested, NamedTerm)], _from: Int, _result: NamedTerm) -> Result[NamedTerm, ProofError] {
  if _from >= len(_arms) {
    return Err(unsupported("a match with no arm for a value"))
  }
  tested(_t, _known, [(_root, _arms[_from].0)], _root, _arms, _from, _result)
}

/// The value of arm `from` once the tests in `work` pass, each a variable and the pattern it must meet; the arms after it where one fails.
fn tested(
  _t: Translator,
  _known: List[Known],
  _work: List[(String, Tested)],
  _root: String,
  _arms: List[(Tested, NamedTerm)],
  _from: Int,
  _result: NamedTerm,
) -> Result[NamedTerm, ProofError] {
  if len(_work) == 0 {
    return Ok(_arms[_from].1)
  }
  subject := _work[0].0
  rest := _work.drop(1)
  match _work[0].1 {
    Anything => tested(_t, _known, rest, _root, _arms, _from, _result),
    Taken { name, domain } => {
      inner := tested(_t, _known, rest, _root, _arms, _from, _result)!
      Ok(Applied { function: FunctionOf { name, domain, body: inner }, arguments: [Name(subject)] })
    },
    Literal { number } => {
      inner := tested(_t, _known, rest, _root, _arms, _from, _result)!
      otherwise := decided(_t, _known, _root, _arms, _from + 1, _result)!
      Ok(
        MatchOn {
          inductive: "Bool",
          parameters: [],
          motive: function_of([("_", Name("Bool"))], _result),
          subject: call("Integer.same_value", [Name(subject), Number(number)]),
          arms: [NamedArm { names: [], body: inner }, NamedArm { names: [], body: otherwise }],
        },
      )
    },
    Made { info, items, domain, position, parts } => {
      for fact in _known {
        if fact.name == subject {
          if fact.position != position {
            return decided(_t, _known, _root, _arms, _from + 1, _result)
          }
          mut more: List[(String, Tested)] = []
          for index in 0..len(parts) {
            if index < len(fact.fields) {
              mut more.push((fact.fields[index], parts[index]))
            }
          }
          return tested(_t, _known, more + rest, _root, _arms, _from, _result)
        }
      }
      mut cases: List[NamedArm] = []
      for index in 0..len(info.constructors) {
        constructor := info.constructors[index]
        mut fields: List[String] = []
        for place in 0..len(constructor.fields) {
          mut fields.push(f"{subject}.{place}")
        }
        mut names := fields
        for flag in constructor.recursive {
          if flag {
            mut names.push("_")
          }
        }
        known := _known + [Known { name: subject, position: index, fields }]
        body := if index == position {
          mut more: List[(String, Tested)] = []
          for place in 0..len(parts) {
            if place < len(fields) {
              mut more.push((fields[place], parts[place]))
            }
          }
          tested(_t, known, more + rest, _root, _arms, _from, _result)!
        } else {
          decided(_t, known, _root, _arms, _from + 1, _result)!
        }
        mut cases.push(NamedArm { names, body })
      }
      Ok(MatchOn { inductive: info.name, parameters: items, motive: function_of([("_", domain)], _result), subject: Name(subject), arms: cases })
    },
  }
}

/// The names an arm gives a constructor's binders: its fields, then the induction hypothesis of each recursive field, recorded in the frame for the calls and facts that usage it.
fn arm_names(mut _f: Frame, _constructor: ConstructorInfo, _shape: Shape) -> List[String] {
  mut names := _shape.names
  while len(names) < len(_constructor.fields) {
    mut names.push("_")
  }
  for position in 0..len(_constructor.fields) {
    if _constructor.recursive[position] {
      hypothesis := f"{names[position]}.again"
      mut names.push(hypothesis)
      if position < len(_shape.nodes) && _shape.nodes[position] >= 0 {
        mut _f.again.insert(_shape.nodes[position], hypothesis)
      }
    }
  }
  names
}

/// A match's arms as values, one per constructor in the type's order; an arm for every value fills the constructors left. `others` are rebound around each arm's value (a recursive function's other parameters).
fn arms_of(
  mut _t: Translator,
  mut _f: Frame,
  _info: TypeInfo,
  _arms: List[Arm],
  _others: List[(String, NamedTerm)],
) -> Result[List[NamedArm], ProofError] {
  mut found: List[(Int, NamedArm)] = []
  for arm in _arms {
    shape := shape_of(_t, mut _f, _info, arm.pattern)!
    if arm.condition is Some(_) {
      return Err(unsupported("an arm with a condition"))
    }
    names := if shape.position >= 0 {
      constructor := constructor_of(_info, shape.position)!
      arm_names(mut _f, constructor, shape)
    } else {
      []
    }
    body := value(mut _t, mut _f, arm.body)!
    mut found.push((shape.position, NamedArm { names, body: function_of(_others, body) }))
    mut _f.next = _f.next + 1
  }
  mut ordered: List[NamedArm] = []
  for position in 0..len(_info.constructors) {
    mut chosen: Option[NamedArm] = None
    for candidate in found {
      if chosen is None && (candidate.0 == position || candidate.0 == -1) {
        chosen = Some(candidate.1)
      }
    }
    match chosen {
      Some(arm) => {
        mut ordered.push(arm)
      },
      None => {
        return Err(unsupported("a match with no arm for a member"))
      },
    }
  }
  Ok(ordered)
}

/// The library name of a function, defined in the kernel on the way when it is new: a function that doesn't call itself as its body, one that calls itself through the recursor of the parameter its body matches.
fn function_added(mut _t: Translator, _key: Key) -> Result[String, ProofError] {
  text := key_text(_key)
  match _t.functions.get(text) {
    Some(name) => {
      return Ok(name)
    },
    None => {},
  }
  name := qualified(_t, _key)
  if _t.busy.contains(text) {
    return Err(unsupported(f"`{name}`, which calls itself through another function,"))
  }
  home := match entry_of(_t.index, _key) {
    Some(FunctionEntry { home: found }) => found,
    _ => {
      return Err(unsupported(f"`{name}`, which is no function with a body,"))
    },
  }
  module := _t.index.modules.get(module_text(home.module)) or {
    return Err(unsupported(f"`{name}`, whose module is not found,"))
  }
  layouts := function_layouts(home.top)
  if home.method != 0 || len(layouts) == 0 {
    return Err(unsupported(f"the method `{name}`"))
  }
  layout := layouts[0]
  match home.top.form {
    Function { parameters, result, body, .. } => {
      given := body or {
        return Err(unsupported(f"`{name}`, which has no body,"))
      }
      mut frame := frame_of(module, home.module, home.top.id)
      mut binders: List[(String, NamedTerm)] = []
      for index in layout.type_parameters {
        parameter := local_name(frame, index)
        mut frame.binders.insert(index, parameter)
        mut binders.push((parameter, Name("Type")))
      }
      mut plain: List[(String, NamedTerm)] = []
      if len(layout.parameters) != len(parameters) {
        return Err(unsupported(f"`{name}`, whose parameters are not laid out one by one,"))
      }
      for position in 0..len(parameters) {
        index := layout.parameters[position]
        parameter := parameter_name(frame, parameters[position], index)
        mut frame.binders.insert(index, parameter)
        domain := type_term(mut _t, frame, parameters[position]._type)!
        mut plain.push((parameter, domain))
      }
      result_type := type_term(mut _t, frame, result)!
      mut _t.busy.push(text)
      mut frame.next = layout.body
      attempt := if calls(ExpressionNode(given), text) {
        recursive_value(mut _t, mut frame, text, layout.parameters, plain, result_type, given)
      } else {
        value(mut _t, mut frame, given)
      }
      _ := mut _t.busy.pop()
      translated := attempt!
      library := with_definition(
        _t.library,
        name,
        for_all(binders + plain, result_type),
        function_of(binders + plain, translated),
      )!
      mut _t.library = library
      mut _t.functions.insert(text, name)
      Ok(name)
    },
    _ => Err(unsupported(f"`{name}`, which is no function,")),
  }
}

/// The value of a function that calls itself: its body is a match on one of its parameters, and each call of itself is on a field of the matched value, which the recursor gives as that field's induction hypothesis.
fn recursive_value(
  mut _t: Translator,
  mut _f: Frame,
  _own: String,
  _parameter_nodes: List[Int],
  _parameters: List[(String, NamedTerm)],
  _result: NamedTerm,
  _body: Expression,
) -> Result[NamedTerm, ProofError] {
  matched := match _body.form {
    Block { statements, result } => if len(statements) == 0 {
      result
    } else {
      return Err(unsupported("a function that calls itself after other statements"))
    },
    _ => _body,
  }
  match matched.form {
    Match { subject, arms, .. } => match subject.form {
      Local { binder } => {
        mut position := -1
        for index in 0..len(_parameter_nodes) {
          if _parameter_nodes[index] == binder {
            position = index
          }
        }
        if position < 0 {
          return Err(unsupported("a function that calls itself and matches a value that is no parameter"))
        }
        mut others: List[(String, NamedTerm)] = []
        mut other_names: List[NamedTerm] = []
        for index in 0..len(_parameters) {
          if index != position {
            mut others.push(_parameters[index])
            mut other_names.push(Name(_parameters[index].0))
          }
        }
        info := type_info(mut _t, _f, subject._type)!
        items := type_arguments(mut _t, _f, subject._type)!
        mut _f.own = _own
        mut _f.subject = position
        mut _f.next = _f.next + 1
        translated := arms_of(mut _t, mut _f, info, arms, others)!
        Ok(
          Applied {
            function: MatchOn {
              inductive: info.name,
              parameters: items,
              motive: function_of([("_", _parameters[position].1)], for_all(others, _result)),
              subject: Name(_parameters[position].0),
              arms: translated,
            },
            arguments: other_names,
          },
        )
      },
      _ => Err(unsupported("a function that calls itself and matches a value that is no parameter")),
    },
    _ => Err(unsupported("a function that calls itself outside a match on a parameter")),
  }
}

/// A stored condition as a kernel proposition: `==` as equality, the comparisons of integers as `<=`, the connectives as the library's, any other `Bool` value as being `true`. The frame moves past the condition's nodes.
fn proposition(mut _t: Translator, mut _f: Frame, _e: Expression) -> Result[NamedTerm, ProofError] {
  end := _f.next + size(ExpressionNode(_e))
  result := proposition_inside(mut _t, mut _f, _e)
  mut _f.next = end
  result
}

fn comparison(mut _t: Translator, mut _f: Frame, _operator: String, _arguments: List[Argument]) -> Result[NamedTerm, ProofError] {
  if len(_arguments) != 2 {
    return Err(unsupported("a comparison of other than two values"))
  }
  operands := values(mut _t, mut _f, _arguments)!
  if _operator == "eq" {
    carrier := type_term(mut _t, _f, _arguments[0].value._type or _arguments[0].value)!
    return Ok(equals(carrier, operands[0], operands[1]))
  }
  if !is_integer(mut _t, _f, _arguments[0].value._type) {
    return Err(unsupported("an order on values that are no integers"))
  }
  if _operator == "le" {
    Ok(at_most(operands[0], operands[1]))
  } else if _operator == "lt" {
    Ok(at_most(plus(operands[0], Number(1)), operands[1]))
  } else if _operator == "ge" {
    Ok(at_most(operands[1], operands[0]))
  } else {
    Ok(at_most(plus(operands[1], Number(1)), operands[0]))
  }
}

fn proposition_inside(mut _t: Translator, mut _f: Frame, _e: Expression) -> Result[NamedTerm, ProofError] {
  match _e.form {
    And { left, right } => {
      first := proposition(mut _t, mut _f, left)!
      second := proposition(mut _t, mut _f, right)!
      Ok(call("And", [first, second]))
    },
    Or { left, right } => {
      first := proposition(mut _t, mut _f, left)!
      second := proposition(mut _t, mut _f, right)!
      Ok(call("Or", [first, second]))
    },
    Implies { left, right } => {
      first := proposition(mut _t, mut _f, left)!
      second := proposition(mut _t, mut _f, right)!
      Ok(implies(first, second))
    },
    Iff { left, right } => {
      first := proposition(mut _t, mut _f, left)!
      second := proposition(mut _t, mut _f, right)!
      Ok(call("And", [implies(first, second), implies(second, first)]))
    },
    Not { value: inner } => {
      one := proposition(mut _t, mut _f, inner)!
      Ok(call("Not", [one]))
    },
    Call { target, arguments } => {
      operator := match target {
        Static { written_as, .. } => match written_as {
          Some(written) => operator_of(_t, written),
          None => "",
        },
        Bound { method, .. } => operator_of(_t, method),
        _ => "",
      }
      if ["eq", "lt", "le", "gt", "ge"].contains(operator) {
        comparison(mut _t, mut _f, operator, arguments)
      } else {
        one := value_inside(mut _t, mut _f, _e)!
        Ok(equals(Name("Bool"), one, Name("true")))
      }
    },
    Global { key } => {
      name := qualified(_t, key)
      if name == "core:types.True" {
        Ok(Name("True"))
      } else if name == "core:types.False" {
        Ok(Name("False"))
      } else {
        one := value_inside(mut _t, mut _f, _e)!
        Ok(equals(Name("Bool"), one, Name("true")))
      }
    },
    _ => {
      one := value_inside(mut _t, mut _f, _e)!
      Ok(equals(Name("Bool"), one, Name("true")))
    },
  }
}

/// The hypotheses a type's refinements give about the value named `name`.
fn refinements(mut _t: Translator, _f: Frame, _type: Expression, _name: String) -> Result[List[NamedTerm], ProofError] {
  match _type.form {
    Refinement { base, predicate } => {
      mut scratch := _f
      mut scratch.it_name = _name
      one := proposition(mut _t, mut scratch, predicate)!
      rest := refinements(mut _t, _f, base, _name)!
      Ok([one] + rest)
    },
    Global { key } => match top_definition(_t, key) {
      Some(found) => match found.1.form {
        TypeDefinition { type_parameters, value, .. } => match value.form {
          _ where machine_range(qualified(_t, key)) is Some(_) => {
            range := machine_range(qualified(_t, key)) or (0, 0)
            Ok([at_most(Number(range.0), Name(_name)), at_most(Name(_name), Number(range.1))])
          },
          Refinement { .. } => if len(type_parameters) == 0 {
            refinements(mut _t, frame_of(found.0, key.module, found.1.id), value, _name)
          } else {
            Ok([])
          },
          _ => Ok([]),
        },
        _ => Ok([]),
      },
      None => Ok([]),
    },
    _ => Ok([]),
  }
}

/// Each conjunct of some propositions, in order: `And(p, q)` gives `p` and `q` apart, so each is a hypothesis of its own.
fn conjuncts_of(_propositions: List[NamedTerm]) -> List[NamedTerm] {
  mut found: List[NamedTerm] = []
  for one in _propositions {
    match one {
      Applied { function, arguments } => {
        if function == Name("And") && len(arguments) == 2 {
          found += conjuncts_of(arguments)
        } else {
          mut found.push(one)
        }
      },
      _ => {
        mut found.push(one)
      },
    }
  }
  found
}

/// The binders of some parameters: each with its type, then one hypothesis per refinement of its type. The frame moves past the parameters' nodes.
fn parameter_binders(mut _t: Translator, mut _f: Frame, _parameters: List[Parameter]) -> Result[List[(String, NamedTerm)], ProofError] {
  mut binders: List[(String, NamedTerm)] = []
  for parameter in _parameters {
    index := _f.next + size(ParameterNode(parameter)) - 1
    name := parameter_name(_f, parameter, index)
    mut _f.binders.insert(index, name)
    domain := type_term(mut _t, _f, parameter._type)!
    mut binders.push((name, domain))
    refined := conjuncts_of(refinements(mut _t, _f, parameter._type, name)!)
    for position in 0..len(refined) {
      mut binders.push((f"{name}.refined{position}", refined[position]))
    }
    mut _f.next = index + 1
  }
  Ok(binders)
}

/// A bound's dictionary, curried: one binder per method of the trait, named `T.method`, and one hypothesis per law of the trait, named `T.law`.
fn dictionary(mut _t: Translator, _name: String, _bound: Expression) -> Result[List[(String, NamedTerm)], ProofError] {
  key := head_key(_bound) or {
    return Err(unsupported("this form of bound"))
  }
  if module_text(key.module) == "core:ops" {
    return Ok([])
  }
  found := top_definition(_t, key) or {
    return Err(unsupported(f"the bound `{qualified(_t, key)}`"))
  }
  match found.1.form {
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      mut binders: List[(String, NamedTerm)] = []
      mut frame := frame_of(found.0, key.module, found.1.id)
      mut frame.self_name = _name
      for type_parameter in type_parameters {
        index := frame.next + size(TypeParameterNode(type_parameter)) - 1
        mut frame.binders.insert(index, _name)
        mut frame.next = index + 1
      }
      for above in supertraits {
        inherited := dictionary(mut _t, _name, above)!
        binders += inherited
        mut frame.next = frame.next + size(ExpressionNode(above))
      }
      for declared in models {
        mut frame.next = frame.next + size(ExpressionNode(declared._type))
      }
      for contract in contracts {
        mut frame.next = frame.next + size(ContractNode(contract))
      }
      for method in methods {
        match method.form {
          Function { parameters, result, .. } => {
            mut built := type_term(mut _t, frame, result)!
            for parameter in parameters.reversed() {
              domain := type_term(mut _t, frame, parameter._type)!
              built = implies(domain, built)
            }
            mut binders.push((f"{_name}.{found.0.names.get(method.id) or "method"}", built))
          },
          _ => {},
        }
      }
      for stated in laws {
        match stated.form {
          Law { type_parameters: own, parameters, _requires: required, _holds: held, .. } => {
            for type_parameter in own {
              mut frame.next = frame.next + size(TypeParameterNode(type_parameter))
            }
            mut inner := parameter_binders(mut _t, mut frame, parameters)!
            match required {
              Some(condition) => {
                one := proposition(mut _t, mut frame, condition)!
                mut inner.push(("required", one))
              },
              None => {},
            }
            statement := proposition(mut _t, mut frame, held)!
            mut frame.next = frame.next + 1
            mut binders.push((f"{_name}.{found.0.names.get(stated.id) or "law"}", for_all(inner, statement)))
          },
          _ => {},
        }
      }
      Ok(binders)
    },
    _ => Err(unsupported(f"the bound `{qualified(_t, key)}`, which is no trait,")),
  }
}

/// A law or a hypothesis a proof names, at its arguments, as a kernel term.
fn fact_term(mut _t: Translator, mut _f: Frame, _e: Expression) -> Result[NamedTerm, ProofError] {
  end := _f.next + size(ExpressionNode(_e))
  result := fact_inside(mut _t, mut _f, _e)
  mut _f.next = end
  result
}

fn fact_inside(mut _t: Translator, mut _f: Frame, _e: Expression) -> Result[NamedTerm, ProofError] {
  match _e.form {
    Local { binder } => Ok(Name(bound_name(_f, binder))),
    Global { key } => {
      _ := law_proven(mut _t, key)!
      Ok(Name(qualified(_t, key)))
    },
    Call { target, arguments } => match target {
      Static { definition, .. } => {
        operands := values(mut _t, mut _f, arguments)!
        if key_text(definition) == _f.own {
          for position in 0..len(arguments) {
            match arguments[position].value.form {
              Local { binder } => match _f.again.get(binder) {
                Some(hypothesis) => {
                  return Ok(Applied { function: Name(hypothesis), arguments: operands.drop(position + 1) })
                },
                None => {},
              },
              _ => {},
            }
          }
          return Err(unsupported("a law called on itself at a value that is no field of a matched parameter"))
        }
        _ := law_proven(mut _t, definition)!
        mut items: List[NamedTerm] = []
        match top_definition(_t, definition) {
          Some(found) => match found.1.form {
            Law { type_parameters, parameters, .. } => {
              mut nodes: List[Int] = []
              mut next := 0
              for type_parameter in type_parameters {
                next += size(TypeParameterNode(type_parameter))
                mut nodes.push(next - 1)
              }
              items = call_type_arguments(mut _t, _f, nodes, parameters, arguments, None, None)!
            },
            _ => {},
          },
          None => {},
        }
        Ok(Applied { function: Name(qualified(_t, definition)), arguments: items + operands })
      },
      _ => Err(unsupported("a fact that is no law at its arguments")),
    },
    _ => Err(unsupported("a fact that is no law and no hypothesis")),
  }
}

/// A written proof as the kernel's steps: a block's statements in order, a `match` or an `if` whose arms are proofs. The frame moves past the proof's nodes.
fn proof_steps(mut _t: Translator, mut _f: Frame, _e: Expression) -> Result[List[Step], ProofError] {
  end := _f.next + size(ExpressionNode(_e))
  result := proof_inside(mut _t, mut _f, _e)
  mut _f.next = end
  result
}

fn proof_inside(mut _t: Translator, mut _f: Frame, _e: Expression) -> Result[List[Step], ProofError] {
  match _e.form {
    Block { statements, result } => {
      mut steps: List[Step] = []
      for statement in statements {
        more := statement_steps(mut _t, mut _f, statement)!
        steps += more
      }
      match result.form {
        Tuple { .. } => {},
        _ => {
          more := proof_steps(mut _t, mut _f, result)!
          steps += more
        },
      }
      Ok(steps)
    },
    Match { subject, arms, .. } => {
      info := type_info(mut _t, _f, subject._type)!
      matched_value := match subject.form {
        Local { .. } => {
          mut _f.next = _f.next + 1
          None
        },
        _ => Some(value(mut _t, mut _f, subject)!),
      }
      {
        mut found: List[(Int, List[String], List[Step])] = []
        for arm in arms {
          shape := shape_of(_t, mut _f, info, arm.pattern)!
          names := if shape.position >= 0 {
            constructor := constructor_of(info, shape.position)!
            arm_names(mut _f, constructor, shape)
          } else {
            []
          }
          steps := proof_steps(mut _t, mut _f, arm.body)!
          mut found.push((shape.position, names, steps))
          mut _f.next = _f.next + 1
        }
        mut ordered: List[ProofArm] = []
        for position in 0..len(info.constructors) {
          mut chosen := false
          for candidate in found {
            if !chosen && (candidate.0 == position || candidate.0 == -1) {
              mut ordered.push(step_arm(candidate.1, candidate.2))
              chosen = true
            }
          }
          if !chosen {
            return Err(unsupported("a proof by cases with no arm for a member"))
          }
        }
        match matched_value {
          Some(one) => Ok([step_match_value(one, ordered)]),
          None => match subject.form {
            Local { binder } => Ok([step_match(bound_name(_f, binder), ordered)]),
            _ => Err(unsupported("a proof by cases on this value")),
          },
        }
      }
    },
    If { condition, then, otherwise } => {
      tested := value(mut _t, mut _f, condition)!
      mut first := proof_steps(mut _t, mut _f, then)!
      mut second := proof_steps(mut _t, mut _f, otherwise)!
      match tested {
        Applied { function, arguments } => {
          if function == Name("Integer.at_most_value") && len(arguments) == 2 {
            first = [step_fact("condition.holds", call("Integer.at_most_value_gives", arguments + [Name("condition")]))] + first
            second = [step_fact("condition.fails", call("Integer.at_most_value_denies", arguments + [Name("condition")]))] + second
          }
          if function == Name("Integer.same_value") && len(arguments) == 2 {
            first = [step_fact("condition.holds", call("Integer.same_value_gives", arguments + [Name("condition")]))] + first
          }
        },
        _ => {},
      }
      Ok([step_cases(tested, "condition", first, second)])
    },
    _ => Err(unsupported("a proof that is no block, match or if")),
  }
}

fn statement_steps(mut _t: Translator, mut _f: Frame, _statement: Statement) -> Result[List[Step], ProofError] {
  end := _f.next + size(StatementNode(_statement))
  result := statement_inside(mut _t, mut _f, _statement, end - 1)
  mut _f.next = end
  result
}

fn statement_inside(mut _t: Translator, mut _f: Frame, _statement: Statement, _own: Int) -> Result[List[Step], ProofError] {
  match _statement {
    Evaluate { value: inner } => proof_steps(mut _t, mut _f, inner),
    Simplify { laws, _once: once_only } => {
      mut facts: List[NamedTerm] = []
      for used in laws {
        one := fact_term(mut _t, mut _f, used)!
        mut facts.push(one)
      }
      if !once_only {
        facts += known_rewrites(_t)
      }
      Ok([step_simplify(facts, once_only)])
    },
    Fact { _law: used } => {
      one := fact_term(mut _t, mut _f, used)!
      name := _f.module.local_names.get(NodeKey { definition: _f.definition, node: _own }) or f"fact{_own}"
      mut _f.binders.insert(_own, name)
      Ok([step_fact(name, one)])
    },
    Unfold { functions } => {
      mut names: List[String] = []
      for function in functions {
        name := function_added(mut _t, function)!
        mut names.push(name)
      }
      Ok([step_unfold(names)])
    },
    Witness { value: given } => {
      one := value(mut _t, mut _f, given)!
      Ok([step_witness(one)])
    },
    Assume { condition } => match condition {
      Some(given) => {
        one := proposition(mut _t, mut _f, given)!
        Ok([step_assume(f"assumed{_own}", one)])
      },
      None => Err(unsupported("a bare `assume`, which trusts the goal as it stands")),
    },
    Lemma { condition, proof } => {
      stated := _f.next + size(ExpressionNode(condition)) - 1
      one := proposition(mut _t, mut _f, condition)!
      steps := proof_steps(mut _t, mut _f, proof)!
      name := _f.module.local_names.get(NodeKey { definition: _f.definition, node: _own }) or {
        _f.module.local_names.get(NodeKey { definition: _f.definition, node: stated }) or f"lemma{_own}"
      }
      mut _f.binders.insert(_own, name)
      mut _f.binders.insert(stated, name)
      Ok([step_lemma(name, one, steps)])
    },
    Calc { first, steps } => {
      start := value(mut _t, mut _f, first)!
      mut links: List[CalcLink] = []
      for step in steps {
        relation := name_of(_t.index, step.relation)
        if relation != "eq" && relation != "le" {
          return Err(unsupported(f"a chain link by `{relation}`"))
        }
        next_value := value(mut _t, mut _f, step.value)!
        proof := match step.proof {
          Some(written) => proof_steps(mut _t, mut _f, written)!,
          None => [],
        }
        mut links.push(calc_link(relation == "eq", next_value, proof))
      }
      Ok([step_calc(start, links)])
    },
    Decide { procedure } => Ok(
      [
        step_decide(
          match procedure {
            Arithmetic => 0,
            Nonlinear => 1,
            Bits => 2,
            Compute => 3,
            Auto => 4,
          },
        ),
      ],
    ),
    _ => Err(unsupported("this statement in a proof")),
  }
}

/// The theorem of the law `key`: its statement from its parameters, their refinements, its bounds' dictionaries and its `requires`; its proof from its `by`, or `auto` with none. Laws its proof names are proven first.
pub fn law_proven(mut _t: Translator, _key: Key) -> Result[Theorem, ProofError] {
  text := key_text(_key)
  match _t.laws.get(text) {
    Some(theorem) => {
      return Ok(theorem)
    },
    None => {},
  }
  name := qualified(_t, _key)
  if _t.busy.contains(text) {
    return Err(unsupported(f"the law `{name}`, used in its own proof through another law,"))
  }
  found := top_definition(_t, _key) or {
    return Err(unsupported(f"`{name}`, which is no law of a module,"))
  }
  match found.1.form {
    Law { type_parameters, parameters, _requires: required, _holds: held, proof } => {
      mut frame := frame_of(found.0, _key.module, found.1.id)
      mut binders: List[(String, NamedTerm)] = []
      for type_parameter in type_parameters {
        index := frame.next + size(TypeParameterNode(type_parameter)) - 1
        parameter := local_name(frame, index)
        mut frame.binders.insert(index, parameter)
        mut binders.push((parameter, Name("Type")))
        for bound in type_parameter.bounds {
          given := dictionary(mut _t, parameter, bound)!
          binders += given
        }
        mut frame.next = index + 1
      }
      plain := parameter_binders(mut _t, mut frame, parameters)!
      binders += plain
      match required {
        Some(condition) => {
          one := proposition(mut _t, mut frame, condition)!
          parts := conjuncts_of([one])
          for position in 0..len(parts) {
            mut binders.push((if position == 0 { "required" } else { f"required.{position}" }, parts[position]))
          }
        },
        None => {},
      }
      statement := proposition(mut _t, mut frame, held)!
      mut frame.next = frame.next + 1
      mut frame.own = text
      mut _t.busy.push(text)
      steps := match proof {
        Some(written) => proof_steps(mut _t, mut frame, written),
        None => Ok([step_decide(4)]),
      }
      _ := mut _t.busy.pop()
      result := proven(_t.library, name, for_all(binders, statement), steps!)!
      mut _t.library = result.0
      mut _t.laws.insert(text, result.1)
      Ok(result.1)
    },
    _ => Err(unsupported(f"`{name}`, which is no law,")),
  }
}

/// The kernel's verdict on the law `key`, with the translator kept for the laws after it.
pub fn prove_with(mut _t: Translator, _key: Key) -> Verdict {
  match law_proven(mut _t, _key) {
    Ok(theorem) => Proven { rung: Kernel, core: basis_of(theorem), facts_contradict: false },
    Err(error) => if error.step == "translate" {
      Unknown { reason: NotEncoded { reason: error.reason } }
    } else {
      FailedProof { step: error.step, goal: error.goal, reason: error.reason }
    },
  }
}

/// The kernel's verdict on the law `key` of some stored packages, core among them.
pub fn prove_by_kernel(_packages: List[Package], _key: Key) -> Verdict {
  match translator_for(_packages) {
    Ok(translator) => {
      mut started := translator
      prove_with(mut started, _key)
    },
    Err(error) => FailedProof { step: error.step, goal: error.goal, reason: error.reason },
  }
}

/// The laws of a package's modules: each law's name and key, in order.
pub fn laws_of(_package: Package) -> List[(String, Key)] {
  mut found: List[(String, Key)] = []
  for module in _package.modules {
    for definition in module.module.definitions {
      match definition.form {
        Law { .. } => {
          mut found.push((module.module.names.get(definition.id) or "law", Key { module: module.path, id: definition.id }))
        },
        _ => {},
      }
    }
  }
  found
}

/// The translation makes no theorem of its own: a law it proves has a proof `kernel_core` accepts for its statement, in the library the translation leaves.
law translation_agrees_with_kernel(translator, after: Translator, key: Key, theorem: Theorem)
  requires {
    mut started := translator
    law_proven(mut started, key) == Ok(theorem) && started == after
  }
  holds check(after.library.environment, [], proof_of(theorem), statement_of(theorem), default_fuel) is Ok

/// A verdict is proven only when the law's theorem exists.
law proven_only_with_a_theorem(translator: Translator, key: Key)
  holds {
    mut started := translator
    verdict := prove_with(mut started, key)
    !(verdict is Proven { .. }) || started.laws.contains(key_text(key))
  }
