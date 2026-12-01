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

use types.{empty_solver}

use builtin_keys.{integer_type}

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
pub type Declared = { pub definition: Definition, pub jobs: List[BodyJob], pub nodes: Int }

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
  // a law's proof: its steps are stored, and it gives no value
  pub is_proof: Bool,
  pub position: Int,
  // a trait's or an impl's method, whose signature is fixed: a capability it never uses is no problem
  pub fixed_signature: Bool,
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
  mut _state: State,
  _written: WrittenDefinition,
  _id: Id,
) -> Option[Declared] {
  begin_definition(mut _state, _id)
  match _written.form {
    WrittenFunction { .. } => {
      signature := function_interface(
        mut _state,
        _written,
        _id,
        _written.public,
        -1,
        true,
      )
      jobs: List[BodyJob] = match signature.job {
        Some(found) => [found],
        None => [],
      }
      Declared {
        definition: signature.definition,
        jobs,
        nodes: _state.next_node,
      }
    },
    WrittenTypeDefinition { .. } => type_definition(mut _state, _written, _id),
    WrittenTrait { .. } => trait_definition(mut _state, _written, _id),
    WrittenImpl { .. } => impl_definition(mut _state, _written, _id),
    WrittenConstant { _type: declared, value } => {
      require_snake_case(
        mut _state,
        _written.position,
        "a constant",
        _written.name,
      )
      typed := type_node(mut _state, declared)
      stored_value := if _state.expressions {
        check(mut _state, value, typed._type)
      } else {
        make(
          mut _state,
          _written.position,
          typed._type,
          Hole { choices: [] },
        )
      }
      index := count_node(mut _state)
      document(mut _state, index, _written.doc)
      comment(mut _state, index, _written.comments)
      definition := Definition {
        id: _id,
        public: _written.public,
        form: Constant { _type: typed.expression, value: stored_value },
      }
      Declared {
        definition: settled_definition(mut _state, definition),
        jobs: [],
        nodes: _state.next_node,
      }
    },
    WrittenExtern { language, _blocking: blocking_, _pure: is_pure, parameters: written_parameters, result, contracts: written_contracts } => {
      require_snake_case(
        mut _state,
        _written.position,
        "a function",
        _written.name,
      )
      if _written.public {
        report(
          mut _state,
          _written.position,
          f"an extern function can't be `pub`: wrap `{_written.name}` in a function",
        )
      }
      if language != tree.C {
        not_built(
          mut _state,
          _written.position,
          "an extern of a language other than C",
        )
      }
      stored_parameters := parameters(mut _state, written_parameters)
      typed_result := type_node(mut _state, result)
      if _state.expressions && _state.module_scope.path.package != "core" {
        for binding in _state.locals {
          if !crosses(_state, binding._type, false) {
            message := f"`{binding.name}` is a `{show(_state, binding._type)}`, which doesn't cross to C"
            report(
              mut _state,
              _written.position,
              message,
            )
          }
        }
        if !crosses(_state, typed_result._type, true) {
          message_2 := f"the result is a `{show(_state, typed_result._type)}`, which doesn't cross to C"
          report(
            mut _state,
            _written.position,
            message_2,
          )
        }
      }
      stored_contracts := contracts(
        mut _state,
        written_contracts,
        typed_result._type,
        [],
      )
      index := count_node(mut _state)
      document(mut _state, index, _written.doc)
      comment(mut _state, index, _written.comments)
      definition := Definition { id: _id, public: false, form: Extern {
        language,
        _blocking: blocking_,
        _pure: is_pure,
        parameters: stored_parameters,
        result: typed_result.expression,
        contracts: stored_contracts,
      } }
      Declared {
        definition: settled_definition(mut _state, definition),
        jobs: [],
        nodes: _state.next_node,
      }
    },
    WrittenTest { .. } => None,
    WrittenLaw { .. } => {
      signature := law_interface(mut _state, _written, _id, _written.public, false)
      jobs: List[BodyJob] = match signature.job {
        Some(found) => [found],
        None => [],
      }
      Declared {
        definition: signature.definition,
        jobs,
        nodes: _state.next_node,
      }
    },
  }
}

fn function_interface(
  mut _state: State,
  _written: WrittenDefinition,
  _id: Id,
  _public: Bool,
  _method: Int,
  _needs_body: Bool,
) -> Signature {
  generics_mark := len(_state.generics)
  locals_mark := len(_state.locals)
  match _written.form {
    WrittenFunction { type_parameters: written_type_parameters, parameters: written_parameters, result, result_names, contracts: written_contracts, body } => {
      require_snake_case(
        mut _state,
        _written.position,
        "a function",
        _written.name,
      )
      stored_type_parameters := type_parameters(mut _state, written_type_parameters, false)
      stored_parameters := parameters(mut _state, written_parameters)
      if _written.name == "main"
        && _method < 0
        && _state.module_scope.path.path == ["main"] {
        for parameter in written_parameters {
          if parameter.mode != Capability {
            report(
              mut _state,
              parameter.position,
              f"`main` takes capabilities, which the runtime gives it: `{parameter.name}` is none",
            )
          }
        }
      }
      typed_result := type_node(mut _state, result)
      if len(result_names) > 0 {
        match typed_result.expression.form {
          TupleType { elements } => {
            mut index := _state.next_node - 2
            mut place := len(elements) - 1
            while place >= 0 {
              match get(result_names, place) {
                Some(name) => name_node(mut _state, index, name),
                None => (),
              }
              match get(elements, place) {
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
        mut _state,
        written_contracts,
        typed_result._type,
        result_names,
      )
      index := count_node(mut _state)
      document(mut _state, index, _written.doc)
      comment(mut _state, index, _written.comments)
      if len(_written.derives) > 0 {
        not_built(mut _state, _written.position, "`derive`")
      }
      if body is None && _needs_body {
        report(
          mut _state,
          _written.position,
          f"`{_written.name}` has no body",
        )
      }
      definition := Definition { id: _id, public: _public, form: Function {
        type_parameters: stored_type_parameters,
        parameters: stored_parameters,
        result: typed_result.expression,
        contracts: stored_contracts,
        body: None,
      } }
      context := settle_context(mut _state)
      settled := match settle_node(context, walk.DefinitionNode(definition)) {
        walk.DefinitionNode(found) => found,
        _ => definition,
      }
      job := match body {
        Some(written_body) => {
          mut locals: List[LocalBinding] = []
          for binding in _state.locals {
            mut locals.push(
              LocalBinding {
                ...binding,
                _type: settle_type(context, binding._type),
                original: settle_type(context, binding.original),
              },
            )
          }
          self_type := match _state.self_type {
            Some(declared) => Some(settle_type(context, declared)),
            None => None,
          }
          Some(BodyJob {
            method: _method,
            body: written_body,
            generics: _state.generics,
            self_generic: _state.self_generic,
            self_type,
            in_trait: _state.in_trait,
            locals,
            result: settle_type(context, typed_result._type),
            is_proof: false,
            position: _written.position,
            fixed_signature: _method >= 0,
          })
        },
        None => None,
      }
      mut _state.generics = take(_state.generics, generics_mark)
      leave_scope(mut _state, locals_mark)
      Signature { definition: settled, job }
    },
    _ => {
      report(
        mut _state,
        _written.position,
        "a function is expected here",
      )
      declared_value := kind_type(_state)
      declared_value_2 := kind_type(_state)
      Signature {
        definition: Definition { id: _id, public: _public, form: Constant { _type: make(
          mut _state,
          _written.position,
          declared_value,
          Hole { choices: [] },
        ), value: make(
          mut _state,
          _written.position,
          declared_value_2,
          Hole { choices: [] },
        ) } },
        job: None,
      }
    },
  }
}

/// A definition's type parameters, each with its bounds: traits, or an open
/// record. A default is read only where `defaults` allows one (a trait's).
fn type_parameters(
  mut _state: State,
  _written: List[WrittenTypeParameter],
  _defaults: Bool,
) -> List[TypeParameter] {
  mut stored: List[TypeParameter] = []
  for parameter in _written {
    require_upper_camel(
      mut _state,
      parameter.position,
      "a type parameter",
      parameter.name,
    )
    if any(_state.generics, generic -> generic.name == parameter.name) {
      report(
        mut _state,
        parameter.position,
        f"`{parameter.name}` is already a type parameter here",
      )
    }
    declared_value := kind_type(_state)
    form_2 := Global { key: _state.core.type_of_types }
    declared := make(
      mut _state,
      parameter.position,
      declared_value,
      form_2,
    )
    mut stored_bounds: List[Expression] = []
    mut bounds: List[Bound] = []
    for bound in parameter.bounds {
      match bound.form {
        WrittenRecordType { open, .. } => {
          typed := type_node(mut _state, bound)
          if open || !open {
            report(
              mut _state,
              bound.position,
              "a record is no bound: a bound is a trait, or a kind such as `Record` (kinds as bounds are not built yet)",
            )
          }
          mut stored_bounds.push(typed.expression)
          mut bounds.push(RecordBound { _type: typed._type })
        },
        _ => match trait_use(mut _state, bound) {
          Some(used) => {
            mut stored_bounds.push(used.node)
            mut bounds.push(
              TraitBound {
                _trait: used.key,
                arguments: used.arguments,
              },
            )
          },
          None => (),
        },
      }
    }
    default := match parameter.default {
      Some(written_default) => if _defaults {
        Some(type_node(mut _state, written_default).expression)
      } else {
        not_built(
          mut _state,
          parameter.position,
          "a default for a type parameter outside a trait",
        )
        None
      },
      None => None,
    }
    index := count_node(mut _state)
    mut _state.generics.push(
      GenericBinder { name: parameter.name, binder: index, bounds },
    )
    name_node(mut _state, index, parameter.name)
    mut stored.push(
      TypeParameter {
        _type: declared,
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

fn trait_use(mut _state: State, _written: WrittenExpression) -> Option[TraitUse] {
  base := match _written.form {
    WrittenBracket { base: applied, .. } => applied,
    _ => _written,
  }
  entry: Option[Entry] = match base.form {
    WrittenName { name } => find_global(mut _state, name),
    WrittenMember { base: module_written, name } => match module_written.form {
      WrittenName { name: module_name } => match find_module(mut _state, module_name) {
        Some(module) => find_in_module(mut _state, _written.position, module, name),
        None => None,
      },
      _ => None,
    },
    _ => None,
  }
  match entry {
    Some(found) => {
      if found.kind != TraitEntry {
        report(mut _state, _written.position, "this names no trait")
        return None
      }
      declared_value := kind_type(_state)
      generic := make(
        mut _state,
        base.position,
        declared_value,
        Global { key: found.key },
      )
      match _written.form {
        WrittenBracket { items, .. } => {
          mut nodes: List[Expression] = []
          mut arguments: List[Type] = []
          for item in items {
            typed := type_node(mut _state, item)
            mut nodes.push(typed.expression)
            mut arguments.push(typed._type)
          }
          declared_value_2 := kind_type(_state)
          TraitUse { key: found.key, node: make(
            mut _state,
            _written.position,
            declared_value_2,
            TypeApplication { generic, arguments: nodes },
          ), arguments }
        },
        _ => TraitUse { key: found.key, node: generic, arguments: [] },
      }
    },
    None => {
      report(
        mut _state,
        _written.position,
        "no such trait is in scope",
      )
      None
    },
  }
}

/// A function's, test's or law's parameters, each brought into scope as it is
/// made. `self` takes the type the trait or impl is for.
fn parameters(
  mut _state: State,
  _written: List[WrittenParameter],
) -> List[Parameter] {
  mut stored: List[Parameter] = []
  mut named_seen := false
  for parameter in _written {
    is_self := parameter.name == "self"
    if !is_self {
      require_snake_case(
        mut _state,
        parameter.position,
        "a parameter",
        parameter.name,
      )
    }
    if byte_len(parameter.name) > 0 && Int(byte_at(parameter.name, 0)) == 95 {
      if named_seen {
        report(
          mut _state,
          parameter.position,
          f"`{parameter.name}` is passed without its name: it comes before the parameters passed by name",
        )
      }
    } else if !is_self {
      named_seen = true
    }
    typed := match parameter._type {
      Some(written_type) => {
        mut _state.capability_type = parameter.mode == Capability
        given := type_node(mut _state, written_type)
        mut _state.capability_type = false
        given
      },
      None => match _state.self_type {
        Some(declared) => {
          if !is_self || len(stored) > 0 {
            report(
              mut _state,
              parameter.position,
              "only `self`, the first parameter of a method, has no written type",
            )
          }
          declared_value := kind_type(_state)
          Typed { expression: make(
            mut _state,
            parameter.position,
            declared_value,
            SelfType,
          ), _type: declared }
        },
        None => {
          report(
            mut _state,
            parameter.position,
            f"write the type of `{parameter.name}`",
          )
          declared_value_2 := kind_type(_state)
          Typed { expression: make(
            mut _state,
            parameter.position,
            declared_value_2,
            Hole { choices: [] },
          ), _type: TypeNamed { key: _state.core.never, arguments: [] } }
        },
      },
    }
    if parameter.mode == AtComptime {
      not_built(
        mut _state,
        parameter.position,
        "a `comptime` parameter",
      )
    }
    if _state.expressions && !is_self {
      holds_ := is_capability(_state, typed._type)
      if parameter.mode == Capability && !holds_ {
        message := f"`cap` marks a capability, and `{show(_state, typed._type)}` is none: its type implements no trait under `Capability`"
        report(
          mut _state,
          parameter.position,
          message,
        )
      } else if parameter.mode != Capability && holds_ {
        report(
          mut _state,
          parameter.position,
          f"`{parameter.name}` is a capability: declare it `cap {parameter.name}`",
        )
      }
    }
    default := match parameter.default {
      Some(written_default) => if _state.expressions {
        Some(check(mut _state, written_default, typed._type))
      } else {
        Some(make(
          mut _state,
          parameter.position,
          typed._type,
          Hole { choices: [] },
        ))
      },
      None => None,
    }
    id := draw_id(mut _state, parameter.name)
    index := count_node(mut _state)
    bind_local(
      mut _state,
      parameter.position,
      parameter.name,
      index,
      typed._type,
      parameter.mode == Mutable,
      parameter.mode == Capability,
    )
    document(mut _state, index, parameter.doc)
    comment(mut _state, index, parameter.comments)
    mut stored.push(
      Parameter {
        id,
        _type: typed.expression,
        mode: parameter.mode,
        default,
      },
    )
  }
  stored
}

fn contracts(
  mut _state: State,
  _written: List[WrittenContract],
  _result: Type,
  _result_names: List[String],
) -> List[Contract] {
  mut stored: List[Contract] = []
  if !_state.expressions {
    return stored
  }
  mut _state.in_contract = true
  for contract in _written {
    mark := len(_state.locals)
    form := match contract.form {
      WrittenRequires { condition } => {
        expected := boolean(_state)
        Requires {
        condition: check(mut _state, condition, expected),
      }
      },
      WrittenEnsures { condition } => {
        mut _state.it_type = Some(_result)
        mut _state.result_names = _result_names
        expected_2 := boolean(_state)
        ensured := check(mut _state, condition, expected_2)
        mut _state.it_type = None
        mut _state.result_names = []
        Ensures { condition: ensured }
      },
      WrittenDecreases { measures } => {
        mut stored_measures: List[Expression] = []
        for measure in measures {
          mut stored_measures.push(
            infer(mut _state, measure, None).expression,
          )
        }
        Decreases { measures: stored_measures }
      },
    }
    leave_scope(mut _state, mark)
    _ := count_node(mut _state)
    mut stored.push(Contract { _assumed: contract._assumed, form })
  }
  mut _state.in_contract = false
  stored
}

fn boolean(_state: State) -> Type {
  TypeNamed { key: _state.core.bool, arguments: [] }
}

/// What settles the nodes made so far, with the type parameters now in scope.
fn settle_context(mut _state: State) -> SettleContext {
  slots := finish_types(mut _state)
  for slot in slots {
    remember_names(mut _state, slot)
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
fn remember_names(mut _state: State, _declared: Type) {
  match _declared {
    TypeNamed { arguments, .. } => {
      for argument in arguments {
        remember_names(mut _state, argument)
      }
    },
    TypeRecord { fields, .. } => {
      for field in fields {
        mut _state.names.insert(structural_id(field.name), field.name)
        remember_names(mut _state, field._type)
      }
    },
    TypeTuple { elements } => {
      for element in elements {
        remember_names(mut _state, element)
      }
    },
    TypeSum { members } => {
      for member in members {
        remember_names(mut _state, member)
      }
    },
    TypeFunction { parameters, result } => {
      for parameter in parameters {
        mut _state.names.insert(
          structural_id(parameter.name),
          parameter.name,
        )
        remember_names(mut _state, parameter._type)
      }
      remember_names(mut _state, result)
    },
    TypeRefined { base, .. } => remember_names(mut _state, base),
    TypeGeneric { .. } => (),
    TypeVariable { .. } => (),
  }
}

fn type_definition(
  mut _state: State,
  _written: WrittenDefinition,
  _id: Id,
) -> Declared {
  match _written.form {
    WrittenTypeDefinition { is_distinct, type_parameters: written_type_parameters, value } => {
      require_upper_camel(
        mut _state,
        _written.position,
        "a type",
        _written.name,
      )
      stored_type_parameters := type_parameters(mut _state, written_type_parameters, false)
      stored_value := match value.form {
        WrittenHole { name } => {
          declared_value := kind_type(_state)
          hole := make(
            mut _state,
            value.position,
            declared_value,
            Hole { choices: [] },
          )
          index_2 := _state.next_node - 1
          name_node(mut _state, index_2, name)
          hole
        },
        WrittenRecordType { fields, open } => nominal_record(
          mut _state,
          value.position,
          [],
          [],
          fields,
          open,
        ),
        WrittenSumType { members, shared } => sum_value(mut _state, value.position, _id, members, shared),
        WrittenRefinement { base, predicate } => match base.form {
          WrittenRecordType { fields, open } => {
            record := nominal_record(
              mut _state,
              base.position,
              [],
              [],
              fields,
              open,
            )
            if _state.expressions {
              mut arguments: List[Type] = []
              for generic in _state.generics {
                value_2 := TypeGeneric { index: len(arguments) }
                mut arguments.push(
                  value_2,
                )
              }
              mut _state.it_type = Some(TypeNamed {
                key: Key { module: _state.module_scope.path, id: _id },
                arguments,
              })
              mark := len(_state.locals)
              expected := boolean(_state)
              condition := check(mut _state, predicate, expected)
              leave_scope(mut _state, mark)
              mut _state.it_type = None
              declared_value_2 := kind_type(_state)
              make(
                mut _state,
                value.position,
                declared_value_2,
                Refinement { base: record, predicate: condition },
              )
            } else {
              record
            }
          },
          _ => type_node(mut _state, value).expression,
        },
        WrittenTupleType { .. } => type_node(mut _state, value).expression,
        _ => {
          if !is_distinct {
            report(
              mut _state,
              value.position,
              f"`{_written.name}` is only another name for a type that exists: add a `where`, or write `distinct type`",
            )
          }
          type_node(mut _state, value).expression
        },
      }
      index := count_node(mut _state)
      document(mut _state, index, _written.doc)
      comment(mut _state, index, _written.comments)
      if len(_written.derives) > 0 {
        not_built(mut _state, _written.position, "`derive`")
      }
      definition := Definition {
        id: _id,
        public: _written.public,
        form: TypeDefinition {
          is_distinct,
          type_parameters: stored_type_parameters,
          value: stored_value,
        },
      }
      Declared {
        definition: settled_definition(mut _state, definition),
        jobs: [],
        nodes: _state.next_node,
      }
    },
    _ => Declared { definition: Definition {
      id: _id,
      public: false,
      form: Test { parameters: [], body: make(
        mut _state,
        _written.position,
        unit(),
        Tuple { elements: [] },
      ) },
    }, jobs: [], nodes: _state.next_node },
  }
}

/// The record type of a nominal record or of a record member: the shared
/// fields first, under the ids they have in every member, then its own.
fn nominal_record(
  mut _state: State,
  _position: Int,
  _shared: List[WrittenField],
  _shared_ids: List[Id],
  _fields: List[WrittenField],
  _open: Bool,
) -> Expression {
  if _open {
    report(
      mut _state,
      _position,
      "a type definition's record is closed: `..` is written in a parameter's type",
    )
  }
  mut stored: List[Field] = []
  mut names: List[String] = []
  mut place := 0
  for field in _shared {
    mut names.push(field.name)
    mut stored.push(
      field_node(mut _state, field, get(_shared_ids, place) or 1),
    )
    place += 1
  }
  for field in _fields {
    if contains(names, field.name) {
      report(
        mut _state,
        field.position,
        f"the field `{field.name}` is declared twice",
      )
    }
    mut names.push(field.name)
    id := draw_id(mut _state, field.name)
    mut stored.push(field_node(mut _state, field, id))
  }
  declared_value := kind_type(_state)
  make(
    mut _state,
    _position,
    declared_value,
    RecordType { fields: stored, open: false },
  )
}

/// A field of a nominal record, under its id.
fn field_node(mut _state: State, _field: WrittenField, _id: Id) -> Field {
  require_snake_case(
    mut _state,
    _field.position,
    "a field",
    _field.name,
  )
  require_no_leading_underscore(mut _state, _field.position, "a field", _field.name)
  typed := type_node(mut _state, _field._type)
  if _state.expressions && is_capability(_state, typed._type) {
    report(
      mut _state,
      _field.position,
      f"`{_field.name}` is a capability: a named record can't hold one (capabilities are held in parameters and variables)",
    )
  }
  if _state.expressions && type_holds(_state, typed._type, _state.core.owned) {
    not_built(
      mut _state,
      _field.position,
      f"`{_field.name}` holds an `Owned`, which goes only into a type declared owned (how a type is declared owned is not settled)",
    )
  }
  default := match _field.default {
    Some(written_default) => if _state.expressions {
      Some(check(mut _state, written_default, typed._type))
    } else {
      Some(make(
        mut _state,
        _field.position,
        typed._type,
        Hole { choices: [] },
      ))
    },
    None => None,
  }
  index := count_node(mut _state)
  document(mut _state, index, _field.doc)
  comment(mut _state, index, _field.comments)
  Field {
    id: _id,
    public: _field.public,
    _type: typed.expression,
    default,
  }
}

/// The value of a sum's definition: each member a type or atom the sum
/// declares, or a type declared elsewhere (SPEC.md 6.1, R1).
fn sum_value(
  mut _state: State,
  _position: Int,
  _definition: Id,
  _members: List[WrittenExpression],
  _shared: List[WrittenField],
) -> Expression {
  mut shared_ids: List[Id] = []
  for field in _shared {
    mut shared_ids.push(draw_id(mut _state, field.name))
  }
  mut stored: List[Expression] = []
  mut own_members := 0
  for member in _members {
    match member.form {
      WrittenDeclared { name, doc, comments, payload } => {
        entry := _state.module_scope.own.get(name)
        declared_here := match entry {
          Some(found) => found.kind == MemberEntry
            && _state.member_owner.get(found.key.id) == Some(_definition),
          None => false,
        }
        if declared_here {
          own_members += 1
          id := match entry {
            Some(found) => found.key.id,
            None => 1,
          }
          node := match payload {
            None => if len(_shared) > 0 {
              inner := nominal_record(
                mut _state,
                member.position,
                _shared,
                shared_ids,
                [],
                false,
              )
              declared_value := kind_type(_state)
              make(
                mut _state,
                member.position,
                declared_value,
                Named { id, inner },
              )
            } else {
              declared_value_2 := kind_type(_state)
              make(
                mut _state,
                member.position,
                declared_value_2,
                Atom { id },
              )
            },
            Some(written_payload) => {
              inner := match written_payload.form {
                WrittenRecordType { fields, open } => nominal_record(
                  mut _state,
                  written_payload.position,
                  _shared,
                  shared_ids,
                  fields,
                  open,
                ),
                WrittenTupleType { elements } => {
                  if len(_shared) > 0 {
                    report(
                      mut _state,
                      member.position,
                      f"`{name}` holds no record: with shared fields every member is a record",
                    )
                  }
                  if len(elements) == 1 {
                    mut only: Option[Expression] = None
                    for element in elements {
                      only = type_node(mut _state, element).expression
                    }
                    only or {
                      declared_value_3 := kind_type(_state)
                      make(
                        mut _state,
                        member.position,
                        declared_value_3,
                        Hole { choices: [] },
                      )
                    }
                  } else {
                    type_node(mut _state, written_payload).expression
                  }
                },
                _ => type_node(mut _state, written_payload).expression,
              }
              declared_value_4 := kind_type(_state)
              make(
                mut _state,
                member.position,
                declared_value_4,
                Named { id, inner },
              )
            },
          }
          index := _state.next_node - 1
          document(mut _state, index, doc)
          index_2 := _state.next_node - 1
          comment(mut _state, index_2, comments)
          mut stored.push(node)
        } else {
          if payload is Some(_) {
            report(
              mut _state,
              member.position,
              f"`{name}` is declared twice in this module",
            )
          }
          typed := type_node(mut _state, WrittenExpression {
            position: member.position,
            annotation: None,
            form: WrittenName { name },
          })
          own_members += member_checks(
            mut _state,
            member.position,
            typed._type,
            len(_shared) > 0,
          )
          mut stored.push(typed.expression)
        }
      },
      _ => {
        typed := type_node(mut _state, member)
        own_members += member_checks(
          mut _state,
          member.position,
          typed._type,
          len(_shared) > 0,
        )
        mut stored.push(typed.expression)
      },
    }
  }
  if own_members == 0 && _state.expressions {
    report(
      mut _state,
      _position,
      "every member of this sum comes from another module: it is another name for their sum, which a type definition can't be (declare a member, or write the sum where it is used)",
    )
  }
  declared_value_5 := kind_type(_state)
  make(
    mut _state,
    _position,
    declared_value_5,
    SumType { members: stored },
  )
}

/// Checks a member that the sum does not declare; gives 1 when it is one of
/// the module's own types.
fn member_checks(
  mut _state: State,
  _position: Int,
  _declared: Type,
  _shared: Bool,
) -> Int {
  if _shared {
    report(
      mut _state,
      _position,
      "with shared fields every member is a record the sum declares",
    )
  }
  match _declared {
    TypeGeneric { .. } => {
      report(
        mut _state,
        _position,
        "a type parameter in a sum is wrapped: write a member that holds it, `Replace(T)`",
      )
      return 0
    },
    TypeNamed { key, .. } => if key.module != _state.module_scope.path {
      match _state.world.members.get(key) {
        Some(member) => if member.payload == AtomPayload {
          report(
            mut _state,
            _position,
            f"`{member.name}` is another module's atom: a sum lists that module's whole sum, never its atom alone",
          )
        },
        None => (),
      }
    },
    _ => (),
  }
  if is_own_type(_state, _declared) {
    1
  } else {
    0
  }
}

fn is_own_type(_state: State, _declared: Type) -> Bool {
  match _declared {
    TypeNamed { key, arguments } => key.module == _state.module_scope.path
      || any(arguments, argument -> is_own_type(_state, argument)),
    _ => false,
  }
}

fn settled_definition(mut _state: State, _definition: Definition) -> Definition {
  context := settle_context(mut _state)
  match settle_node(context, walk.DefinitionNode(_definition)) {
    walk.DefinitionNode(settled) => settled,
    _ => _definition,
  }
}

fn trait_definition(
  mut _state: State,
  _written: WrittenDefinition,
  _id: Id,
) -> Declared {
  key := Key { module: _state.module_scope.path, id: _id }
  mut jobs: List[BodyJob] = []
  match _written.form {
    WrittenTrait { type_parameters: written_type_parameters, supertraits, models, contracts: written_contracts, laws, methods } => {
      require_upper_camel(
        mut _state,
        _written.position,
        "a trait",
        _written.name,
      )
      mut _state.self_generic = true
      mut _state.in_trait = Some(key)
      mut _state.self_type = Some(TypeGeneric { index: 0 })
      declared_value := kind_type(_state)
      form_2 := Global { key: _state.core.type_of_types }
      self_declared := make(
        mut _state,
        _written.position,
        declared_value,
        form_2,
      )
      self_index := count_node(mut _state)
      mut _state.generics.push(
        GenericBinder {
          name: "Self",
          binder: self_index,
          bounds: [],
        },
      )
      mut stored_type_parameters: List[TypeParameter] = [TypeParameter {
        _type: self_declared,
        bounds: [],
        variance: Invariant,
        default: None,
      }]
      for parameter in type_parameters(mut _state, written_type_parameters, true) {
        mut stored_type_parameters.push(parameter)
      }
      mut with_self: List[GenericBinder] = []
      for generic in _state.generics {
        if len(with_self) == 0 {
          mut with_self.push(
            GenericBinder { ...generic, bounds: [TraitBound {
              _trait: key,
              arguments: drop(generic_arguments(len(_state.generics)), 1),
            }] },
          )
        } else {
          mut with_self.push(generic)
        }
      }
      mut _state.generics = with_self
      mut stored_supertraits: List[Expression] = []
      for supertrait in supertraits {
        match trait_use(mut _state, supertrait) {
          Some(used_trait) => mut stored_supertraits.push(used_trait.node),
          None => (),
        }
      }
      mut stored_models: List[tree.ModelDeclaration] = []
      for model in models {
        require_snake_case(
          mut _state,
          model.position,
          "ghost state",
          model.name,
        )
        model_id := draw_id(mut _state, model.name)
        mut stored_models.push(
          tree.ModelDeclaration {
            id: model_id,
            _type: type_node(mut _state, model._type).expression,
          },
        )
      }
      mut _state.self_as_it = true
      for contract in written_contracts {
        match contract.form {
          WrittenEnsures { .. } => (),
          _ => report(
            mut _state,
            contract.position,
            "a trait's own rule is an `ensures`: what every `mut` method keeps",
          ),
        }
      }
      stored_trait_contracts := contracts(
        mut _state,
        written_contracts,
        TypeGeneric { index: 0 },
        [],
      )
      mut _state.self_as_it = false
      mut stored_laws: List[Definition] = []
      for stated in laws {
        law_id := draw_id(mut _state, stated.name)
        mut stored_laws.push(
          law_interface(mut _state, stated, law_id, true, true).definition,
        )
      }
      mut stored_methods: List[Definition] = []
      mut names: List[String] = []
      for method in methods {
        if contains(names, method.name) {
          report(
            mut _state,
            method.position,
            f"the trait has two methods `{method.name}`",
          )
        }
        mut names.push(method.name)
        method_id := draw_id(mut _state, method.name)
        signature := function_interface(
          mut _state,
          method,
          method_id,
          _written.public,
          len(stored_methods),
          false,
        )
        match signature.job {
          Some(found) => mut jobs.push(found),
          None => (),
        }
        mut stored_methods.push(signature.definition)
      }
      index := count_node(mut _state)
      document(mut _state, index, _written.doc)
      comment(mut _state, index, _written.comments)
      definition := Definition { id: _id, public: _written.public, form: Trait {
        type_parameters: stored_type_parameters,
        supertraits: stored_supertraits,
        models: stored_models,
        contracts: stored_trait_contracts,
        laws: stored_laws,
        methods: stored_methods,
      } }
      Declared {
        definition: settled_definition(mut _state, definition),
        jobs,
        nodes: _state.next_node,
      }
    },
    _ => type_definition(mut _state, _written, _id),
  }
}

/// A law's interface: its parameters, what it requires and what holds. In a
/// trait it is an obligation of every impl, stated over `Self`, and its proof
/// is not built; a law of the module leaves its proof for later, as a
/// function leaves its body.
fn law_interface(
  mut _state: State,
  _written: WrittenDefinition,
  _id: Id,
  _public: Bool,
  _in_trait: Bool,
) -> Signature {
  generics_mark := len(_state.generics)
  locals_mark := len(_state.locals)
  match _written.form {
    WrittenLaw { type_parameters: written_type_parameters, parameters: written_parameters, _requires: required, _holds: held, proof } => {
      require_snake_case(
        mut _state,
        _written.position,
        "a law",
        _written.name,
      )
      stored_type_parameters := type_parameters(mut _state, written_type_parameters, false)
      stored_parameters := parameters(mut _state, written_parameters)
      returned := variable(mut _state)
      mut _state.in_contract = true
      mut _state.result = Some(returned)
      stored_required := match required {
        Some(condition) => if _state.expressions {
          expected := boolean(_state)
          Some(check(mut _state, condition, expected))
        } else {
          None
        },
        None => None,
      }
      stored_held := if _state.expressions {
        expected_2 := boolean(_state)
        check(mut _state, held, expected_2)
      } else {
        declared_value := boolean(_state)
        make(
          mut _state,
          _written.position,
          declared_value,
          Hole { choices: [] },
        )
      }
      mut _state.result = None
      mut _state.in_contract = false
      close_unknowns(mut _state, returned)
      if proof is Some(_) && _in_trait && _state.expressions {
        not_built(
          mut _state,
          _written.position,
          "the proof of a trait's law",
        )
      }
      index := count_node(mut _state)
      document(mut _state, index, _written.doc)
      comment(mut _state, index, _written.comments)
      definition := Definition { id: _id, public: _public, form: Law {
        type_parameters: stored_type_parameters,
        parameters: stored_parameters,
        _requires: stored_required,
        _holds: stored_held,
        proof: None,
      } }
      context := settle_context(mut _state)
      settled := match settle_node(context, walk.DefinitionNode(definition)) {
        walk.DefinitionNode(found) => found,
        _ => definition,
      }
      job := match proof {
        Some(steps) => if _in_trait {
          None
        } else {
          mut locals: List[LocalBinding] = []
          for binding in _state.locals {
            mut locals.push(
              LocalBinding {
                ...binding,
                _type: settle_type(context, binding._type),
                original: settle_type(context, binding.original),
              },
            )
          }
          Some(BodyJob {
            method: -1,
            body: steps,
            generics: _state.generics,
            self_generic: false,
            self_type: None,
            in_trait: None,
            locals,
            result: unit(),
            is_proof: true,
            position: _written.position,
            fixed_signature: true,
          })
        },
        None => None,
      }
      mut _state.generics = take(_state.generics, generics_mark)
      leave_scope(mut _state, locals_mark)
      Signature { definition: settled, job }
    },
    _ => {
      report(mut _state, _written.position, "a law is expected here")
      declared_value_2 := boolean(_state)
      Signature { definition: Definition { id: _id, public: _public, form: Law {
        type_parameters: [],
        parameters: [],
        _requires: None,
        _holds: make(
          mut _state,
          _written.position,
          declared_value_2,
          Hole { choices: [] },
        ),
        proof: None,
      } }, job: None }
    },
  }
}

fn impl_definition(
  mut _state: State,
  _written: WrittenDefinition,
  _id: Id,
) -> Declared {
  mut jobs: List[BodyJob] = []
  match _written.form {
    WrittenImpl { type_parameters: written_type_parameters, _trait: implemented, target, models, laws, methods } => {
      stored_type_parameters := type_parameters(mut _state, written_type_parameters, false)
      impl_generics := len(stored_type_parameters)
      used := match implemented {
        Some(written_trait) => trait_use(mut _state, written_trait),
        None => None,
      }
      typed_target := type_node(mut _state, target)
      mut _state.self_type = Some(typed_target._type)
      target_module: Option[ModulePath] = match typed_target._type {
        TypeNamed { key, .. } => key.module,
        _ => None,
      }
      here := _state.module_scope.path
      match used {
        Some(used_trait) => {
          trait_key := used_trait.key
          arguments := used_trait.arguments
          in_package := trait_key.module.package == here.package
            || match target_module {
              Some(module) => module.package == here.package,
              None => false,
            }
            || any(arguments, argument -> match argument {
              TypeNamed { key, .. } => key.module.package == here.package,
              _ => false,
            })
          if !in_package {
            report(
              mut _state,
              _written.position,
              "an impl is written in the package of its trait, of its target type or of a type among the trait's arguments",
            )
          }
          match typed_target._type {
            TypeGeneric { .. } => if trait_key.module.package != here.package {
              report(
                mut _state,
                _written.position,
                "a blanket impl is written in its trait's package",
              )
            },
            _ => (),
          }
        },
        None => if implemented is None && target_module != Some(here) {
          report(
            mut _state,
            _written.position,
            "a type's own methods are written in the type's module",
          )
        },
      }
      mut stored_models: List[tree.ModelValue] = []
      if _state.expressions {
        declared_models: List[ModelInfo] = match used {
          Some(used_trait) => match _state.world.traits.get(used_trait.key) {
            Some(trait_info) => trait_info.models,
            None => [],
          },
          None => [],
        }
        for declared_model in declared_models {
          if !any(models, model -> model.name == declared_model.name) {
            report(
              mut _state,
              _written.position,
              f"the impl gives no `ghost {declared_model.name} = …`",
            )
          }
        }
        for model in models {
          mut found := false
          for declared_model in declared_models {
            if declared_model.name == model.name && !found {
              found = true
              mut _state.self_as_it = true
              mut _state.it_type = Some(typed_target._type)
              mut _state.in_contract = true
              mut arguments: List[Type] = [typed_target._type]
              match used {
                Some(used_trait) => {
                  for argument in used_trait.arguments {
                    mut arguments.push(argument)
                  }
                },
                None => (),
              }
              value := check(
                mut _state,
                model.value,
                substitute(declared_model._type, arguments),
              )
              mut _state.self_as_it = false
              mut _state.it_type = None
              mut _state.in_contract = false
              mut stored_models.push(
                tree.ModelValue { model: declared_model.key, value },
              )
            }
          }
          if !found {
            report(
              mut _state,
              model.position,
              f"the trait declares no ghost state `{model.name}`",
            )
          }
        }
      }
      if len(laws) > 0 {
        not_built(
          mut _state,
          _written.position,
          "an impl's law proofs",
        )
      }
      mut stored_methods: List[Definition] = []
      mut names: List[String] = []
      for method in methods {
        if contains(names, method.name) {
          report(
            mut _state,
            method.position,
            f"the impl has two methods `{method.name}`",
          )
        }
        mut names.push(method.name)
        method_id := draw_id(mut _state, method.name)
        public := if implemented is Some(_) {
          true
        } else {
          method.public
        }
        signature := function_interface(
          mut _state,
          method,
          method_id,
          public,
          len(stored_methods),
          true,
        )
        match signature.job {
          Some(found) => mut jobs.push(found),
          None => (),
        }
        mut stored_methods.push(signature.definition)
      }
      if _state.expressions {
        match used {
          Some(used_trait) => check_impl(
            mut _state,
            _written.position,
            used_trait.key,
            used_trait.arguments,
            typed_target._type,
            impl_generics,
            stored_methods,
          ),
          None => (),
        }
      }
      index := count_node(mut _state)
      document(mut _state, index, _written.doc)
      comment(mut _state, index, _written.comments)
      stored_implemented := match used {
        Some(used_trait) => Some(used_trait.node),
        None => None,
      }
      definition := Definition { id: _id, public: _written.public, form: Impl {
        type_parameters: stored_type_parameters,
        _trait: stored_implemented,
        target: typed_target.expression,
        models: stored_models,
        laws: [],
        derived: None,
        methods: stored_methods,
      } }
      Declared {
        definition: settled_definition(mut _state, definition),
        jobs,
        nodes: _state.next_node,
      }
    },
    _ => type_definition(mut _state, _written, _id),
  }
}

/// Checks an impl of a trait against the trait (SPEC.md 6.6): each method
/// without a default is given, no other method is, and each signature
/// matches, parameter names included.
fn check_impl(
  mut _state: State,
  _position: Int,
  _trait_key: Key,
  _arguments: List[Type],
  _target: Type,
  _impl_generics: Int,
  _methods: List[Definition],
) {
  info := _state.world.traits.get(_trait_key) or return
  mut full: List[Type] = [_target]
  for argument in _arguments {
    mut full.push(argument)
  }
  mut index := len(full)
  if index > info.generics {
    report(
      mut _state,
      _position,
      f"`{info.name}` takes {info.generics - 1} type arguments",
    )
  }
  while index < info.generics {
    match get(info.defaults, index) {
      Some(Some(default)) => {
        value := substitute(default, full)
        mut full.push(value)
      },
      _ => {
        report(
          mut _state,
          _position,
          f"the impl gives `{info.name}` too few type arguments",
        )
        mut full.push(_target)
      },
    }
    index += 1
  }
  mut given: List[String] = []
  for method in _methods {
    name := _state.names.get(method.id) or ""
    mut given.push(name)
    mut in_trait: Option[Key] = None
    for candidate in info.methods {
      if candidate.name == name {
        in_trait = candidate.key
      }
    }
    match in_trait {
      None => report(
        mut _state,
        _position,
        f"`{info.name}` has no method `{name}`",
      ),
      Some(trait_method) => {
        own := _state.world.functions.get(
          Key { module: _state.module_scope.path, id: method.id },
        )
        wanted := _state.world.functions.get(trait_method)
        match own {
          Some(mine) => match wanted {
            Some(theirs) => {
              mut instantiation := full
              mut extra := 0
              while len(instantiation) < theirs.generics {
                mut instantiation.push(
                  TypeGeneric { index: _impl_generics + extra },
                )
                extra += 1
              }
              if len(mine.parameters) < len(theirs.parameters) {
                report(
                  mut _state,
                  _position,
                  f"`{name}` takes {len(theirs.parameters)} parameters in `{info.name}`",
                )
              }
              mut place := 0
              for parameter in theirs.parameters {
                match get(mine.parameters, place) {
                  Some(given_parameter) => {
                    mut solver := empty_solver()
                    if given_parameter.name != parameter.name {
                      report(
                        mut _state,
                        _position,
                        f"`{name}`'s parameter `{given_parameter.name}` is named `{parameter.name}` in `{info.name}`",
                      )
                    } else if given_parameter.mode != parameter.mode {
                      report(
                        mut _state,
                        _position,
                        f"`{name}`'s parameter `{parameter.name}` has another mark in `{info.name}`",
                      )
                    } else if !types.unify(
                      mut solver,
                      _state.world,
                      _state.core,
                      given_parameter._type,
                      substitute(parameter._type, instantiation),
                    ) {
                      message := f"`{name}`'s parameter `{parameter.name}` is a `{show(_state, substitute(parameter._type, instantiation))}` in `{info.name}`, and a `{show(_state, given_parameter._type)}` here"
                      report(
                        mut _state,
                        _position,
                        message,
                      )
                    }
                  },
                  None => (),
                }
                place += 1
              }
              for added in drop(mine.parameters, len(theirs.parameters)) {
                if !added.has_default {
                  report(
                    mut _state,
                    _position,
                    f"`{name}`'s parameter `{added.name}` is not in `{info.name}`: it needs a default",
                  )
                }
              }
              mut solver := empty_solver()
              if !types.unify(
                mut solver,
                _state.world,
                _state.core,
                mine.result,
                substitute(theirs.result, instantiation),
              ) {
                message_2 := f"`{name}` gives a `{show(_state, substitute(theirs.result, instantiation))}` in `{info.name}`, and a `{show(_state, mine.result)}` here"
                report(
                  mut _state,
                  _position,
                  message_2,
                )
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
    if !contains(given, candidate.name) {
      has_default := match _state.world.functions.get(candidate.key) {
        Some(found) => found.has_body,
        None => false,
      }
      if !has_default {
        report(
          mut _state,
          _position,
          f"the impl gives no `{candidate.name}`, which `{info.name}` has no default for",
        )
      }
    }
  }
}

/// Whether a value of a type crosses to C (SPEC.md 11.1): machine integers,
/// floats, `Bool`, a `distinct` type (a handle), an `Option` of one, a
/// `String` as a parameter, `()` and a `Result` as a result, and a record
/// whose fields all cross.
fn crosses(_state: State, _declared: Type, _is_result: Bool) -> Bool {
  match types.head(_state.solver, _state.world, _declared) {
    TypeNamed { key, arguments } => {
      if integer_type(_state.core, key) is Some(_)
        || contains(_state.core.floats, key)
        || key == _state.core.bool {
        return true
      }
      if key == _state.core.string {
        return !_is_result
      }
      if key == _state.core.option {
        return all(
          arguments,
          argument -> crosses(_state, argument, _is_result),
        )
      }
      if key == _state.core.result {
        return _is_result
          && crosses(_state, get(arguments, 0) or _declared, true)
      }
      match _state.world.types.get(key) {
        Some(info) => match info.shape {
          DistinctShape { .. } => true,
          RecordShape { fields } => all(
            fields,
            field -> crosses(_state, field._type, false),
          ),
          _ => false,
        },
        None => false,
      }
    },
    TypeTuple { elements } => _is_result && len(elements) == 0,
    TypeRecord { fields, open } => !open
      && all(fields, field -> crosses(_state, field._type, false)),
    _ => false,
  }
}

/// A test, elaborated whole: None for any other definition.
pub fn whole(
  mut _state: State,
  _written: WrittenDefinition,
  _id: Id,
) -> Option[Definition] {
  begin_definition(mut _state, _id)
  match _written.form {
    WrittenTest { parameters: written_parameters, body } => {
      require_snake_case(
        mut _state,
        _written.position,
        "a test",
        _written.name,
      )
      stored_parameters := parameters(mut _state, written_parameters)
      index := count_node(mut _state)
      document(mut _state, index, _written.doc)
      comment(mut _state, index, _written.comments)
      mut _state.result = Some(unit())
      mut _state.in_test = true
      stored_body := check(mut _state, body, unit())
      settled_definition(mut _state, Definition {
        id: _id,
        public: _written.public,
        form: Test { parameters: stored_parameters, body: stored_body },
      })
    },
    _ => None,
  }
}

/// The definition with each function body elaborated, in the order of the
/// functions that have them: the bodies' nodes are numbered after the
/// interface's.
pub fn bodies(mut _state: State, _declared: Declared) -> Definition {
  begin_definition(mut _state, _declared.definition.id)
  mut _state.next_node = _declared.nodes
  mut definition := _declared.definition
  for job in _declared.jobs {
    mut _state.generics = job.generics
    mut _state.self_generic = job.self_generic
    mut _state.self_type = job.self_type
    mut _state.in_trait = job.in_trait
    mut _state.locals = job.locals
    mut _state.result = Some(job.result)
    mut _state.lambda_depth = 0
    mut _state.loops = 0
    mut _state.used_capabilities = []
    mut _state.used_fields = []
    mut _state.in_contract = job.is_proof
    body := if job.is_proof {
      infer(mut _state, job.body, unit()).expression
    } else {
      check(mut _state, job.body, job.result)
    }
    is_hole := match job.body.form {
      WrittenBlock { statements, result } => len(statements) == 0
        && match result {
          Some(value) => value.form is (WrittenHole { .. }),
          None => false,
        },
      _ => false,
    }
    if !job.fixed_signature && !is_hole {
      for binding in job.locals {
        if binding.capability
          && !contains(_state.used_capabilities, binding.binder) {
          match binding._type {
            TypeRecord { fields, .. } => {
              for field in fields {
                if !contains(
                  _state.used_fields,
                  f"{binding.binder}.{field.name}",
                ) {
                  report(
                    mut _state,
                    job.position,
                    f"the capability `{binding.name}.{field.name}` is passed and never used: take it out of the record",
                  )
                }
              }
            },
            _ => report(
              mut _state,
              job.position,
              f"the capability `{binding.name}` is passed and never used: remove the parameter",
            ),
          }
        }
      }
    }
    context := settle_context(mut _state)
    settled := match settle_node(context, walk.ExpressionNode(body)) {
      walk.ExpressionNode(found) => found,
      _ => body,
    }
    definition = with_body(definition, job.method, settled)
  }
  definition
}

fn with_body(
  _definition: Definition,
  _method: Int,
  _body: Expression,
) -> Definition {
  form := match _definition.form {
    Function { type_parameters, parameters, result, contracts: stored_contracts, .. } => Function {
      type_parameters,
      parameters,
      result,
      contracts: stored_contracts,
      body: _body,
    },
    Law { type_parameters, parameters, _requires: required, _holds: held, .. } => Law { type_parameters, parameters, _requires: required, _holds: held, proof: _body },
    Trait { type_parameters, supertraits, models, contracts: stored_contracts, laws, methods } => Trait {
      type_parameters,
      supertraits,
      models,
      contracts: stored_contracts,
      laws,
      methods: with_method_body(methods, _method, _body),
    },
    Impl { type_parameters, _trait: implemented, target, models, laws, derived, methods } => Impl {
      type_parameters,
      _trait: implemented,
      target,
      models,
      laws,
      derived,
      methods: with_method_body(methods, _method, _body),
    },
    other => other,
  }
  Definition { id: _definition.id, public: _definition.public, form }
}

fn with_method_body(
  _methods: List[Definition],
  _method: Int,
  _body: Expression,
) -> List[Definition] {
  mut changed: List[Definition] = []
  mut place := 0
  for candidate in _methods {
    if place == _method {
      mut changed.push(with_body(candidate, -1, _body))
    } else {
      mut changed.push(candidate)
    }
    place += 1
  }
  changed
}
