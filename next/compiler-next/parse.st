//! The parser: SPEC.md section 2. It reads a module's tokens into the written tree, with every sugar already its core form.

use parse_cursor.{
  Parser,
  start,
  peek,
  here,
  advance,
  at_punctuation,
  punctuation_ahead,
  punctuation_at,
  at_keyword,
  keyword_ahead,
  identifier_ahead,
  at_identifier,
  at_newline,
  at_end,
  skip_newlines,
  unexpected,
  pass_punctuation,
  pass_keyword,
  expect_identifier,
  accept_punctuation,
  accept_keyword,
  matching_close,
  comments_above,
  comments_within,
  leave_comments,
  documentation,
  enter,
  enter_head,
}
use parse_expressions.{parse_expression_here, parse_head, parse_comparison}
use parse_expressions.{literal_of, is_number}
use parse_expressions.{parse_block, parse_proof}
use parse_expressions.{
  parse_type,
  parse_named_type,
  parse_type_value,
  parse_type_parameters,
  parse_parameters,
}
use sugar.{
  expression,
  negated,
  unit_type,
  refined,
  refine_parameter,
  refine_element,
  requires_home,
  ensures_home,
  StaysContract,
  RefinesParameter,
  RefinesResult,
  RefinesResultElement,
  SaysNothing,
}
use token.{Token, ModuleDocToken, FormatStringToken}
use tree.{ForeignLanguage, C, Rust, Python, TypeScript}
use written.{
  ParseError,
  WrittenModule,
  WrittenImport,
  WrittenImportedName,
  WrittenDefinition,
  WrittenDefinitionForm,
  WrittenExpression,
  WrittenAnd,
  WrittenComptime,
  WrittenTupleType,
  WrittenParameter,
  WrittenFunction,
  WrittenExtern,
  WrittenTypeDefinition,
  WrittenTrait,
  WrittenImpl,
  WrittenTest,
  WrittenConstant,
  WrittenLaw,
  WrittenTypeParameter,
  WrittenContract,
  WrittenRequires,
  WrittenEnsures,
  WrittenDecreases,
  WrittenModelDeclaration,
  WrittenModelValue,
  WrittenLawProof,
}

/// A definition's name and form.
type Named = { name: String, form: WrittenDefinitionForm }

/// What a function's signature holds while its contracts are read: a
/// contract about one value moves into that value's type.
type Signature = {
  parameters: List[WrittenParameter],
  result: WrittenExpression,
  result_names: List[String],
  contracts: List[WrittenContract],
}

/// One part of a contract's condition, and the names it mentions.
type Part = { condition: WrittenExpression, mentions: List[String] }

/// The module a token list writes, or its first error.
pub fn parse_module(_tokens: List[Token]) -> Result[WrittenModule, ParseError] {
  mut p := start(_tokens)
  mut doc: List[String] = []
  loop {
    skip_newlines(mut p)
    match peek(p).kind {
      ModuleDocToken(text) => {
        mut doc.push(text)
        advance(mut p)
      },
      _ => {
        break
      },
    }
  }
  mut imports: List[WrittenImport] = []
  loop {
    skip_newlines(mut p)
    if !at_keyword(p, text: "use") {
      break
    }
    mut imports.push(parse_import(mut p)!)
    end_of_line(p, what: "the end of the import")!
  }
  mut definitions: List[WrittenDefinition] = []
  mut last: Option[WrittenDefinition] = None
  loop {
    skip_newlines(mut p)
    if at_end(p) {
      break
    }
    match last {
      Some(earlier) => mut definitions.push(earlier),
      None => (),
    }
    last = Some(parse_definition(mut p)!)
    end_of_line(p, what: "the end of the definition")!
  }
  left := comments_above(mut p)
  match last {
    Some(final) => mut definitions.push(
      WrittenDefinition { ...final, comments: final.comments + left },
    ),
    None => if left.len() > 0 {
      return ParseError {
        position: here(p),
        message: "expected a definition for the comment to belong to, found the end of the text",
      }
    },
  }
  WrittenModule { doc, imports, definitions }
}

/// `use a.b`, `use a.b as c`, `use a.b.{x, y as z}`.
fn parse_import(mut _p: Parser) -> Result[WrittenImport, ParseError] {
  position := here(_p)
  pass_keyword(p: mut _p, text_: "use")!
  mut path := [expect_identifier(p: mut _p, what: "a module's name")!]
  mut names: Option[List[WrittenImportedName]] = None
  while accept_punctuation(p: mut _p, text: ".") {
    if at_punctuation(p: _p, text: "{") {
      advance(mut _p)
      mut imported: List[WrittenImportedName] = []
      while !at_punctuation(p: _p, text: "}") {
        at := here(_p)
        given := expect_identifier(p: mut _p, what: "a name to import")!
        mut alias: Option[String] = None
        if accept_keyword(p: mut _p, text: "as") {
          alias = Some(expect_identifier(p: mut _p, what: "a name")!)
        }
        mut imported.push(
          WrittenImportedName { position: at, name: given, alias },
        )
        if !accept_punctuation(p: mut _p, text: ",") {
          break
        }
      }
      pass_punctuation(p: mut _p, text_: "}")!
      names = Some(imported)
      break
    }
    mut path.push(expect_identifier(p: mut _p, what: "a module's name")!)
  }
  mut alias: Option[String] = None
  if names is None && accept_keyword(p: mut _p, text: "as") {
    alias = Some(expect_identifier(p: mut _p, what: "a name")!)
  }
  WrittenImport { position, path, alias, names }
}

/// Checks that a line break or the end of the text stands here.
fn end_of_line(p: Parser, what: String) -> Result[(), ParseError] {
  if at_newline(p) || at_end(p) {
    ()
  } else {
    unexpected(p, expected: what)
  }
}

/// A definition, with its doc, its comments, `pub` and its derives.
fn parse_definition(mut _p: Parser) -> Result[WrittenDefinition, ParseError] {
  above := comments_above(mut _p)
  doc := documentation(mut _p)
  position := here(_p)
  mut public := accept_keyword(p: mut _p, text: "pub")
  mut derives: List[WrittenExpression] = []
  if accept_keyword(p: mut _p, text: "derive") {
    mut derives.push(parse_named_type(mut _p)!)
    while accept_punctuation(p: mut _p, text: ",") {
      mut derives.push(parse_named_type(mut _p)!)
    }
    pass_keyword(p: mut _p, text_: "for")!
    skip_newlines(mut _p)
    if !public {
      public = accept_keyword(p: mut _p, text: "pub")
    }
  }
  named := parse_definition_form(mut _p)!
  comments := above + comments_within(mut _p)
  WrittenDefinition {
    position,
    name: named.name,
    public,
    doc,
    comments,
    derives,
    form: named.form,
  }
}

/// The definition the keyword at the current token starts.
fn parse_definition_form(mut _p: Parser) -> Result[Named, ParseError] {
  if at_keyword(p: _p, text: "fn") {
    parse_function(p: mut _p, in_trait: false, with_body: true)
  } else if at_keyword(p: _p, text: "type")
    || at_keyword(p: _p, text: "distinct") {
    is_distinct := accept_keyword(p: mut _p, text: "distinct")
    pass_keyword(p: mut _p, text_: "type")!
    given := expect_identifier(p: mut _p, what: "a type's name")!
    type_parameters := parse_type_parameters(mut _p)!
    pass_punctuation(p: mut _p, text_: "=")!
    value := parse_type_value(mut _p)!
    Named {
      name: given,
      form: WrittenTypeDefinition {
        distinct_: is_distinct,
        type_parameters,
        value,
      },
    }
  } else if at_keyword(p: _p, text: "trait") {
    parse_trait(mut _p)
  } else if at_keyword(p: _p, text: "impl") {
    parse_impl(mut _p)
  } else if at_keyword(p: _p, text: "test") {
    advance(mut _p)
    given := expect_identifier(p: mut _p, what: "a test's name")!
    mut parameters: List[WrittenParameter] = []
    if at_punctuation(p: _p, text: "(") {
      parameters = parse_parameters(mut _p)!
    }
    body := parse_block(mut _p)!
    Named { name: given, form: WrittenTest { parameters, body } }
  } else if at_keyword(p: _p, text: "extern") {
    parse_extern(mut _p)
  } else if at_keyword(p: _p, text: "law") || at_keyword(p: _p, text: "lemma") {
    parse_law(mut _p)
  } else if at_keyword(p: _p, text: "let") {
    parse_constant(mut _p)
  } else {
    unexpected(
      p: _p,
      expected: "a definition (`fn`, `type`, `trait`, `impl`, `test`, `extern`, `law` or `let`)",
    )
  }
}

/// `fn name[T](parameters) -> result contracts { body }`. A trait's method
/// may have no body.
fn parse_function(
  mut p: Parser,
  in_trait, with_body: Bool,
) -> Result[Named, ParseError] {
  pass_keyword(mut p, text_: "fn")!
  given := expect_identifier(mut p, what: "a function's name")!
  type_parameters := parse_type_parameters(mut p)!
  parameters := parse_parameters(mut p)!
  (result, result_names) := parse_result(mut p)!
  mut signature := Signature { parameters, result, result_names, contracts: [] }
  parse_contracts(mut p, mut signature, in_trait)!
  mut body: Option[WrittenExpression] = None
  if at_punctuation(p, text: "{") || with_body {
    body = Some(parse_block(mut p)!)
  }
  Named {
    name: given,
    form: WrittenFunction {
      type_parameters,
      parameters: signature.parameters,
      result: signature.result,
      result_names: signature.result_names,
      contracts: signature.contracts,
      body,
    },
  }
}

/// What follows a signature's parameters: `-> type`, or named results
/// `-> (a: A, b: B)`, a tuple type with its elements' names. With no `->`
/// the result is `()`.
fn parse_result(
  mut _p: Parser,
) -> Result[(WrittenExpression, List[String]), ParseError] {
  position := here(_p)
  if !accept_punctuation(p: mut _p, text: "->") {
    return Ok((unit_type(position), []))
  }
  was := enter_head(mut _p)
  named := at_punctuation(p: _p, text: "(")
    && identifier_ahead(p: _p, offset: 1)
    && punctuation_ahead(p: _p, offset: 2, text: ":")
    && !punctuation_at(
      p: _p,
      at: matching_close(p: _p, open: _p.at) + 1,
      text: "->",
    )
  if !named {
    result := parse_type(mut _p)!
    mut _p.head = was
    return Ok((result, []))
  }
  at := here(_p)
  advance(mut _p)
  mut _p.head = false
  mut names: List[String] = []
  mut elements: List[WrittenExpression] = []
  while !at_punctuation(p: _p, text: ")") {
    mut names.push(expect_identifier(p: mut _p, what: "a result's name")!)
    pass_punctuation(p: mut _p, text_: ":")!
    mut elements.push(parse_type(mut _p)!)
    if !accept_punctuation(p: mut _p, text: ",") {
      break
    }
  }
  pass_punctuation(p: mut _p, text_: ")")!
  mut _p.head = was
  if names.len() < 2 {
    return ParseError {
      position: at,
      message: "expected two or more named results, found one: a single result has no name",
    }
  }
  (expression(position: at, form: WrittenTupleType { elements }), names)
}

/// The contracts after a signature: `requires`, `ensures` and `decreases`,
/// each with `assumed` before it or not.
fn parse_contracts(
  mut p: Parser,
  mut signature: Signature,
  in_trait: Bool,
) -> Result[(), ParseError] {
  loop {
    if at_newline(p) && keyword_ahead(p, offset: 1, text: "assumed") {
      advance(mut p)
    }
    position := here(p)
    starts := at_keyword(p, text: "requires")
      || at_keyword(p, text: "ensures")
      || at_keyword(p, text: "decreases")
    if !starts && !at_keyword(p, text: "assumed") {
      break
    }
    assumed_ := accept_keyword(mut p, text: "assumed")
    if accept_keyword(mut p, text: "requires") {
      parse_condition(
        mut p,
        mut signature,
        position,
        assumed_,
        is_requires: true,
        in_trait,
      )!
    } else if accept_keyword(mut p, text: "ensures") {
      parse_condition(
        mut p,
        mut signature,
        position,
        assumed_,
        is_requires: false,
        in_trait,
      )!
    } else if accept_keyword(mut p, text: "decreases") {
      mut measures := [parse_head(mut p)!]
      while accept_punctuation(mut p, text: ",") {
        mut measures.push(parse_head(mut p)!)
      }
      mut signature.contracts.push(
        WrittenContract {
          position,
          assumed_,
          form: WrittenDecreases { measures },
        },
      )
    } else {
      return unexpected(p, expected: "`requires` or `ensures` after `assumed`")
    }
  }
  ()
}

/// The condition of a `requires` or an `ensures`, split at its top-level
/// `&&`: each part about one value becomes that value's refinement, and the
/// parts left stay one contract.
fn parse_condition(
  mut p: Parser,
  mut signature: Signature,
  position: Int,
  assumed_, is_requires, in_trait: Bool,
) -> Result[(), ParseError] {
  whole := assumed_ || !splits(p)!
  mut kept: Option[WrittenExpression] = None
  loop {
    before := p
    at := here(p)
    part := parse_part(mut p, whole, renamed: None)!
    mut home := if is_requires {
      requires_home(
        mentions: part.mentions,
        parameters: signature.parameters,
        in_trait,
      )
    } else {
      ensures_home(
        mentions: part.mentions,
        parameters: signature.parameters,
        result_names: signature.result_names,
      )
    }
    if assumed_ && home != SaysNothing {
      home = StaysContract
    }
    match home {
      SaysNothing => return ParseError {
        position: at,
        message: "expected a condition on a parameter or on the result: this one mentions neither, so it says nothing about a call",
      },
      StaysContract => {
        kept = match kept {
          Some(earlier) => Some(
            expression(
              position: earlier.position,
              form: WrittenAnd { left: earlier, right: part.condition },
            ),
          ),
          None => Some(part.condition),
        }
      },
      RefinesParameter(index) => match signature.parameters.get(index) {
        Some(parameter) => {
          p = before
          again := parse_part(mut p, whole, renamed: parameter.name)!
          mut signature.parameters = with_parameter(
            parameters: signature.parameters,
            index,
            changed: refine_parameter(parameter, predicate: again.condition),
          )
        },
        None => (),
      },
      RefinesResult => {
        mut signature.result = refined(
          base: signature.result,
          predicate: part.condition,
        )
      },
      RefinesResultElement(index) => match signature.result_names.get(index) {
        Some(element) => {
          p = before
          again := parse_part(mut p, whole, renamed: element)!
          mut signature.result = refine_element(
            result: signature.result,
            index,
            predicate: again.condition,
          )
        },
        None => (),
      },
    }
    if whole || !accept_punctuation(mut p, text: "&&") {
      break
    }
  }
  match kept {
    Some(condition) => {
      form := if is_requires {
        WrittenRequires { condition }
      } else {
        WrittenEnsures { condition }
      }
      mut signature.contracts.push(WrittenContract { position, assumed_, form })
    },
    None => (),
  }
  ()
}

/// Whether the condition at the current token is comparisons joined by `&&`
/// and nothing looser.
fn splits(_p: Parser) -> Result[Bool, ParseError] {
  mut ahead := _p
  mut ahead.head = true
  _ := parse_comparison(mut ahead)!
  while accept_punctuation(p: mut ahead, text: "&&") {
    _ := parse_comparison(mut ahead)!
  }
  !(at_punctuation(p: ahead, text: "||")
    || at_punctuation(p: ahead, text: "==>")
    || at_punctuation(p: ahead, text: "<=>"))
}

/// A part of a condition, in a head: the whole expression, or one operand
/// of its top-level `&&`. The name `renamed` is read as `it`.
fn parse_part(
  mut p: Parser,
  whole: Bool,
  renamed: Option[String],
) -> Result[Part, ParseError] {
  was := enter_head(mut p)
  mut p.tracking = true
  mut p.mentions = []
  mut p.renamed = renamed
  condition := if whole {
    parse_expression_here(mut p)!
  } else {
    parse_comparison(mut p)!
  }
  mentions := p.mentions
  mut p.tracking = false
  mut p.mentions = []
  mut p.renamed = None
  mut p.head = was
  Part { condition, mentions }
}

/// The parameters with the one at `index` replaced.
fn with_parameter(
  parameters: List[WrittenParameter],
  index: Int,
  changed: WrittenParameter,
) -> List[WrittenParameter] {
  mut result: List[WrittenParameter] = []
  for parameter in parameters {
    if result.len() == index {
      mut result.push(changed)
    } else {
      mut result.push(parameter)
    }
  }
  result
}

/// `trait Name[T]: Bound + Bound { methods, ghost state, ensures, laws }`.
fn parse_trait(mut _p: Parser) -> Result[Named, ParseError] {
  pass_keyword(p: mut _p, text_: "trait")!
  given := expect_identifier(p: mut _p, what: "a trait's name")!
  type_parameters := parse_type_parameters(mut _p)!
  mut supertraits: List[WrittenExpression] = []
  if accept_punctuation(p: mut _p, text: ":") {
    mut supertraits.push(parse_named_type(mut _p)!)
    while accept_punctuation(p: mut _p, text: "+") {
      mut supertraits.push(parse_named_type(mut _p)!)
    }
  }
  pass_punctuation(p: mut _p, text_: "{")!
  was := enter(mut _p)
  mut models: List[WrittenModelDeclaration] = []
  mut contracts: List[WrittenContract] = []
  mut laws: List[WrittenDefinition] = []
  mut methods: List[WrittenDefinition] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(p: _p, text: "}") {
      break
    }
    above := comments_above(mut _p)
    doc := documentation(mut _p)
    position := here(_p)
    if accept_keyword(p: mut _p, text: "ghost") {
      ghost_name := expect_identifier(
        p: mut _p,
        what: "a name for the ghost state",
      )!
      pass_punctuation(p: mut _p, text_: ":")!
      declared := parse_type(mut _p)!
      mut models.push(
        WrittenModelDeclaration {
          position,
          name: ghost_name,
          doc,
          type_: declared,
        },
      )
      leave_comments(p: mut _p, comments: above)
    } else if at_keyword(p: _p, text: "law") {
      named := parse_law(mut _p)!
      comments := above + comments_within(mut _p)
      mut laws.push(
        WrittenDefinition {
          position,
          name: named.name,
          public: false,
          doc,
          comments,
          derives: [],
          form: named.form,
        },
      )
    } else if at_keyword(p: _p, text: "fn") {
      mut methods.push(parse_method(p: mut _p, above, doc, in_trait: true)!)
    } else if doc.len() > 0 {
      return unexpected(
        p: _p,
        expected: "a method, ghost state or a law after the doc comment",
      )
    } else if accept_keyword(p: mut _p, text: "ensures") {
      if methods.len() > 0 {
        return ParseError {
          position,
          message: "a trait's own `ensures` comes before its methods",
        }
      }
      condition := parse_expression_here(mut _p)!
      mut contracts.push(
        WrittenContract {
          position,
          assumed_: false,
          form: WrittenEnsures { condition },
        },
      )
      leave_comments(p: mut _p, comments: above)
    } else {
      return unexpected(
        p: _p,
        expected: "a method, `ghost`, `ensures` or `law`",
      )
    }
    if !at_punctuation(p: _p, text: "}")
      && !at_newline(_p)
      && !at_keyword(p: _p, text: "ensures") {
      return unexpected(p: _p, expected: "the end of the line")
    }
  }
  advance(mut _p)
  mut _p.head = was
  Named {
    name: given,
    form: WrittenTrait {
      type_parameters,
      supertraits,
      models,
      contracts,
      laws,
      methods,
    },
  }
}

/// `law name[T](parameters) requires … holds … by …`; a top-level `lemma` is a law.
fn parse_law(mut _p: Parser) -> Result[Named, ParseError] {
  if !accept_keyword(p: mut _p, text: "lemma") {
    pass_keyword(p: mut _p, text_: "law")!
  }
  given := expect_identifier(p: mut _p, what: "a law's name")!
  type_parameters := parse_type_parameters(mut _p)!
  parameters := parse_parameters(mut _p)!
  mut required: Option[WrittenExpression] = None
  if accept_keyword(p: mut _p, text: "requires") {
    required = Some(parse_expression_here(mut _p)!)
  }
  pass_keyword(p: mut _p, text_: "holds")!
  held := if at_punctuation(p: _p, text: "{") {
    parse_block(mut _p)!
  } else {
    parse_expression_here(mut _p)!
  }
  mut proof: Option[WrittenExpression] = None
  if accept_keyword(p: mut _p, text: "by") {
    proof = Some(parse_proof(p: mut _p, in_calc: false)!)
  }
  Named {
    name: given,
    form: WrittenLaw {
      type_parameters,
      parameters,
      requires_: required,
      holds_: held,
      proof,
    },
  }
}

/// A method of a trait or an impl, with its doc and comments.
fn parse_method(
  mut p: Parser,
  above, doc: List[String],
  in_trait: Bool,
) -> Result[WrittenDefinition, ParseError] {
  position := here(p)
  public := accept_keyword(mut p, text: "pub")
  named := parse_function(mut p, in_trait, with_body: !in_trait)!
  comments := above + comments_within(mut p)
  WrittenDefinition {
    position,
    name: named.name,
    public,
    doc,
    comments,
    derives: [],
    form: named.form,
  }
}

/// `impl[T] Trait for Target { methods, ghost values, law proofs }`, or `impl
/// Target { methods }`. With nothing to give, no block.
fn parse_impl(mut _p: Parser) -> Result[Named, ParseError] {
  pass_keyword(p: mut _p, text_: "impl")!
  mut type_parameters: List[WrittenTypeParameter] = []
  if at_punctuation(p: _p, text: "[")
    && !punctuation_ahead(p: _p, offset: 1, text: "]") {
    type_parameters = parse_type_parameters(mut _p)!
  }
  was := enter_head(mut _p)
  first := parse_type(mut _p)!
  mut implemented: Option[WrittenExpression] = None
  mut target := first
  if accept_keyword(p: mut _p, text: "for") {
    implemented = Some(first)
    target = parse_type(mut _p)!
  }
  mut _p.head = false
  mut models: List[WrittenModelValue] = []
  mut laws: List[WrittenLawProof] = []
  mut methods: List[WrittenDefinition] = []
  if accept_punctuation(p: mut _p, text: "{") {
    loop {
      skip_newlines(mut _p)
      if at_punctuation(p: _p, text: "}") {
        break
      }
      above := comments_above(mut _p)
      doc := documentation(mut _p)
      position := here(_p)
      if at_keyword(p: _p, text: "fn") || at_keyword(p: _p, text: "pub") {
        mut methods.push(parse_method(p: mut _p, above, doc, in_trait: false)!)
      } else if doc.len() > 0 {
        return unexpected(p: _p, expected: "a method after the doc comment")
      } else if accept_keyword(p: mut _p, text: "ghost") {
        ghost_name := expect_identifier(
          p: mut _p,
          what: "the name of the ghost state",
        )!
        pass_punctuation(p: mut _p, text_: "=")!
        value := parse_expression_here(mut _p)!
        mut models.push(WrittenModelValue { position, name: ghost_name, value })
        leave_comments(p: mut _p, comments: above)
      } else if accept_keyword(p: mut _p, text: "law") {
        proven := expect_identifier(p: mut _p, what: "the name of the law")!
        pass_keyword(p: mut _p, text_: "by")!
        proof := parse_proof(p: mut _p, in_calc: false)!
        mut laws.push(WrittenLawProof { position, name: proven, proof })
        leave_comments(p: mut _p, comments: above)
      } else {
        return unexpected(p: _p, expected: "a method, `ghost` or `law`")
      }
      if !at_punctuation(p: _p, text: "}") && !at_newline(_p) {
        return unexpected(p: _p, expected: "the end of the line")
      }
    }
    advance(mut _p)
  }
  mut _p.head = was
  Named {
    name: "",
    form: WrittenImpl {
      type_parameters,
      trait_: implemented,
      target,
      models,
      laws,
      methods,
    },
  }
}

/// `extern c blocking pure fn name(parameters) -> result contracts`.
fn parse_extern(mut _p: Parser) -> Result[Named, ParseError] {
  pass_keyword(p: mut _p, text_: "extern")!
  language := language_at(_p) or {
    return unexpected(
      p: _p,
      expected: "the language `c`, `rust`, `python` or `ts`",
    )
  }
  advance(mut _p)
  blocking_ := accept_keyword(p: mut _p, text: "blocking")
  is_pure := accept_keyword(p: mut _p, text: "pure")
  pass_keyword(p: mut _p, text_: "fn")!
  given := expect_identifier(p: mut _p, what: "a function's name")!
  parameters := parse_parameters(mut _p)!
  (result, result_names) := parse_result(mut _p)!
  mut signature := Signature { parameters, result, result_names, contracts: [] }
  parse_contracts(p: mut _p, mut signature, in_trait: false)!
  Named {
    name: given,
    form: WrittenExtern {
      language,
      blocking_,
      pure_: is_pure,
      parameters: signature.parameters,
      result: signature.result,
      contracts: signature.contracts,
    },
  }
}

/// The language an `extern` names.
fn language_at(_p: Parser) -> Option[ForeignLanguage] {
  if at_identifier(p: _p, text: "c") {
    C
  } else if at_identifier(p: _p, text: "rust") {
    Rust
  } else if at_identifier(p: _p, text: "python") {
    Python
  } else if at_identifier(p: _p, text: "ts") {
    TypeScript
  } else {
    None
  }
}

/// `let name: T = literal`, or `= comptime e`.
fn parse_constant(mut _p: Parser) -> Result[Named, ParseError] {
  pass_keyword(p: mut _p, text_: "let")!
  given := expect_identifier(p: mut _p, what: "a constant's name")!
  pass_punctuation(p: mut _p, text_: ":")!
  declared := parse_type(mut _p)!
  pass_punctuation(p: mut _p, text_: "=")!
  position := here(_p)
  if accept_keyword(p: mut _p, text: "comptime") {
    computed := parse_expression_here(mut _p)!
    return Named {
      name: given,
      form: WrittenConstant {
        type_: declared,
        value: expression(position, form: WrittenComptime { value: computed }),
      },
    }
  }
  negative := accept_punctuation(p: mut _p, text: "-")
  token := peek(_p)
  if negative && !is_number(token) {
    return unexpected(p: _p, expected: "a number")
  }
  written := match literal_of(token) {
    Some(literal) => {
      advance(mut _p)
      literal
    },
    None => if token.kind is FormatStringToken(_) {
      parse_expression_here(mut _p)!
    } else {
      return unexpected(
        p: _p,
        expected: "a literal, or `comptime` and an expression",
      )
    },
  }
  value := if negative {
    negated(position, value: written)
  } else {
    written
  }
  Named { name: given, form: WrittenConstant { type_: declared, value } }
}

/// The expression a token list writes, or its first error.
pub fn parse_expression(
  _tokens: List[Token],
) -> Result[WrittenExpression, ParseError] {
  mut p := start(_tokens)
  skip_newlines(mut p)
  value := parse_expression_here(mut p)!
  skip_newlines(mut p)
  if !at_end(p) {
    return unexpected(p, expected: "the end of the expression")
  }
  value
}
