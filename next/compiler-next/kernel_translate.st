//! The translation from the stored tree to the kernel (SPEC.md section 8.5): type definitions to inductive types, terminating functions to definitions through recursors, laws to statements, written proofs to the kernel's steps. Untrusted: every type, definition and proof it makes is checked by `kernel_core` as it is added, and a law is proven only when `kernel_core.prove` gives its theorem.

use tree.{
  SelfValue,
  Move,
  Module,
  ModulePath,
  Key,
  Id,
  NodeKey,
  Definition,
  Expression,
  Pattern,
  Statement,
  Arm,
  Parameter,
  TypeParameter,
  Argument,
  Function,
  TypeDefinition,
  Trait,
  Law,
  Integer,
  Small,
  Local,
  Global,
  SelfType,
  Call,
  Lambda,
  Construct,
  RecordLiteral,
  Tuple,
  ListLiteral,
  FieldAccess,
  TupleElement,
  Text,
  Large,
  Block,
  If,
  Match,
  And,
  Or,
  Implies,
  Iff,
  Not,
  It,
  RecordType,
  TupleType,
  Named,
  Atom,
  SumType,
  FunctionType,
  Refinement,
  TypeApplication,
  Static,
  Bound,
  Value,
  Bind,
  Evaluate,
  Assign,
  Simplify,
  Fact,
  Unfold,
  Witness,
  Assume,
  Lemma,
  Calc,
  Decide,
  Arithmetic,
  Nonlinear,
  Bits,
  Compute,
  Auto,
  Wildcard,
  Binding,
  LiteralPattern,
  NamedPattern,
  RecordPattern,
  ListPattern,
  TuplePattern,
  For,
}
use program.Package
use verdict.{Verdict, Proven, FailedProof, Unknown, NotEncoded, Kernel}
use walk.{
  Node,
  ExpressionNode,
  PatternNode,
  StatementNode,
  ParameterNode,
  TypeParameterNode,
  ContractNode,
  children,
  size,
}
use lower_index.{
  Index,
  FunctionEntry,
  build_index,
  entry_of,
  name_of,
  key_text,
  module_text,
  head_key,
  core_key,
}
use lower_layout.function_layouts
use kernel_core.{Theorem, basis_of, check, statement_of, proof_of, default_fuel}
use kernel_names.{
  NamedTerm,
  Name,
  Number,
  Applied,
  FunctionOf,
  MatchOn,
  NamedArm,
  Library,
  ProofError,
  call,
  for_all,
  function_of,
  implies,
  equals,
  with_definition,
  with_admitted,
  with_declaration,
  with_inductive,
  with_inductive_group,
}
use kernel_decisions.{decision_library, at_most_value}
use kernel_steps.{
  Step,
  CalcLink,
  ProofArm,
  proven,
  step_simplify,
  step_fact,
  step_unfold,
  step_witness,
  step_assume,
  step_lemma,
  step_calc,
  calc_link,
  step_decide,
  step_match,
  step_match_value,
  step_arm,
  step_cases,
}

/// A constructor as the translation knows it: its name in the library, its fields' names, and which fields are of the type itself.
type ConstructorInfo = {
  name: String,
  fields: List[String],
  recursive: List[Bool],
}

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
  ProofError {
    step: "translate",
    goal: "",
    reason: f"{_what} is not translated to the kernel yet",
  }
}

fn frame_of(module: Module, path: ModulePath, definition: Id) -> Frame {
  Frame {
    module,
    path,
    definition,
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
pub fn translator_for(
  _packages: List[Package],
) -> Result[Translator, ProofError] {
  library := decision_library()!
  index := build_index(_packages)
  mut types: Dict[String, TypeInfo] = Dict {}
  mut members: Dict[String, MemberInfo] = Dict {}
  match core_key(index, module: "types", name: "Bool") {
    Some(key) => {
      mut types.insert(
        key: key_text(key),
        value: TypeInfo {
          name: "Bool",
          constructors: [
            ConstructorInfo { name: "true", fields: [], recursive: [] },
            ConstructorInfo { name: "false", fields: [], recursive: [] },
          ],
        },
      )
      match core_key(index, module: "types", name: "True") {
        Some(member) => {
          mut members.insert(
            key: key_text(member),
            value: MemberInfo { owner: key_text(key), position: 0 },
          )
        },
        None => {},
      }
      match core_key(index, module: "types", name: "False") {
        Some(member) => {
          mut members.insert(
            key: key_text(member),
            value: MemberInfo { owner: key_text(key), position: 1 },
          )
        },
        None => {},
      }
    },
    None => {},
  }
  match core_key(index, module: "collections", name: "List") {
    Some(key) => {
      mut types.insert(
        key: key_text(key),
        value: TypeInfo {
          name: "List",
          constructors: [
            ConstructorInfo { name: "empty", fields: [], recursive: [] },
            ConstructorInfo {
              name: "prepend",
              fields: ["head", "tail"],
              recursive: [false, true],
            },
          ],
        },
      )
    },
    None => {},
  }
  Translator {
    library,
    index,
    types,
    members,
    functions: Dict {},
    laws: Dict {},
    busy: [],
    making: [],
    together: [],
    specialized: Dict {},
    sames: Dict {},
  }
}

fn qualified(t: Translator, key: Key) -> String {
  module_text(key.module) + "." + name_of(index: t.index, key)
}

fn top_definition(t: Translator, key: Key) -> Option[(Module, Definition)] {
  module := t.index.modules.get(module_text(key.module))?
  for definition in module.definitions {
    if definition.id == key.id {
      return (module, definition)
    }
  }
  None
}

/// The name a field was declared with.
fn field_name(t: Translator, field: Key) -> String {
  match t.index.modules.get(module_text(field.module)) {
    Some(module) => module.names.get(field.id) or name_of(
      index: t.index,
      key: field,
    ),
    None => name_of(index: t.index, key: field),
  }
}

fn local_name(frame: Frame, index: Int) -> String {
  frame.module.local_names.get(
    NodeKey { definition: frame.definition, node: index },
  ) or f"local{index}"
}

fn bound_name(frame: Frame, binder: Int) -> String {
  frame.binders.get(binder) or f"local{binder}"
}

fn parameter_name(frame: Frame, parameter: Parameter, index: Int) -> String {
  match parameter.id {
    Some(id) => frame.module.names.get(id) or local_name(frame, index),
    None => local_name(frame, index),
  }
}

/// The range of a machine integer type of core, by its qualified name.
fn machine_range(_name: String) -> Option[(Int, Int)] {
  if _name == "core:numbers.u8" {
    (0, 255)
  } else if _name == "core:numbers.u16" {
    (0, 65535)
  } else if _name == "core:numbers.u32" {
    (0, 4294967295)
  } else if _name == "core:numbers.u64" {
    (0, 18446744073709551615)
  } else if _name == "core:numbers.s8" {
    (-128, 127)
  } else if _name == "core:numbers.s16" {
    (-32768, 32767)
  } else if _name == "core:numbers.s32" {
    (-2147483648, 2147483647)
  } else if _name == "core:numbers.s64" {
    (-9223372036854775808, 9223372036854775807)
  } else {
    None
  }
}

/// The kernel type a named type stands for, made on the way when it is new. A type that can't be made is a type about which nothing is known.
fn named_type(mut t: Translator, key: Key) -> Result[NamedTerm, ProofError] {
  match named_type_made(mut t, key) {
    Ok(term) => term,
    Err(error) => {
      if error.reason.contains("refers to itself") {
        return error
      }
      name := qualified(t, key)
      mut statement := Name("Type")
      match top_definition(t, key) {
        Some(found) => match found.1.form {
          TypeDefinition { type_parameters, .. } => {
            for parameter in type_parameters {
              statement = implies(
                condition: Name("Type"),
                conclusion: statement,
              )
            }
          },
          _ => {
            return error
          },
        },
        None => {
          return error
        },
      }
      library := with_declaration(library: t.library, name, statement)!
      mut t.library = library
      mut t.types.insert(
        key: key_text(key),
        value: TypeInfo { name, constructors: [] },
      )
      Name(name)
    },
  }
}

fn named_type_made(
  mut t: Translator,
  key: Key,
) -> Result[NamedTerm, ProofError] {
  name := qualified(t, key)
  if name == "core:numbers.Int" || machine_range(name) is Some(_) {
    return Name("Integer")
  }
  if name == "core:types.Type" {
    return Name("Type")
  }
  text := key_text(key)
  for family in [("Dict", 2), ("Set", 1)] {
    if name == f"core:collections.{family.0}"
      || name == f"core:collections.{family.0}Of" {
      opaque := f"core:collections.{family.0}"
      if !t.types.contains(opaque) {
        mut statement := Name("Type")
        for position in 0..family.1 {
          statement = implies(condition: Name("Type"), conclusion: statement)
        }
        library := with_declaration(
          library: t.library,
          name: opaque,
          statement,
        )!
        mut t.library = library
        mut t.types.insert(
          key: opaque,
          value: TypeInfo { name: opaque, constructors: [] },
        )
      }
      return Name(opaque)
    }
  }
  match t.members.get(text) {
    Some(member) => match t.types.get(member.owner) {
      Some(info) => {
        return Name(info.name)
      },
      None => {},
    },
    None => {},
  }
  match t.types.get(text) {
    Some(info) => {
      if t.making.contains(text)
        && t.making.last() != Some(text)
        && !t.together.contains(text) {
        return unsupported(
          f"`{name}`, a type that refers to itself through another type,",
        )
      }
      return Name(info.name)
    },
    None => {},
  }
  if name == "core:text.String" {
    library := with_inductive(
      library: t.library,
      name: "String",
      parameters: [],
      level: 0,
      constructors: [
        (
          "String.of",
          [("bytes", call(function: "List", arguments: [Name("Integer")]))],
        ),
      ],
    )!
    mut t.library = library
    mut t.types.insert(
      key: text,
      value: TypeInfo {
        name: "String",
        constructors: [
          ConstructorInfo {
            name: "String.of",
            fields: ["bytes"],
            recursive: [false],
          },
        ],
      },
    )
    return Name("String")
  }
  looked := top_definition(t, key)
  match looked {
    Some(found) => match found.1.form {
      TypeDefinition { type_parameters, value, .. } => match value.form {
        SumType { members } => {
          plan := group_for(t, key)
          if plan.0.len() > 1 || plan.1.len() > 0 {
            added_group(mut t, members: plan.0, uses: plan.1)!
          } else {
            added_type(
              mut t,
              module: found.0,
              key,
              definition: found.1.id,
              type_parameters,
              members,
            )!
          }
          Name(name)
        },
        RecordType { .. } => {
          plan := group_for(t, key)
          if plan.0.len() > 1 || plan.1.len() > 0 {
            added_group(mut t, members: plan.0, uses: plan.1)!
          } else {
            added_type(
              mut t,
              module: found.0,
              key,
              definition: found.1.id,
              type_parameters,
              members: [value],
            )!
          }
          Name(name)
        },
        _ => {
          if type_parameters.len() > 0 {
            return unsupported(f"the generic alias `{name}`")
          }
          type_term(
            mut t,
            frame: frame_of(
              module: found.0,
              path: key.module,
              definition: found.1.id,
            ),
            type_: value,
          )
        },
      },
      _ => unsupported(f"`{name}` as a type"),
    },
    None => unsupported(
      f"the type `{name}`, a member declared by another sum or a definition not found,",
    ),
  }
}

/// Adds the inductive type of a sum or a record: one constructor per member, a member's record or tuple as its fields. A type that can't be made leaves no trace.
fn added_type(
  mut t: Translator,
  module: Module,
  key: Key,
  definition: Id,
  type_parameters: List[TypeParameter],
  members: List[Expression],
) -> Result[(), ProofError] {
  text := key_text(key)
  mut t.types.insert(
    key: text,
    value: TypeInfo { name: qualified(t, key), constructors: [] },
  )
  mut t.making.push(text)
  result := added_type_inside(
    mut t,
    module,
    key,
    definition,
    type_parameters,
    members,
  )
  _ := mut t.making.pop()
  if result is Err(_) {
    mut t.types.remove(text)
  }
  result
}

fn added_type_inside(
  mut t: Translator,
  module: Module,
  key: Key,
  definition: Id,
  type_parameters: List[TypeParameter],
  members: List[Expression],
) -> Result[(), ProofError] {
  name := qualified(t, key)
  text := key_text(key)
  mut frame := frame_of(module, path: key.module, definition)
  mut parameters: List[(String, NamedTerm)] = []
  for type_parameter in type_parameters {
    index := frame.next + size(TypeParameterNode(type_parameter)) - 1
    parameter := local_name(frame, index)
    mut frame.binders.insert(key: index, value: parameter)
    mut parameters.push((parameter, Name("Type")))
    mut frame.next = index + 1
  }
  made := constructors_of(mut t, module, key, frame, members, group: [name])!
  constructors := made.0
  infos := made.1
  library := with_inductive(
    library: t.library,
    name,
    parameters,
    level: 0,
    constructors,
  )!
  mut t.library = library
  mut t.types.insert(key: text, value: TypeInfo { name, constructors: infos })
  ()
}

/// The constructors of a type definition's members: for the library, and as the translation knows them. A field is recursive when its type is one of `group`, the library names of the types being made together.
fn constructors_of(
  mut t: Translator,
  module: Module,
  key: Key,
  frame: Frame,
  members: List[Expression],
  group: List[String],
) -> Result[
  (List[(String, List[(String, NamedTerm)])], List[ConstructorInfo]),
  ProofError,
] {
  frame_ := frame
  name := qualified(t, key)
  text := key_text(key)
  mut constructors: List[(String, List[(String, NamedTerm)])] = []
  mut infos: List[ConstructorInfo] = []
  mut position := 0
  for member in members {
    mut constructor := name + ".make"
    mut declared: List[(String, Expression)] = []
    match member.form {
      Named { id, inner } => {
        member_key := Key { module: key.module, id }
        constructor = qualified(t, key: member_key)
        mut t.members.insert(
          key: key_text(member_key),
          value: MemberInfo { owner: text, position },
        )
        match inner.form {
          RecordType { fields, .. } => {
            for field in fields {
              place := declared.len()
              mut declared.push(
                (module.names.get(field.id) or f"field{place}", field.type_),
              )
            }
          },
          TupleType { elements } => {
            for element in elements {
              place := declared.len()
              mut declared.push((f"item{place}", element))
            }
          },
          _ => {
            mut declared.push(("value", inner))
          },
        }
      },
      Atom { id } => {
        member_key := Key { module: key.module, id }
        constructor = qualified(t, key: member_key)
        mut t.members.insert(
          key: key_text(member_key),
          value: MemberInfo { owner: text, position },
        )
      },
      RecordType { fields, .. } => {
        mut t.members.insert(
          key: text,
          value: MemberInfo { owner: text, position },
        )
        for field in fields {
          place := declared.len()
          mut declared.push(
            (module.names.get(field.id) or f"field{place}", field.type_),
          )
        }
      },
      _ => {
        return unsupported(
          f"a member of `{name}` that is a type declared elsewhere",
        )
      },
    }
    mut fields: List[(String, NamedTerm)] = []
    mut field_names: List[String] = []
    mut recursive: List[Bool] = []
    for field in declared {
      field_type := type_term(mut t, frame: frame_, type_: field.1)!
      mut fields.push((field.0, field_type))
      mut field_names.push(field.0)
      mut recursive.push(match field_type {
        Name(head) => group.contains(head),
        Applied { function, .. } => match function {
          Name(head) => group.contains(head),
          _ => false,
        },
        _ => false,
      })
    }
    mut constructors.push((constructor, fields))
    mut infos.push(
      ConstructorInfo { name: constructor, fields: field_names, recursive },
    )
    position += 1
  }
  (constructors, infos)
}

/// Core's container a type is, at one named type: `List` or `Option`, and that type's key.
fn container_of(t: Translator, type_: Expression) -> Option[(String, Key)] {
  given := stripped(type_)
  match given.form {
    TypeApplication { generic, arguments } => {
      if arguments.len() != 1 {
        return None
      }
      head := head_key(generic)?
      name := qualified(t, key: head)
      mut container := ""
      if name == "core:collections.List" {
        container = "List"
      }
      if name == "core:types.Option"
        || name == "core:types.Some"
        || name == "core:types.None" {
        container = "Option"
      }
      if container == "" {
        return None
      }
      match stripped(arguments[0]).form {
        Global { key } => (container, key),
        _ => None,
      }
    },
    _ => None,
  }
}

fn special_key(container: String, key: Key) -> String {
  f"{container}<{key_text(key)}>"
}

/// Whether a type is a container held inside its own type's group, made as a member of that group.
fn is_specialized(t: Translator, type_: Expression) -> Bool {
  match container_of(t, type_) {
    Some(usage) => t.specialized.contains(
      special_key(container: usage.0, key: usage.1),
    ),
    None => false,
  }
}

/// The members of a sum or record type definition with no type parameters.
fn plain_members(
  t: Translator,
  key: Key,
) -> Option[(Module, Definition, List[Expression])] {
  found := top_definition(t, key)?
  match found.1.form {
    TypeDefinition { type_parameters, value, .. } => {
      if type_parameters.len() > 0 {
        return None
      }
      match value.form {
        SumType { members } => (found.0, found.1, members),
        RecordType { .. } => (found.0, found.1, [value]),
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
          mut found.push(field.type_)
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
fn references(
  t: Translator,
  type_: Expression,
  mut types: List[Key],
  mut uses: List[(String, Key)],
) {
  given := stripped(type_)
  match container_of(t, type_: given) {
    Some(usage) => {
      if plain_members(t, key: usage.1) is Some(_) {
        mut uses.push(usage)
        mut types.push(usage.1)
      }
      return
    },
    None => {},
  }
  match given.form {
    Global { key } => {
      if plain_members(t, key) is Some(_) {
        mut types.push(key)
      }
    },
    TypeApplication { generic, arguments } => {
      references(t, type_: generic, mut types, mut uses)
      for argument in arguments {
        references(t, type_: argument, mut types, mut uses)
      }
    },
    _ => {},
  }
}

/// Every type the fields of `key`'s type reach, through any number of types.
fn reached(t: Translator, key: Key) -> List[Key] {
  mut found: List[Key] = []
  mut texts: List[String] = []
  mut waiting := [key]
  mut first := true
  while waiting.len() > 0 {
    next := mut waiting.pop() or key
    text := key_text(next)
    if first || !texts.contains(text) {
      if !first {
        mut texts.push(text)
        mut found.push(next)
      }
      first = false
      match plain_members(t, key: next) {
        Some(definition) => {
          mut uses: List[(String, Key)] = []
          for field in field_types(definition.2) {
            references(t, type_: field, types: mut waiting, mut uses)
          }
        },
        None => {},
      }
    }
  }
  found
}

/// The types that must be made together with `key`'s: those it reaches that reach it back, itself first, and the containers that hold one of them inside another. A type that only holds itself directly is alone, with no containers.
fn group_for(t: Translator, key: Key) -> (List[Key], List[(String, Key)]) {
  own := key_text(key)
  mut members := [key]
  mut texts := [own]
  for candidate in reached(t, key) {
    text := key_text(candidate)
    if !texts.contains(text)
      && [key_text(back) for back in reached(t, key: candidate)].contains(own) {
      mut members.push(candidate)
      mut texts.push(text)
    }
  }
  mut uses: List[(String, Key)] = []
  mut seen: List[String] = []
  for member in members {
    match plain_members(t, key: member) {
      Some(definition) => {
        mut named: List[Key] = []
        mut held: List[(String, Key)] = []
        for field in field_types(definition.2) {
          references(t, type_: field, types: mut named, uses: mut held)
        }
        for usage in held {
          special := special_key(container: usage.0, key: usage.1)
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
fn added_group(
  mut t: Translator,
  members: List[Key],
  uses: List[(String, Key)],
) -> Result[(), ProofError] {
  before := t.together
  for member in members {
    text := key_text(member)
    mut t.types.insert(
      key: text,
      value: TypeInfo { name: qualified(t, key: member), constructors: [] },
    )
    mut t.making.push(text)
    mut t.together.push(text)
  }
  for usage in uses {
    mut t.specialized.insert(
      key: special_key(container: usage.0, key: usage.1),
      value: f"{usage.0}<{qualified(t, key: usage.1)}>",
    )
  }
  result := added_group_inside(mut t, members, uses)
  for member in members {
    _ := mut t.making.pop()
    if result is Err(_) {
      mut t.types.remove(key_text(member))
    }
  }
  if result is Err(_) {
    for usage in uses {
      mut t.specialized.remove(special_key(container: usage.0, key: usage.1))
      mut t.types.remove(special_key(container: usage.0, key: usage.1))
    }
  }
  mut t.together = before
  result
}

fn added_group_inside(
  mut t: Translator,
  members: List[Key],
  uses: List[(String, Key)],
) -> Result[(), ProofError] {
  mut names: List[String] = []
  for member in members {
    mut names.push(qualified(t, key: member))
  }
  for usage in uses {
    mut names.push(f"{usage.0}<{qualified(t, key: usage.1)}>")
  }
  mut declared: List[(String, List[(String, List[(String, NamedTerm)])])] = []
  mut infos: List[(String, TypeInfo)] = []
  for member in members {
    definition := plain_members(t, key: member) or {
      return unsupported(
        f"`{qualified(t, key: member)}`, a generic type that refers to itself through another type,",
      )
    }
    made := constructors_of(
      mut t,
      module: definition.0,
      key: member,
      frame: frame_of(
        module: definition.0,
        path: member.module,
        definition: definition.1.id,
      ),
      members: definition.2,
      group: names,
    )!
    name := qualified(t, key: member)
    mut declared.push((name, made.0))
    mut infos.push((key_text(member), TypeInfo { name, constructors: made.1 }))
  }
  for usage in uses {
    name := f"{usage.0}<{qualified(t, key: usage.1)}>"
    held := Name(qualified(t, key: usage.1))
    if usage.0 == "List" {
      mut declared.push(
        (
          name,
          [
            (f"{name}.empty", []),
            (f"{name}.prepend", [("head", held), ("tail", Name(name))]),
          ],
        ),
      )
      mut infos.push(
        (
          special_key(container: usage.0, key: usage.1),
          TypeInfo {
            name,
            constructors: [
              ConstructorInfo {
                name: f"{name}.empty",
                fields: [],
                recursive: [],
              },
              ConstructorInfo {
                name: f"{name}.prepend",
                fields: ["head", "tail"],
                recursive: [true, true],
              },
            ],
          },
        ),
      )
    } else {
      mut declared.push(
        (name, [(f"{name}.Some", [("value", held)]), (f"{name}.None", [])]),
      )
      mut infos.push(
        (
          special_key(container: usage.0, key: usage.1),
          TypeInfo {
            name,
            constructors: [
              ConstructorInfo {
                name: f"{name}.Some",
                fields: ["value"],
                recursive: [true],
              },
              ConstructorInfo {
                name: f"{name}.None",
                fields: [],
                recursive: [],
              },
            ],
          },
        ),
      )
    }
  }
  library := with_inductive_group(library: t.library, members: declared)!
  mut t.library = library
  for info in infos {
    mut t.types.insert(key: info.0, value: info.1)
  }
  ()
}

/// The kernel type of a stored type.
fn type_term(
  mut t: Translator,
  frame: Frame,
  type_: Expression,
) -> Result[NamedTerm, ProofError] {
  match type_.form {
    Global { key } => named_type(mut t, key),
    TypeApplication { generic, arguments } => {
      match container_of(t, type_) {
        Some(usage) => {
          _ := named_type(mut t, key: usage.1)!
          match t.specialized.get(
            special_key(container: usage.0, key: usage.1),
          ) {
            Some(name) => {
              return Name(name)
            },
            None => {},
          }
        },
        None => {},
      }
      head := type_term(mut t, frame, type_: generic)!
      mut resolved: List[NamedTerm] = []
      for argument in arguments {
        resolved_argument := type_term(mut t, frame, type_: argument)!
        mut resolved.push(resolved_argument)
      }
      Applied { function: head, arguments: resolved }
    },
    Local { binder } => Name(bound_name(frame, binder)),
    SelfType => Name(frame.self_name),
    Refinement { base, .. } => type_term(mut t, frame, type_: base),
    FunctionType { parameters, result } => {
      mut built := type_term(mut t, frame, type_: result)!
      for parameter in parameters.reversed() {
        domain := type_term(mut t, frame, type_: parameter.type_)!
        built = implies(condition: domain, conclusion: built)
      }
      built
    },
    TupleType { elements } => if elements.len() == 0 {
      Name("True")
    } else {
      info := tuple_info(mut t, count: elements.len())!
      mut resolved: List[NamedTerm] = []
      for element in elements {
        one := type_term(mut t, frame, type_: element)!
        mut resolved.push(one)
      }
      Applied { function: Name(info.name), arguments: resolved }
    },
    _ => unsupported("this form of type"),
  }
}

/// The tuples of `count` elements as an inductive type with one constructor, made when first asked for.
fn tuple_info(mut t: Translator, count: Int) -> Result[TypeInfo, ProofError] {
  name := f"Tuple{count}"
  match t.types.get(name) {
    Some(info) => {
      return info
    },
    None => {},
  }
  mut parameters: List[(String, NamedTerm)] = []
  mut fields: List[(String, NamedTerm)] = []
  mut names: List[String] = []
  mut recursive: List[Bool] = []
  for position in 0..count {
    mut parameters.push((f"type{position}", Name("Type")))
    mut fields.push((f"item{position}", Name(f"type{position}")))
    mut names.push(f"item{position}")
    mut recursive.push(false)
  }
  library := with_inductive(
    library: t.library,
    name,
    parameters,
    level: 0,
    constructors: [(f"{name}.make", fields)],
  )!
  mut t.library = library
  info := TypeInfo {
    name,
    constructors: [
      ConstructorInfo { name: f"{name}.make", fields: names, recursive },
    ],
  }
  mut t.types.insert(key: name, value: info)
  info
}

/// The `Bool`-valued `==` of a type: the integers' own, or a function taken on the word of the compiler's structural equality, which decides equality (named in the basis of every theorem that uses it).
fn same_at(
  mut t: Translator,
  frame: Frame,
  type_: Expression,
) -> Result[NamedTerm, ProofError] {
  carrier := type_term(mut t, frame, type_)!
  if carrier == Name("Integer") {
    return Name("Integer.same_value")
  }
  text := term_text(carrier) or {
    return unsupported("`==` as a value on this type")
  }
  match t.sames.get(text) {
    Some(name) => {
      return Name(name)
    },
    None => {},
  }
  name := f"{text}.same"
  oracle := "structural equality"
  a := Name("a")
  b := Name("b")
  first := with_admitted(
    library: t.library,
    oracle,
    name,
    statement: implies(
      condition: carrier,
      conclusion: implies(condition: carrier, conclusion: Name("Bool")),
    ),
  ) except error {
    return unsupported("`==` as a value on a type that is not closed")
  }
  second := with_admitted(
    library: first,
    oracle,
    name: f"{name}_reflexive",
    statement: for_all(
      binders: [("a", carrier)],
      body: equals(
        carrier: Name("Bool"),
        left: call(function: name, arguments: [a, a]),
        right: Name("true"),
      ),
    ),
  )!
  third := with_admitted(
    library: second,
    oracle,
    name: f"{name}_gives",
    statement: for_all(
      binders: [("a", carrier), ("b", carrier)],
      body: implies(
        condition: equals(
          carrier: Name("Bool"),
          left: call(function: name, arguments: [a, b]),
          right: Name("true"),
        ),
        conclusion: equals(carrier, left: a, right: b),
      ),
    ),
  )!
  mut t.library = third
  mut t.sames.insert(key: text, value: name)
  Name(name)
}

/// A type's kernel term as text, when it is a name or a name applied to such types.
fn term_text(_term: NamedTerm) -> Option[String] {
  match _term {
    Name(name) => name,
    Applied { function, arguments } => {
      mut text := term_text(function)? + "["
      for position in 0..arguments.len() {
        if position > 0 {
          text += ", "
        }
        text += term_text(arguments[position])?
      }
      text + "]"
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
fn type_arguments(
  mut t: Translator,
  frame: Frame,
  type_: Option[Expression],
) -> Result[List[NamedTerm], ProofError] {
  match type_ {
    Some(given) => match given.form {
      TypeApplication { arguments, .. } => {
        if is_specialized(t, type_: given) {
          return Ok([])
        }
        mut resolved: List[NamedTerm] = []
        for argument in arguments {
          resolved_argument := type_term(mut t, frame, type_: argument)!
          mut resolved.push(resolved_argument)
        }
        resolved
      },
      Refinement { base, .. } => type_arguments(mut t, frame, type_: base),
      TupleType { elements } => {
        mut resolved: List[NamedTerm] = []
        for element in elements {
          one := type_term(mut t, frame, type_: element)!
          mut resolved.push(one)
        }
        resolved
      },
      _ => Ok([]),
    },
    None => Ok([]),
  }
}

/// What is known of the inductive type a stored type names.
fn type_info(
  mut t: Translator,
  frame: Frame,
  type_: Option[Expression],
) -> Result[TypeInfo, ProofError] {
  given := type_ or { return unsupported("a value with no type") }
  _ := type_term(mut t, frame, type_: given)!
  match stripped(given).form {
    TupleType { elements } => {
      if elements.len() > 0 {
        return tuple_info(mut t, count: elements.len())
      }
    },
    _ => {},
  }
  match container_of(t, type_: given) {
    Some(usage) => match t.types.get(
      special_key(container: usage.0, key: usage.1),
    ) {
      Some(info) => {
        return info
      },
      None => {},
    },
    None => {},
  }
  head := head_key(given) or {
    return unsupported("a match on a value of this type")
  }
  text := key_text(head)
  match t.members.get(text) {
    Some(member) => match t.types.get(member.owner) {
      Some(info) => info,
      None => unsupported("a match on a value of this type"),
    },
    None => match t.types.get(text) {
      Some(info) => info,
      None => unsupported(f"a match on a `{qualified(t, key: head)}`"),
    },
  }
}

/// The constructor at `position` of a type, when the type is made and has it.
fn constructor_of(
  info: TypeInfo,
  position: Int,
) -> Result[ConstructorInfo, ProofError] {
  if position < 0 || position >= info.constructors.len() {
    return unsupported(
      f"a member of `{info.name}` used before the type is made, or of another type,",
    )
  }
  info.constructors[position]
}

fn stripped(_type: Expression) -> Expression {
  match _type.form {
    Refinement { base, .. } => stripped(base),
    _ => _type,
  }
}

/// Finds what each type parameter of a declared type stands for in an actual type.
fn bind_types(declared, actual: Expression, mut found: Dict[Int, Expression]) {
  actual_ := stripped(actual)
  match declared.form {
    Local { binder } => {
      if !found.contains(binder) {
        mut found.insert(key: binder, value: actual_)
      }
    },
    Refinement { base, .. } => bind_types(
      declared: base,
      actual: actual_,
      mut found,
    ),
    TypeApplication { arguments, .. } => match actual_.form {
      TypeApplication { arguments: given, .. } => {
        for position in 0..arguments.len() {
          if position < given.len() {
            bind_types(
              declared: arguments[position],
              actual: given[position],
              mut found,
            )
          }
        }
      },
      _ => {},
    },
    FunctionType { parameters, result } => match actual_.form {
      FunctionType { parameters: given, result: given_result } => {
        for position in 0..parameters.len() {
          if position < given.len() {
            bind_types(
              declared: parameters[position].type_,
              actual: given[position].type_,
              mut found,
            )
          }
        }
        bind_types(declared: result, actual: given_result, mut found)
      },
      _ => {},
    },
    _ => {},
  }
}

/// The type arguments of a call: each type parameter of the callee (the nodes `type_parameters`), found by matching its parameters' declared types against the arguments' types.
fn call_type_arguments(
  mut t: Translator,
  frame: Frame,
  type_parameters: List[Int],
  parameters: List[Parameter],
  arguments: List[Argument],
  result, call_type: Option[Expression],
) -> Result[List[NamedTerm], ProofError] {
  mut found: Dict[Int, Expression] = Dict {}
  for argument in arguments {
    for parameter in parameters {
      if parameter.id == Some(argument.parameter.id) {
        match argument.value.type_ {
          Some(actual) => bind_types(
            declared: parameter.type_,
            actual,
            mut found,
          ),
          None => {},
        }
      }
    }
  }
  match result {
    Some(declared) => match call_type {
      Some(actual) => bind_types(declared, actual, mut found),
      None => {},
    },
    None => {},
  }
  mut resolved: List[NamedTerm] = []
  for type_parameter in type_parameters {
    match found.get(type_parameter) {
      Some(actual) => {
        argument := type_term(mut t, frame, type_: actual)!
        mut resolved.push(argument)
      },
      None => {
        return unsupported(
          "a call whose type arguments its arguments don't give",
        )
      },
    }
  }
  resolved
}

/// The name of core's operator a call is written with, or "" when it is none.
fn operator_of(t: Translator, key: Key) -> String {
  if module_text(key.module) != "core:ops" {
    return ""
  }
  name := name_of(index: t.index, key)
  if ["add", "sub", "mul", "neg", "eq", "lt", "le", "gt", "ge"].contains(name) {
    name
  } else {
    ""
  }
}

fn is_integer(
  mut t: Translator,
  frame: Frame,
  type_: Option[Expression],
) -> Bool {
  match type_ {
    Some(given) => match type_term(mut t, frame, type_: given) {
      Ok(term) => term == Name("Integer"),
      Err(_) => false,
    },
    None => false,
  }
}

fn is_list(t: Translator, type_: Option[Expression]) -> Bool {
  match type_ {
    Some(given) => match head_key(given) {
      Some(head) => qualified(t, key: head) == "core:collections.List",
      None => false,
    },
    None => false,
  }
}

fn plus(left, right: NamedTerm) -> NamedTerm {
  call(function: "Integer.add", arguments: [left, right])
}

fn at_most(left, right: NamedTerm) -> NamedTerm {
  call(function: "Integer.less_equal", arguments: [left, right])
}

/// Whether a function's body calls the function with the key text `key`.
fn calls(node: Node, key: String) -> Bool {
  match node {
    ExpressionNode(expression) => match expression.form {
      Call { target, .. } => match target {
        Static { definition, .. } => {
          if key_text(definition) == key {
            return true
          }
        },
        _ => {},
      },
      _ => {},
    },
    _ => {},
  }
  for child in children(node) {
    if calls(node: child, key) {
      return true
    }
  }
  false
}

/// A stored value as a kernel term. The frame moves past the value's nodes.
fn value(
  mut t: Translator,
  mut f: Frame,
  e: Expression,
) -> Result[NamedTerm, ProofError] {
  end := f.next + size(ExpressionNode(e))
  result := value_inside(mut t, mut f, e)
  mut f.next = end
  result
}

fn values(
  mut t: Translator,
  mut f: Frame,
  arguments: List[Argument],
) -> Result[List[NamedTerm], ProofError] {
  mut translated: List[NamedTerm] = []
  for argument in arguments {
    one := value(mut t, mut f, e: argument.value)!
    mut translated.push(one)
  }
  translated
}

fn operation(
  mut t: Translator,
  mut f: Frame,
  operator: String,
  arguments: List[Argument],
  type_: Option[Expression],
) -> Result[NamedTerm, ProofError] {
  operands := values(mut t, mut f, arguments)!
  first := if arguments.len() > 0 {
    arguments[0].value.type_
  } else {
    None
  }
  if is_integer(mut t, frame: f, type_: first) {
    if operator == "add" && operands.len() == 2 {
      return plus(left: operands[0], right: operands[1])
    }
    if operator == "sub" && operands.len() == 2 {
      return plus(
        left: operands[0],
        right: call(
          function: "Integer.multiply",
          arguments: [Number(-1), operands[1]],
        ),
      )
    }
    if operator == "mul" && operands.len() == 2 {
      return call(
        function: "Integer.multiply",
        arguments: [operands[0], operands[1]],
      )
    }
    if operator == "neg" && operands.len() == 1 {
      return call(
        function: "Integer.multiply",
        arguments: [Number(-1), operands[0]],
      )
    }
  }
  if is_integer(mut t, frame: f, type_: first) && operands.len() == 2 {
    if operator == "le" {
      return at_most_value(left: operands[0], right: operands[1])
    }
    if operator == "lt" {
      return at_most_value(
        left: plus(left: operands[0], right: Number(1)),
        right: operands[1],
      )
    }
    if operator == "ge" {
      return at_most_value(left: operands[1], right: operands[0])
    }
    if operator == "gt" {
      return at_most_value(
        left: plus(left: operands[1], right: Number(1)),
        right: operands[0],
      )
    }
  }
  if operator == "eq" && operands.len() == 2 {
    same := same_at(mut t, frame: f, type_: first or arguments[0].value)!
    return Applied { function: same, arguments: operands }
  }
  if is_list(t, type_: first) && operator == "add" && operands.len() == 2 {
    if is_specialized(t, type_: first or arguments[0].value) {
      return unsupported("`+` on a list held inside its own type")
    }
    items := type_arguments(mut t, frame: f, type_)!
    return call(function: "List.append", arguments: items + operands)
  }
  unsupported(f"the operator `{operator}` as a value on this type")
}

/// A match whose patterns each name one constructor and bind its fields: the recursor of the subject's type.
fn flat_match(
  mut t: Translator,
  mut f: Frame,
  subject: Expression,
  arms: List[Arm],
  matched, domain, result: NamedTerm,
) -> Result[NamedTerm, ProofError] {
  info := type_info(mut t, frame: f, type_: subject.type_)!
  items := type_arguments(mut t, frame: f, type_: subject.type_)!
  translated := arms_of(mut t, mut f, info, arms, others: [])!
  MatchOn {
    inductive: info.name,
    parameters: items,
    motive: function_of(binders: [("_", domain)], body: result),
    subject: matched,
    arms: translated,
  }
}

/// The name of core's list method a key is, among those the library has a model of, or "".
fn list_method(t: Translator, key: Key) -> String {
  for name in ["get", "map", "all", "any", "contains"] {
    if Some(key)
      == core_key(index: t.index, module: "collections", name: f"List.{name}") {
      return name
    }
  }
  ""
}

/// A call of one of core's list methods, as its model: `map`, `all` and `any` the library's, `contains` an `any` with the items' equality, `get` by recursion on the list with the index counted down.
fn list_call(
  mut t: Translator,
  mut f: Frame,
  method: String,
  arguments: List[Argument],
  type_: Option[Expression],
) -> Result[NamedTerm, ProofError] {
  listed := arguments[0].value.type_
  items := type_arguments(mut t, frame: f, type_: listed)!
  special := is_specialized(t, type_: listed or arguments[0].value)
  operands := values(mut t, mut f, arguments)!
  if method == "get" && operands.len() == 2 {
    from := type_info(mut t, frame: f, type_: listed)!
    into := type_info(mut t, frame: f, type_)!
    domain := type_term(mut t, frame: f, type_: listed or arguments[0].value)!
    result := type_term(mut t, frame: f, type_: type_ or arguments[0].value)!
    into_items := type_arguments(mut t, frame: f, type_)!
    mut some := -1
    mut none := -1
    for position in 0..into.constructors.len() {
      if into.constructors[position].fields.len() == 1 {
        some = position
      } else {
        none = position
      }
    }
    found := constructor_of(info: into, position: some)!
    missing := constructor_of(info: into, position: none)!
    taken := constructor_of(info: from, position: 1)!
    mut names := ["get.head", "_"]
    if taken.recursive.len() > 0 && taken.recursive[0] {
      mut names.push("_")
    }
    mut names.push("get.rest")
    index := Name("get.index")
    nothing := call(function: missing.name, arguments: into_items)
    return Applied {
      function: MatchOn {
        inductive: from.name,
        parameters: items,
        motive: function_of(
          binders: [("_", domain)],
          body: implies(condition: Name("Integer"), conclusion: result),
        ),
        subject: operands[0],
        arms: [
          NamedArm {
            names: [],
            body: function_of(
              binders: [("get.index", Name("Integer"))],
              body: nothing,
            ),
          },
          NamedArm {
            names,
            body: function_of(
              binders: [("get.index", Name("Integer"))],
              body: call(
                function: "Integer.choose",
                arguments: [
                  result,
                  index,
                  Number(-1),
                  nothing,
                  call(
                    function: "Integer.choose",
                    arguments: [
                      result,
                      index,
                      Number(0),
                      call(
                        function: found.name,
                        arguments: into_items + [Name("get.head")],
                      ),
                      call(
                        function: "get.rest",
                        arguments: [plus(left: index, right: Number(-1))],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          },
        ],
      },
      arguments: [operands[1]],
    }
  }
  if method == "map" && operands.len() == 2 {
    into_items := type_arguments(mut t, frame: f, type_)!
    if !special && !is_specialized(t, type_: type_ or arguments[0].value) {
      return call(
        function: "List.map",
        arguments: items + into_items + operands,
      )
    }
    from := type_info(mut t, frame: f, type_: listed)!
    into := type_info(mut t, frame: f, type_)!
    domain := type_term(mut t, frame: f, type_: listed or arguments[0].value)!
    result := type_term(mut t, frame: f, type_: type_ or arguments[0].value)!
    taken := constructor_of(info: from, position: 1)!
    nothing := constructor_of(info: into, position: 0)!
    more := constructor_of(info: into, position: 1)!
    mut names := ["map.head", "_"]
    if taken.recursive.len() > 0 && taken.recursive[0] {
      mut names.push("_")
    }
    mut names.push("map.rest")
    return MatchOn {
      inductive: from.name,
      parameters: items,
      motive: function_of(binders: [("_", domain)], body: result),
      subject: operands[0],
      arms: [
        NamedArm {
          names: [],
          body: call(function: nothing.name, arguments: into_items),
        },
        NamedArm {
          names,
          body: call(
            function: more.name,
            arguments: into_items
              + [
                Applied {
                  function: operands[1],
                  arguments: [Name("map.head")],
                },
                Name("map.rest"),
              ],
          ),
        },
      ],
    }
  }
  if special {
    return unsupported(f"`{method}` of a list held inside its own type")
  }
  if (method == "all" || method == "any") && operands.len() == 2 {
    return call(function: f"List.{method}", arguments: items + operands)
  }
  if method == "contains" && operands.len() == 2 && items.len() == 1 {
    item_type := match (listed or arguments[0].value).form {
      TypeApplication { arguments: given, .. } => if given.len() == 1 {
        given[0]
      } else {
        return unsupported("`contains` of this list")
      },
      _ => {
        return unsupported("`contains` of this list")
      },
    }
    same := same_at(mut t, frame: f, type_: item_type)!
    return call(
      function: "List.any",
      arguments: items
        + [
          operands[0],
          function_of(
            binders: [("contains.item", items[0])],
            body: Applied {
              function: same,
              arguments: [Name("contains.item"), operands[1]],
            },
          ),
        ],
    )
  }
  unsupported(f"the list method `{method}` with these arguments")
}

fn value_inside(
  mut t: Translator,
  mut f: Frame,
  e: Expression,
) -> Result[NamedTerm, ProofError] {
  match e.form {
    Integer { value: number } => match number {
      Small(small) => Number(small),
      Large(bytes) => {
        mut total := 0
        for byte in bytes.reversed() {
          total = total * 256 + byte
        }
        Number(total)
      },
    },
    Text { value: text } => {
      string_key := core_key(
        index: t.index,
        module: "text",
        name: "String",
      ) or { return unsupported("a text with no `String` in core") }
      _ := named_type(mut t, key: string_key)!
      mut bytes := call(function: "empty", arguments: [Name("Integer")])
      mut position := text.byte_len() - 1
      while position >= 0 {
        bytes = call(
          function: "prepend",
          arguments: [
            Name("Integer"),
            Number(Int(text.byte_at(position))),
            bytes,
          ],
        )
        position -= 1
      }
      call(function: "String.of", arguments: [bytes])
    },
    Local { binder } => Name(bound_name(frame: f, binder)),
    It => Name(f.it_name),
    SelfValue => unsupported("`self` in a trait's own rule or a ghost value"),
    Move { value: moved } => value_inside(mut t, mut f, e: moved),
    Global { key } => {
      match t.members.get(key_text(key)) {
        Some(member) => {
          info := type_info(mut t, frame: f, type_: e.type_)!
          items := type_arguments(mut t, frame: f, type_: e.type_)!
          constructor := constructor_of(info, position: member.position)!
          call(function: constructor.name, arguments: items)
        },
        None => {
          _ := type_term(mut t, frame: f, type_: e.type_ or e)!
          match t.members.get(key_text(key)) {
            Some(member) => {
              info := type_info(mut t, frame: f, type_: e.type_)!
              items := type_arguments(mut t, frame: f, type_: e.type_)!
              constructor := constructor_of(info, position: member.position)!
              call(function: constructor.name, arguments: items)
            },
            None => unsupported(f"the constant `{qualified(t, key)}`"),
          }
        },
      }
    },
    Call { target, arguments } => match target {
      Static { definition, written_as } => {
        operator := match written_as {
          Some(written) => operator_of(t, key: written),
          None => "",
        }
        if operator != "" {
          return operation(mut t, mut f, operator, arguments, type_: e.type_)
        }
        if qualified(t, key: definition) == "core:collections.len"
          || Some(definition)
            == core_key(
              index: t.index,
              module: "collections",
              name: "List.len",
            ) {
          items := if arguments.len() > 0 {
            type_arguments(mut t, frame: f, type_: arguments[0].value.type_)!
          } else {
            []
          }
          if arguments.len() > 0
            && is_specialized(
              t,
              type_: arguments[0].value.type_ or arguments[0].value,
            ) {
            return unsupported("`len` of a list held inside its own type")
          }
          operands := values(mut t, mut f, arguments)!
          return call(function: "List.count", arguments: items + operands)
        }
        method := list_method(t, key: definition)
        if method != "" && arguments.len() > 0 {
          return list_call(mut t, mut f, method, arguments, type_: e.type_)
        }
        if key_text(definition) == f.own && f.subject >= 0 {
          operands := values(mut t, mut f, arguments)!
          if f.subject < arguments.len() {
            match arguments[f.subject].value.form {
              Local { binder } => match f.again.get(binder) {
                Some(hypothesis) => {
                  mut others: List[NamedTerm] = []
                  for position in 0..operands.len() {
                    if position != f.subject {
                      mut others.push(operands[position])
                    }
                  }
                  return Applied {
                    function: Name(hypothesis),
                    arguments: others,
                  }
                },
                None => {},
              },
              _ => {},
            }
          }
          return unsupported(
            "a recursive call on a value that is no field of the matched one",
          )
        }
        name := function_added(mut t, key: definition)!
        mut items: List[NamedTerm] = []
        match entry_of(index: t.index, key: definition) {
          Some(FunctionEntry { home }) => match home.top.form {
            Function { parameters, result, .. } => {
              layouts := function_layouts(home.top)
              if home.method < layouts.len() {
                items = call_type_arguments(
                  mut t,
                  frame: f,
                  type_parameters: layouts[home.method].type_parameters,
                  parameters,
                  arguments,
                  result: result,
                  call_type: e.type_,
                )!
              }
            },
            _ => {},
          },
          _ => {},
        }
        operands := values(mut t, mut f, arguments)!
        Applied { function: Name(name), arguments: items + operands }
      },
      Bound { type_parameter, method } => {
        operator := operator_of(t, key: method)
        if operator != "" {
          return operation(mut t, mut f, operator, arguments, type_: e.type_)
        }
        operands := values(mut t, mut f, arguments)!
        Applied {
          function: Name(
            f"{bound_name(frame: f, binder: type_parameter)}.{name_of(index: t.index, key: method)}",
          ),
          arguments: operands,
        }
      },
      Value { function } => {
        applied := value(mut t, mut f, e: function)!
        operands := values(mut t, mut f, arguments)!
        Applied { function: applied, arguments: operands }
      },
      _ => unsupported("a call through a trait value"),
    },
    Lambda { parameters, body } => {
      mut binders: List[(String, NamedTerm)] = []
      for parameter in parameters {
        index := f.next + size(ParameterNode(parameter)) - 1
        name := parameter_name(frame: f, parameter, index)
        mut f.binders.insert(key: index, value: name)
        domain := type_term(mut t, frame: f, type_: parameter.type_)!
        mut binders.push((name, domain))
        mut f.next = index + 1
      }
      inner := value(mut t, mut f, e: body)!
      function_of(binders, body: inner)
    },
    Construct { named, value: payload } => {
      _ := type_term(mut t, frame: f, type_: e.type_ or e)!
      member := t.members.get(key_text(named)) or {
        return unsupported(f"making a `{qualified(t, key: named)}`")
      }
      info := type_info(mut t, frame: f, type_: e.type_)!
      items := type_arguments(mut t, frame: f, type_: e.type_)!
      mut fields: List[NamedTerm] = []
      match payload.form {
        RecordLiteral { base, fields: given } => {
          match base {
            Some(updated) => {
              constructor := constructor_of(info, position: member.position)!
              previous := value(mut t, mut f, e: updated)!
              domain := type_term(mut t, frame: f, type_: e.type_ or e)!
              mut names: List[String] = []
              mut parts: List[NamedTerm] = []
              for position in 0..constructor.fields.len() {
                mut names.push(f"field{position}")
                mut parts.push(Name(f"field{position}"))
              }
              for field in given {
                one := value(mut t, mut f, e: field.value)!
                wanted := field_name(t, field: field.field)
                for position in 0..constructor.fields.len() {
                  if constructor.fields[position] == wanted {
                    mut parts[position] = one
                    ()
                  }
                }
              }
              return MatchOn {
                inductive: info.name,
                parameters: items,
                motive: function_of(binders: [("_", domain)], body: domain),
                subject: previous,
                arms: [
                  NamedArm {
                    names,
                    body: call(
                      function: constructor.name,
                      arguments: items + parts,
                    ),
                  },
                ],
              }
            },
            None => {},
          }
          for field in given {
            one := value(mut t, mut f, e: field.value)!
            mut fields.push(one)
          }
        },
        Tuple { elements } => {
          for element in elements {
            one := value(mut t, mut f, e: element)!
            mut fields.push(one)
          }
        },
        _ => {
          one := value(mut t, mut f, e: payload)!
          mut fields.push(one)
        },
      }
      made := constructor_of(info, position: member.position)!
      call(function: made.name, arguments: items + fields)
    },
    FieldAccess { record, field } => {
      subject := value(mut t, mut f, e: record)!
      info := type_info(mut t, frame: f, type_: record.type_)!
      wanted := field_name(t, field)
      domain := type_term(mut t, frame: f, type_: record.type_ or record)!
      result := type_term(mut t, frame: f, type_: e.type_ or e)!
      items := type_arguments(mut t, frame: f, type_: record.type_)!
      mut arms: List[NamedArm] = []
      for constructor in info.constructors {
        mut names: List[String] = []
        mut found := false
        for position in 0..constructor.fields.len() {
          mut names.push(f"field{position}")
          if constructor.fields[position] == wanted {
            found = true
          }
        }
        if !found {
          return unsupported(
            f"the field `{wanted}`, which a member of the sum doesn't have,",
          )
        }
        mut chosen := Name("field0")
        for position in 0..constructor.fields.len() {
          if constructor.fields[position] == wanted {
            chosen = Name(f"field{position}")
          }
        }
        mut arms.push(NamedArm { names, body: chosen })
      }
      if items.len() == 0 {
        projection := f"{info.name}.{wanted}"
        if !t.functions.contains(projection) {
          library := with_definition(
            library: t.library,
            name: projection,
            statement: implies(condition: domain, conclusion: result),
            value: function_of(
              binders: [("projected", domain)],
              body: MatchOn {
                inductive: info.name,
                parameters: [],
                motive: function_of(binders: [("_", domain)], body: result),
                subject: Name("projected"),
                arms,
              },
            ),
          )!
          mut t.library = library
          mut t.functions.insert(key: projection, value: projection)
        }
        return call(function: projection, arguments: [subject])
      }
      MatchOn {
        inductive: info.name,
        parameters: items,
        motive: function_of(binders: [("_", domain)], body: result),
        subject,
        arms,
      }
    },
    Block { statements, result } => {
      entries := entries_of(mut t, mut f, statements, result)!
      inner := value(mut t, mut f, e: result)!
      whole := if entries.any(entry -> entry.parts is Some(_)) {
        type_term(mut t, frame: f, type_: e.type_ or result)!
      } else {
        Name("True")
      }
      wrapped(entries, inner, whole)
    },
    If { condition, then, otherwise } => {
      tested := value(mut t, mut f, e: condition)!
      first := value(mut t, mut f, e: then)!
      second := value(mut t, mut f, e: otherwise)!
      result := type_term(mut t, frame: f, type_: e.type_ or e)!
      MatchOn {
        inductive: "Bool",
        parameters: [],
        motive: function_of(binders: [("_", Name("Bool"))], body: result),
        subject: tested,
        arms: [
          NamedArm { names: [], body: first },
          NamedArm { names: [], body: second },
        ],
      }
    },
    Match { subject, name, arms } => {
      if name is Some(_) {
        return unsupported("a named match")
      }
      matched := value(mut t, mut f, e: subject)!
      domain := type_term(mut t, frame: f, type_: subject.type_ or subject)!
      result := type_term(mut t, frame: f, type_: e.type_ or e)!
      saved := f
      match flat_match(mut t, mut f, subject, arms, matched, domain, result) {
        Ok(translated) => translated,
        Err(_) => {
          f = saved
          mut read: List[(Tested, NamedTerm)] = []
          for arm in arms {
            if arm.condition is Some(_) {
              return unsupported("an arm with a condition")
            }
            tested := read_pattern(mut t, mut f, pattern: arm.pattern)!
            body := value(mut t, mut f, e: arm.body)!
            mut read.push((tested, body))
            mut f.next += 1
          }
          match matched {
            Name(root) => decided(
              t,
              known: [],
              root,
              arms: read,
              from: 0,
              result,
            ),
            _ => {
              root := f"matched{f.next}"
              tree := decided(t, known: [], root, arms: read, from: 0, result)!
              Applied {
                function: FunctionOf { name: root, domain, body: tree },
                arguments: [matched],
              }
            },
          }
        },
      }
    },
    Not { value: inner } => {
      one := value(mut t, mut f, e: inner)!
      call(function: "Bool.not", arguments: [one])
    },
    And { left, right } => {
      first := value(mut t, mut f, e: left)!
      second := value(mut t, mut f, e: right)!
      call(function: "Bool.and", arguments: [first, second])
    },
    Or { left, right } => {
      first := value(mut t, mut f, e: left)!
      second := value(mut t, mut f, e: right)!
      call(function: "Bool.or", arguments: [first, second])
    },
    ListLiteral { elements } => {
      items := type_arguments(mut t, frame: f, type_: e.type_)!
      mut translated: List[NamedTerm] = []
      for element in elements {
        one := value(mut t, mut f, e: element)!
        mut translated.push(one)
      }
      info := type_info(mut t, frame: f, type_: e.type_)!
      nothing := constructor_of(info, position: 0)!
      more := constructor_of(info, position: 1)!
      mut built := call(function: nothing.name, arguments: items)
      for element in translated.reversed() {
        built = call(function: more.name, arguments: items + [element, built])
      }
      built
    },
    Tuple { elements } => if elements.len() == 0 {
      Name("trivial")
    } else {
      info := tuple_info(mut t, count: elements.len())!
      items := type_arguments(mut t, frame: f, type_: e.type_)!
      mut parts: List[NamedTerm] = []
      for element in elements {
        one := value(mut t, mut f, e: element)!
        mut parts.push(one)
      }
      call(function: info.constructors[0].name, arguments: items + parts)
    },
    TupleElement { tuple, index } => {
      subject := value(mut t, mut f, e: tuple)!
      info := type_info(mut t, frame: f, type_: tuple.type_)!
      items := type_arguments(mut t, frame: f, type_: tuple.type_)!
      domain := type_term(mut t, frame: f, type_: tuple.type_ or tuple)!
      result := type_term(mut t, frame: f, type_: e.type_ or e)!
      constructor := constructor_of(info, position: 0)!
      mut names: List[String] = []
      for position in 0..constructor.fields.len() {
        mut names.push(f"field{position}")
      }
      MatchOn {
        inductive: info.name,
        parameters: items,
        motive: function_of(binders: [("_", domain)], body: result),
        subject,
        arms: [NamedArm { names, body: Name(f"field{index}") }],
      }
    },
    _ => unsupported("this form of expression"),
  }
}

/// What one statement of a block binds for the statements after it: a name and its value, or the names a value taken apart gives.
type Entry = {
  name: String,
  domain: NamedTerm,
  term: NamedTerm,
  parts: Option[(TypeInfo, List[NamedTerm], List[String])],
}

/// `inner` after the bindings of `entries`, the first outermost. `whole` is `inner`'s type, read when a value is taken apart.
fn wrapped(entries: List[Entry], inner, whole: NamedTerm) -> NamedTerm {
  mut inner_ := inner
  mut place := entries.len() - 1
  while place >= 0 {
    entry := entries[place]
    inner_ = match entry.parts {
      Some(parts) => MatchOn {
        inductive: parts.0.name,
        parameters: parts.1,
        motive: function_of(binders: [("_", entry.domain)], body: whole),
        subject: entry.term,
        arms: [NamedArm { names: parts.2, body: inner_ }],
      },
      None => Applied {
        function: FunctionOf {
          name: entry.name,
          domain: entry.domain,
          body: inner_,
        },
        arguments: [entry.term],
      },
    }
    place -= 1
  }
  inner_
}

/// A variable a statement changes: its binder's node, its name and its type.
type Changed = { binder: Int, name: String, domain: NamedTerm }

/// Whether a key is core's `push` on a list.
fn is_push(t: Translator, key: Key) -> Bool {
  Some(key)
    == core_key(index: t.index, module: "collections", name: "List.push")
}

fn note_changed(
  mut t: Translator,
  f: Frame,
  place: Expression,
  before: Int,
  mut found: List[Changed],
) -> Result[(), ProofError] {
  match place.form {
    Local { binder } => {
      if binder < before && !found.any(known -> known.binder == binder) {
        domain := type_term(mut t, frame: f, type_: place.type_ or place)!
        mut found.push(
          Changed { binder, name: bound_name(frame: f, binder), domain },
        )
      }
      ()
    },
    _ => unsupported("an assignment to part of a value"),
  }
}

/// The variables declared before the node `before` that an expression in a statement's place changes: those it assigns, and the lists it pushes onto.
fn changed_by(
  mut t: Translator,
  f: Frame,
  e: Expression,
  before: Int,
  mut found: List[Changed],
) -> Result[(), ProofError] {
  match e.form {
    Block { statements, result } => {
      for statement in statements {
        match statement {
          Assign { place, .. } => {
            note_changed(mut t, f, place, before, mut found)!
          },
          Evaluate { value: inner } => {
            changed_by(mut t, f, e: inner, before, mut found)!
          },
          For { body, .. } => {
            changed_by(mut t, f, e: body, before, mut found)!
          },
          _ => {},
        }
      }
      changed_by(mut t, f, e: result, before, mut found)
    },
    If { then, otherwise, .. } => {
      changed_by(mut t, f, e: then, before, mut found)!
      changed_by(mut t, f, e: otherwise, before, mut found)
    },
    Call { target, arguments } => match target {
      Static { definition, .. } => {
        if is_push(t, key: definition) && arguments.len() == 2 {
          note_changed(mut t, f, place: arguments[0].value, before, mut found)!
        }
        ()
      },
      _ => (),
    },
    _ => (),
  }
}

/// The values of some changed variables together: the one, or a tuple of them; with its type.
fn together(
  mut t: Translator,
  changed: List[Changed],
) -> Result[(NamedTerm, NamedTerm), ProofError] {
  if changed.len() == 1 {
    return Ok((Name(changed[0].name), changed[0].domain))
  }
  if changed.len() == 0 {
    return Ok((Name("trivial"), Name("True")))
  }
  info := tuple_info(mut t, count: changed.len())!
  domains := [one.domain for one in changed]
  Ok((
    call(
      function: info.constructors[0].name,
      arguments: domains + [Name(one.name) for one in changed],
    ),
    Applied { function: Name(info.name), arguments: domains },
  ))
}

/// The entry that gives some changed variables their new values from `term`, their values together.
fn rebound(
  mut t: Translator,
  changed: List[Changed],
  term: NamedTerm,
) -> Result[List[Entry], ProofError] {
  if changed.len() == 0 {
    return Ok([])
  }
  state := together(mut t, changed)!
  if changed.len() == 1 {
    return Ok(
      [Entry { name: changed[0].name, domain: state.1, term, parts: None }],
    )
  }
  info := tuple_info(mut t, count: changed.len())!
  Ok(
    [
      Entry {
        name: "_",
        domain: state.1,
        term,
        parts: (
          info,
          [one.domain for one in changed],
          [one.name for one in changed],
        ),
      },
    ],
  )
}

/// A block in a statement's place, run for what it changes: the values of `changed` together after it. The frame moves past the block's nodes.
fn after_block(
  mut t: Translator,
  mut f: Frame,
  body: Expression,
  changed: List[Changed],
) -> Result[NamedTerm, ProofError] {
  end := f.next + size(ExpressionNode(body))
  state := together(mut t, changed)!
  result := match body.form {
    Block { statements, result: last } => {
      mut entries := entries_of(mut t, mut f, statements, result: last)!
      more := effect_of(mut t, mut f, e: last)!
      entries += more
      Ok(wrapped(entries, inner: state.0, whole: state.1))
    },
    _ => {
      entries := effect_of(mut t, mut f, e: body)!
      Ok(wrapped(entries, inner: state.0, whole: state.1))
    },
  }
  mut f.next = end
  result
}

/// What an expression in a statement's place binds: a push onto a list rebinds the list, an `if` rebinds what its blocks change. The frame moves past the expression's nodes.
fn effect_of(
  mut t: Translator,
  mut f: Frame,
  e: Expression,
) -> Result[List[Entry], ProofError] {
  start := f.next
  end := start + size(ExpressionNode(e))
  result := effect_inside(mut t, mut f, e, start)
  mut f.next = end
  result
}

fn effect_inside(
  mut t: Translator,
  mut f: Frame,
  e: Expression,
  start: Int,
) -> Result[List[Entry], ProofError] {
  match e.form {
    Tuple { elements } => if elements.len() == 0 {
      Ok([])
    } else {
      unsupported("a value thrown away in a function's body")
    },
    Call { target, arguments } => match target {
      Static { definition, .. } => {
        if !is_push(t, key: definition) || arguments.len() != 2 {
          return unsupported(
            "a call in a statement's place that is no push onto a list",
          )
        }
        listed := arguments[0].value.type_
        if is_specialized(t, type_: listed or arguments[0].value) {
          return unsupported(
            "a push onto a list held inside its own type, outside a loop that maps",
          )
        }
        items := type_arguments(mut t, frame: f, type_: listed)!
        domain := type_term(
          mut t,
          frame: f,
          type_: listed or arguments[0].value,
        )!
        operands := values(mut t, mut f, arguments)!
        match operands[0] {
          Name(name) => Ok(
            [
              Entry {
                name,
                domain,
                term: call(
                  function: "List.append",
                  arguments: items
                    + [
                      operands[0],
                      call(
                        function: "prepend",
                        arguments: items
                          + [
                            operands[1],
                            call(function: "empty", arguments: items),
                          ],
                      ),
                    ],
                ),
                parts: None,
              },
            ],
          ),
          _ => unsupported("a push onto a list that is no variable"),
        }
      },
      _ => unsupported(
        "a call in a statement's place that is no push onto a list",
      ),
    },
    If { condition, then, otherwise } => {
      mut changed: List[Changed] = []
      changed_by(mut t, f, e: then, before: start, found: mut changed)!
      changed_by(mut t, f, e: otherwise, before: start, found: mut changed)!
      tested := value(mut t, mut f, e: condition)!
      first := after_block(mut t, mut f, body: then, changed)!
      second := after_block(mut t, mut f, body: otherwise, changed)!
      state := together(mut t, changed)!
      rebound(
        mut t,
        changed,
        term: MatchOn {
          inductive: "Bool",
          parameters: [],
          motive: function_of(binders: [("_", Name("Bool"))], body: state.1),
          subject: tested,
          arms: [
            NamedArm { names: [], body: first },
            NamedArm { names: [], body: second },
          ],
        },
      )
    },
    _ => unsupported(
      "a statement other than a binding, an assignment, a push, an `if` or a `for` over a list, in a function's body,",
    ),
  }
}

/// A `for` over a list as a fold: the variables its body changes, together, start at their values and take each item in turn.
fn fold_of(
  mut t: Translator,
  mut f: Frame,
  pattern: Pattern,
  iterable, body: Expression,
  start: Int,
) -> Result[List[Entry], ProofError] {
  match pattern.form {
    Binding { .. } => {},
    _ => {
      return unsupported("a `for` whose pattern is no name")
    },
  }
  mut changed: List[Changed] = []
  changed_by(mut t, f, e: body, before: start, found: mut changed)!
  item := local_name(frame: f, index: start)
  mut f.binders.insert(key: start, value: item)
  mut f.next = start + 1
  items := value(mut t, mut f, e: iterable)!
  from := type_info(mut t, frame: f, type_: iterable.type_)!
  if from.constructors.len() != 2 {
    return unsupported("a `for` over a value that is no list")
  }
  parameters := type_arguments(mut t, frame: f, type_: iterable.type_)!
  domain := type_term(mut t, frame: f, type_: iterable.type_ or iterable)!
  state := together(mut t, changed)!
  after := after_block(mut t, mut f, body, changed)!
  taken := constructor_of(info: from, position: 1)!
  mut names := [item, "_"]
  if taken.recursive.len() > 0 && taken.recursive[0] {
    mut names.push("_")
  }
  mut names.push("fold.rest")
  taken_apart := rebound(mut t, changed, term: Name("fold.state"))!
  step := wrapped(
    entries: taken_apart,
    inner: call(function: "fold.rest", arguments: [after]),
    whole: state.1,
  )
  again := wrapped(entries: taken_apart, inner: state.0, whole: state.1)
  rebound(
    mut t,
    changed,
    term: Applied {
      function: MatchOn {
        inductive: from.name,
        parameters,
        motive: function_of(
          binders: [("_", domain)],
          body: implies(condition: state.1, conclusion: state.1),
        ),
        subject: items,
        arms: [
          NamedArm {
            names: [],
            body: function_of(binders: [("fold.state", state.1)], body: again),
          },
          NamedArm {
            names,
            body: function_of(binders: [("fold.state", state.1)], body: step),
          },
        ],
      },
      arguments: [state.0],
    },
  )
}

/// What the statements of a block bind, in order. `result` is the block's last expression, whose type a loop that maps may give its list.
fn entries_of(
  mut t: Translator,
  mut f: Frame,
  statements: List[Statement],
  result: Expression,
) -> Result[List[Entry], ProofError] {
  mut entries: List[Entry] = []
  mut position := 0
  while position < statements.len() {
    mut taken := false
    start := f.next
    if position + 1 < statements.len() {
      after := start
        + size(StatementNode(statements[position]))
        + size(StatementNode(statements[position + 1]))
      made_type := match statements[position] {
        Bind { pattern, value: given } => pattern.type_ or {
          given.type_ or given
        },
        _ => result,
      }
      match mapping_loop(
        mut t,
        mut f,
        first: statements[position],
        second: statements[position + 1],
        type_: made_type,
      ) {
        Some(mapped) => {
          term := mapped!
          name := local_name(frame: f, index: start)
          mut f.binders.insert(key: start, value: name)
          domain := type_term(mut t, frame: f, type_: made_type)!
          mut entries.push(Entry { name, domain, term, parts: None })
          mut f.next = after
          position += 2
          taken = true
        },
        None => {
          mut f.next = start
        },
      }
    }
    if !taken {
      end := start + size(StatementNode(statements[position]))
      match statements[position] {
        Bind { pattern, value: given } => match pattern.form {
          Binding { .. } => {
            name := local_name(frame: f, index: f.next)
            mut f.binders.insert(key: f.next, value: name)
            mut f.next += 1
            domain := type_term(
              mut t,
              frame: f,
              type_: pattern.type_ or { given.type_ or given },
            )!
            one := value(mut t, mut f, e: given)!
            mut entries.push(Entry { name, domain, term: one, parts: None })
          },
          _ => {
            info := type_info(mut t, frame: f, type_: pattern.type_)!
            items := type_arguments(mut t, frame: f, type_: pattern.type_)!
            shape := shape_of(t, mut f, info, pattern)!
            domain := type_term(
              mut t,
              frame: f,
              type_: pattern.type_ or { given.type_ or given },
            )!
            one := value(mut t, mut f, e: given)!
            mut entries.push(
              Entry {
                name: "_",
                domain,
                term: one,
                parts: (info, items, shape.names),
              },
            )
          },
        },
        Assign { place, value: given } => match place.form {
          Local { binder } => {
            domain := type_term(mut t, frame: f, type_: place.type_ or place)!
            mut f.next += 1
            one := value(mut t, mut f, e: given)!
            mut entries.push(
              Entry {
                name: bound_name(frame: f, binder),
                domain,
                term: one,
                parts: None,
              },
            )
          },
          _ => {
            return unsupported("an assignment to part of a value")
          },
        },
        Evaluate { value: inner } => {
          more := effect_of(mut t, mut f, e: inner)!
          entries += more
        },
        For { pattern, iterable, invariants, decreases_: measures, body, .. } => {
          if invariants.len() > 0 || measures.len() > 0 {
            return unsupported("a `for` with clauses")
          }
          more := fold_of(mut t, mut f, pattern, iterable, body, start)!
          entries += more
        },
        _ => {
          return unsupported(
            "a statement other than a binding, an assignment, a push, an `if` or a `for` over a list, in a function's body,",
          )
        },
      }
      mut f.next = end
      position += 1
    }
  }
  entries
}

/// A loop read as a map: `mut made: List[U] = []`, then `for item in items { mut made.push(e) }`, makes `made` the list of `e` for each item, built by the recursor of `items`' type. `None` when the three are another shape.
fn mapping_loop(
  mut t: Translator,
  mut f: Frame,
  first, second: Statement,
  type_: Option[Expression],
) -> Option[Result[NamedTerm, ProofError]] {
  start := f.next
  match first {
    Bind { pattern, value: initial } => {
      match pattern.form {
        Binding { .. } => {},
        _ => {
          return None
        },
      }
      match initial.form {
        ListLiteral { elements } => {
          if elements.len() > 0 {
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
  match second {
    For { pattern, iterable, invariants, decreases_: measures, body, .. } => {
      if invariants.len() > 0 || measures.len() > 0 {
        return None
      }
      match pattern.form {
        Binding { .. } => {},
        _ => {
          return None
        },
      }
      pushed := match body.form {
        Block { statements, result: last } => if statements.len() == 0 {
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
              if name_of(index: t.index, key: definition) != "push"
                || arguments.len() != 2 {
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
          mapped_list(
            mut t,
            mut f,
            start,
            iterable,
            element: arguments[1].value,
            type_,
          )
        },
        _ => None,
      }
    },
    _ => None,
  }
}

fn mapped_list(
  mut t: Translator,
  mut f: Frame,
  start: Int,
  iterable, element: Expression,
  type_: Option[Expression],
) -> Result[NamedTerm, ProofError] {
  item := local_name(frame: f, index: start + 3)
  mut f.binders.insert(key: start + 3, value: item)
  mut f.next = start + 4
  items := value(mut t, mut f, e: iterable)!
  from := type_info(mut t, frame: f, type_: iterable.type_)!
  into := type_info(mut t, frame: f, type_)!
  from_items := type_arguments(mut t, frame: f, type_: iterable.type_)!
  into_items := type_arguments(mut t, frame: f, type_)!
  domain := type_term(mut t, frame: f, type_: iterable.type_ or iterable)!
  result := type_term(mut t, frame: f, type_: type_ or iterable)!
  mut f.next += 1
  element_ := value(mut t, mut f, e: element)!
  taken := constructor_of(info: from, position: 1)!
  nothing := constructor_of(info: into, position: 0)!
  more := constructor_of(info: into, position: 1)!
  mapped := f"mapped{start}"
  mut names := [item, "_"]
  if taken.recursive.len() > 0 && taken.recursive[0] {
    mut names.push("_")
  }
  mut names.push(mapped)
  MatchOn {
    inductive: from.name,
    parameters: from_items,
    motive: function_of(binders: [("_", domain)], body: result),
    subject: items,
    arms: [
      NamedArm {
        names: [],
        body: call(function: nothing.name, arguments: into_items),
      },
      NamedArm {
        names,
        body: call(
          function: more.name,
          arguments: into_items + [element_, Name(mapped)],
        ),
      },
    ],
  }
}

/// What an arm's pattern matches: the constructor's place (-1 for every one), a name for each of its fields, and the node of each field's binding (-1 with none).
type Shape = { position: Int, names: List[String], nodes: List[Int] }

fn bound_field(
  mut f: Frame,
  pattern: Pattern,
  position: Int,
  mut shape: Shape,
) -> Result[(), ProofError] {
  match pattern.form {
    Binding { .. } => {
      name := local_name(frame: f, index: f.next)
      mut f.binders.insert(key: f.next, value: name)
      if position >= 0 && position < shape.names.len() {
        mut shape.names[position] = name
        mut shape.nodes[position] = f.next
        ()
      }
      mut f.next += 1
      ()
    },
    Wildcard => {
      mut f.next += 1
      ()
    },
    _ => unsupported("a pattern inside a pattern"),
  }
}

/// Reads an arm's pattern over the type `info`. The frame moves past the pattern's nodes.
fn shape_of(
  t: Translator,
  mut f: Frame,
  info: TypeInfo,
  pattern: Pattern,
) -> Result[Shape, ProofError] {
  end := f.next + size(PatternNode(pattern))
  mut shape := Shape { position: -1, names: [], nodes: [] }
  match pattern.form {
    Wildcard => {},
    LiteralPattern { value: literal } => match literal.form {
      Global { key } => match t.members.get(key_text(key)) {
        Some(member) => {
          shape = Shape { position: member.position, names: [], nodes: [] }
        },
        None => {
          return unsupported("a pattern that is a constant")
        },
      },
      _ => {
        return unsupported("a literal pattern")
      },
    },
    NamedPattern { named, inner } => {
      member := t.members.get(key_text(named)) or {
        return unsupported("a pattern of this member")
      }
      constructor := constructor_of(info, position: member.position)!
      shape = Shape {
        position: member.position,
        names: ["_" for field in constructor.fields],
        nodes: [-1 for field in constructor.fields],
      }
      match inner.form {
        RecordPattern { fields, .. } => {
          for field in fields {
            wanted := field_name(t, field: field.field)
            mut position := -1
            for index in 0..constructor.fields.len() {
              if constructor.fields[index] == wanted {
                position = index
              }
            }
            bound_field(mut f, pattern: field.pattern, position, mut shape)!
          }
        },
        TuplePattern { elements } => {
          for index in 0..elements.len() {
            bound_field(
              mut f,
              pattern: elements[index],
              position: index,
              mut shape,
            )!
          }
        },
        _ => {
          bound_field(mut f, pattern: inner, position: 0, mut shape)!
        },
      }
    },
    RecordPattern { fields, .. } => {
      constructor := constructor_of(info, position: 0)!
      shape = Shape {
        position: 0,
        names: ["_" for field in constructor.fields],
        nodes: [-1 for field in constructor.fields],
      }
      for field in fields {
        wanted := field_name(t, field: field.field)
        mut position := -1
        for index in 0..constructor.fields.len() {
          if constructor.fields[index] == wanted {
            position = index
          }
        }
        bound_field(mut f, pattern: field.pattern, position, mut shape)!
      }
    },
    TuplePattern { elements } => {
      shape = Shape {
        position: 0,
        names: ["_" for element in elements],
        nodes: [-1 for element in elements],
      }
      for index in 0..elements.len() {
        bound_field(
          mut f,
          pattern: elements[index],
          position: index,
          mut shape,
        )!
      }
    },
    ListPattern { elements, rest } => {
      if elements.len() == 0 && rest is None {
        shape = Shape { position: 0, names: [], nodes: [] }
      } else if elements.len() == 1 {
        shape = Shape { position: 1, names: ["_", "_"], nodes: [-1, -1] }
        bound_field(mut f, pattern: elements[0], position: 0, mut shape)!
        match rest {
          Some(tail) => {
            bound_field(mut f, pattern: tail, position: 1, mut shape)!
          },
          None => {
            return unsupported("a list pattern of a fixed length")
          },
        }
      } else {
        return unsupported("a list pattern of more than a head and the rest")
      }
    },
    _ => {
      return unsupported("this form of pattern")
    },
  }
  mut f.next = end
  shape
}

/// A pattern as a test of a value: anything, a name for it, or a constructor with a test for each field.
type Tested =
  | Anything
  | Taken { name: String, domain: NamedTerm }
  | Literal { number: Int }
  | Made {
    info: TypeInfo,
    items: List[NamedTerm],
    domain: NamedTerm,
    position: Int,
    parts: List[Tested],
  }

/// What is known of a variable on one path of a match: its constructor, and the names of its fields.
type Known = { name: String, position: Int, fields: List[String] }

fn made_of(
  mut t: Translator,
  f: Frame,
  pattern: Pattern,
  position: Int,
  parts: List[Tested],
) -> Result[Tested, ProofError] {
  info := type_info(mut t, frame: f, type_: pattern.type_)!
  items := type_arguments(mut t, frame: f, type_: pattern.type_)!
  given := pattern.type_ or { return unsupported("a pattern with no type") }
  domain := type_term(mut t, frame: f, type_: given)!
  constructor := constructor_of(info, position)!
  mut parts_ := parts
  while parts_.len() < constructor.fields.len() {
    mut parts_.push(Anything)
  }
  Made { info, items, domain, position, parts: parts_ }
}

fn field_place(constructor: ConstructorInfo, wanted: String) -> Int {
  mut position := -1
  for index in 0..constructor.fields.len() {
    if constructor.fields[index] == wanted {
      position = index
    }
  }
  position
}

/// Reads a pattern of any depth. The frame moves past the pattern's nodes.
fn read_pattern(
  mut t: Translator,
  mut f: Frame,
  pattern: Pattern,
) -> Result[Tested, ProofError] {
  end := f.next + size(PatternNode(pattern))
  result := read_pattern_inside(mut t, mut f, pattern)
  mut f.next = end
  result
}

fn read_pattern_inside(
  mut t: Translator,
  mut f: Frame,
  pattern: Pattern,
) -> Result[Tested, ProofError] {
  match pattern.form {
    Wildcard => Anything,
    Binding { .. } => {
      name := local_name(frame: f, index: f.next)
      mut f.binders.insert(key: f.next, value: name)
      given := pattern.type_ or { return unsupported("a binding with no type") }
      domain := type_term(mut t, frame: f, type_: given)!
      Taken { name, domain }
    },
    LiteralPattern { value: literal } => match literal.form {
      Global { key } => {
        _ := type_info(mut t, frame: f, type_: pattern.type_)!
        member := t.members.get(key_text(key)) or {
          return unsupported("a pattern that is a constant")
        }
        made_of(mut t, f, pattern, position: member.position, parts: [])
      },
      Integer { value: Small(number) } => Literal { number },
      _ => unsupported(
        "a literal pattern that is no atom and no natural number",
      ),
    },
    NamedPattern { named, inner } => {
      info := type_info(mut t, frame: f, type_: pattern.type_)!
      member := t.members.get(key_text(named)) or {
        return unsupported("a pattern of this member")
      }
      constructor := constructor_of(info, position: member.position)!
      mut parts: List[Tested] = [Anything for field in constructor.fields]
      match inner.form {
        RecordPattern { fields, .. } => {
          for field in fields {
            one := read_pattern(mut t, mut f, pattern: field.pattern)!
            place := field_place(
              constructor,
              wanted: field_name(t, field: field.field),
            )
            if place >= 0 {
              mut parts[place] = one
              ()
            }
          }
        },
        TuplePattern { elements } => {
          for index in 0..elements.len() {
            one := read_pattern(mut t, mut f, pattern: elements[index])!
            if index < parts.len() {
              mut parts[index] = one
              ()
            }
          }
        },
        _ => {
          one := read_pattern(mut t, mut f, pattern: inner)!
          if parts.len() > 0 {
            mut parts[0] = one
            ()
          }
        },
      }
      made_of(mut t, f, pattern, position: member.position, parts)
    },
    RecordPattern { fields, .. } => {
      info := type_info(mut t, frame: f, type_: pattern.type_)!
      constructor := constructor_of(info, position: 0)!
      mut parts: List[Tested] = [Anything for field in constructor.fields]
      for field in fields {
        one := read_pattern(mut t, mut f, pattern: field.pattern)!
        place := field_place(
          constructor,
          wanted: field_name(t, field: field.field),
        )
        if place >= 0 {
          mut parts[place] = one
          ()
        }
      }
      made_of(mut t, f, pattern, position: 0, parts)
    },
    TuplePattern { elements } => {
      mut parts: List[Tested] = []
      for element in elements {
        one := read_pattern(mut t, mut f, pattern: element)!
        mut parts.push(one)
      }
      made_of(mut t, f, pattern, position: 0, parts)
    },
    ListPattern { elements, rest } => {
      if elements.len() == 0 && rest is None {
        return made_of(mut t, f, pattern, position: 0, parts: [])
      }
      if elements.len() != 1 {
        return unsupported("a list pattern of more than a head and the rest")
      }
      head := read_pattern(mut t, mut f, pattern: elements[0])!
      match rest {
        Some(tail_pattern) => {
          tail := read_pattern(mut t, mut f, pattern: tail_pattern)!
          made_of(mut t, f, pattern, position: 1, parts: [head, tail])
        },
        None => unsupported("a list pattern of a fixed length"),
      }
    },
    _ => unsupported("this form of pattern"),
  }
}

/// The value of a match from its arm `from` on: the first arm whose pattern the variable `root` meets gives its body.
fn decided(
  t: Translator,
  known: List[Known],
  root: String,
  arms: List[(Tested, NamedTerm)],
  from: Int,
  result: NamedTerm,
) -> Result[NamedTerm, ProofError] {
  if from >= arms.len() {
    return unsupported("a match with no arm for a value")
  }
  tested(t, known, work: [(root, arms[from].0)], root, arms, from, result)
}

/// The value of arm `from` once the tests in `work` pass, each a variable and the pattern it must meet; the arms after it where one fails.
fn tested(
  t: Translator,
  known: List[Known],
  work: List[(String, Tested)],
  root: String,
  arms: List[(Tested, NamedTerm)],
  from: Int,
  result: NamedTerm,
) -> Result[NamedTerm, ProofError] {
  if work.len() == 0 {
    return arms[from].1
  }
  subject := work[0].0
  rest := work.drop(1)
  match work[0].1 {
    Anything => tested(t, known, work: rest, root, arms, from, result),
    Taken { name, domain } => {
      inner := tested(t, known, work: rest, root, arms, from, result)!
      Applied {
        function: FunctionOf { name, domain, body: inner },
        arguments: [Name(subject)],
      }
    },
    Literal { number } => {
      inner := tested(t, known, work: rest, root, arms, from, result)!
      otherwise := decided(t, known, root, arms, from: from + 1, result)!
      MatchOn {
        inductive: "Bool",
        parameters: [],
        motive: function_of(binders: [("_", Name("Bool"))], body: result),
        subject: call(
          function: "Integer.same_value",
          arguments: [Name(subject), Number(number)],
        ),
        arms: [
          NamedArm { names: [], body: inner },
          NamedArm { names: [], body: otherwise },
        ],
      }
    },
    Made { info, items, domain, position, parts } => {
      for fact in known {
        if fact.name == subject {
          if fact.position != position {
            return decided(t, known, root, arms, from: from + 1, result)
          }
          mut more: List[(String, Tested)] = []
          for index in 0..parts.len() {
            if index < fact.fields.len() {
              mut more.push((fact.fields[index], parts[index]))
            }
          }
          return tested(t, known, work: more + rest, root, arms, from, result)
        }
      }
      mut cases: List[NamedArm] = []
      for index in 0..info.constructors.len() {
        constructor := info.constructors[index]
        mut fields: List[String] = []
        for place in 0..constructor.fields.len() {
          mut fields.push(f"{subject}.{place}")
        }
        mut names := fields
        for flag in constructor.recursive {
          if flag {
            mut names.push("_")
          }
        }
        known_ := known + [Known { name: subject, position: index, fields }]
        body := if index == position {
          mut more: List[(String, Tested)] = []
          for place in 0..parts.len() {
            if place < fields.len() {
              mut more.push((fields[place], parts[place]))
            }
          }
          tested(t, known: known_, work: more + rest, root, arms, from, result)!
        } else {
          decided(t, known: known_, root, arms, from: from + 1, result)!
        }
        mut cases.push(NamedArm { names, body })
      }
      MatchOn {
        inductive: info.name,
        parameters: items,
        motive: function_of(binders: [("_", domain)], body: result),
        subject: Name(subject),
        arms: cases,
      }
    },
  }
}

/// The names an arm gives a constructor's binders: its fields, then the induction hypothesis of each recursive field, recorded in the frame for the calls and facts that usage it.
fn arm_names(
  mut f: Frame,
  constructor: ConstructorInfo,
  shape: Shape,
) -> List[String] {
  mut names := shape.names
  while names.len() < constructor.fields.len() {
    mut names.push("_")
  }
  for position in 0..constructor.fields.len() {
    if constructor.recursive[position] {
      hypothesis := f"{names[position]}.again"
      mut names.push(hypothesis)
      if position < shape.nodes.len() && shape.nodes[position] >= 0 {
        mut f.again.insert(key: shape.nodes[position], value: hypothesis)
      }
    }
  }
  names
}

/// A match's arms as values, one per constructor in the type's order; an arm for every value fills the constructors left. `others` are rebound around each arm's value (a recursive function's other parameters).
fn arms_of(
  mut t: Translator,
  mut f: Frame,
  info: TypeInfo,
  arms: List[Arm],
  others: List[(String, NamedTerm)],
) -> Result[List[NamedArm], ProofError] {
  mut found: List[(Int, NamedArm)] = []
  for arm in arms {
    shape := shape_of(t, mut f, info, pattern: arm.pattern)!
    if arm.condition is Some(_) {
      return unsupported("an arm with a condition")
    }
    names := if shape.position >= 0 {
      constructor := constructor_of(info, position: shape.position)!
      arm_names(mut f, constructor, shape)
    } else {
      []
    }
    body := value(mut t, mut f, e: arm.body)!
    mut found.push(
      (
        shape.position,
        NamedArm { names, body: function_of(binders: others, body) },
      ),
    )
    mut f.next += 1
  }
  mut ordered: List[NamedArm] = []
  for position in 0..info.constructors.len() {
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
        return unsupported("a match with no arm for a member")
      },
    }
  }
  ordered
}

/// The library name of a function, defined in the kernel on the way when it is new: a function that doesn't call itself as its body, one that calls itself through the recursor of the parameter its body matches.
fn function_added(mut t: Translator, key: Key) -> Result[String, ProofError] {
  text := key_text(key)
  match t.functions.get(text) {
    Some(name) => {
      return name
    },
    None => {},
  }
  name := qualified(t, key)
  if t.busy.contains(text) {
    return unsupported(
      f"`{name}`, which calls itself through another function,",
    )
  }
  home := match entry_of(index: t.index, key) {
    Some(FunctionEntry { home: found }) => found,
    _ => {
      return unsupported(f"`{name}`, which is no function with a body,")
    },
  }
  module := t.index.modules.get(module_text(home.module)) or {
    return unsupported(f"`{name}`, whose module is not found,")
  }
  layouts := function_layouts(home.top)
  if home.method != 0 || layouts.len() == 0 {
    return unsupported(f"the method `{name}`")
  }
  layout := layouts[0]
  match home.top.form {
    Function { parameters, result, body, .. } => {
      given := body or { return unsupported(f"`{name}`, which has no body,") }
      mut frame := frame_of(module, path: home.module, definition: home.top.id)
      mut binders: List[(String, NamedTerm)] = []
      for index in layout.type_parameters {
        parameter := local_name(frame, index)
        mut frame.binders.insert(key: index, value: parameter)
        mut binders.push((parameter, Name("Type")))
      }
      mut plain: List[(String, NamedTerm)] = []
      if layout.parameters.len() != parameters.len() {
        return unsupported(
          f"`{name}`, whose parameters are not laid out one by one,",
        )
      }
      for position in 0..parameters.len() {
        index := layout.parameters[position]
        parameter := parameter_name(
          frame,
          parameter: parameters[position],
          index,
        )
        mut frame.binders.insert(key: index, value: parameter)
        domain := type_term(mut t, frame, type_: parameters[position].type_)!
        mut plain.push((parameter, domain))
      }
      result_type := type_term(mut t, frame, type_: result)!
      mut t.busy.push(text)
      mut frame.next = layout.body
      attempt := if calls(node: ExpressionNode(given), key: text) {
        recursive_value(
          mut t,
          f: mut frame,
          own: text,
          parameter_nodes: layout.parameters,
          parameters: plain,
          result: result_type,
          body: given,
        )
      } else {
        value(mut t, f: mut frame, e: given)
      }
      _ := mut t.busy.pop()
      translated := attempt!
      library := with_definition(
        library: t.library,
        name,
        statement: for_all(binders: binders + plain, body: result_type),
        value: function_of(binders: binders + plain, body: translated),
      )!
      mut t.library = library
      mut t.functions.insert(key: text, value: name)
      name
    },
    _ => unsupported(f"`{name}`, which is no function,"),
  }
}

/// The value of a function that calls itself: its body is a match on one of its parameters, and each call of itself is on a field of the matched value, which the recursor gives as that field's induction hypothesis.
fn recursive_value(
  mut t: Translator,
  mut f: Frame,
  own: String,
  parameter_nodes: List[Int],
  parameters: List[(String, NamedTerm)],
  result: NamedTerm,
  body: Expression,
) -> Result[NamedTerm, ProofError] {
  matched := match body.form {
    Block { statements, result: result_ } => if statements.len() == 0 {
      result_
    } else {
      return unsupported("a function that calls itself after other statements")
    },
    _ => body,
  }
  match matched.form {
    Match { subject, arms, .. } => match subject.form {
      Local { binder } => {
        mut position := -1
        for index in 0..parameter_nodes.len() {
          if parameter_nodes[index] == binder {
            position = index
          }
        }
        if position < 0 {
          return unsupported(
            "a function that calls itself and matches a value that is no parameter",
          )
        }
        mut others: List[(String, NamedTerm)] = []
        mut other_names: List[NamedTerm] = []
        for index in 0..parameters.len() {
          if index != position {
            mut others.push(parameters[index])
            mut other_names.push(Name(parameters[index].0))
          }
        }
        info := type_info(mut t, frame: f, type_: subject.type_)!
        items := type_arguments(mut t, frame: f, type_: subject.type_)!
        mut f.own = own
        mut f.subject = position
        mut f.next += 1
        translated := arms_of(mut t, mut f, info, arms, others)!
        Applied {
          function: MatchOn {
            inductive: info.name,
            parameters: items,
            motive: function_of(
              binders: [("_", parameters[position].1)],
              body: for_all(binders: others, body: result),
            ),
            subject: Name(parameters[position].0),
            arms: translated,
          },
          arguments: other_names,
        }
      },
      _ => unsupported(
        "a function that calls itself and matches a value that is no parameter",
      ),
    },
    _ => unsupported(
      "a function that calls itself outside a match on a parameter",
    ),
  }
}

/// A stored condition as a kernel proposition: `==` as equality, the comparisons of integers as `<=`, the connectives as the library's, any other `Bool` value as being `true`. The frame moves past the condition's nodes.
fn proposition(
  mut t: Translator,
  mut f: Frame,
  e: Expression,
) -> Result[NamedTerm, ProofError] {
  end := f.next + size(ExpressionNode(e))
  result := proposition_inside(mut t, mut f, e)
  mut f.next = end
  result
}

fn comparison(
  mut t: Translator,
  mut f: Frame,
  operator: String,
  arguments: List[Argument],
) -> Result[NamedTerm, ProofError] {
  if arguments.len() != 2 {
    return unsupported("a comparison of other than two values")
  }
  operands := values(mut t, mut f, arguments)!
  if operator == "eq" {
    carrier := type_term(
      mut t,
      frame: f,
      type_: arguments[0].value.type_ or arguments[0].value,
    )!
    return equals(carrier, left: operands[0], right: operands[1])
  }
  if !is_integer(mut t, frame: f, type_: arguments[0].value.type_) {
    return unsupported("an order on values that are no integers")
  }
  if operator == "le" {
    at_most(left: operands[0], right: operands[1])
  } else if operator == "lt" {
    at_most(left: plus(left: operands[0], right: Number(1)), right: operands[1])
  } else if operator == "ge" {
    at_most(left: operands[1], right: operands[0])
  } else {
    at_most(left: plus(left: operands[1], right: Number(1)), right: operands[0])
  }
}

fn proposition_inside(
  mut t: Translator,
  mut f: Frame,
  e: Expression,
) -> Result[NamedTerm, ProofError] {
  match e.form {
    And { left, right } => {
      first := proposition(mut t, mut f, e: left)!
      second := proposition(mut t, mut f, e: right)!
      call(function: "And", arguments: [first, second])
    },
    Or { left, right } => {
      first := proposition(mut t, mut f, e: left)!
      second := proposition(mut t, mut f, e: right)!
      call(function: "Or", arguments: [first, second])
    },
    Implies { left, right } => {
      first := proposition(mut t, mut f, e: left)!
      second := proposition(mut t, mut f, e: right)!
      implies(condition: first, conclusion: second)
    },
    Iff { left, right } => {
      first := proposition(mut t, mut f, e: left)!
      second := proposition(mut t, mut f, e: right)!
      call(
        function: "And",
        arguments: [
          implies(condition: first, conclusion: second),
          implies(condition: second, conclusion: first),
        ],
      )
    },
    Not { value: inner } => {
      one := proposition(mut t, mut f, e: inner)!
      call(function: "Not", arguments: [one])
    },
    Call { target, arguments } => {
      operator := match target {
        Static { written_as, .. } => match written_as {
          Some(written) => operator_of(t, key: written),
          None => "",
        },
        Bound { method, .. } => operator_of(t, key: method),
        _ => "",
      }
      if ["eq", "lt", "le", "gt", "ge"].contains(operator) {
        comparison(mut t, mut f, operator, arguments)
      } else {
        one := value_inside(mut t, mut f, e)!
        equals(carrier: Name("Bool"), left: one, right: Name("true"))
      }
    },
    Global { key } => {
      name := qualified(t, key)
      if name == "core:types.True" {
        Name("True")
      } else if name == "core:types.False" {
        Name("False")
      } else {
        one := value_inside(mut t, mut f, e)!
        equals(carrier: Name("Bool"), left: one, right: Name("true"))
      }
    },
    _ => {
      one := value_inside(mut t, mut f, e)!
      equals(carrier: Name("Bool"), left: one, right: Name("true"))
    },
  }
}

/// The hypotheses a type's refinements give about the value named `name`.
fn refinements(
  mut t: Translator,
  f: Frame,
  type_: Expression,
  name: String,
) -> Result[List[NamedTerm], ProofError] {
  match type_.form {
    Refinement { base, predicate } => {
      mut scratch := f
      mut scratch.it_name = name
      one := proposition(mut t, f: mut scratch, e: predicate)!
      rest := refinements(mut t, f, type_: base, name)!
      [one] + rest
    },
    Global { key } => match top_definition(t, key) {
      Some(found) => match found.1.form {
        TypeDefinition { type_parameters, value, .. } => match value.form {
          where machine_range(qualified(t, key)) is Some(_) => {
            range := machine_range(qualified(t, key)) or (0, 0)
            Ok(
              [
                at_most(left: Number(range.0), right: Name(name)),
                at_most(left: Name(name), right: Number(range.1)),
              ],
            )
          },
          Refinement { .. } => if type_parameters.len() == 0 {
            refinements(
              mut t,
              f: frame_of(
                module: found.0,
                path: key.module,
                definition: found.1.id,
              ),
              type_: value,
              name,
            )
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
        if function == Name("And") && arguments.len() == 2 {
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
fn parameter_binders(
  mut t: Translator,
  mut f: Frame,
  parameters: List[Parameter],
) -> Result[List[(String, NamedTerm)], ProofError] {
  mut binders: List[(String, NamedTerm)] = []
  for parameter in parameters {
    index := f.next + size(ParameterNode(parameter)) - 1
    name := parameter_name(frame: f, parameter, index)
    mut f.binders.insert(key: index, value: name)
    domain := type_term(mut t, frame: f, type_: parameter.type_)!
    mut binders.push((name, domain))
    refined := conjuncts_of(
      refinements(mut t, f, type_: parameter.type_, name)!,
    )
    for position in 0..refined.len() {
      mut binders.push((f"{name}.refined{position}", refined[position]))
    }
    mut f.next = index + 1
  }
  binders
}

/// A bound's dictionary, curried: one binder per method of the trait, named `T.method`, and one hypothesis per law of the trait, named `T.law`.
fn dictionary(
  mut t: Translator,
  name: String,
  bound: Expression,
) -> Result[List[(String, NamedTerm)], ProofError] {
  key := head_key(bound) or { return unsupported("this form of bound") }
  if module_text(key.module) == "core:ops" {
    return Ok([])
  }
  found := top_definition(t, key) or {
    return unsupported(f"the bound `{qualified(t, key)}`")
  }
  match found.1.form {
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      mut binders: List[(String, NamedTerm)] = []
      mut frame := frame_of(
        module: found.0,
        path: key.module,
        definition: found.1.id,
      )
      mut frame.self_name = name
      for type_parameter in type_parameters {
        index := frame.next + size(TypeParameterNode(type_parameter)) - 1
        mut frame.binders.insert(key: index, value: name)
        mut frame.next = index + 1
      }
      for above in supertraits {
        inherited := dictionary(mut t, name, bound: above)!
        binders += inherited
        mut frame.next += size(ExpressionNode(above))
      }
      for declared in models {
        mut frame.next += size(ExpressionNode(declared.type_))
      }
      for contract in contracts {
        mut frame.next += size(ContractNode(contract))
      }
      for method in methods {
        match method.form {
          Function { parameters, result, .. } => {
            mut built := type_term(mut t, frame, type_: result)!
            for parameter in parameters.reversed() {
              domain := type_term(mut t, frame, type_: parameter.type_)!
              built = implies(condition: domain, conclusion: built)
            }
            mut binders.push(
              (f"{name}.{found.0.names.get(method.id) or "method"}", built),
            )
          },
          _ => {},
        }
      }
      for stated in laws {
        match stated.form {
          Law { type_parameters: own, parameters, requires_: required, holds_: held, .. } => {
            for type_parameter in own {
              mut frame.next += size(TypeParameterNode(type_parameter))
            }
            mut inner := parameter_binders(mut t, f: mut frame, parameters)!
            match required {
              Some(condition) => {
                one := proposition(mut t, f: mut frame, e: condition)!
                mut inner.push(("required", one))
              },
              None => {},
            }
            statement := proposition(mut t, f: mut frame, e: held)!
            mut frame.next += 1
            mut binders.push(
              (
                f"{name}.{found.0.names.get(stated.id) or "law"}",
                for_all(binders: inner, body: statement),
              ),
            )
          },
          _ => {},
        }
      }
      binders
    },
    _ => unsupported(f"the bound `{qualified(t, key)}`, which is no trait,"),
  }
}

/// A law or a hypothesis a proof names, at its arguments, as a kernel term.
fn fact_term(
  mut t: Translator,
  mut f: Frame,
  e: Expression,
) -> Result[NamedTerm, ProofError] {
  end := f.next + size(ExpressionNode(e))
  result := fact_inside(mut t, mut f, e)
  mut f.next = end
  result
}

fn fact_inside(
  mut t: Translator,
  mut f: Frame,
  e: Expression,
) -> Result[NamedTerm, ProofError] {
  match e.form {
    Local { binder } => Name(bound_name(frame: f, binder)),
    Global { key } => {
      _ := law_proven(mut t, key)!
      Name(qualified(t, key))
    },
    Call { target, arguments } => match target {
      Static { definition, .. } => {
        operands := values(mut t, mut f, arguments)!
        if key_text(definition) == f.own {
          for position in 0..arguments.len() {
            match arguments[position].value.form {
              Local { binder } => match f.again.get(binder) {
                Some(hypothesis) => {
                  return Applied {
                    function: Name(hypothesis),
                    arguments: operands.drop(position + 1),
                  }
                },
                None => {},
              },
              _ => {},
            }
          }
          return unsupported(
            "a law called on itself at a value that is no field of a matched parameter",
          )
        }
        _ := law_proven(mut t, key: definition)!
        mut items: List[NamedTerm] = []
        match top_definition(t, key: definition) {
          Some(found) => match found.1.form {
            Law { type_parameters, parameters, .. } => {
              mut nodes: List[Int] = []
              mut next := 0
              for type_parameter in type_parameters {
                next += size(TypeParameterNode(type_parameter))
                mut nodes.push(next - 1)
              }
              items = call_type_arguments(
                mut t,
                frame: f,
                type_parameters: nodes,
                parameters,
                arguments,
                result: None,
                call_type: None,
              )!
            },
            _ => {},
          },
          None => {},
        }
        Applied {
          function: Name(qualified(t, key: definition)),
          arguments: items + operands,
        }
      },
      _ => unsupported("a fact that is no law at its arguments"),
    },
    _ => unsupported("a fact that is no law and no hypothesis"),
  }
}

/// A written proof as the kernel's steps: a block's statements in order, a `match` or an `if` whose arms are proofs. The frame moves past the proof's nodes.
fn proof_steps(
  mut t: Translator,
  mut f: Frame,
  e: Expression,
) -> Result[List[Step], ProofError] {
  end := f.next + size(ExpressionNode(e))
  result := proof_inside(mut t, mut f, e)
  mut f.next = end
  result
}

fn proof_inside(
  mut t: Translator,
  mut f: Frame,
  e: Expression,
) -> Result[List[Step], ProofError] {
  match e.form {
    Block { statements, result } => {
      mut steps: List[Step] = []
      for statement in statements {
        more := statement_steps(mut t, mut f, statement)!
        steps += more
      }
      match result.form {
        Tuple { .. } => {},
        _ => {
          more := proof_steps(mut t, mut f, e: result)!
          steps += more
        },
      }
      steps
    },
    Match { subject, arms, .. } => {
      info := type_info(mut t, frame: f, type_: subject.type_)!
      matched_value := match subject.form {
        Local { .. } => {
          mut f.next += 1
          None
        },
        _ => Some(value(mut t, mut f, e: subject)!),
      }
      {
        mut found: List[(Int, List[String], List[Step])] = []
        for arm in arms {
          shape := shape_of(t, mut f, info, pattern: arm.pattern)!
          names := if shape.position >= 0 {
            constructor := constructor_of(info, position: shape.position)!
            arm_names(mut f, constructor, shape)
          } else {
            []
          }
          steps := proof_steps(mut t, mut f, e: arm.body)!
          mut found.push((shape.position, names, steps))
          mut f.next += 1
        }
        mut ordered: List[ProofArm] = []
        for position in 0..info.constructors.len() {
          mut chosen := false
          for candidate in found {
            if !chosen && (candidate.0 == position || candidate.0 == -1) {
              mut ordered.push(step_arm(names: candidate.1, proof: candidate.2))
              chosen = true
            }
          }
          if !chosen {
            return unsupported("a proof by cases with no arm for a member")
          }
        }
        match matched_value {
          Some(one) => Ok([step_match_value(subject: one, arms: ordered)]),
          None => match subject.form {
            Local { binder } => Ok(
              [step_match(subject: bound_name(frame: f, binder), arms: ordered)],
            ),
            _ => unsupported("a proof by cases on this value"),
          },
        }
      }
    },
    If { condition, then, otherwise } => {
      tested := value(mut t, mut f, e: condition)!
      mut first := proof_steps(mut t, mut f, e: then)!
      mut second := proof_steps(mut t, mut f, e: otherwise)!
      match tested {
        Applied { function, arguments } => {
          if function == Name("Integer.at_most_value") && arguments.len() == 2 {
            first = [
              step_fact(
                name: "condition.holds",
                proof: call(
                  function: "Integer.at_most_value_gives",
                  arguments: arguments + [Name("condition")],
                ),
              ),
            ]
              + first
            second = [
              step_fact(
                name: "condition.fails",
                proof: call(
                  function: "Integer.at_most_value_denies",
                  arguments: arguments + [Name("condition")],
                ),
              ),
            ]
              + second
          }
          if function == Name("Integer.same_value") && arguments.len() == 2 {
            first = [
              step_fact(
                name: "condition.holds",
                proof: call(
                  function: "Integer.same_value_gives",
                  arguments: arguments + [Name("condition")],
                ),
              ),
            ]
              + first
          }
        },
        _ => {},
      }
      Ok(
        [
          step_cases(
            condition: tested,
            name: "condition",
            holds_proof: first,
            fails_proof: second,
          ),
        ],
      )
    },
    _ => unsupported("a proof that is no block, match or if"),
  }
}

fn statement_steps(
  mut t: Translator,
  mut f: Frame,
  statement: Statement,
) -> Result[List[Step], ProofError] {
  end := f.next + size(StatementNode(statement))
  result := statement_inside(mut t, mut f, statement, own: end - 1)
  mut f.next = end
  result
}

fn statement_inside(
  mut t: Translator,
  mut f: Frame,
  statement: Statement,
  own: Int,
) -> Result[List[Step], ProofError] {
  match statement {
    Evaluate { value: inner } => proof_steps(mut t, mut f, e: inner),
    Simplify { laws, once_: once_only } => {
      mut facts: List[NamedTerm] = []
      for used in laws {
        one := fact_term(mut t, mut f, e: used)!
        mut facts.push(one)
      }
      if !once_only {
        facts += known_rewrites(t)
      }
      Ok([step_simplify(laws: facts, once_only)])
    },
    Fact { law_: used } => {
      one := fact_term(mut t, mut f, e: used)!
      name := f.module.local_names.get(
        NodeKey { definition: f.definition, node: own },
      ) or f"fact{own}"
      mut f.binders.insert(key: own, value: name)
      Ok([step_fact(name, proof: one)])
    },
    Unfold { functions } => {
      mut names: List[String] = []
      for function in functions {
        name := function_added(mut t, key: function)!
        mut names.push(name)
      }
      Ok([step_unfold(names)])
    },
    Witness { value: given } => {
      one := value(mut t, mut f, e: given)!
      Ok([step_witness(one)])
    },
    Assume { condition } => match condition {
      Some(given) => {
        one := proposition(mut t, mut f, e: given)!
        Ok([step_assume(name: f"assumed{own}", condition: one)])
      },
      None => unsupported(
        "a bare `assume`, which trusts the goal as it stands",
      ),
    },
    Lemma { condition, proof } => {
      stated := f.next + size(ExpressionNode(condition)) - 1
      one := proposition(mut t, mut f, e: condition)!
      steps := proof_steps(mut t, mut f, e: proof)!
      name := f.module.local_names.get(
        NodeKey { definition: f.definition, node: own },
      ) or {
        f.module.local_names.get(
          NodeKey { definition: f.definition, node: stated },
        ) or f"lemma{own}"
      }
      mut f.binders.insert(key: own, value: name)
      mut f.binders.insert(key: stated, value: name)
      Ok([step_lemma(name, statement: one, proof: steps)])
    },
    Calc { first, steps } => {
      start := value(mut t, mut f, e: first)!
      mut links: List[CalcLink] = []
      for step in steps {
        relation := name_of(index: t.index, key: step.relation)
        if relation != "eq" && relation != "le" {
          return unsupported(f"a chain link by `{relation}`")
        }
        next_value := value(mut t, mut f, e: step.value)!
        proof := match step.proof {
          Some(written) => proof_steps(mut t, mut f, e: written)!,
          None => [],
        }
        mut links.push(
          calc_link(is_equal: relation == "eq", value: next_value, proof),
        )
      }
      Ok([step_calc(first: start, links)])
    },
    Decide { procedure } => Ok(
      [
        step_decide(match procedure {
          Arithmetic => 0,
          Nonlinear => 1,
          Bits => 2,
          Compute => 3,
          Auto => 4,
        }),
      ],
    ),
    _ => unsupported("this statement in a proof"),
  }
}

/// The theorem of the law `key`: its statement from its parameters, their refinements, its bounds' dictionaries and its `requires`; its proof from its `by`, or `auto` with none. Laws its proof names are proven first.
pub fn law_proven(mut t: Translator, key: Key) -> Result[Theorem, ProofError] {
  text := key_text(key)
  match t.laws.get(text) {
    Some(theorem) => {
      return theorem
    },
    None => {},
  }
  name := qualified(t, key)
  if t.busy.contains(text) {
    return unsupported(
      f"the law `{name}`, used in its own proof through another law,",
    )
  }
  found := top_definition(t, key) or {
    return unsupported(f"`{name}`, which is no law of a module,")
  }
  match found.1.form {
    Law { type_parameters, parameters, requires_: required, holds_: held, proof } => {
      mut frame := frame_of(
        module: found.0,
        path: key.module,
        definition: found.1.id,
      )
      mut binders: List[(String, NamedTerm)] = []
      for type_parameter in type_parameters {
        index := frame.next + size(TypeParameterNode(type_parameter)) - 1
        parameter := local_name(frame, index)
        mut frame.binders.insert(key: index, value: parameter)
        mut binders.push((parameter, Name("Type")))
        for bound in type_parameter.bounds {
          given := dictionary(mut t, name: parameter, bound)!
          binders += given
        }
        mut frame.next = index + 1
      }
      plain := parameter_binders(mut t, f: mut frame, parameters)!
      binders += plain
      match required {
        Some(condition) => {
          one := proposition(mut t, f: mut frame, e: condition)!
          parts := conjuncts_of([one])
          for position in 0..parts.len() {
            mut binders.push((
              if position == 0 {
                "required"
              } else {
                f"required.{position}"
              },
              parts[position],
            ))
          }
        },
        None => {},
      }
      statement := proposition(mut t, f: mut frame, e: held)!
      mut frame.next += 1
      mut frame.own = text
      mut t.busy.push(text)
      steps := match proof {
        Some(written) => proof_steps(mut t, f: mut frame, e: written),
        None => Ok([step_decide(4)]),
      }
      _ := mut t.busy.pop()
      result := proven(
        library: t.library,
        name,
        statement: for_all(binders, body: statement),
        steps: steps!,
      )!
      mut t.library = result.0
      mut t.laws.insert(key: text, value: result.1)
      result.1
    },
    _ => unsupported(f"`{name}`, which is no law,"),
  }
}

/// The kernel's verdict on the law `key`, with the translator kept for the laws after it.
pub fn prove_with(mut t: Translator, key: Key) -> Verdict {
  match law_proven(mut t, key) {
    Ok(theorem) => Proven {
      rung: Kernel,
      core: basis_of(theorem),
      facts_contradict: false,
    },
    Err(error) => if error.step == "translate" {
      Unknown { reason: NotEncoded { reason: error.reason } }
    } else {
      FailedProof { step: error.step, goal: error.goal, reason: error.reason }
    },
  }
}

/// The kernel's verdict on the law `key` of some stored packages, core among them.
pub fn prove_by_kernel(packages: List[Package], key: Key) -> Verdict {
  match translator_for(packages) {
    Ok(translator) => {
      mut started := translator
      prove_with(t: mut started, key)
    },
    Err(error) => FailedProof {
      step: error.step,
      goal: error.goal,
      reason: error.reason,
    },
  }
}

/// The laws of a package's modules: each law's name and key, in order.
pub fn laws_of(_package: Package) -> List[(String, Key)] {
  mut found: List[(String, Key)] = []
  for module in _package.modules {
    for definition in module.module.definitions {
      match definition.form {
        Law { .. } => {
          mut found.push(
            (
              module.module.names.get(definition.id) or "law",
              Key { module: module.path, id: definition.id },
            ),
          )
        },
        _ => {},
      }
    }
  }
  found
}

/// The translation makes no theorem of its own: a law it proves has a proof `kernel_core` accepts for its statement, in the library the translation leaves.
law translation_agrees_with_kernel(
  translator, after: Translator,
  key: Key,
  theorem: Theorem,
)
  requires {
    mut started := translator
    law_proven(t: mut started, key) == Ok(theorem) && started == after
  }
  holds check(
    environment: after.library.environment,
    context: [],
    term: proof_of(theorem),
    expected: statement_of(theorem),
    fuel: default_fuel,
  ) is Ok

/// A verdict is proven only when the law's theorem exists.
law proven_only_with_a_theorem(translator: Translator, key: Key)
  holds {
    mut started := translator
    verdict := prove_with(t: mut started, key)
    !(verdict is Proven { .. }) || started.laws.contains(key_text(key))
  }
