//! Definitions (SPEC.md 3.3): each written definition becomes its stored one, the interface first and the function bodies after, so that the node indices of an interface never depend on a body.

use types
use tree
use walk
use tree.{
  Key,
  ModulePath,
  Id,
  Definition,
  Function,
  TypeDefinition,
  Trait,
  Impl,
  Test,
  Constant,
  Law,
  Expression,
  Global,
  SelfType,
  RecordType,
  TupleType,
  Named,
  Atom,
  SumType,
  TypeApplication,
  Hole,
  Tuple,
  Parameter,
  Mutable,
  Capability,
  AtComptime,
  TypeParameter,
  Invariant,
  Field,
  Contract,
  Requires,
  Ensures,
  Decreases,
  Extern,
  Refinement,
}
use written.{
  WrittenBlock,
  WrittenDefinition,
  WrittenFunction,
  WrittenExtern,
  WrittenTypeDefinition,
  WrittenTrait,
  WrittenImpl,
  WrittenTest,
  WrittenConstant,
  WrittenLaw,
  WrittenExpression,
  WrittenName,
  WrittenMember,
  WrittenBracket,
  WrittenHole,
  WrittenRecordType,
  WrittenTupleType,
  WrittenSumType,
  WrittenDeclared,
  WrittenRefinement,
  WrittenParameter,
  WrittenTypeParameter,
  WrittenField,
  WrittenContract,
  WrittenRequires,
  WrittenEnsures,
  WrittenDecreases,
}
use world.{
  ModelInfo,
  Type,
  TypeNamed,
  TypeTuple,
  TypeGeneric,
  Entry,
  MemberEntry,
  TraitEntry,
  substitute,
  AtomPayload,
  generic_arguments,
  TypeRecord,
  TypeSum,
  TypeFunction,
  TypeRefined,
  TypeVariable,
  structural_id,
  DistinctShape,
  RecordShape,
  Bound,
  TraitBound,
  RecordBound,
}
use types.empty_solver
use builtin_keys.integer_type
use state.{
  require_no_leading_underscore,
  State,
  LocalBinding,
  GenericBinder,
  report,
  not_built,
  make,
  count_node,
  name_node,
  comment,
  document,
  draw_id,
  bind_local,
  leave_scope,
  begin_definition,
  find_global,
  find_module,
  find_in_module,
  show,
  require_snake_case,
  require_upper_camel,
  variable,
}
use infer.{
  Typed,
  type_node,
  check,
  infer,
  finish_types,
  unit,
  is_capability,
  close_unknowns,
  type_holds,
}
use settle.{SettleContext, settle_node, settle_type}

/// A definition's stored interface, the bodies it still lacks, and how many
/// nodes the interface has.
pub type Declared = {
  pub definition: Definition,
  pub jobs: List[BodyJob],
  pub nodes: Int,
}

/// A function body still to elaborate, with what was in scope at the end of
/// its signature. `method` is the function's place among its trait's or
/// impl's methods, or -1 for a function of the module.
pub type BodyJob = {
  pub method: Int,
  pub body: WrittenExpression,
  pub generics: List[GenericBinder],
  pub self_generic: Bool,
  pub self_type: Option[Type],
  pub in_trait: Option[Key],
  pub locals: List[LocalBinding],
  pub result: Type,
  pub is_proof: Bool, // a law's proof: its steps are stored, and it gives no value
  pub position: Int,
  pub fixed_signature: Bool, // a trait's or an impl's method, whose signature is fixed: a capability it never uses is no problem
}

/// A function's interface: its type parameters, parameters, result and
/// contracts, and the definition's own node. The body is left for later.
/// A function's stored interface and its body still to elaborate.
type Signature = { definition: Definition, job: Option[BodyJob] }

/// The trait a written expression names, with the nodes of its use.
type TraitUse = { key: Key, node: Expression, arguments: List[Type] }

/// A definition's interface, stored and settled: None for a test, which has
/// no interface and is elaborated whole with the bodies.
pub fn interface(
  mut state: State,
  written: WrittenDefinition,
  id: Id,
) -> Option[Declared] {
  begin_definition(mut state, id)
  match written.form {
    WrittenFunction { .. } => {
      signature := function_interface(
        mut state,
        written,
        id,
        public: written.public,
        method: -1,
        needs_body: true,
      )
      jobs := match signature.job {
        Some(found) => [found],
        None => [],
      }
      Declared {
        definition: signature.definition,
        jobs,
        nodes: state.next_node,
      }
    },
    WrittenTypeDefinition { .. } => type_definition(mut state, written, id),
    WrittenTrait { .. } => trait_definition(mut state, written, id),
    WrittenImpl { .. } => impl_definition(mut state, written, id),
    WrittenConstant { type_: declared, value } => {
      require_snake_case(
        mut state,
        position: written.position,
        what: "a constant",
        name: written.name,
      )
      typed := type_node(mut state, written: declared)
      stored_value := if state.expressions {
        check(mut state, written: value, expected: typed.type_)
      } else {
        make(
          mut state,
          position: written.position,
          declared: typed.type_,
          form: Hole { choices: [] },
        )
      }
      index := count_node(mut state)
      document(mut state, index, doc: written.doc)
      comment(mut state, index, lines: written.comments)
      definition := Definition {
        id,
        public: written.public,
        form: Constant { type_: typed.expression, value: stored_value },
      }
      Declared {
        definition: settled_definition(mut state, definition),
        jobs: [],
        nodes: state.next_node,
      }
    },
    WrittenExtern { language, blocking_, pure_: is_pure, parameters: written_parameters, result, contracts: written_contracts } => {
      require_snake_case(
        mut state,
        position: written.position,
        what: "a function",
        name: written.name,
      )
      if written.public {
        report(
          mut state,
          position: written.position,
          message: f"an extern function can't be `pub`: wrap `{written.name}` in a function",
        )
      }
      if language != tree.C {
        not_built(
          mut state,
          position: written.position,
          what: "an extern of a language other than C",
        )
      }
      stored_parameters := parameters(mut state, written: written_parameters)
      typed_result := type_node(mut state, written: result)
      if state.expressions && state.module_scope.path.package != "core" {
        for binding in state.locals {
          if !crosses(state, declared: binding.type_, is_result: false) {
            message := f"`{binding.name}` is a `{show(state, declared: binding.type_)}`, which doesn't cross to C"
            report(mut state, position: written.position, message)
          }
        }
        if !crosses(state, declared: typed_result.type_, is_result: true) {
          message_2 := f"the result is a `{show(state, declared: typed_result.type_)}`, which doesn't cross to C"
          report(mut state, position: written.position, message: message_2)
        }
      }
      stored_contracts := contracts(
        mut state,
        written: written_contracts,
        result: typed_result.type_,
        result_names: [],
      )
      index := count_node(mut state)
      document(mut state, index, doc: written.doc)
      comment(mut state, index, lines: written.comments)
      definition := Definition {
        id,
        public: false,
        form: Extern {
          language,
          blocking_,
          pure_: is_pure,
          parameters: stored_parameters,
          result: typed_result.expression,
          contracts: stored_contracts,
        },
      }
      Declared {
        definition: settled_definition(mut state, definition),
        jobs: [],
        nodes: state.next_node,
      }
    },
    WrittenTest { .. } => None,
    WrittenLaw { .. } => {
      signature := law_interface(
        mut state,
        written,
        id,
        public: written.public,
        in_trait: false,
      )
      jobs := match signature.job {
        Some(found) => [found],
        None => [],
      }
      Declared {
        definition: signature.definition,
        jobs,
        nodes: state.next_node,
      }
    },
  }
}

fn function_interface(
  mut state: State,
  written: WrittenDefinition,
  id: Id,
  public: Bool,
  method: Int,
  needs_body: Bool,
) -> Signature {
  generics_mark := state.generics.len()
  locals_mark := state.locals.len()
  match written.form {
    WrittenFunction { type_parameters: written_type_parameters, parameters: written_parameters, result, result_names, contracts: written_contracts, body } => {
      require_snake_case(
        mut state,
        position: written.position,
        what: "a function",
        name: written.name,
      )
      stored_type_parameters := type_parameters(
        mut state,
        written: written_type_parameters,
        defaults: false,
      )
      stored_parameters := parameters(mut state, written: written_parameters)
      if written.name == "main"
        && method < 0
        && state.module_scope.path.path == ["main"] {
        for parameter in written_parameters {
          if parameter.mode != Capability {
            report(
              mut state,
              position: parameter.position,
              message: f"`main` takes capabilities, which the runtime gives it: `{parameter.name}` is none",
            )
          }
        }
      }
      typed_result := type_node(mut state, written: result)
      if result_names.len() > 0 {
        match typed_result.expression.form {
          TupleType { elements } => {
            mut index := state.next_node - 2
            mut place := elements.len() - 1
            while place >= 0 {
              match result_names.get(place) {
                Some(name) => name_node(mut state, index, name),
                None => (),
              }
              match elements.get(place) {
                Some(element) => {
                  index -= walk.size(walk.ExpressionNode(element))
                },
                None => (),
              }
              place -= 1
            }
          },
          _ => (),
        }
      }
      stored_contracts := contracts(
        mut state,
        written: written_contracts,
        result: typed_result.type_,
        result_names,
      )
      index := count_node(mut state)
      document(mut state, index, doc: written.doc)
      comment(mut state, index, lines: written.comments)
      if written.derives.len() > 0 {
        not_built(mut state, position: written.position, what: "`derive`")
      }
      if body is None && needs_body {
        report(
          mut state,
          position: written.position,
          message: f"`{written.name}` has no body",
        )
      }
      definition := Definition {
        id,
        public,
        form: Function {
          type_parameters: stored_type_parameters,
          parameters: stored_parameters,
          result: typed_result.expression,
          contracts: stored_contracts,
          body: None,
        },
      }
      context := settle_context(mut state)
      settled := match settle_node(
        context,
        node: walk.DefinitionNode(definition),
      ) {
        walk.DefinitionNode(found) => found,
        _ => definition,
      }
      job: Option[BodyJob] = match body {
        Some(written_body) => {
          mut locals: List[LocalBinding] = []
          for binding in state.locals {
            mut locals.push(
              LocalBinding {
                ...binding,
                type_: settle_type(context, declared: binding.type_),
                original: settle_type(context, declared: binding.original),
              },
            )
          }
          self_type := match state.self_type {
            Some(declared) => Some(settle_type(context, declared)),
            None => None,
          }
          BodyJob {
            method,
            body: written_body,
            generics: state.generics,
            self_generic: state.self_generic,
            self_type,
            in_trait: state.in_trait,
            locals,
            result: settle_type(context, declared: typed_result.type_),
            is_proof: false,
            position: written.position,
            fixed_signature: method >= 0,
          }
        },
        None => None,
      }
      mut state.generics = state.generics.take(generics_mark)
      leave_scope(mut state, count: locals_mark)
      Signature { definition: settled, job }
    },
    _ => {
      report(
        mut state,
        position: written.position,
        message: "a function is expected here",
      )
      declared_value := kind_type(state)
      declared_value_2 := kind_type(state)
      Signature {
        definition: Definition {
          id,
          public,
          form: Constant {
            type_: make(
              mut state,
              position: written.position,
              declared: declared_value,
              form: Hole { choices: [] },
            ),
            value: make(
              mut state,
              position: written.position,
              declared: declared_value_2,
              form: Hole { choices: [] },
            ),
          },
        },
        job: None,
      }
    },
  }
}

/// A definition's type parameters, each with its bounds: traits, or an open
/// record. A default is read only where `defaults` allows one (a trait's).
fn type_parameters(
  mut state: State,
  written: List[WrittenTypeParameter],
  defaults: Bool,
) -> List[TypeParameter] {
  mut stored: List[TypeParameter] = []
  for parameter in written {
    require_upper_camel(
      mut state,
      position: parameter.position,
      what: "a type parameter",
      name: parameter.name,
    )
    if state.generics.any(generic -> generic.name == parameter.name) {
      report(
        mut state,
        position: parameter.position,
        message: f"`{parameter.name}` is already a type parameter here",
      )
    }
    declared_value := kind_type(state)
    form_2 := Global { key: state.core.type_of_types }
    declared := make(
      mut state,
      position: parameter.position,
      declared: declared_value,
      form: form_2,
    )
    mut stored_bounds: List[Expression] = []
    mut bounds: List[Bound] = []
    for bound in parameter.bounds {
      match bound.form {
        WrittenRecordType { open, .. } => {
          typed := type_node(mut state, written: bound)
          if open || !open {
            report(
              mut state,
              position: bound.position,
              message: "a record is no bound: a bound is a trait, or a kind such as `Record` (kinds as bounds are not built yet)",
            )
          }
          mut stored_bounds.push(typed.expression)
          mut bounds.push(RecordBound { type_: typed.type_ })
        },
        _ => match trait_use(mut state, written: bound) {
          Some(used) => {
            mut stored_bounds.push(used.node)
            mut bounds.push(
              TraitBound { trait_: used.key, arguments: used.arguments },
            )
          },
          None => (),
        },
      }
    }
    default: Option[Expression] = match parameter.default {
      Some(written_default) => if defaults {
        type_node(mut state, written: written_default).expression
      } else {
        not_built(
          mut state,
          position: parameter.position,
          what: "a default for a type parameter outside a trait",
        )
        None
      },
      None => None,
    }
    index := count_node(mut state)
    mut state.generics.push(
      GenericBinder { name: parameter.name, binder: index, bounds },
    )
    name_node(mut state, index, name: parameter.name)
    mut stored.push(
      TypeParameter {
        type_: declared,
        bounds: stored_bounds,
        variance: Invariant,
        default,
      },
    )
  }
  stored
}

fn kind_type(_state: State) -> Type {
  TypeNamed { key: _state.core.type_of_types, arguments: [] }
}

fn trait_use(mut state: State, written: WrittenExpression) -> Option[TraitUse] {
  base := match written.form {
    WrittenBracket { base: applied, .. } => applied,
    _ => written,
  }
  entry: Option[Entry] = match base.form {
    WrittenName { name } => find_global(mut state, name),
    WrittenMember { base: module_written, name } => match module_written.form {
      WrittenName { name: module_name } => match find_module(
        mut state,
        name: module_name,
      ) {
        Some(module) => find_in_module(
          mut state,
          position: written.position,
          module,
          name,
        ),
        None => None,
      },
      _ => None,
    },
    _ => None,
  }
  match entry {
    Some(found) => {
      if found.kind != TraitEntry {
        report(
          mut state,
          position: written.position,
          message: "this names no trait",
        )
        return None
      }
      declared_value := kind_type(state)
      generic := make(
        mut state,
        position: base.position,
        declared: declared_value,
        form: Global { key: found.key },
      )
      match written.form {
        WrittenBracket { items, .. } => {
          mut nodes: List[Expression] = []
          mut arguments: List[Type] = []
          for item in items {
            typed := type_node(mut state, written: item)
            mut nodes.push(typed.expression)
            mut arguments.push(typed.type_)
          }
          declared_value_2 := kind_type(state)
          TraitUse {
            key: found.key,
            node: make(
              mut state,
              position: written.position,
              declared: declared_value_2,
              form: TypeApplication { generic, arguments: nodes },
            ),
            arguments,
          }
        },
        _ => TraitUse { key: found.key, node: generic, arguments: [] },
      }
    },
    None => {
      report(
        mut state,
        position: written.position,
        message: "no such trait is in scope",
      )
      None
    },
  }
}

/// A function's, test's or law's parameters, each brought into scope as it is
/// made. `self` takes the type the trait or impl is for.
fn parameters(
  mut state: State,
  written: List[WrittenParameter],
) -> List[Parameter] {
  mut stored: List[Parameter] = []
  mut named_seen := false
  for parameter in written {
    is_self := parameter.name == "self"
    if !is_self {
      require_snake_case(
        mut state,
        position: parameter.position,
        what: "a parameter",
        name: parameter.name,
      )
    }
    if parameter.name.byte_len() > 0 && Int(parameter.name.byte_at(0)) == 95 {
      if named_seen {
        report(
          mut state,
          position: parameter.position,
          message: f"`{parameter.name}` is passed without its name: it comes before the parameters passed by name",
        )
      }
    } else if !is_self {
      named_seen = true
    }
    typed := match parameter.type_ {
      Some(written_type) => {
        mut state.capability_type = parameter.mode == Capability
        given := type_node(mut state, written: written_type)
        mut state.capability_type = false
        given
      },
      None => match state.self_type {
        Some(declared) => {
          if !is_self || stored.len() > 0 {
            report(
              mut state,
              position: parameter.position,
              message: "only `self`, the first parameter of a method, has no written type",
            )
          }
          declared_value := kind_type(state)
          Typed {
            expression: make(
              mut state,
              position: parameter.position,
              declared: declared_value,
              form: SelfType,
            ),
            type_: declared,
          }
        },
        None => {
          report(
            mut state,
            position: parameter.position,
            message: f"write the type of `{parameter.name}`",
          )
          declared_value_2 := kind_type(state)
          Typed {
            expression: make(
              mut state,
              position: parameter.position,
              declared: declared_value_2,
              form: Hole { choices: [] },
            ),
            type_: TypeNamed { key: state.core.never, arguments: [] },
          }
        },
      },
    }
    if parameter.mode == AtComptime {
      not_built(
        mut state,
        position: parameter.position,
        what: "a `comptime` parameter",
      )
    }
    if state.expressions && !is_self {
      holds_ := is_capability(state, declared: typed.type_)
      if parameter.mode == Capability && !holds_ {
        message := f"`cap` marks a capability, and `{show(state, declared: typed.type_)}` is none: its type implements no trait under `Capability`"
        report(mut state, position: parameter.position, message)
      } else if parameter.mode != Capability && holds_ {
        report(
          mut state,
          position: parameter.position,
          message: f"`{parameter.name}` is a capability: declare it `cap {parameter.name}`",
        )
      }
    }
    default: Option[Expression] = match parameter.default {
      Some(written_default) => if state.expressions {
        check(mut state, written: written_default, expected: typed.type_)
      } else {
        make(
          mut state,
          position: parameter.position,
          declared: typed.type_,
          form: Hole { choices: [] },
        )
      },
      None => None,
    }
    id := draw_id(mut state, name: parameter.name)
    index := count_node(mut state)
    bind_local(
      mut state,
      position: parameter.position,
      name: parameter.name,
      binder: index,
      declared: typed.type_,
      mutable: parameter.mode == Mutable,
      capability: parameter.mode == Capability,
    )
    document(mut state, index, doc: parameter.doc)
    comment(mut state, index, lines: parameter.comments)
    mut stored.push(
      Parameter {
        id: id,
        type_: typed.expression,
        mode: parameter.mode,
        default,
      },
    )
  }
  stored
}

fn contracts(
  mut state: State,
  written: List[WrittenContract],
  result: Type,
  result_names: List[String],
) -> List[Contract] {
  mut stored: List[Contract] = []
  if !state.expressions {
    return stored
  }
  mut state.in_contract = true
  for contract in written {
    mark := state.locals.len()
    form: tree.ContractForm = match contract.form {
      WrittenRequires { condition } => {
        expected := boolean(state)
        Requires { condition: check(mut state, written: condition, expected) }
      },
      WrittenEnsures { condition } => {
        mut state.it_type = Some(result)
        mut state.result_names = result_names
        expected_2 := boolean(state)
        ensured := check(mut state, written: condition, expected: expected_2)
        mut state.it_type = None
        mut state.result_names = []
        Ensures { condition: ensured }
      },
      WrittenDecreases { measures } => {
        mut stored_measures: List[Expression] = []
        for measure in measures {
          mut stored_measures.push(
            infer(mut state, written: measure, expected: None).expression,
          )
        }
        Decreases { measures: stored_measures }
      },
    }
    leave_scope(mut state, count: mark)
    _ := count_node(mut state)
    mut stored.push(Contract { assumed_: contract.assumed_, form })
  }
  mut state.in_contract = false
  stored
}

fn boolean(_state: State) -> Type {
  TypeNamed { key: _state.core.bool, arguments: [] }
}

/// What settles the nodes made so far, with the type parameters now in scope.
fn settle_context(mut _state: State) -> SettleContext {
  slots := finish_types(mut _state)
  for slot in slots {
    remember_names(state: mut _state, declared: slot)
  }
  mut binders: List[Int] = []
  for generic in _state.generics {
    mut binders.push(generic.binder)
  }
  SettleContext {
    core: _state.core,
    slots,
    binders,
    self_generic: _state.self_generic,
    targets: _state.targets,
  }
}

/// Puts in the module's `names` the name of each structural field and
/// function-type parameter of a type, under the id made from it (SPEC.md 3.4:
/// the type stores each name).
fn remember_names(mut state: State, declared: Type) {
  match declared {
    TypeNamed { arguments, .. } => {
      for argument in arguments {
        remember_names(mut state, declared: argument)
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        mut state.names.insert(
          key: structural_id(field.name),
          value: field.name,
        )
        remember_names(mut state, declared: field.type_)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        remember_names(mut state, declared: element)
      }
    },
    TypeSum { members } => {
      for member in members {
        remember_names(mut state, declared: member)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        mut state.names.insert(
          key: structural_id(parameter.name),
          value: parameter.name,
        )
        remember_names(mut state, declared: parameter.type_)
      }
      remember_names(mut state, declared: result)
    },
    TypeRefined { base, .. } => remember_names(mut state, declared: base),
    TypeGeneric { .. } => (),
    TypeVariable { .. } => (),
  }
}

fn type_definition(
  mut state: State,
  written: WrittenDefinition,
  id: Id,
) -> Declared {
  match written.form {
    WrittenTypeDefinition { distinct_: is_distinct, type_parameters: written_type_parameters, value } => {
      require_upper_camel(
        mut state,
        position: written.position,
        what: "a type",
        name: written.name,
      )
      stored_type_parameters := type_parameters(
        mut state,
        written: written_type_parameters,
        defaults: false,
      )
      stored_value := match value.form {
        WrittenHole { name } => {
          declared_value := kind_type(state)
          hole := make(
            mut state,
            position: value.position,
            declared: declared_value,
            form: Hole { choices: [] },
          )
          index_2 := state.next_node - 1
          name_node(mut state, index: index_2, name)
          hole
        },
        WrittenRecordType { fields, open } => nominal_record(
          mut state,
          position: value.position,
          shared: [],
          shared_ids: [],
          fields,
          open,
        ),
        WrittenSumType { members, shared } => sum_value(
          mut state,
          position: value.position,
          definition: id,
          members,
          shared,
        ),
        WrittenRefinement { base, predicate } => match base.form {
          WrittenRecordType { fields, open } => {
            record := nominal_record(
              mut state,
              position: base.position,
              shared: [],
              shared_ids: [],
              fields,
              open,
            )
            if state.expressions {
              mut arguments: List[Type] = []
              for generic in state.generics {
                value_2 := TypeGeneric { index: arguments.len() }
                mut arguments.push(value_2)
              }
              mut state.it_type = Some(
                TypeNamed {
                  key: Key { module: state.module_scope.path, id },
                  arguments,
                },
              )
              mark := state.locals.len()
              expected := boolean(state)
              condition := check(mut state, written: predicate, expected)
              leave_scope(mut state, count: mark)
              mut state.it_type = None
              declared_value_2 := kind_type(state)
              make(
                mut state,
                position: value.position,
                declared: declared_value_2,
                form: Refinement { base: record, predicate: condition },
              )
            } else {
              record
            }
          },
          _ => type_node(mut state, written: value).expression,
        },
        WrittenTupleType { .. } => type_node(
          mut state,
          written: value,
        ).expression,
        _ => {
          if !is_distinct {
            report(
              mut state,
              position: value.position,
              message: f"`{written.name}` is only another name for a type that exists: add a `where`, or write `distinct type`",
            )
          }
          type_node(mut state, written: value).expression
        },
      }
      index := count_node(mut state)
      document(mut state, index, doc: written.doc)
      comment(mut state, index, lines: written.comments)
      if written.derives.len() > 0 {
        not_built(mut state, position: written.position, what: "`derive`")
      }
      definition := Definition {
        id,
        public: written.public,
        form: TypeDefinition {
          distinct_: is_distinct,
          type_parameters: stored_type_parameters,
          value: stored_value,
        },
      }
      Declared {
        definition: settled_definition(mut state, definition),
        jobs: [],
        nodes: state.next_node,
      }
    },
    _ => Declared {
      definition: Definition {
        id,
        public: false,
        form: Test {
          parameters: [],
          body: make(
            mut state,
            position: written.position,
            declared: unit(),
            form: Tuple { elements: [] },
          ),
        },
      },
      jobs: [],
      nodes: state.next_node,
    },
  }
}

/// The record type of a nominal record or of a record member: the shared
/// fields first, under the ids they have in every member, then its own.
fn nominal_record(
  mut state: State,
  position: Int,
  shared: List[WrittenField],
  shared_ids: List[Id],
  fields: List[WrittenField],
  open: Bool,
) -> Expression {
  if open {
    report(
      mut state,
      position,
      message: "a type definition's record is closed: `..` is written in a parameter's type",
    )
  }
  mut stored: List[Field] = []
  mut names: List[String] = []
  mut place := 0
  for field in shared {
    mut names.push(field.name)
    mut stored.push(
      field_node(mut state, field, id: shared_ids.get(place) or 1),
    )
    place += 1
  }
  for field in fields {
    if names.contains(field.name) {
      report(
        mut state,
        position: field.position,
        message: f"the field `{field.name}` is declared twice",
      )
    }
    mut names.push(field.name)
    id := draw_id(mut state, name: field.name)
    mut stored.push(field_node(mut state, field, id))
  }
  declared_value := kind_type(state)
  make(
    mut state,
    position,
    declared: declared_value,
    form: RecordType { fields: stored, open: false },
  )
}

/// A field of a nominal record, under its id.
fn field_node(mut state: State, field: WrittenField, id: Id) -> Field {
  require_snake_case(
    mut state,
    position: field.position,
    what: "a field",
    name: field.name,
  )
  require_no_leading_underscore(
    mut state,
    position: field.position,
    what: "a field",
    name: field.name,
  )
  typed := type_node(mut state, written: field.type_)
  if state.expressions && is_capability(state, declared: typed.type_) {
    report(
      mut state,
      position: field.position,
      message: f"`{field.name}` is a capability: a named record can't hold one (capabilities are held in parameters and variables)",
    )
  }
  if state.expressions
    && type_holds(state, declared: typed.type_, key: state.core.owned) {
    not_built(
      mut state,
      position: field.position,
      what: f"`{field.name}` holds an `Owned`, which goes only into a type declared owned (how a type is declared owned is not settled)",
    )
  }
  default: Option[Expression] = match field.default {
    Some(written_default) => if state.expressions {
      check(mut state, written: written_default, expected: typed.type_)
    } else {
      make(
        mut state,
        position: field.position,
        declared: typed.type_,
        form: Hole { choices: [] },
      )
    },
    None => None,
  }
  index := count_node(mut state)
  document(mut state, index, doc: field.doc)
  comment(mut state, index, lines: field.comments)
  Field { id, public: field.public, type_: typed.expression, default }
}

/// The value of a sum's definition: each member a type or atom the sum
/// declares, or a type declared elsewhere (SPEC.md 6.1, R1).
fn sum_value(
  mut state: State,
  position: Int,
  definition: Id,
  members: List[WrittenExpression],
  shared: List[WrittenField],
) -> Expression {
  mut shared_ids: List[Id] = []
  for field in shared {
    mut shared_ids.push(draw_id(mut state, name: field.name))
  }
  mut stored: List[Expression] = []
  mut own_members := 0
  for member in members {
    match member.form {
      WrittenDeclared { name, doc, comments, payload } => {
        entry: Option[Entry] = state.module_scope.own.get(name)
        declared_here := match entry {
          Some(found) => found.kind == MemberEntry
            && state.member_owner.get(found.key.id) == Some(definition),
          None => false,
        }
        if declared_here {
          own_members += 1
          id := match entry {
            Some(found) => found.key.id,
            None => 1,
          }
          node := match payload {
            None => if shared.len() > 0 {
              inner := nominal_record(
                mut state,
                position: member.position,
                shared,
                shared_ids,
                fields: [],
                open: false,
              )
              declared_value := kind_type(state)
              make(
                mut state,
                position: member.position,
                declared: declared_value,
                form: Named { id, inner },
              )
            } else {
              declared_value_2 := kind_type(state)
              make(
                mut state,
                position: member.position,
                declared: declared_value_2,
                form: Atom { id },
              )
            },
            Some(written_payload) => {
              inner := match written_payload.form {
                WrittenRecordType { fields, open } => nominal_record(
                  mut state,
                  position: written_payload.position,
                  shared,
                  shared_ids,
                  fields,
                  open,
                ),
                WrittenTupleType { elements } => {
                  if shared.len() > 0 {
                    report(
                      mut state,
                      position: member.position,
                      message: f"`{name}` holds no record: with shared fields every member is a record",
                    )
                  }
                  if elements.len() == 1 {
                    mut only: Option[Expression] = None
                    for element in elements {
                      only = Some(
                        type_node(mut state, written: element).expression,
                      )
                    }
                    only or {
                      declared_value_3 := kind_type(state)
                      make(
                        mut state,
                        position: member.position,
                        declared: declared_value_3,
                        form: Hole { choices: [] },
                      )
                    }
                  } else {
                    type_node(mut state, written: written_payload).expression
                  }
                },
                _ => type_node(mut state, written: written_payload).expression,
              }
              declared_value_4 := kind_type(state)
              make(
                mut state,
                position: member.position,
                declared: declared_value_4,
                form: Named { id, inner },
              )
            },
          }
          index := state.next_node - 1
          document(mut state, index, doc)
          index_2 := state.next_node - 1
          comment(mut state, index: index_2, lines: comments)
          mut stored.push(node)
        } else {
          if payload is Some(_) {
            report(
              mut state,
              position: member.position,
              message: f"`{name}` is declared twice in this module",
            )
          }
          typed := type_node(
            mut state,
            written: WrittenExpression {
              position: member.position,
              annotation: None,
              form: WrittenName { name },
            },
          )
          own_members += member_checks(
            mut state,
            position: member.position,
            declared: typed.type_,
            shared: shared.len() > 0,
          )
          mut stored.push(typed.expression)
        }
      },
      _ => {
        typed := type_node(mut state, written: member)
        own_members += member_checks(
          mut state,
          position: member.position,
          declared: typed.type_,
          shared: shared.len() > 0,
        )
        mut stored.push(typed.expression)
      },
    }
  }
  if own_members == 0 && state.expressions {
    report(
      mut state,
      position,
      message: "every member of this sum comes from another module: it is another name for their sum, which a type definition can't be (declare a member, or write the sum where it is used)",
    )
  }
  declared_value_5 := kind_type(state)
  make(
    mut state,
    position,
    declared: declared_value_5,
    form: SumType { members: stored },
  )
}

/// Checks a member that the sum does not declare; gives 1 when it is one of
/// the module's own types.
fn member_checks(
  mut state: State,
  position: Int,
  declared: Type,
  shared: Bool,
) -> Int {
  if shared {
    report(
      mut state,
      position,
      message: "with shared fields every member is a record the sum declares",
    )
  }
  match declared {
    TypeGeneric { .. } => {
      report(
        mut state,
        position,
        message: "a type parameter in a sum is wrapped: write a member that holds it, `Replace(T)`",
      )
      return 0
    },
    TypeNamed { key, .. } => if key.module != state.module_scope.path {
      match state.world.members.get(key) {
        Some(member) => if member.payload == AtomPayload {
          report(
            mut state,
            position,
            message: f"`{member.name}` is another module's atom: a sum lists that module's whole sum, never its atom alone",
          )
        },
        None => (),
      }
    },
    _ => (),
  }
  if is_own_type(state, declared) {
    1
  } else {
    0
  }
}

fn is_own_type(state: State, declared: Type) -> Bool {
  match declared {
    TypeNamed { key, arguments } => key.module == state.module_scope.path
      || arguments.any(argument -> is_own_type(state, declared: argument)),
    _ => false,
  }
}

fn settled_definition(mut state: State, definition: Definition) -> Definition {
  context := settle_context(mut state)
  match settle_node(context, node: walk.DefinitionNode(definition)) {
    walk.DefinitionNode(settled) => settled,
    _ => definition,
  }
}

fn trait_definition(
  mut state: State,
  written: WrittenDefinition,
  id: Id,
) -> Declared {
  key := Key { module: state.module_scope.path, id }
  mut jobs: List[BodyJob] = []
  match written.form {
    WrittenTrait { type_parameters: written_type_parameters, supertraits, models, contracts: written_contracts, laws, methods } => {
      require_upper_camel(
        mut state,
        position: written.position,
        what: "a trait",
        name: written.name,
      )
      mut state.self_generic = true
      mut state.in_trait = Some(key)
      mut state.self_type = Some(TypeGeneric { index: 0 })
      declared_value := kind_type(state)
      form_2 := Global { key: state.core.type_of_types }
      self_declared := make(
        mut state,
        position: written.position,
        declared: declared_value,
        form: form_2,
      )
      self_index := count_node(mut state)
      mut state.generics.push(
        GenericBinder { name: "Self", binder: self_index, bounds: [] },
      )
      mut stored_type_parameters := [
        TypeParameter {
          type_: self_declared,
          bounds: [],
          variance: Invariant,
          default: None,
        },
      ]
      for parameter in type_parameters(
        mut state,
        written: written_type_parameters,
        defaults: true,
      ) {
        mut stored_type_parameters.push(parameter)
      }
      mut with_self: List[GenericBinder] = []
      for generic in state.generics {
        if with_self.len() == 0 {
          mut with_self.push(
            GenericBinder {
              ...generic,
              bounds: [
                TraitBound {
                  trait_: key,
                  arguments: generic_arguments(state.generics.len()).drop(1),
                },
              ],
            },
          )
        } else {
          mut with_self.push(generic)
        }
      }
      mut state.generics = with_self
      mut stored_supertraits: List[Expression] = []
      for supertrait in supertraits {
        match trait_use(mut state, written: supertrait) {
          Some(used_trait) => mut stored_supertraits.push(used_trait.node),
          None => (),
        }
      }
      mut stored_models: List[tree.ModelDeclaration] = []
      for model in models {
        require_snake_case(
          mut state,
          position: model.position,
          what: "ghost state",
          name: model.name,
        )
        model_id := draw_id(mut state, name: model.name)
        mut stored_models.push(
          tree.ModelDeclaration {
            id: model_id,
            type_: type_node(mut state, written: model.type_).expression,
          },
        )
      }
      mut state.self_as_it = true
      for contract in written_contracts {
        match contract.form {
          WrittenEnsures { .. } => (),
          _ => report(
            mut state,
            position: contract.position,
            message: "a trait's own rule is an `ensures`: what every `mut` method keeps",
          ),
        }
      }
      stored_trait_contracts := contracts(
        mut state,
        written: written_contracts,
        result: TypeGeneric { index: 0 },
        result_names: [],
      )
      mut state.self_as_it = false
      mut stored_laws: List[Definition] = []
      for stated in laws {
        law_id := draw_id(mut state, name: stated.name)
        mut stored_laws.push(
          law_interface(
            mut state,
            written: stated,
            id: law_id,
            public: true,
            in_trait: true,
          ).definition,
        )
      }
      mut stored_methods: List[Definition] = []
      mut names: List[String] = []
      for method in methods {
        if names.contains(method.name) {
          report(
            mut state,
            position: method.position,
            message: f"the trait has two methods `{method.name}`",
          )
        }
        mut names.push(method.name)
        method_id := draw_id(mut state, name: method.name)
        signature := function_interface(
          mut state,
          written: method,
          id: method_id,
          public: written.public,
          method: stored_methods.len(),
          needs_body: false,
        )
        match signature.job {
          Some(found) => mut jobs.push(found),
          None => (),
        }
        mut stored_methods.push(signature.definition)
      }
      index := count_node(mut state)
      document(mut state, index, doc: written.doc)
      comment(mut state, index, lines: written.comments)
      definition := Definition {
        id,
        public: written.public,
        form: Trait {
          type_parameters: stored_type_parameters,
          supertraits: stored_supertraits,
          models: stored_models,
          contracts: stored_trait_contracts,
          laws: stored_laws,
          methods: stored_methods,
        },
      }
      Declared {
        definition: settled_definition(mut state, definition),
        jobs,
        nodes: state.next_node,
      }
    },
    _ => type_definition(mut state, written, id),
  }
}

/// A law's interface: its parameters, what it requires and what holds. In a
/// trait it is an obligation of every impl, stated over `Self`, and its proof
/// is not built; a law of the module leaves its proof for later, as a
/// function leaves its body.
fn law_interface(
  mut state: State,
  written: WrittenDefinition,
  id: Id,
  public, in_trait: Bool,
) -> Signature {
  generics_mark := state.generics.len()
  locals_mark := state.locals.len()
  match written.form {
    WrittenLaw { type_parameters: written_type_parameters, parameters: written_parameters, requires_: required, holds_: held, proof } => {
      require_snake_case(
        mut state,
        position: written.position,
        what: "a law",
        name: written.name,
      )
      stored_type_parameters := type_parameters(
        mut state,
        written: written_type_parameters,
        defaults: false,
      )
      stored_parameters := parameters(mut state, written: written_parameters)
      returned := variable(mut state)
      mut state.in_contract = true
      mut state.result = Some(returned)
      stored_required: Option[Expression] = match required {
        Some(condition) => if state.expressions {
          expected := boolean(state)
          check(mut state, written: condition, expected)
        } else {
          None
        },
        None => None,
      }
      stored_held := if state.expressions {
        expected_2 := boolean(state)
        check(mut state, written: held, expected: expected_2)
      } else {
        declared_value := boolean(state)
        make(
          mut state,
          position: written.position,
          declared: declared_value,
          form: Hole { choices: [] },
        )
      }
      mut state.result = None
      mut state.in_contract = false
      close_unknowns(mut state, declared: returned)
      if proof is Some(_) && in_trait && state.expressions {
        not_built(
          mut state,
          position: written.position,
          what: "the proof of a trait's law",
        )
      }
      index := count_node(mut state)
      document(mut state, index, doc: written.doc)
      comment(mut state, index, lines: written.comments)
      definition := Definition {
        id,
        public,
        form: Law {
          type_parameters: stored_type_parameters,
          parameters: stored_parameters,
          requires_: stored_required,
          holds_: stored_held,
          proof: None,
        },
      }
      context := settle_context(mut state)
      settled := match settle_node(
        context,
        node: walk.DefinitionNode(definition),
      ) {
        walk.DefinitionNode(found) => found,
        _ => definition,
      }
      job: Option[BodyJob] = match proof {
        Some(steps) => if in_trait {
          None
        } else {
          mut locals: List[LocalBinding] = []
          for binding in state.locals {
            mut locals.push(
              LocalBinding {
                ...binding,
                type_: settle_type(context, declared: binding.type_),
                original: settle_type(context, declared: binding.original),
              },
            )
          }
          BodyJob {
            method: -1,
            body: steps,
            generics: state.generics,
            self_generic: false,
            self_type: None,
            in_trait: None,
            locals,
            result: unit(),
            is_proof: true,
            position: written.position,
            fixed_signature: true,
          }
        },
        None => None,
      }
      mut state.generics = state.generics.take(generics_mark)
      leave_scope(mut state, count: locals_mark)
      Signature { definition: settled, job }
    },
    _ => {
      report(
        mut state,
        position: written.position,
        message: "a law is expected here",
      )
      declared_value_2 := boolean(state)
      Signature {
        definition: Definition {
          id,
          public,
          form: Law {
            type_parameters: [],
            parameters: [],
            requires_: None,
            holds_: make(
              mut state,
              position: written.position,
              declared: declared_value_2,
              form: Hole { choices: [] },
            ),
            proof: None,
          },
        },
        job: None,
      }
    },
  }
}

fn impl_definition(
  mut state: State,
  written: WrittenDefinition,
  id: Id,
) -> Declared {
  mut jobs: List[BodyJob] = []
  match written.form {
    WrittenImpl { type_parameters: written_type_parameters, trait_: implemented, target, models, laws, methods } => {
      stored_type_parameters := type_parameters(
        mut state,
        written: written_type_parameters,
        defaults: false,
      )
      impl_generics := stored_type_parameters.len()
      used := match implemented {
        Some(written_trait) => trait_use(mut state, written: written_trait),
        None => None,
      }
      typed_target := type_node(mut state, written: target)
      mut state.self_type = Some(typed_target.type_)
      target_module: Option[ModulePath] = match typed_target.type_ {
        TypeNamed { key, .. } => key.module,
        _ => None,
      }
      here: ModulePath = state.module_scope.path
      match used {
        Some(used_trait) => {
          trait_key := used_trait.key
          arguments := used_trait.arguments
          in_package := trait_key.module.package == here.package
            || match target_module {
              Some(module) => module.package == here.package,
              None => false,
            }
            || arguments.any(argument -> match argument {
              TypeNamed { key, .. } => key.module.package == here.package,
              _ => false,
            })
          if !in_package {
            report(
              mut state,
              position: written.position,
              message: "an impl is written in the package of its trait, of its target type or of a type among the trait's arguments",
            )
          }
          match typed_target.type_ {
            TypeGeneric { .. } => if trait_key.module.package != here.package {
              report(
                mut state,
                position: written.position,
                message: "a blanket impl is written in its trait's package",
              )
            },
            _ => (),
          }
        },
        None => if implemented is None && target_module != Some(here) {
          report(
            mut state,
            position: written.position,
            message: "a type's own methods are written in the type's module",
          )
        },
      }
      mut stored_models: List[tree.ModelValue] = []
      if state.expressions {
        declared_models: List[ModelInfo] = match used {
          Some(used_trait) => match state.world.traits.get(used_trait.key) {
            Some(trait_info) => trait_info.models,
            None => [],
          },
          None => [],
        }
        for declared_model in declared_models {
          if !models.any(model -> model.name == declared_model.name) {
            report(
              mut state,
              position: written.position,
              message: f"the impl gives no `ghost {declared_model.name} = …`",
            )
          }
        }
        for model in models {
          mut found := false
          for declared_model in declared_models {
            if declared_model.name == model.name && !found {
              found = true
              mut state.self_as_it = true
              mut state.it_type = Some(typed_target.type_)
              mut state.in_contract = true
              mut arguments := [typed_target.type_]
              match used {
                Some(used_trait) => {
                  for argument in used_trait.arguments {
                    mut arguments.push(argument)
                  }
                },
                None => (),
              }
              value := check(
                mut state,
                written: model.value,
                expected: substitute(declared: declared_model.type_, arguments),
              )
              mut state.self_as_it = false
              mut state.it_type = None
              mut state.in_contract = false
              mut stored_models.push(
                tree.ModelValue { model: declared_model.key, value },
              )
            }
          }
          if !found {
            report(
              mut state,
              position: model.position,
              message: f"the trait declares no ghost state `{model.name}`",
            )
          }
        }
      }
      if laws.len() > 0 {
        not_built(
          mut state,
          position: written.position,
          what: "an impl's law proofs",
        )
      }
      mut stored_methods: List[Definition] = []
      mut names: List[String] = []
      for method in methods {
        if names.contains(method.name) {
          report(
            mut state,
            position: method.position,
            message: f"the impl has two methods `{method.name}`",
          )
        }
        mut names.push(method.name)
        method_id := draw_id(mut state, name: method.name)
        public := if implemented is Some(_) {
          true
        } else {
          method.public
        }
        signature := function_interface(
          mut state,
          written: method,
          id: method_id,
          public,
          method: stored_methods.len(),
          needs_body: true,
        )
        match signature.job {
          Some(found) => mut jobs.push(found),
          None => (),
        }
        mut stored_methods.push(signature.definition)
      }
      if state.expressions {
        match used {
          Some(used_trait) => check_impl(
            mut state,
            position: written.position,
            trait_key: used_trait.key,
            arguments: used_trait.arguments,
            target: typed_target.type_,
            impl_generics,
            methods: stored_methods,
          ),
          None => (),
        }
      }
      index := count_node(mut state)
      document(mut state, index, doc: written.doc)
      comment(mut state, index, lines: written.comments)
      stored_implemented := match used {
        Some(used_trait) => Some(used_trait.node),
        None => None,
      }
      definition := Definition {
        id,
        public: written.public,
        form: Impl {
          type_parameters: stored_type_parameters,
          trait_: stored_implemented,
          target: typed_target.expression,
          models: stored_models,
          laws: [],
          derived: None,
          methods: stored_methods,
        },
      }
      Declared {
        definition: settled_definition(mut state, definition),
        jobs,
        nodes: state.next_node,
      }
    },
    _ => type_definition(mut state, written, id),
  }
}

/// Checks an impl of a trait against the trait (SPEC.md 6.6): each method
/// without a default is given, no other method is, and each signature
/// matches, parameter names included.
fn check_impl(
  mut state: State,
  position: Int,
  trait_key: Key,
  arguments: List[Type],
  target: Type,
  impl_generics: Int,
  methods: List[Definition],
) {
  info := state.world.traits.get(trait_key) or return
  mut full := [target]
  for argument in arguments {
    mut full.push(argument)
  }
  mut index := full.len()
  if index > info.generics {
    report(
      mut state,
      position,
      message: f"`{info.name}` takes {info.generics - 1} type arguments",
    )
  }
  while index < info.generics {
    match info.defaults.get(index) {
      Some(Some(default)) => {
        value := substitute(declared: default, arguments: full)
        mut full.push(value)
      },
      _ => {
        report(
          mut state,
          position,
          message: f"the impl gives `{info.name}` too few type arguments",
        )
        mut full.push(target)
      },
    }
    index += 1
  }
  mut given: List[String] = []
  for method in methods {
    name := state.names.get(method.id) or ""
    mut given.push(name)
    mut in_trait: Option[Key] = None
    for candidate in info.methods {
      if candidate.name == name {
        in_trait = Some(candidate.key)
      }
    }
    match in_trait {
      None => report(
        mut state,
        position,
        message: f"`{info.name}` has no method `{name}`",
      ),
      Some(trait_method) => {
        own := state.world.functions.get(
          Key { module: state.module_scope.path, id: method.id },
        )
        wanted := state.world.functions.get(trait_method)
        match own {
          Some(mine) => match wanted {
            Some(theirs) => {
              mut instantiation := full
              mut extra := 0
              while instantiation.len() < theirs.generics {
                mut instantiation.push(
                  TypeGeneric { index: impl_generics + extra },
                )
                extra += 1
              }
              if mine.parameters.len() < theirs.parameters.len() {
                report(
                  mut state,
                  position,
                  message: f"`{name}` takes {theirs.parameters.len()} parameters in `{info.name}`",
                )
              }
              mut place := 0
              for parameter in theirs.parameters {
                match mine.parameters.get(place) {
                  Some(given_parameter) => {
                    mut solver := empty_solver()
                    if given_parameter.name != parameter.name {
                      report(
                        mut state,
                        position,
                        message: f"`{name}`'s parameter `{given_parameter.name}` is named `{parameter.name}` in `{info.name}`",
                      )
                    } else if given_parameter.mode != parameter.mode {
                      report(
                        mut state,
                        position,
                        message: f"`{name}`'s parameter `{parameter.name}` has another mark in `{info.name}`",
                      )
                    } else if !types.unify(
                      mut solver,
                      world: state.world,
                      core: state.core,
                      left: given_parameter.type_,
                      right: substitute(
                        declared: parameter.type_,
                        arguments: instantiation,
                      ),
                    ) {
                      message := f"`{name}`'s parameter `{parameter.name}` is a `{show(state, declared: substitute(declared: parameter.type_, arguments: instantiation))}` in `{info.name}`, and a `{show(state, declared: given_parameter.type_)}` here"
                      report(mut state, position, message)
                    }
                  },
                  None => (),
                }
                place += 1
              }
              for added in mine.parameters.drop(theirs.parameters.len()) {
                if !added.has_default {
                  report(
                    mut state,
                    position,
                    message: f"`{name}`'s parameter `{added.name}` is not in `{info.name}`: it needs a default",
                  )
                }
              }
              mut solver := empty_solver()
              if !types.unify(
                mut solver,
                world: state.world,
                core: state.core,
                left: mine.result,
                right: substitute(
                  declared: theirs.result,
                  arguments: instantiation,
                ),
              ) {
                message_2 := f"`{name}` gives a `{show(state, declared: substitute(declared: theirs.result, arguments: instantiation))}` in `{info.name}`, and a `{show(state, declared: mine.result)}` here"
                report(mut state, position, message: message_2)
              }
            },
            None => (),
          },
          None => (),
        }
      },
    }
  }
  for candidate in info.methods {
    if !given.contains(candidate.name) {
      has_default := match state.world.functions.get(candidate.key) {
        Some(found) => found.has_body,
        None => false,
      }
      if !has_default {
        report(
          mut state,
          position,
          message: f"the impl gives no `{candidate.name}`, which `{info.name}` has no default for",
        )
      }
    }
  }
}

/// Whether a value of a type crosses to C (SPEC.md 11.1): machine integers,
/// floats, `Bool`, a `distinct` type (a handle), an `Option` of one, a
/// `String` as a parameter, `()` and a `Result` as a result, and a record
/// whose fields all cross.
fn crosses(state: State, declared: Type, is_result: Bool) -> Bool {
  match types.head(solver: state.solver, world: state.world, declared) {
    TypeNamed { key, arguments } => {
      if integer_type(core: state.core, key) is Some(_)
        || state.core.floats.contains(key)
        || key == state.core.bool {
        return true
      }
      if key == state.core.string {
        return !is_result
      }
      if key == state.core.option {
        return arguments.all(
          argument -> crosses(state, declared: argument, is_result),
        )
      }
      if key == state.core.result {
        return is_result
          && crosses(
            state,
            declared: arguments.get(0) or declared,
            is_result: true,
          )
      }
      match state.world.types.get(key) {
        Some(info) => match info.shape {
          DistinctShape { .. } => true,
          RecordShape { fields } => fields.all(
            field -> crosses(state, declared: field.type_, is_result: false),
          ),
          _ => false,
        },
        None => false,
      }
    },
    TypeTuple { elements } => is_result && elements.len() == 0,
    TypeRecord { fields, open } => !open
      && fields.all(
        field -> crosses(state, declared: field.type_, is_result: false),
      ),
    _ => false,
  }
}

/// A test, elaborated whole: None for any other definition.
pub fn whole(
  mut state: State,
  written: WrittenDefinition,
  id: Id,
) -> Option[Definition] {
  begin_definition(mut state, id)
  match written.form {
    WrittenTest { parameters: written_parameters, body } => {
      require_snake_case(
        mut state,
        position: written.position,
        what: "a test",
        name: written.name,
      )
      stored_parameters := parameters(mut state, written: written_parameters)
      index := count_node(mut state)
      document(mut state, index, doc: written.doc)
      comment(mut state, index, lines: written.comments)
      mut state.result = Some(unit())
      mut state.in_test = true
      stored_body := check(mut state, written: body, expected: unit())
      settled_definition(
        mut state,
        definition: Definition {
          id,
          public: written.public,
          form: Test { parameters: stored_parameters, body: stored_body },
        },
      )
    },
    _ => None,
  }
}

/// The definition with each function body elaborated, in the order of the
/// functions that have them: the bodies' nodes are numbered after the
/// interface's.
pub fn bodies(mut state: State, declared: Declared) -> Definition {
  begin_definition(mut state, id: declared.definition.id)
  mut state.next_node = declared.nodes
  mut definition := declared.definition
  for job in declared.jobs {
    mut state.generics = job.generics
    mut state.self_generic = job.self_generic
    mut state.self_type = job.self_type
    mut state.in_trait = job.in_trait
    mut state.locals = job.locals
    mut state.result = Some(job.result)
    mut state.lambda_depth = 0
    mut state.loops = 0
    mut state.used_capabilities = []
    mut state.used_fields = []
    mut state.in_contract = job.is_proof
    body := if job.is_proof {
      infer(mut state, written: job.body, expected: unit()).expression
    } else {
      check(mut state, written: job.body, expected: job.result)
    }
    is_hole := match job.body.form {
      WrittenBlock { statements, result } => statements.len() == 0
        && match result {
          Some(value) => value.form is WrittenHole { .. },
          None => false,
        },
      _ => false,
    }
    if !job.fixed_signature && !is_hole {
      for binding in job.locals {
        if binding.capability
          && !state.used_capabilities.contains(binding.binder) {
          match binding.type_ {
            TypeRecord { fields, .. } => {
              for field in fields {
                if !state.used_fields.contains(
                  f"{binding.binder}.{field.name}",
                ) {
                  report(
                    mut state,
                    position: job.position,
                    message: f"the capability `{binding.name}.{field.name}` is passed and never used: take it out of the record",
                  )
                }
              }
            },
            _ => report(
              mut state,
              position: job.position,
              message: f"the capability `{binding.name}` is passed and never used: remove the parameter",
            ),
          }
        }
      }
    }
    context := settle_context(mut state)
    settled := match settle_node(context, node: walk.ExpressionNode(body)) {
      walk.ExpressionNode(found) => found,
      _ => body,
    }
    definition = with_body(definition, method: job.method, body: settled)
  }
  definition
}

fn with_body(
  definition: Definition,
  method: Int,
  body: Expression,
) -> Definition {
  form := match definition.form {
    Function { type_parameters, parameters, result, contracts: stored_contracts, .. } => Function {
      type_parameters,
      parameters,
      result,
      contracts: stored_contracts,
      body: body,
    },
    Law { type_parameters, parameters, requires_: required, holds_: held, .. } => Law {
      type_parameters,
      parameters,
      requires_: required,
      holds_: held,
      proof: body,
    },
    Trait { type_parameters, supertraits, models, contracts: stored_contracts, laws, methods } => Trait {
      type_parameters,
      supertraits,
      models,
      contracts: stored_contracts,
      laws,
      methods: with_method_body(methods, method, body),
    },
    Impl { type_parameters, trait_: implemented, target, models, laws, derived, methods } => Impl {
      type_parameters,
      trait_: implemented,
      target,
      models,
      laws,
      derived,
      methods: with_method_body(methods, method, body),
    },
    other => other,
  }
  Definition { id: definition.id, public: definition.public, form }
}

fn with_method_body(
  methods: List[Definition],
  method: Int,
  body: Expression,
) -> List[Definition] {
  mut changed: List[Definition] = []
  mut place := 0
  for candidate in methods {
    if place == method {
      mut changed.push(with_body(definition: candidate, method: -1, body))
    } else {
      mut changed.push(candidate)
    }
    place += 1
  }
  changed
}
