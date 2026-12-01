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
    if !at_keyword(p, "use") {
      break
    }
    mut imports.push(parse_import(mut p)!)
    end_of_line(p, "the end of the import")!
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
    end_of_line(p, "the end of the definition")!
  }
  left := comments_above(mut p)
  match last {
    Some(final) => mut definitions.push(
      WrittenDefinition { ...final, comments: final.comments + left },
    ),
    None => if len(left) > 0 {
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
  pass_keyword(mut _p, "use")!
  mut path := [expect_identifier(mut _p, "a module's name")!]
  mut names: Option[List[WrittenImportedName]] = None
  while accept_punctuation(mut _p, ".") {
    if at_punctuation(_p, "{") {
      advance(mut _p)
      mut imported: List[WrittenImportedName] = []
      while !at_punctuation(_p, "}") {
        at := here(_p)
        given := expect_identifier(mut _p, "a name to import")!
        mut alias: Option[String] = None
        if accept_keyword(mut _p, "as") {
          alias = Some(expect_identifier(mut _p, "a name")!)
        }
        mut imported.push(
          WrittenImportedName { position: at, name: given, alias },
        )
        if !accept_punctuation(mut _p, ",") {
          break
        }
      }
      pass_punctuation(mut _p, "}")!
      names = imported
      break
    }
    mut path.push(expect_identifier(mut _p, "a module's name")!)
  }
  mut alias: Option[String] = None
  if names is None && accept_keyword(mut _p, "as") {
    alias = Some(expect_identifier(mut _p, "a name")!)
  }
  WrittenImport { position, path, alias, names }
}

/// Checks that a line break or the end of the text stands here.
fn end_of_line(_p: Parser, _what: String) -> Result[(), ParseError] {
  if at_newline(_p) || at_end(_p) {
    ()
  } else {
    unexpected(_p, _what)
  }
}

/// A definition, with its doc, its comments, `pub` and its derives.
fn parse_definition(mut _p: Parser) -> Result[WrittenDefinition, ParseError] {
  above := comments_above(mut _p)
  doc := documentation(mut _p)
  position := here(_p)
  mut public := accept_keyword(mut _p, "pub")
  mut derives: List[WrittenExpression] = []
  if accept_keyword(mut _p, "derive") {
    mut derives.push(parse_named_type(mut _p)!)
    while accept_punctuation(mut _p, ",") {
      mut derives.push(parse_named_type(mut _p)!)
    }
    pass_keyword(mut _p, "for")!
    skip_newlines(mut _p)
    if !public {
      public = accept_keyword(mut _p, "pub")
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
  if at_keyword(_p, "fn") {
    parse_function(mut _p, false, true)
  } else if at_keyword(_p, "type") || at_keyword(_p, "distinct") {
    is_distinct := accept_keyword(mut _p, "distinct")
    pass_keyword(mut _p, "type")!
    given := expect_identifier(mut _p, "a type's name")!
    type_parameters := parse_type_parameters(mut _p)!
    pass_punctuation(mut _p, "=")!
    value := parse_type_value(mut _p)!
    Named {
      name: given,
      form: WrittenTypeDefinition { is_distinct, type_parameters, value },
    }
  } else if at_keyword(_p, "trait") {
    parse_trait(mut _p)
  } else if at_keyword(_p, "impl") {
    parse_impl(mut _p)
  } else if at_keyword(_p, "test") {
    advance(mut _p)
    given := expect_identifier(mut _p, "a test's name")!
    mut parameters: List[WrittenParameter] = []
    if at_punctuation(_p, "(") {
      parameters = parse_parameters(mut _p)!
    }
    body := parse_block(mut _p)!
    Named { name: given, form: WrittenTest { parameters, body } }
  } else if at_keyword(_p, "extern") {
    parse_extern(mut _p)
  } else if at_keyword(_p, "law") || at_keyword(_p, "lemma") {
    parse_law(mut _p)
  } else if at_keyword(_p, "let") {
    parse_constant(mut _p)
  } else {
    unexpected(
      _p,
      "a definition (`fn`, `type`, `trait`, `impl`, `test`, `extern`, `law` or `let`)",
    )
  }
}

/// `fn name[T](parameters) -> result contracts { body }`. A trait's method
/// may have no body.
fn parse_function(
  mut _p: Parser,
  _in_trait: Bool,
  _with_body: Bool,
) -> Result[Named, ParseError] {
  pass_keyword(mut _p, "fn")!
  given := expect_identifier(mut _p, "a function's name")!
  type_parameters := parse_type_parameters(mut _p)!
  parameters := parse_parameters(mut _p)!
  (result, result_names) := parse_result(mut _p)!
  mut signature := Signature { parameters, result, result_names, contracts: [] }
  parse_contracts(mut _p, mut signature, _in_trait)!
  mut body: Option[WrittenExpression] = None
  if at_punctuation(_p, "{") || _with_body {
    body = Some(parse_block(mut _p)!)
  }
  Named { name: given, form: WrittenFunction {
    type_parameters,
    parameters: signature.parameters,
    result: signature.result,
    result_names: signature.result_names,
    contracts: signature.contracts,
    body,
  } }
}

/// What follows a signature's parameters: `-> type`, or named results
/// `-> (a: A, b: B)`, a tuple type with its elements' names. With no `->`
/// the result is `()`.
fn parse_result(
  mut _p: Parser,
) -> Result[(WrittenExpression, List[String]), ParseError] {
  position := here(_p)
  if !accept_punctuation(mut _p, "->") {
    return Ok((unit_type(position), []))
  }
  was := enter_head(mut _p)
  named := at_punctuation(_p, "(")
    && identifier_ahead(_p, 1)
    && punctuation_ahead(_p, 2, ":")
    && !punctuation_at(_p, matching_close(_p, _p.at) + 1, "->")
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
  while !at_punctuation(_p, ")") {
    mut names.push(expect_identifier(mut _p, "a result's name")!)
    pass_punctuation(mut _p, ":")!
    mut elements.push(parse_type(mut _p)!)
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, ")")!
  mut _p.head = was
  if len(names) < 2 {
    return ParseError {
      position: at,
      message: "expected two or more named results, found one: a single result has no name",
    }
  }
  (expression(at, WrittenTupleType { elements }), names)
}

/// The contracts after a signature: `requires`, `ensures` and `decreases`,
/// each with `assumed` before it or not.
fn parse_contracts(
  mut _p: Parser,
  mut _signature: Signature,
  _in_trait: Bool,
) -> Result[(), ParseError] {
  loop {
    if at_newline(_p) && keyword_ahead(_p, 1, "assumed") {
      advance(mut _p)
    }
    position := here(_p)
    starts := at_keyword(_p, "requires")
      || at_keyword(_p, "ensures")
      || at_keyword(_p, "decreases")
    if !starts && !at_keyword(_p, "assumed") {
      break
    }
    assumed_ := accept_keyword(mut _p, "assumed")
    if accept_keyword(mut _p, "requires") {
      parse_condition(
        mut _p,
        mut _signature,
        position,
        assumed_,
        true,
        _in_trait,
      )!
    } else if accept_keyword(mut _p, "ensures") {
      parse_condition(
        mut _p,
        mut _signature,
        position,
        assumed_,
        false,
        _in_trait,
      )!
    } else if accept_keyword(mut _p, "decreases") {
      mut measures := [parse_head(mut _p)!]
      while accept_punctuation(mut _p, ",") {
        mut measures.push(parse_head(mut _p)!)
      }
      mut _signature.contracts.push(
        WrittenContract {
          position,
          _assumed: assumed_,
          form: WrittenDecreases { measures },
        },
      )
    } else {
      return unexpected(_p, "`requires` or `ensures` after `assumed`")
    }
  }
}

/// The condition of a `requires` or an `ensures`, split at its top-level
/// `&&`: each part about one value becomes that value's refinement, and the
/// parts left stay one contract.
fn parse_condition(
  mut _p: Parser,
  mut _signature: Signature,
  _position: Int,
  _assumed: Bool,
  _is_requires: Bool,
  _in_trait: Bool,
) -> Result[(), ParseError] {
  whole := _assumed || !splits(_p)!
  mut kept: Option[WrittenExpression] = None
  loop {
    before := _p
    at := here(_p)
    part := parse_part(mut _p, whole, None)!
    mut home := if _is_requires {
      requires_home(part.mentions, _signature.parameters, _in_trait)
    } else {
      ensures_home(
        part.mentions,
        _signature.parameters,
        _signature.result_names,
      )
    }
    if _assumed && home != SaysNothing {
      home = StaysContract
    }
    match home {
      SaysNothing => return ParseError {
        position: at,
        message: "expected a condition on a parameter or on the result: this one mentions neither, so it says nothing about a call",
      },
      StaysContract => {
        kept = match kept {
          Some(earlier) => expression(
            earlier.position,
            WrittenAnd { left: earlier, right: part.condition },
          ),
          None => part.condition,
        }
      },
      RefinesParameter(index) => match get(_signature.parameters, index) {
        Some(parameter) => {
          _p = before
          again := parse_part(mut _p, whole, parameter.name)!
          mut _signature.parameters = with_parameter(
            _signature.parameters,
            index,
            refine_parameter(parameter, again.condition),
          )
        },
        None => (),
      },
      RefinesResult => {
        mut _signature.result = refined(_signature.result, part.condition)
      },
      RefinesResultElement(index) => match get(_signature.result_names, index) {
        Some(element) => {
          _p = before
          again := parse_part(mut _p, whole, element)!
          mut _signature.result = refine_element(_signature.result, index, again.condition)
        },
        None => (),
      },
    }
    if whole || !accept_punctuation(mut _p, "&&") {
      break
    }
  }
  match kept {
    Some(condition) => {
      form := if _is_requires {
        WrittenRequires { condition }
      } else {
        WrittenEnsures { condition }
      }
      mut _signature.contracts.push(
        WrittenContract { position: _position, _assumed, form },
      )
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
  while accept_punctuation(mut ahead, "&&") {
    _ := parse_comparison(mut ahead)!
  }
  !(at_punctuation(ahead, "||")
    || at_punctuation(ahead, "==>")
    || at_punctuation(ahead, "<=>"))
}

/// A part of a condition, in a head: the whole expression, or one operand
/// of its top-level `&&`. The name `renamed` is read as `it`.
fn parse_part(
  mut _p: Parser,
  _whole: Bool,
  _renamed: Option[String],
) -> Result[Part, ParseError] {
  was := enter_head(mut _p)
  mut _p.tracking = true
  mut _p.mentions = []
  mut _p.renamed = _renamed
  condition := if _whole {
    parse_expression_here(mut _p)!
  } else {
    parse_comparison(mut _p)!
  }
  mentions := _p.mentions
  mut _p.tracking = false
  mut _p.mentions = []
  mut _p.renamed = None
  mut _p.head = was
  Part { condition, mentions }
}

/// The parameters with the one at `index` replaced.
fn with_parameter(
  _parameters: List[WrittenParameter],
  _index: Int,
  _changed: WrittenParameter,
) -> List[WrittenParameter] {
  mut result: List[WrittenParameter] = []
  for parameter in _parameters {
    if len(result) == _index {
      mut result.push(_changed)
    } else {
      mut result.push(parameter)
    }
  }
  result
}

/// `trait Name[T]: Bound + Bound { methods, ghost state, ensures, laws }`.
fn parse_trait(mut _p: Parser) -> Result[Named, ParseError] {
  pass_keyword(mut _p, "trait")!
  given := expect_identifier(mut _p, "a trait's name")!
  type_parameters := parse_type_parameters(mut _p)!
  mut supertraits: List[WrittenExpression] = []
  if accept_punctuation(mut _p, ":") {
    mut supertraits.push(parse_named_type(mut _p)!)
    while accept_punctuation(mut _p, "+") {
      mut supertraits.push(parse_named_type(mut _p)!)
    }
  }
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  mut models: List[WrittenModelDeclaration] = []
  mut contracts: List[WrittenContract] = []
  mut laws: List[WrittenDefinition] = []
  mut methods: List[WrittenDefinition] = []
  loop {
    skip_newlines(mut _p)
    if at_punctuation(_p, "}") {
      break
    }
    above := comments_above(mut _p)
    doc := documentation(mut _p)
    position := here(_p)
    if accept_keyword(mut _p, "ghost") {
      ghost_name := expect_identifier(mut _p, "a name for the ghost state")!
      pass_punctuation(mut _p, ":")!
      declared := parse_type(mut _p)!
      mut models.push(
        WrittenModelDeclaration {
          position,
          name: ghost_name,
          doc,
          _type: declared,
        },
      )
      leave_comments(mut _p, above)
    } else if at_keyword(_p, "law") {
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
    } else if at_keyword(_p, "fn") {
      mut methods.push(parse_method(mut _p, above, doc, true)!)
    } else if len(doc) > 0 {
      return unexpected(
        _p,
        "a method, ghost state or a law after the doc comment",
      )
    } else if accept_keyword(mut _p, "ensures") {
      if len(methods) > 0 {
        return ParseError { position, message: "a trait's own `ensures` comes before its methods" }
      }
      condition := parse_expression_here(mut _p)!
      mut contracts.push(
        WrittenContract {
          position,
          _assumed: false,
          form: WrittenEnsures { condition },
        },
      )
      leave_comments(mut _p, above)
    } else {
      return unexpected(_p, "a method, `ghost`, `ensures` or `law`")
    }
    if !at_punctuation(_p, "}")
      && !at_newline(_p)
      && !at_keyword(_p, "ensures") {
      return unexpected(_p, "the end of the line")
    }
  }
  advance(mut _p)
  mut _p.head = was
  Named { name: given, form: WrittenTrait {
    type_parameters,
    supertraits,
    models,
    contracts,
    laws,
    methods,
  } }
}

/// `law name[T](parameters) requires … holds … by …`; a top-level `lemma` is a law.
fn parse_law(mut _p: Parser) -> Result[Named, ParseError] {
  if !accept_keyword(mut _p, "lemma") {
    pass_keyword(mut _p, "law")!
  }
  given := expect_identifier(mut _p, "a law's name")!
  type_parameters := parse_type_parameters(mut _p)!
  parameters := parse_parameters(mut _p)!
  mut required: Option[WrittenExpression] = None
  if accept_keyword(mut _p, "requires") {
    required = Some(parse_expression_here(mut _p)!)
  }
  pass_keyword(mut _p, "holds")!
  held := if at_punctuation(_p, "{") {
    parse_block(mut _p)!
  } else {
    parse_expression_here(mut _p)!
  }
  mut proof: Option[WrittenExpression] = None
  if accept_keyword(mut _p, "by") {
    proof = Some(parse_proof(mut _p, false)!)
  }
  Named {
    name: given,
    form: WrittenLaw {
      type_parameters,
      parameters,
      _requires: required,
      _holds: held,
      proof,
    },
  }
}

/// A method of a trait or an impl, with its doc and comments.
fn parse_method(
  mut _p: Parser,
  _above: List[String],
  _doc: List[String],
  _in_trait: Bool,
) -> Result[WrittenDefinition, ParseError] {
  position := here(_p)
  public := accept_keyword(mut _p, "pub")
  named := parse_function(mut _p, _in_trait, !_in_trait)!
  comments := _above + comments_within(mut _p)
  WrittenDefinition {
    position,
    name: named.name,
    public,
    doc: _doc,
    comments,
    derives: [],
    form: named.form,
  }
}

/// `impl[T] Trait for Target { methods, ghost values, law proofs }`, or `impl
/// Target { methods }`. With nothing to give, no block.
fn parse_impl(mut _p: Parser) -> Result[Named, ParseError] {
  pass_keyword(mut _p, "impl")!
  mut type_parameters: List[WrittenTypeParameter] = []
  if at_punctuation(_p, "[") && !punctuation_ahead(_p, 1, "]") {
    type_parameters = parse_type_parameters(mut _p)!
  }
  was := enter_head(mut _p)
  first := parse_type(mut _p)!
  mut implemented: Option[WrittenExpression] = None
  mut target := first
  if accept_keyword(mut _p, "for") {
    implemented = first
    target = parse_type(mut _p)!
  }
  mut _p.head = false
  mut models: List[WrittenModelValue] = []
  mut laws: List[WrittenLawProof] = []
  mut methods: List[WrittenDefinition] = []
  if accept_punctuation(mut _p, "{") {
    loop {
      skip_newlines(mut _p)
      if at_punctuation(_p, "}") {
        break
      }
      above := comments_above(mut _p)
      doc := documentation(mut _p)
      position := here(_p)
      if at_keyword(_p, "fn") || at_keyword(_p, "pub") {
        mut methods.push(parse_method(mut _p, above, doc, false)!)
      } else if len(doc) > 0 {
        return unexpected(_p, "a method after the doc comment")
      } else if accept_keyword(mut _p, "ghost") {
        ghost_name := expect_identifier(mut _p, "the name of the ghost state")!
        pass_punctuation(mut _p, "=")!
        value := parse_expression_here(mut _p)!
        mut models.push(
          WrittenModelValue { position, name: ghost_name, value },
        )
        leave_comments(mut _p, above)
      } else if accept_keyword(mut _p, "law") {
        proven := expect_identifier(mut _p, "the name of the law")!
        pass_keyword(mut _p, "by")!
        proof := parse_proof(mut _p, false)!
        mut laws.push(WrittenLawProof { position, name: proven, proof })
        leave_comments(mut _p, above)
      } else {
        return unexpected(_p, "a method, `ghost` or `law`")
      }
      if !at_punctuation(_p, "}") && !at_newline(_p) {
        return unexpected(_p, "the end of the line")
      }
    }
    advance(mut _p)
  }
  mut _p.head = was
  Named { name: "", form: WrittenImpl {
    type_parameters,
    _trait: implemented,
    target,
    models,
    laws,
    methods,
  } }
}

/// `extern c blocking pure fn name(parameters) -> result contracts`.
fn parse_extern(mut _p: Parser) -> Result[Named, ParseError] {
  pass_keyword(mut _p, "extern")!
  language := language_at(_p) or {
    return unexpected(_p, "the language `c`, `rust`, `python` or `ts`")
  }
  advance(mut _p)
  blocking_ := accept_keyword(mut _p, "blocking")
  is_pure := accept_keyword(mut _p, "pure")
  pass_keyword(mut _p, "fn")!
  given := expect_identifier(mut _p, "a function's name")!
  parameters := parse_parameters(mut _p)!
  (result, result_names) := parse_result(mut _p)!
  mut signature := Signature { parameters, result, result_names, contracts: [] }
  parse_contracts(mut _p, mut signature, false)!
  Named { name: given, form: WrittenExtern {
    language,
    _blocking: blocking_,
    _pure: is_pure,
    parameters: signature.parameters,
    result: signature.result,
    contracts: signature.contracts,
  } }
}

/// The language an `extern` names.
fn language_at(_p: Parser) -> Option[ForeignLanguage] {
  if at_identifier(_p, "c") {
    C
  } else if at_identifier(_p, "rust") {
    Rust
  } else if at_identifier(_p, "python") {
    Python
  } else if at_identifier(_p, "ts") {
    TypeScript
  } else {
    None
  }
}

/// `let name: T = literal`, or `= comptime e`.
fn parse_constant(mut _p: Parser) -> Result[Named, ParseError] {
  pass_keyword(mut _p, "let")!
  given := expect_identifier(mut _p, "a constant's name")!
  pass_punctuation(mut _p, ":")!
  declared := parse_type(mut _p)!
  pass_punctuation(mut _p, "=")!
  position := here(_p)
  if accept_keyword(mut _p, "comptime") {
    computed := parse_expression_here(mut _p)!
    return Named { name: given, form: WrittenConstant {
      _type: declared,
      value: expression(position, WrittenComptime { value: computed }),
    } }
  }
  negative := accept_punctuation(mut _p, "-")
  token := peek(_p)
  if negative && !is_number(token) {
    return unexpected(_p, "a number")
  }
  written := match literal_of(token) {
    Some(literal) => {
      advance(mut _p)
      literal
    },
    None => if token.kind is FormatStringToken(_) {
      parse_expression_here(mut _p)!
    } else {
      return unexpected(_p, "a literal, or `comptime` and an expression")
    },
  }
  value := if negative {
    negated(position, written)
  } else {
    written
  }
  Named { name: given, form: WrittenConstant { _type: declared, value } }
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
    return unexpected(p, "the end of the expression")
  }
  value
}
