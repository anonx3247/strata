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
  module: PackageModule,
  program: List[Package],
  settings: Settings,
) -> String {
  site := module_scope(module, program, settings)
  first := module_text(site)
  unused := unwritten_imports(site, text: first)
  if unused.len() == 0 {
    first
  } else {
    module_text(keeping(site, kept: unused))
  }
}

/// A stored module as text, at the site of a module of the same packages
/// under the same settings.
pub fn print_module_beside(site: Site, module: PackageModule) -> String {
  site_ := module_site(site, module)
  first := module_text(site_)
  unused := unwritten_imports(site: site_, text: first)
  if unused.len() == 0 {
    first
  } else {
    module_text(keeping(site: site_, kept: unused))
  }
}

/// A module's text at a site.
fn module_text(_site: Site) -> String {
  module := _site.module
  settings := _site.settings
  mut parts: List[Document] = []
  for line in module.module.doc {
    parts += [Words(marked_line(marker: "//!", text: line)), Forced]
  }
  if module.module.doc.len() > 0
    && (module.module.imports.len() > 0
      || module.module.definitions.len() > 0) {
    mut parts.push(Blank)
  }
  for imported in module.module.imports {
    parts += [import_form(site: _site, imported), Forced]
  }
  if module.module.imports.len() > 0 && module.module.definitions.len() > 0 {
    mut parts.push(Blank)
  }
  mut written := 0
  for definition in module.module.definitions {
    if !is_shown_as_derive(module: module.module, definition) {
      if written > 0 {
        mut parts.push(Blank)
      }
      mut parts.push(top_level_form(site: _site, definition))
      mut parts.push(Forced)
      written += 1
    }
  }
  text := render(
    document: Sequence(parts),
    width: settings.width,
    indentation: settings.indentation,
  )
  if text == "" {
    ""
  } else {
    text + "\n"
  }
}

/// An import: `use a.b`, `use a.b as c`, `use a.b.x`, `use a.b.{x, y as z}`,
/// the names one per line when they don't fit on one.
fn import_form(site: Site, imported: Import) -> Document {
  match imported {
    WholeModule { module, alias } => match alias {
      Some(name) => Words(
        "use " + path_text(site, path: module) + " as " + name,
      ),
      None => Words("use " + path_text(site, path: module)),
    },
    Names { module, names } => {
      mut items: List[Document] = []
      mut plain := names.len() == 1
      for entry in names {
        (written_name, given_alias) := match entry {
          ImportedDefinition { key, alias } => (name_of_key(site, key), alias),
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
        Sequence(
          [Words("use " + path_text(site, path: module) + "."), Sequence(items)],
        )
      } else {
        Sequence(
          [
            Words("use " + path_text(site, path: module) + "."),
            listed(opening: "{", items, closing: "}"),
          ],
        )
      }
    },
  }
}

/// Whether a definition is an impl a `derive` gave for a type of the
/// module: it is written as the `derive … for` line above that type.
fn is_shown_as_derive(module: Module, definition: Definition) -> Bool {
  match definition.form {
    Impl { derived, target, trait_: implemented, .. } => derived != None
      && implemented != None
      && target_definition(module, target) != None,
    _ => false,
  }
}

/// The id of the type definition of the module an impl's target names.
fn target_definition(module: Module, target: Expression) -> Option[Id] {
  key := match target.form {
    Global { key } => key,
    TypeApplication { generic, .. } => match generic.form {
      Global { key } => key,
      _ => return None,
    },
    _ => return None,
  }
  for definition in module.definitions {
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
fn top_level_form(site: Site, definition: Definition) -> Document {
  inner := definition_scope(site, definition)
  definition_form(
    site: inner,
    definition,
    start: 0,
    ordinal: 0,
    starts: body_starts(definition),
    container: AtTopLevel,
  )
}

/// A definition: its docs and comments, then its form. `start` is the
/// index of its first interface node, `ordinal` the number of its first
/// body among those of the top-level definition, which start at `starts`.
fn definition_form(
  site: Site,
  definition: Definition,
  start, ordinal: Int,
  starts: List[Int],
  container: Container,
) -> Document {
  index := start + span(DefinitionNode(definition)) - 1
  mut parts: List[Document] = []
  for doc in docs_of(site, index) {
    parts += [Words(marked_line(marker: "///", text: doc)), Forced]
  }
  parts += comment_lines(comments_of(site, index))
  shown_public := definition.public
    && match container {
      AtTopLevel => true,
      InOwnImpl => true,
      _ => false,
    }
  visibility := if shown_public {
    "pub "
  } else {
    ""
  }
  name := name_of_id(site, id: definition.id)
  match definition.form {
    Function { type_parameters, parameters, result, contracts, body } => {
      mut next := start
      generics := type_parameters_form(
        site,
        type_parameters,
        start: next,
        skipped: 0,
      )
      for type_parameter in type_parameters {
        next += size(TypeParameterNode(type_parameter))
      }
      listed_parameters := placed_parameters(parameters, start: next)
      for parameter in parameters {
        next += size(ParameterNode(parameter))
      }
      result_part := placed(written: result, start: next)
      names := result_names(site, result: result_part)
      next += expression_size(result)
      parts += [
        Words(visibility + "fn " + name),
        generics,
        parameters_form(site, parameters: listed_parameters),
        result_form(site, result: result_part, names),
        contracts_form(
          site: with_results(site, results: names),
          contracts,
          start: next,
        ),
      ]
      match body {
        Some(written) => {
          returns := closed_type(result)
          parts += [
            Words(" "),
            block_form(
              site: with_returns(site, returns),
              part: placed(written, start: body_start(starts, ordinal)),
              place: Place {
                ...anywhere(),
                argument: match result.form {
                  tree.FunctionType { .. } => true,
                  _ => false,
                },
                expected: returns,
              },
              lined: true,
            ),
          ]
        },
        None => (),
      }
    },
    Extern { language, blocking_, pure_: is_pure, parameters, result, contracts } => {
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
      listed_parameters := placed_parameters(parameters, start)
      mut next := start
      for parameter in parameters {
        next += size(ParameterNode(parameter))
      }
      result_part := placed(written: result, start: next)
      parts += [
        Words(text + " fn " + name),
        parameters_form(site, parameters: listed_parameters),
        result_form(site, result: result_part, names: []),
        contracts_form(site, contracts, start: next + expression_size(result)),
      ]
    },
    TypeDefinition { distinct_: is_distinct, type_parameters, value } => {
      derives := derived_for(site, id: definition.id)
      mut text := visibility
      if derives.len() > 0 && !site.settings.core {
        parts += [
          Words(
            visibility
              + "derive "
              + join(parts: derives, separator: ", ")
              + " for",
          ),
          Forced,
        ]
        text = ""
      }
      if is_distinct {
        text += "distinct "
      }
      mut next := start
      for type_parameter in type_parameters {
        next += size(TypeParameterNode(type_parameter))
      }
      parts += [
        Words(text + "type " + name),
        type_parameters_form(site, type_parameters, start, skipped: 0),
        Words(" ="),
      ]
      value_part := placed(written: value, start: next)
      declared := match value.form {
        SumType { members } => declares_members(members),
        _ => false,
      }
      if declared {
        mut parts.push(
          type_form(
            site,
            part: value_part,
            place: Place { ...anywhere(), in_type: true },
            value: true,
          ),
        )
      } else {
        parts += [
          Words(" "),
          type_form(
            site,
            part: value_part,
            place: Place { ...anywhere(), in_type: true },
            value: true,
          ),
        ]
      }
    },
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      mut next := start
      for type_parameter in type_parameters {
        next += size(TypeParameterNode(type_parameter))
      }
      parts += [
        Words(visibility + "trait " + name),
        type_parameters_form(site, type_parameters, start, skipped: 1),
      ]
      if supertraits.len() > 0 {
        mut parts.push(Words(": "))
        mut parts.push(
          joined(
            items: [type_operand(
              site,
              part: bound,
              place: Place { ...before_block(anywhere()), in_type: true },
              limit: 0,
            ) for bound in placed_in_order(items: supertraits, start: next)],
            separator: " + ",
          ),
        )
      }
      for bound in supertraits {
        next += expression_size(bound)
      }
      mut lines: List[Document] = []
      for model_declaration in models {
        mut lines.push(
          Sequence(
            [
              Words(
                "ghost " + name_of_id(site, id: model_declaration.id) + ": ",
              ),
              type_document(
                site,
                part: placed(written: model_declaration.type_, start: next),
                place: anywhere(),
              ),
            ],
          ),
        )
        next += expression_size(model_declaration.type_)
      }
      for contract in contracts {
        mut lines.push(
          contract_form(site: with_self(site), contract, start: next),
        )
        next += size(ContractNode(contract))
      }
      mut body_ordinal := ordinal
      for stated in laws {
        mut lines.push(
          definition_form(
            site,
            definition: stated,
            start: next,
            ordinal: body_ordinal,
            starts,
            container: InTrait,
          ),
        )
        next += span(DefinitionNode(stated))
        body_ordinal += bodies_of(stated).len()
      }
      for method in methods {
        mut lines.push(
          definition_form(
            site,
            definition: method,
            start: next,
            ordinal: body_ordinal,
            starts,
            container: InTrait,
          ),
        )
        next += span(DefinitionNode(method))
        body_ordinal += bodies_of(method).len()
      }
      parts += [Words(" "), braced_lines(lines)]
    },
    Impl { type_parameters, trait_: implemented, target, models, laws, methods, .. } => {
      mut next := start
      for type_parameter in type_parameters {
        next += size(TypeParameterNode(type_parameter))
      }
      parts += [
        Words("impl"),
        type_parameters_form(site, type_parameters, start, skipped: 0),
        Words(" "),
      ]
      head := Place { ...before_block(anywhere()), in_type: true }
      match implemented {
        Some(implemented_trait) => {
          parts += [
            type_operand(
              site,
              part: placed(written: implemented_trait, start: next),
              place: head,
              limit: 0,
            ),
            Words(" for "),
          ]
          next += expression_size(implemented_trait)
        },
        None => (),
      }
      mut parts.push(
        type_operand(
          site,
          part: placed(written: target, start: next),
          place: head,
          limit: 4,
        ),
      )
      next += expression_size(target)
      mut lines: List[Document] = []
      for model_value in models {
        mut lines.push(
          Sequence(
            [
              Words(
                "ghost " + name_of_key(site, key: model_value.model) + " = ",
              ),
              expression(
                site: with_self(site),
                part: placed(written: model_value.value, start: next),
                place: anywhere(),
              ),
            ],
          ),
        )
        next += expression_size(model_value.value)
      }
      mut body_ordinal := ordinal
      for law_proof in laws {
        match law_proof.proof {
          Some(given) => {
            mut lines.push(
              Sequence(
                [
                  Words(
                    "law " + name_of_key(site, key: law_proof.law_) + " by ",
                  ),
                  proof_form(
                    site,
                    part: placed(
                      written: given,
                      start: body_start(starts, ordinal: body_ordinal),
                    ),
                    place: anywhere(),
                  ),
                ],
              ),
            )
            body_ordinal += 1
          },
          None => (),
        }
      }
      inner: Container = if implemented == None {
        InOwnImpl
      } else {
        InTraitImpl
      }
      for method in methods {
        mut lines.push(
          definition_form(
            site,
            definition: method,
            start: next,
            ordinal: body_ordinal,
            starts,
            container: inner,
          ),
        )
        next += span(DefinitionNode(method))
        body_ordinal += bodies_of(method).len()
      }
      if lines.len() > 0 {
        parts += [Words(" "), braced_lines(lines)]
      }
    },
    Test { parameters, body } => {
      mut parts_of_head: List[Document] = [Words("test " + name)]
      if parameters.len() > 0 {
        mut parts_of_head.push(
          parameters_form(
            site,
            parameters: placed_parameters(parameters, start),
          ),
        )
      }
      parts += parts_of_head
      parts += [
        Words(" "),
        block_form(
          site,
          part: placed(written: body, start: body_start(starts, ordinal)),
          place: anywhere(),
          lined: true,
        ),
      ]
    },
    Conflict { ours, theirs } => {
      parts += [
        AtMargin("<<<<<<< ours"),
        Forced,
        definition_form(
          site,
          definition: ours,
          start,
          ordinal,
          starts,
          container,
        ),
        AtMargin("======="),
        Forced,
        definition_form(
          site,
          definition: theirs,
          start: start + span(DefinitionNode(ours)),
          ordinal: ordinal + bodies_of(ours).len(),
          starts,
          container,
        ),
        AtMargin(">>>>>>> theirs"),
      ]
    },
    Constant { type_: declared, value } => {
      parts += [
        Words(visibility + "let " + name + ": "),
        type_document(
          site,
          part: placed(written: declared, start),
          place: anywhere(),
        ),
        Words(" = "),
        expression(
          site,
          part: placed(
            written: value,
            start: start + expression_size(declared),
          ),
          place: Place { ...anywhere(), untyped: true },
        ),
      ]
    },
    Law { type_parameters, parameters, requires_: required, holds_: held, proof } => {
      mut next := start
      for type_parameter in type_parameters {
        next += size(TypeParameterNode(type_parameter))
      }
      listed_parameters := placed_parameters(parameters, start: next)
      for parameter in parameters {
        next += size(ParameterNode(parameter))
      }
      mut clauses: List[Document] = []
      match required {
        Some(condition) => {
          clauses += [
            Forced,
            Words("requires "),
            operand(
              site,
              part: placed(written: condition, start: next),
              place: Place { ...anywhere(), chained: false },
              limit: 17,
            ),
          ]
          next += expression_size(condition)
        },
        None => (),
      }
      held_part := placed(written: held, start: next)
      clauses += [
        Forced,
        Words("holds "),
        match held.form {
          Block { .. } => block_form(
            site,
            part: held_part,
            place: anywhere(),
            lined: true,
          ),
          _ => operand(
            site,
            part: held_part,
            place: Place { ...anywhere(), chained: false },
            limit: 17,
          ),
        },
      ]
      match proof {
        Some(given) => {
          clauses += [
            Forced,
            Words("by "),
            proof_form(
              site,
              part: placed(written: given, start: body_start(starts, ordinal)),
              place: anywhere(),
            ),
          ]
        },
        None => (),
      }
      parts += [
        Words(visibility + "law " + name),
        type_parameters_form(site, type_parameters, start, skipped: 0),
        parameters_form(site, parameters: listed_parameters),
        Nested(Sequence(clauses)),
      ]
    },
  }
  Sequence(parts)
}

/// `[T: A + B = D, N: s64]`; the first `skipped` are not written (a
/// trait's `Self`).
fn type_parameters_form(
  site: Site,
  type_parameters: List[TypeParameter],
  start, skipped: Int,
) -> Document {
  mut items: List[Document] = []
  mut next := start
  mut position := 0
  for type_parameter in type_parameters {
    index := next + size(TypeParameterNode(type_parameter)) - 1
    if position >= skipped {
      mut parts: List[Document] = [Words(binder_name(site, index))]
      mut bounds: List[Document] = []
      if !is_core_global(site, written: type_parameter.type_, name: "Type") {
        mut bounds.push(
          type_operand(
            site,
            part: placed(written: type_parameter.type_, start: next),
            place: Place { ...anywhere(), in_type: true },
            limit: 0,
          ),
        )
      }
      bounds += [type_operand(
        site,
        part: bound,
        place: Place { ...anywhere(), in_type: true },
        limit: 0,
      ) for bound in placed_in_order(
        items: type_parameter.bounds,
        start: next + expression_size(type_parameter.type_),
      )]
      if bounds.len() > 0 {
        parts += [Words(": "), joined(items: bounds, separator: " + ")]
      }
      match type_parameter.default {
        Some(default) => {
          mut default_start := next + expression_size(type_parameter.type_)
          for bound in type_parameter.bounds {
            default_start += expression_size(bound)
          }
          parts += [
            Words(" = "),
            type_document(
              site,
              part: placed(written: default, start: default_start),
              place: anywhere(),
            ),
          ]
        },
        None => (),
      }
      mut items.push(Sequence(parts))
    }
    next += size(TypeParameterNode(type_parameter))
    position += 1
  }
  if items.len() == 0 {
    Words("")
  } else {
    listed(opening: "[", items, closing: "]")
  }
}

/// The names of a function's results, when its result is a tuple type whose
/// elements are all named.
fn result_names(site: Site, result: Placed) -> List[String] {
  match result.written.form {
    TupleType { elements } => {
      if elements.len() < 2 {
        return []
      }
      mut names: List[String] = []
      mut next := result.start
      for element in elements {
        next += expression_size(element)
        match local_name(site, index: next - 1) {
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
fn parameters_form(site: Site, parameters: List[PlacedParameter]) -> Document {
  mut items: List[Document] = []
  mut lined := false
  mut names: List[String] = []
  mut trailing: List[Document] = []
  mut index := 0
  for item in parameters {
    mut names.push(parameter_name(site, item))
    grouped_with_next := match parameters.get(index + 1) {
      Some(following) => joins_group(site, earlier: item, later: following),
      None => false,
    }
    if !grouped_with_next {
      own_index := parameter_index(item)
      mut parts: List[Document] = []
      for doc in docs_of(site, index: own_index) {
        parts += [Words(marked_line(marker: "///", text: doc)), Forced]
        lined = true
      }
      name := join(parts: names, separator: ", ")
      is_self := name == "self"
      plain_self := is_self
        && match item.parameter.type_.form {
          Refinement { .. } => false,
          _ => true,
        }
      if plain_self {
        mut parts.push(Words(mode_mark(item.parameter.mode) + "self"))
      } else {
        parts += [
          Words(mode_mark(item.parameter.mode) + name + ": "),
          type_document(
            site,
            part: placed(written: item.parameter.type_, start: item.start),
            place: anywhere(),
          ),
        ]
      }
      match item.parameter.default {
        Some(default) => {
          parts += [
            Words(" = "),
            expression(
              site,
              part: placed(
                written: default,
                start: item.start + expression_size(item.parameter.type_),
              ),
              place: anywhere(),
            ),
          ]
        },
        None => (),
      }
      comments := comments_of(site, index: own_index)
      if comments.len() > 0 {
        lined = true
      }
      match comments.get(0) {
        Some(only) => if comments.len() == 1 {
          mut items.push(Sequence(parts))
          mut trailing.push(Words(", " + marked_line(marker: "//", text: only)))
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
      lines += [Forced, item, trailing.get(position) or Words(",")]
      position += 1
    }
    Sequence([Words("("), Nested(Sequence(lines)), Forced, Words(")")])
  } else {
    listed(opening: "(", items, closing: ")")
  }
}

/// A parameter's name.
fn parameter_name(site: Site, item: PlacedParameter) -> String {
  match item.parameter.id {
    Some(id) => name_of_id(site, id),
    None => binder_name(site, index: parameter_index(item)),
  }
}

/// Whether a parameter is written with the one before it, `a, b: T`: the
/// same mode and type, no default, no doc and no comment on either.
fn joins_group(site: Site, earlier, later: PlacedParameter) -> Bool {
  !site.settings.core
    && earlier.parameter.mode == later.parameter.mode
    && earlier.parameter.type_ == later.parameter.type_
    && earlier.parameter.default == None
    && later.parameter.default == None
    && docs_of(site, index: parameter_index(earlier)).len() == 0
    && comments_of(site, index: parameter_index(earlier)).len() == 0
    && docs_of(site, index: parameter_index(later)).len() == 0
    && comments_of(site, index: parameter_index(later)).len() == 0
    && parameter_name(site, item: earlier) != "self"
}

/// ` -> type`, nothing for `()`, ` -> (a: A, b: B)` for named results.
fn result_form(site: Site, result: Placed, names: List[String]) -> Document {
  head := before_block(anywhere())
  match result.written.form {
    TupleType { elements } => {
      if elements.len() == 0 {
        return Words("")
      }
      if names.len() == elements.len() && !site.settings.core {
        mut items: List[Document] = []
        mut index := 0
        for element in placed_in_order(items: elements, start: result.start) {
          mut items.push(
            Sequence(
              [
                Words((names.get(index) or "") + ": "),
                type_document(site, part: element, place: anywhere()),
              ],
            ),
          )
          index += 1
        }
        return Sequence(
          [
            Words(" -> "),
            on_one_line(listed(opening: "(", items, closing: ")")),
          ],
        )
      }
    },
    _ => (),
  }
  Sequence(
    [Words(" -> "), on_one_line(type_document(site, part: result, place: head))],
  )
}

/// A document as words on one line when it can stand on one of at most 60
/// columns, so that what stands before it breaks first.
fn on_one_line(_document: Document) -> Document {
  match flat_width(_document) {
    Some(needed) => if needed <= 60 {
      Words(render(document: _document, width: 1000000, indentation: 2))
    } else {
      _document
    },
    None => _document,
  }
}

/// A function's contracts, each on a line of its own after the signature.
fn contracts_form(
  site: Site,
  contracts: List[Contract],
  start: Int,
) -> Document {
  mut lines: List[Document] = []
  mut next := start
  for contract in contracts {
    lines += [Forced, contract_form(site, contract, start: next)]
    next += size(ContractNode(contract))
  }
  Nested(Sequence(lines))
}

/// One contract: `requires e`, `ensures e`, `decreases a, b`, after
/// `assumed` when it is.
fn contract_form(site: Site, contract: Contract, start: Int) -> Document {
  head := before_block(Place { ...anywhere(), chained: false })
  prefix := if contract.assumed_ {
    "assumed "
  } else {
    ""
  }
  match contract.form {
    Requires { condition } => Sequence(
      [
        Words(prefix + "requires "),
        operand(
          site,
          part: placed(written: condition, start),
          place: head,
          limit: 17,
        ),
      ],
    ),
    Ensures { condition } => Sequence(
      [
        Words(prefix + "ensures "),
        operand(
          site,
          part: placed(written: condition, start),
          place: head,
          limit: 17,
        ),
      ],
    ),
    Decreases { measures } => Sequence(
      [
        Words(prefix + "decreases "),
        joined(
          items: [operand(
            site,
            part: measure,
            place: head,
            limit: 17,
          ) for measure in placed_in_order(items: measures, start)],
          separator: ", ",
        ),
      ],
    ),
  }
}

/// The index of the first node of a definition's body number `ordinal`.
fn body_start(starts: List[Int], ordinal: Int) -> Int {
  starts.get(ordinal) or 0
}

/// The traits derived for a type definition, in the order of their impls.
fn derived_for(site: Site, id: Id) -> List[String] {
  mut traits: List[String] = []
  for definition in site.module.module.definitions {
    match definition.form {
      Impl { derived, target, trait_: implemented, .. } => if derived != None
        && target_definition(module: site.module.module, target) == Some(id) {
        match implemented {
          Some(implemented_trait) => mut traits.push(
            render(
              document: type_document(
                site,
                part: placed(written: implemented_trait, start: 0),
                place: anywhere(),
              ),
              width: 1000000,
              indentation: 2,
            ),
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
fn unwritten_imports(site: Site, text: String) -> List[Key] {
  mut unused: List[Key] = []
  mut body := ""
  mut in_import := false
  for line in text.split("\n") {
    if line.starts_with("use ") {
      in_import = line.ends_with("{")
    } else if in_import {
      in_import = line != "}"
    } else {
      body += code_of(line) + "\n"
    }
  }
  for imported in site.module.module.imports {
    match imported {
      Names { names, .. } => {
        for entry in names {
          match entry {
            ImportedDefinition { key, alias } => {
              name := alias or name_of_key(site, key)
              if !has_word(text: body, word: name) {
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
  while start < _line.byte_len() && Int(_line.byte_at(start)) == 32 {
    start += 1
  }
  if start + 1 < _line.byte_len()
    && Int(_line.byte_at(start)) == 47
    && Int(_line.byte_at(start + 1)) == 47 {
    return ""
  }
  mut code := ""
  mut index := 0
  mut from := 0
  mut in_string := false
  while index < _line.byte_len() {
    byte := Int(_line.byte_at(index))
    if in_string && byte == 92 {
      index += 1
    } else if byte == 34 {
      if in_string {
        from = index
      } else {
        code += _line.slice(from, to: index)
      }
      in_string = !in_string
    }
    index += 1
  }
  if !in_string {
    code += _line.slice(from, to: _line.byte_len())
  }
  code
}

/// Whether a text holds a word: the name with no letter, digit or `_`
/// against it.
fn has_word(text, word: String) -> Bool {
  parts := text.split(word)
  mut index := 0
  for part in parts {
    if index + 1 < parts.len() {
      following := parts.get(index + 1) or ""
      before_ok := part.byte_len() == 0
        || !is_word_byte(Int(part.byte_at(part.byte_len() - 1)))
      after_ok := following.byte_len() == 0
        || !is_word_byte(Int(following.byte_at(0)))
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
  module: PackageModule,
  program: List[Package],
  settings: Settings,
  definition: Definition,
) -> String {
  site := module_scope(module, program, settings)
  render(
    document: top_level_form(site, definition),
    width: settings.width,
    indentation: settings.indentation,
  )
}
