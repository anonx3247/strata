//! The printer: a stored module written back as text under a reader's settings (SPEC.md section 2.10).

use tree

use tree.{
  Module,
  Key,
  Id,
  Import,
  WholeModule,
  Names,
  ImportedDefinition,
  ImportedModule,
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
  TypeApplication,
  SumType,
  TupleType,
  Refinement,
  Block,
  TypeParameter,
  Contract,
  Requires,
  Ensures,
  Decreases,
  C,
  Rust,
  Python,
  TypeScript,
}

use program.{Package, PackageModule}

use walk.{DefinitionNode, ParameterNode, TypeParameterNode, ContractNode, size}

use layout.{
  Document,
  Words,
  Sequence,
  Nested,
  Forced,
  Blank,
  AtMargin,
  listed,
  braced_lines,
  joined,
  render,
  flat_width,
}

use print_scope.{
  module_site,
  keeping,
  with_self,
  Site,
  Settings,
  closed_type,
  with_returns,
  module_scope,
  definition_scope,
  with_results,
  name_of_id,
  name_of_key,
  path_text,
  is_core_global,
  local_name,
  binder_name,
  docs_of,
  comments_of,
  span,
  bodies_of,
  body_starts,
  expression_size,
}

use sugar_readers.{Placed, placed, placed_in_order}

use print_expressions.{
  Place,
  anywhere,
  before_block,
  expression,
  operand,
  type_document,
  type_form,
  type_operand,
  block_form,
  proof_form,
  comment_lines,
  marked_line,
  PlacedParameter,
  placed_parameters,
  parameter_index,
  mode_mark,
  declares_members,
}

/// Where a definition stands.
type Container =
  | AtTopLevel
  | InTrait
  | InTraitImpl
  | InOwnImpl

/// A stored module as text.
pub fn print_module(
  _module: PackageModule,
  _program: List[Package],
  _settings: Settings,
) -> String {
  site := module_scope(_module, _program, _settings)
  first := module_text(site)
  unused := unwritten_imports(site, first)
  if len(unused) == 0 {
    first
  } else {
    module_text(keeping(site, unused))
  }
}

/// A stored module as text, at the site of a module of the same packages
/// under the same settings.
pub fn print_module_beside(_site: Site, _module: PackageModule) -> String {
  site := module_site(_site, _module)
  first := module_text(site)
  unused := unwritten_imports(site, first)
  if len(unused) == 0 {
    first
  } else {
    module_text(keeping(site, unused))
  }
}

/// A module's text at a site.
fn module_text(_site: Site) -> String {
  module := _site.module
  settings := _site.settings
  mut parts: List[Document] = []
  for line in module.module.doc {
    parts += [Words(marked_line("//!", line)), Forced]
  }
  if len(module.module.doc) > 0
    && (len(module.module.imports) > 0
      || len(module.module.definitions) > 0) {
    mut parts.push(Blank)
  }
  for imported in module.module.imports {
    parts += [import_form(_site, imported), Forced]
  }
  if len(module.module.imports) > 0
    && len(module.module.definitions) > 0 {
    mut parts.push(Blank)
  }
  mut written := 0
  for definition in module.module.definitions {
    if !is_shown_as_derive(module.module, definition) {
      if written > 0 {
        mut parts.push(Blank)
      }
      mut parts.push(top_level_form(_site, definition))
      mut parts.push(Forced)
      written += 1
    }
  }
  text := render(Sequence(parts), settings.width, settings.indentation)
  if text == "" {
    ""
  } else {
    text + "\n"
  }
}

/// An import: `use a.b`, `use a.b as c`, `use a.b.x`, `use a.b.{x, y as z}`,
/// the names one per line when they don't fit on one.
fn import_form(_site: Site, _imported: Import) -> Document {
  match _imported {
    WholeModule { module, alias } => match alias {
      Some(name) => Words("use " + path_text(_site, module) + " as " + name),
      None => Words("use " + path_text(_site, module)),
    },
    Names { module, names } => {
      mut items: List[Document] = []
      mut plain := len(names) == 1
      for entry in names {
        (written_name, given_alias) := match entry {
          ImportedDefinition { key, alias } => (name_of_key(_site, key), alias),
          ImportedModule { name: below, alias } => (below, alias),
        }
        match given_alias {
          Some(alias) => {
            plain = false
            mut items.push(Words(written_name + " as " + alias))
          },
          None => mut items.push(Words(written_name)),
        }
      }
      if plain {
        Sequence([Words("use " + path_text(_site, module) + "."), Sequence(items)])
      } else {
        Sequence([Words("use " + path_text(_site, module) + "."), listed("{", items, "}")])
      }
    },
  }
}

/// Whether a definition is an impl a `derive` gave for a type of the
/// module: it is written as the `derive … for` line above that type.
fn is_shown_as_derive(_module: Module, _definition: Definition) -> Bool {
  match _definition.form {
    Impl { derived, target, _trait: implemented, .. } => derived != None
      && implemented != None
      && target_definition(_module, target) != None,
    _ => false,
  }
}

/// The id of the type definition of the module an impl's target names.
fn target_definition(_module: Module, _target: Expression) -> Option[Id] {
  key := match _target.form {
    Global { key } => key,
    TypeApplication { generic, .. } => match generic.form {
      Global { key } => key,
      _ => return None,
    },
    _ => return None,
  }
  for definition in _module.definitions {
    match definition.form {
      TypeDefinition { .. } => if definition.id == key.id {
        return definition.id
      },
      _ => (),
    }
  }
  None
}

/// A top-level definition, its nodes numbered from 0.
fn top_level_form(_site: Site, _definition: Definition) -> Document {
  inner := definition_scope(_site, _definition)
  definition_form(
    inner,
    _definition,
    0,
    0,
    body_starts(_definition),
    AtTopLevel,
  )
}

/// A definition: its docs and comments, then its form. `start` is the
/// index of its first interface node, `ordinal` the number of its first
/// body among those of the top-level definition, which start at `starts`.
fn definition_form(
  _site: Site,
  _definition: Definition,
  _start: Int,
  _ordinal: Int,
  _starts: List[Int],
  _container: Container,
) -> Document {
  index := _start + span(DefinitionNode(_definition)) - 1
  mut parts: List[Document] = []
  for doc in docs_of(_site, index) {
    parts += [Words(marked_line("///", doc)), Forced]
  }
  parts += comment_lines(comments_of(_site, index))
  shown_public := _definition.public
    && match _container {
      AtTopLevel => true,
      InOwnImpl => true,
      _ => false,
    }
  visibility := if shown_public {
    "pub "
  } else {
    ""
  }
  name := name_of_id(_site, _definition.id)
  match _definition.form {
    Function { type_parameters, parameters, result, contracts, body } => {
      mut next := _start
      generics := type_parameters_form(_site, type_parameters, next, 0)
      for type_parameter in type_parameters {
        next += size(TypeParameterNode(type_parameter))
      }
      listed_parameters := placed_parameters(parameters, next)
      for parameter in parameters {
        next += size(ParameterNode(parameter))
      }
      result_part := placed(result, next)
      names := result_names(_site, result_part)
      next += expression_size(result)
      parts += [
        Words(visibility + "fn " + name),
        generics,
        parameters_form(_site, listed_parameters),
        result_form(_site, result_part, names),
        contracts_form(with_results(_site, names), contracts, next),
      ]
      match body {
        Some(written) => {
          returns := closed_type(result)
          parts += [Words(" "), block_form(
            with_returns(_site, returns),
            placed(written, body_start(_starts, _ordinal)),
            Place {
              ...anywhere(),
              argument: match result.form {
                tree.FunctionType { .. } => true,
                _ => false,
              },
              expected: returns,
            },
            true,
          )]
        },
        None => (),
      }
    },
    Extern { language, _blocking: blocking_, _pure: is_pure, parameters, result, contracts } => {
      mut text := visibility
        + "extern "
        + match language {
          C => "c",
          Rust => "rust",
          Python => "python",
          TypeScript => "ts",
        }
      if blocking_ {
        text += " blocking"
      }
      if is_pure {
        text += " pure"
      }
      listed_parameters := placed_parameters(parameters, _start)
      mut next := _start
      for parameter in parameters {
        next += size(ParameterNode(parameter))
      }
      result_part := placed(result, next)
      parts += [
        Words(text + " fn " + name),
        parameters_form(_site, listed_parameters),
        result_form(_site, result_part, []),
        contracts_form(
          _site,
          contracts,
          next + expression_size(result),
        ),
      ]
    },
    TypeDefinition { is_distinct, type_parameters, value } => {
      derives := derived_for(_site, _definition.id)
      mut text := visibility
      if len(derives) > 0 && !_site.settings.core {
        parts += [
          Words(
            visibility + "derive " + join(derives, ", ") + " for",
          ),
          Forced,
        ]
        text = ""
      }
      if is_distinct {
        text += "distinct "
      }
      mut next := _start
      for type_parameter in type_parameters {
        next += size(TypeParameterNode(type_parameter))
      }
      parts += [
        Words(text + "type " + name),
        type_parameters_form(_site, type_parameters, _start, 0),
        Words(" ="),
      ]
      value_part := placed(value, next)
      declared := match value.form {
        SumType { members } => declares_members(members),
        _ => false,
      }
      if declared {
        mut parts.push(
          type_form(
            _site,
            value_part,
            Place { ...anywhere(), in_type: true },
            true,
          ),
        )
      } else {
        parts += [Words(" "), type_form(
          _site,
          value_part,
          Place { ...anywhere(), in_type: true },
          true,
        )]
      }
    },
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      mut next := _start
      for type_parameter in type_parameters {
        next += size(TypeParameterNode(type_parameter))
      }
      parts += [
        Words(visibility + "trait " + name),
        type_parameters_form(_site, type_parameters, _start, 1),
      ]
      if len(supertraits) > 0 {
        mut parts.push(Words(": "))
        mut parts.push(
          joined(placed_in_order(supertraits, next).map(
            bound -> type_operand(
              _site,
              bound,
              Place { ...before_block(anywhere()), in_type: true },
              0,
            ),
          ), " + "),
        )
      }
      for bound in supertraits {
        next += expression_size(bound)
      }
      mut lines: List[Document] = []
      for model_declaration in models {
        mut lines.push(
          Sequence([Words(
            "ghost " + name_of_id(_site, model_declaration.id) + ": ",
          ), type_document(
            _site,
            placed(model_declaration._type, next),
            anywhere(),
          )]),
        )
        next += expression_size(model_declaration._type)
      }
      for contract in contracts {
        mut lines.push(contract_form(with_self(_site), contract, next))
        next += size(ContractNode(contract))
      }
      mut body_ordinal := _ordinal
      for stated in laws {
        mut lines.push(
          definition_form(
            _site,
            stated,
            next,
            body_ordinal,
            _starts,
            InTrait,
          ),
        )
        next += span(DefinitionNode(stated))
        body_ordinal += len(bodies_of(stated))
      }
      for method in methods {
        mut lines.push(
          definition_form(
            _site,
            method,
            next,
            body_ordinal,
            _starts,
            InTrait,
          ),
        )
        next += span(DefinitionNode(method))
        body_ordinal += len(bodies_of(method))
      }
      parts += [Words(" "), braced_lines(lines)]
    },
    Impl { type_parameters, _trait: implemented, target, models, laws, methods, .. } => {
      mut next := _start
      for type_parameter in type_parameters {
        next += size(TypeParameterNode(type_parameter))
      }
      parts += [
        Words("impl"),
        type_parameters_form(_site, type_parameters, _start, 0),
        Words(" "),
      ]
      head := Place { ...before_block(anywhere()), in_type: true }
      match implemented {
        Some(implemented_trait) => {
          parts += [type_operand(
            _site,
            placed(implemented_trait, next),
            head,
            0,
          ), Words(" for ")]
          next += expression_size(implemented_trait)
        },
        None => (),
      }
      mut parts.push(type_operand(_site, placed(target, next), head, 4))
      next += expression_size(target)
      mut lines: List[Document] = []
      for model_value in models {
        mut lines.push(
          Sequence([Words(
            "ghost " + name_of_key(_site, model_value.model) + " = ",
          ), expression(
            with_self(_site),
            placed(model_value.value, next),
            anywhere(),
          )]),
        )
        next += expression_size(model_value.value)
      }
      mut body_ordinal := _ordinal
      for law_proof in laws {
        match law_proof.proof {
          Some(given) => {
            mut lines.push(
              Sequence([Words(
                "law "
                  + name_of_key(_site, law_proof._law)
                  + " by ",
              ), proof_form(
                _site,
                placed(given, body_start(_starts, body_ordinal)),
                anywhere(),
              )]),
            )
            body_ordinal += 1
          },
          None => (),
        }
      }
      inner := if implemented == None {
        InOwnImpl
      } else {
        InTraitImpl
      }
      for method in methods {
        mut lines.push(
          definition_form(
            _site,
            method,
            next,
            body_ordinal,
            _starts,
            inner,
          ),
        )
        next += span(DefinitionNode(method))
        body_ordinal += len(bodies_of(method))
      }
      if len(lines) > 0 {
        parts += [Words(" "), braced_lines(lines)]
      }
    },
    Test { parameters, body } => {
      mut parts_of_head: List[Document] = [Words("test " + name)]
      if len(parameters) > 0 {
        mut parts_of_head.push(
          parameters_form(
            _site,
            placed_parameters(parameters, _start),
          ),
        )
      }
      parts += parts_of_head
      parts += [Words(" "), block_form(
        _site,
        placed(body, body_start(_starts, _ordinal)),
        anywhere(),
        true,
      )]
    },
    Conflict { ours, theirs } => {
      parts += [
        AtMargin("<<<<<<< ours"),
        Forced,
        definition_form(
          _site,
          ours,
          _start,
          _ordinal,
          _starts,
          _container,
        ),
        AtMargin("======="),
        Forced,
        definition_form(
          _site,
          theirs,
          _start + span(DefinitionNode(ours)),
          _ordinal + len(bodies_of(ours)),
          _starts,
          _container,
        ),
        AtMargin(">>>>>>> theirs"),
      ]
    },
    Constant { _type: declared, value } => {
      parts += [
        Words(visibility + "let " + name + ": "),
        type_document(_site, placed(declared, _start), anywhere()),
        Words(" = "),
        expression(
          _site,
          placed(value, _start + expression_size(declared)),
          Place { ...anywhere(), untyped: true },
        ),
      ]
    },
    Law { type_parameters, parameters, _requires: required, _holds: held, proof } => {
      mut next := _start
      for type_parameter in type_parameters {
        next += size(TypeParameterNode(type_parameter))
      }
      listed_parameters := placed_parameters(parameters, next)
      for parameter in parameters {
        next += size(ParameterNode(parameter))
      }
      mut clauses: List[Document] = []
      match required {
        Some(condition) => {
          clauses += [Forced, Words("requires "), operand(
            _site,
            placed(condition, next),
            Place { ...anywhere(), chained: false },
            17,
          )]
          next += expression_size(condition)
        },
        None => (),
      }
      held_part := placed(held, next)
      clauses += [Forced, Words("holds "), match held.form {
        Block { .. } => block_form(_site, held_part, anywhere(), true),
        _ => operand(
          _site,
          held_part,
          Place { ...anywhere(), chained: false },
          17,
        ),
      }]
      match proof {
        Some(given) => {
          clauses += [Forced, Words("by "), proof_form(
            _site,
            placed(given, body_start(_starts, _ordinal)),
            anywhere(),
          )]
        },
        None => (),
      }
      parts += [
        Words(visibility + "law " + name),
        type_parameters_form(_site, type_parameters, _start, 0),
        parameters_form(_site, listed_parameters),
        Nested(Sequence(clauses)),
      ]
    },
  }
  Sequence(parts)
}

/// `[T: A + B = D, N: s64]`; the first `skipped` are not written (a
/// trait's `Self`).
fn type_parameters_form(
  _site: Site,
  _type_parameters: List[TypeParameter],
  _start: Int,
  _skipped: Int,
) -> Document {
  mut items: List[Document] = []
  mut next := _start
  mut position := 0
  for type_parameter in _type_parameters {
    index := next + size(TypeParameterNode(type_parameter)) - 1
    if position >= _skipped {
      mut parts: List[Document] = [Words(binder_name(_site, index))]
      mut bounds: List[Document] = []
      if !is_core_global(_site, type_parameter._type, "Type") {
        mut bounds.push(
          type_operand(
            _site,
            placed(type_parameter._type, next),
            Place { ...anywhere(), in_type: true },
            0,
          ),
        )
      }
      bounds += placed_in_order(
        type_parameter.bounds,
        next + expression_size(type_parameter._type),
      ).map(
        bound -> type_operand(
          _site,
          bound,
          Place { ...anywhere(), in_type: true },
          0,
        ),
      )
      if len(bounds) > 0 {
        parts += [Words(": "), joined(bounds, " + ")]
      }
      match type_parameter.default {
        Some(default) => {
          mut default_start := next + expression_size(type_parameter._type)
          for bound in type_parameter.bounds {
            default_start += expression_size(bound)
          }
          parts += [Words(" = "), type_document(
            _site,
            placed(default, default_start),
            anywhere(),
          )]
        },
        None => (),
      }
      mut items.push(Sequence(parts))
    }
    next += size(TypeParameterNode(type_parameter))
    position += 1
  }
  if len(items) == 0 {
    Words("")
  } else {
    listed("[", items, "]")
  }
}

/// The names of a function's results, when its result is a tuple type whose
/// elements are all named.
fn result_names(_site: Site, _result: Placed) -> List[String] {
  match _result.written.form {
    TupleType { elements } => {
      if len(elements) < 2 {
        return []
      }
      mut names: List[String] = []
      mut next := _result.start
      for element in elements {
        next += expression_size(element)
        match local_name(_site, next - 1) {
          Some(name) => mut names.push(name),
          None => return [],
        }
      }
      names
    },
    _ => [],
  }
}

/// A definition's parameters between parentheses: grouped where they share
/// a type, `self` with no type, one per line when any has a doc or a
/// comment, the comment at the end of its line.
fn parameters_form(_site: Site, _parameters: List[PlacedParameter]) -> Document {
  mut items: List[Document] = []
  mut lined := false
  mut names: List[String] = []
  mut trailing: List[Document] = []
  mut index := 0
  for item in _parameters {
    mut names.push(parameter_name(_site, item))
    grouped_with_next := match get(_parameters, index + 1) {
      Some(following) => joins_group(_site, item, following),
      None => false,
    }
    if !grouped_with_next {
      own_index := parameter_index(item)
      mut parts: List[Document] = []
      for doc in docs_of(_site, own_index) {
        parts += [Words(marked_line("///", doc)), Forced]
        lined = true
      }
      name := join(names, ", ")
      is_self := name == "self"
      plain_self := is_self
        && match item.parameter._type.form {
          Refinement { .. } => false,
          _ => true,
        }
      if plain_self {
        mut parts.push(Words(mode_mark(item.parameter.mode) + "self"))
      } else {
        parts += [
          Words(mode_mark(item.parameter.mode) + name + ": "),
          type_document(
            _site,
            placed(item.parameter._type, item.start),
            anywhere(),
          ),
        ]
      }
      match item.parameter.default {
        Some(default) => {
          parts += [Words(" = "), expression(_site, placed(
            default,
            item.start + expression_size(item.parameter._type),
          ), anywhere())]
        },
        None => (),
      }
      comments := comments_of(_site, own_index)
      if len(comments) > 0 {
        lined = true
      }
      match get(comments, 0) {
        Some(only) => if len(comments) == 1 {
          mut items.push(Sequence(parts))
          mut trailing.push(Words(", " + marked_line("//", only)))
        } else {
          mut items.push(Sequence(comment_lines(comments) + parts))
          mut trailing.push(Words(","))
        },
        None => {
          mut items.push(Sequence(parts))
          mut trailing.push(Words(","))
        },
      }
      names = []
    }
    index += 1
  }
  if lined {
    mut lines: List[Document] = []
    mut position := 0
    for item in items {
      lines += [Forced, item, get(trailing, position) or Words(",")]
      position += 1
    }
    Sequence(
      [Words("("), Nested(Sequence(lines)), Forced, Words(")")],
    )
  } else {
    listed("(", items, ")")
  }
}

/// A parameter's name.
fn parameter_name(_site: Site, _item: PlacedParameter) -> String {
  match _item.parameter.id {
    Some(id) => name_of_id(_site, id),
    None => binder_name(_site, parameter_index(_item)),
  }
}

/// Whether a parameter is written with the one before it, `a, b: T`: the
/// same mode and type, no default, no doc and no comment on either.
fn joins_group(
  _site: Site,
  _earlier: PlacedParameter,
  _later: PlacedParameter,
) -> Bool {
  !_site.settings.core
    && _earlier.parameter.mode == _later.parameter.mode
    && _earlier.parameter._type == _later.parameter._type
    && _earlier.parameter.default == None
    && _later.parameter.default == None
    && len(docs_of(_site, parameter_index(_earlier))) == 0
    && len(comments_of(_site, parameter_index(_earlier))) == 0
    && len(docs_of(_site, parameter_index(_later))) == 0
    && len(comments_of(_site, parameter_index(_later))) == 0
    && parameter_name(_site, _earlier) != "self"
}

/// ` -> type`, nothing for `()`, ` -> (a: A, b: B)` for named results.
fn result_form(_site: Site, _result: Placed, _names: List[String]) -> Document {
  head := before_block(anywhere())
  match _result.written.form {
    TupleType { elements } => {
      if len(elements) == 0 {
        return Words("")
      }
      if len(_names) == len(elements) && !_site.settings.core {
        mut items: List[Document] = []
        mut index := 0
        for element in placed_in_order(elements, _result.start) {
          mut items.push(
            Sequence([
              Words((get(_names, index) or "") + ": "),
              type_document(_site, element, anywhere()),
            ]),
          )
          index += 1
        }
        return Sequence(
          [Words(" -> "), on_one_line(listed("(", items, ")"))],
        )
      }
    },
    _ => (),
  }
  Sequence(
    [Words(" -> "), on_one_line(type_document(_site, _result, head))],
  )
}

/// A document as words on one line when it can stand on one of at most 60
/// columns, so that what stands before it breaks first.
fn on_one_line(_document: Document) -> Document {
  match flat_width(_document) {
    Some(needed) => if needed <= 60 {
      Words(render(_document, 1000000, 2))
    } else {
      _document
    },
    None => _document,
  }
}

/// A function's contracts, each on a line of its own after the signature.
fn contracts_form(
  _site: Site,
  _contracts: List[Contract],
  _start: Int,
) -> Document {
  mut lines: List[Document] = []
  mut next := _start
  for contract in _contracts {
    lines += [Forced, contract_form(_site, contract, next)]
    next += size(ContractNode(contract))
  }
  Nested(Sequence(lines))
}

/// One contract: `requires e`, `ensures e`, `decreases a, b`, after
/// `assumed` when it is.
fn contract_form(_site: Site, _contract: Contract, _start: Int) -> Document {
  head := before_block(Place { ...anywhere(), chained: false })
  prefix := if _contract._assumed {
    "assumed "
  } else {
    ""
  }
  match _contract.form {
    Requires { condition } => Sequence([
      Words(prefix + "requires "),
      operand(_site, placed(condition, _start), head, 17),
    ]),
    Ensures { condition } => Sequence([
      Words(prefix + "ensures "),
      operand(_site, placed(condition, _start), head, 17),
    ]),
    Decreases { measures } => Sequence([
      Words(prefix + "decreases "),
      joined(placed_in_order(measures, _start).map(
        measure -> operand(_site, measure, head, 17),
      ), ", "),
    ]),
  }
}

/// The index of the first node of a definition's body number `ordinal`.
fn body_start(_starts: List[Int], _ordinal: Int) -> Int {
  get(_starts, _ordinal) or 0
}

/// The traits derived for a type definition, in the order of their impls.
fn derived_for(_site: Site, _id: Id) -> List[String] {
  mut traits: List[String] = []
  for definition in _site.module.module.definitions {
    match definition.form {
      Impl { derived, target, _trait: implemented, .. } => if derived != None
        && target_definition(_site.module.module, target) == Some(_id) {
        match implemented {
          Some(implemented_trait) => mut traits.push(
            render(type_document(
              _site,
              placed(implemented_trait, 0),
              anywhere(),
            ), 1000000, 2),
          ),
          None => (),
        }
      },
      _ => (),
    }
  }
  traits
}

/// The imported names a module's text never writes after its imports. A
/// type, a constructor or a function's name left out may be the one use of
/// an import, and an import used nowhere is refused (SPEC.md section 5.2).
fn unwritten_imports(_site: Site, _text: String) -> List[Key] {
  mut unused: List[Key] = []
  mut body := ""
  mut in_import := false
  for line in split(_text, "\n") {
    if starts_with(line, "use ") {
      in_import = ends_with(line, "{")
    } else if in_import {
      in_import = line != "}"
    } else {
      body += code_of(line) + "\n"
    }
  }
  for imported in _site.module.module.imports {
    match imported {
      Names { names, .. } => {
        for entry in names {
          match entry {
            ImportedDefinition { key, alias } => {
              name := alias or name_of_key(_site, key)
              if !has_word(body, name) {
                mut unused.push(key)
              }
            },
            ImportedModule { .. } => (),
          }
        }
      },
      WholeModule { .. } => (),
    }
  }
  unused
}

/// A line's code: nothing for a comment line, and no string's text.
fn code_of(_line: String) -> String {
  mut start := 0
  while start < byte_len(_line) && Int(byte_at(_line, start)) == 32 {
    start += 1
  }
  if start + 1 < byte_len(_line)
    && Int(byte_at(_line, start)) == 47
    && Int(byte_at(_line, start + 1)) == 47 {
    return ""
  }
  mut code := ""
  mut index := 0
  mut from := 0
  mut in_string := false
  while index < byte_len(_line) {
    byte := Int(byte_at(_line, index))
    if in_string && byte == 92 {
      index += 1
    } else if byte == 34 {
      if in_string {
        from = index
      } else {
        code += slice(_line, from, index)
      }
      in_string = !in_string
    }
    index += 1
  }
  if !in_string {
    code += slice(_line, from, byte_len(_line))
  }
  code
}

/// Whether a text holds a word: the name with no letter, digit or `_`
/// against it.
fn has_word(_text: String, _word: String) -> Bool {
  parts := split(_text, _word)
  mut index := 0
  for part in parts {
    if index + 1 < len(parts) {
      following := get(parts, index + 1) or ""
      before_ok := byte_len(part) == 0
        || !is_word_byte(Int(byte_at(part, byte_len(part) - 1)))
      after_ok := byte_len(following) == 0
        || !is_word_byte(Int(byte_at(following, 0)))
      if before_ok && after_ok {
        return true
      }
    }
    index += 1
  }
  false
}

fn is_word_byte(_byte: Int) -> Bool {
  _byte >= 48 && _byte <= 57
    || _byte >= 65 && _byte <= 90
    || _byte >= 97 && _byte <= 122
    || _byte == 95
}

/// One definition of a module as text.
pub fn print_definition(
  _module: PackageModule,
  _program: List[Package],
  _settings: Settings,
  _definition: Definition,
) -> String {
  site := module_scope(_module, _program, _settings)
  render(
    top_level_form(site, _definition),
    _settings.width,
    _settings.indentation,
  )
}
