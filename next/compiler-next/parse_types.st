//! Types in type positions, fields, parameters and type parameters: SPEC.md sections 2.3 and 2.4.

use parse_cursor.{
  Parser,
  peek,
  peek_at,
  here,
  advance,
  at_punctuation,
  punctuation_ahead,
  punctuation_at,
  at_keyword,
  keyword_ahead,
  identifier_ahead,
  at_newline,
  at_end,
  touching,
  skip_newlines,
  unexpected,
  expect_punctuation,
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
}

use parse_expressions.{parse_expression_here}

use sugar.{
  expression,
  name,
  option_type,
  list_type,
  result_type,
  unit_type,
  refined,
  grouped_parameters,
  GroupedName,
}

use token.{Identifier, Keyword, Punctuation}

use tree.{ParameterMode, Plain, Mutable, Capability, Comptime}

use written.{
  ParseError,
  WrittenExpression,
  WrittenName,
  WrittenSelfType,
  WrittenMember,
  WrittenBracket,
  WrittenRecordType,
  WrittenTupleType,
  WrittenSumType,
  WrittenDeclared,
  WrittenFunctionType,
  WrittenParameter,
  WrittenField,
  WrittenTypeParameter,
}

/// `[T: Eq + Hash = Default, N: s64]`, or nothing when no `[` stands here.
pub fn parse_type_parameters(
  mut _p: Parser,
) -> Result[List[WrittenTypeParameter], ParseError] {
  mut parameters: List[WrittenTypeParameter] = []
  if !at_punctuation(_p, "[") {
    return parameters
  }
  advance(mut _p)
  was := enter(mut _p)
  while !at_punctuation(_p, "]") {
    position := here(_p)
    given := expect_identifier(mut _p, "a type parameter's name")!
    mut bounds: List[WrittenExpression] = []
    if accept_punctuation(mut _p, ":") {
      mut bounds.push(parse_named_type(mut _p)!)
      while accept_punctuation(mut _p, "+") {
        mut bounds.push(parse_named_type(mut _p)!)
      }
    }
    mut default: Option[WrittenExpression] = None
    if accept_punctuation(mut _p, "=") {
      default = Some(parse_type(mut _p)!)
    }
    mut parameters.push(
      WrittenTypeParameter {
        position,
        name: given,
        bounds,
        default,
      },
    )
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, "]")!
  mut _p.head = was
  parameters
}

/// `Name`, `module.Name`, each with type arguments in brackets that touch it.
pub fn parse_named_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  first := expect_identifier(mut _p, "a type's name")!
  mut value := name(position, first)
  while at_punctuation(_p, ".") && identifier_ahead(_p, 1) {
    advance(mut _p)
    member := expect_identifier(mut _p, "a name")!
    value = expression(
      position,
      WrittenMember { base: value, name: member },
    )
  }
  if at_punctuation(_p, "[") && touching(_p) {
    advance(mut _p)
    items := parse_type_arguments(mut _p)!
    value = expression(position, WrittenBracket { base: value, items })
  }
  value
}

/// The arguments of a type application, after its `[` and through its `]`:
/// each a type, or a value where its tokens are no whole type.
pub fn parse_type_arguments(
  mut _p: Parser,
) -> Result[List[WrittenExpression], ParseError] {
  was := enter(mut _p)
  mut items: List[WrittenExpression] = []
  while !at_punctuation(_p, "]") {
    mut attempt := _p
    read := parse_type(mut attempt)
    match read {
      Ok(item) => if at_punctuation(attempt, ",") || at_punctuation(attempt, "]") {
        _p = attempt
        mut items.push(item)
      } else {
        mut items.push(parse_expression_here(mut _p)!)
      },
      Err(_) => mut items.push(parse_expression_here(mut _p)!),
    }
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, "]")!
  mut _p.head = was
  items
}

/// A type: sums, with `A ! E` splitting the whole at most once.
pub fn parse_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  value := parse_sum_type(mut _p)!
  if at_punctuation(_p, "!") {
    advance(mut _p)
    error := parse_sum_type(mut _p)!
    result_type(position, value, error)
  } else {
    value
  }
}

/// `A | B`, with a `|` allowed before the first member.
fn parse_sum_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  leading := accept_punctuation(mut _p, "|")
  first := parse_list_type(mut _p)!
  if !leading && !at_punctuation(_p, "|") {
    return first
  }
  mut members := [first]
  while accept_punctuation(mut _p, "|") {
    mut members.push(parse_list_type(mut _p)!)
  }
  expression(position, WrittenSumType { members, shared: [] })
}

/// `[]T`, the prefix binding looser than `?`.
fn parse_list_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  if at_punctuation(_p, "[") && punctuation_ahead(_p, 1, "]") {
    advance(mut _p)
    advance(mut _p)
    inner := parse_list_type(mut _p)!
    list_type(position, inner)
  } else {
    parse_option_type(mut _p)
  }
}

/// A type atom with each `?` that touches it, then its `where`.
fn parse_option_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  mut value := parse_type_atom(mut _p)!
  while at_punctuation(_p, "?") && touching(_p) {
    advance(mut _p)
    value = option_type(position, value)
  }
  if accept_keyword(mut _p, "where") {
    predicate := parse_expression_here(mut _p)!
    value = refined(value, predicate)
  }
  value
}

/// A named type, a tuple or grouped type, a record type or a function type.
fn parse_type_atom(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  match peek(_p).kind {
    Identifier(_) => parse_named_type(mut _p),
    Keyword(word) => if word == "Self" {
      advance(mut _p)
      expression(position, WrittenSelfType)
    } else {
      unexpected(_p, "a type")
    },
    Punctuation(text) => if text == "(" {
      if punctuation_at(_p, matching_close(_p, _p.at) + 1, "->") {
        parse_function_type(mut _p)
      } else {
        parse_tuple_type(mut _p)
      }
    } else if text == "{" && !_p.head {
      (fields, open) := parse_fields(mut _p)!
      expression(position, WrittenRecordType { fields, open })
    } else {
      unexpected(_p, "a type")
    },
    _ => unexpected(_p, "a type"),
  }
}

/// `(mut a: A, B) -> C`: an unnamed parameter is named by its place, `_0`,
/// `_1`.
fn parse_function_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := expect_punctuation(mut _p, "(")!
  was := enter(mut _p)
  mut parameters: List[WrittenParameter] = []
  while !at_punctuation(_p, ")") {
    at := here(_p)
    mode := parse_mode(mut _p, false)
    mut given := f"_{len(parameters)}"
    if identifier_ahead(_p, 0) && punctuation_ahead(_p, 1, ":") {
      given = expect_identifier(mut _p, "a parameter's name")!
      advance(mut _p)
    }
    declared := parse_type(mut _p)!
    mut parameters.push(
      WrittenParameter {
        position: at,
        name: given,
        doc: [],
        comments: [],
        _type: declared,
        mode,
        default: None,
      },
    )
    if !accept_punctuation(mut _p, ",") {
      break
    }
  }
  pass_punctuation(mut _p, ")")!
  mut _p.head = was
  pass_punctuation(mut _p, "->")!
  result := parse_type(mut _p)!
  expression(position, WrittenFunctionType { parameters, result })
}

/// The mode a keyword before a parameter gives it.
fn parse_mode(mut _p: Parser, _with_comptime: Bool) -> ParameterMode {
  if accept_keyword(mut _p, "mut") {
    Mutable
  } else if accept_keyword(mut _p, "cap") {
    Capability
  } else if _with_comptime && accept_keyword(mut _p, "comptime") {
    Comptime
  } else {
    Plain
  }
}

/// `()`, a grouped type `(T)`, or a tuple type `(A, B)`.
fn parse_tuple_type(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := expect_punctuation(mut _p, "(")!
  was := enter(mut _p)
  mut elements: List[WrittenExpression] = []
  mut commas := 0
  while !at_punctuation(_p, ")") {
    mut elements.push(parse_type(mut _p)!)
    if accept_punctuation(mut _p, ",") {
      commas += 1
    } else {
      break
    }
  }
  pass_punctuation(mut _p, ")")!
  mut _p.head = was
  if len(elements) == 1 && commas == 0 {
    return Ok(get(elements, 0) or unit_type(position))
  }
  expression(position, WrittenTupleType { elements })
}

/// The fields of a record type, from its `{` through its `}`, and whether it
/// ends with `..`.
pub fn parse_fields(
  mut _p: Parser,
) -> Result[(List[WrittenField], Bool), ParseError] {
  pass_punctuation(mut _p, "{")!
  was := enter(mut _p)
  mut fields: List[WrittenField] = []
  mut open := false
  loop {
    skip_newlines(mut _p)
    if at_punctuation(_p, "}") {
      break
    }
    if accept_punctuation(mut _p, "..") {
      open = true
      skip_newlines(mut _p)
      break
    }
    above := comments_above(mut _p)
    doc := documentation(mut _p)
    position := here(_p)
    public := accept_keyword(mut _p, "pub")
    given := expect_identifier(mut _p, "a field's name")!
    pass_punctuation(mut _p, ":")!
    declared := parse_type(mut _p)!
    mut default: Option[WrittenExpression] = None
    if accept_punctuation(mut _p, "=") {
      default = Some(parse_expression_here(mut _p)!)
    }
    more := accept_punctuation(mut _p, ",")
    comments := above + comments_within(mut _p)
    mut fields.push(
      WrittenField {
        position,
        name: given,
        doc,
        comments,
        public,
        _type: declared,
        default,
      },
    )
    if !more {
      skip_newlines(mut _p)
      break
    }
  }
  pass_punctuation(mut _p, "}")!
  mut _p.head = was
  (fields, open)
}

/// The parameters of a function, from its `(` through its `)`: `self`, and
/// groups of names sharing a type.
pub fn parse_parameters(
  mut _p: Parser,
) -> Result[List[WrittenParameter], ParseError] {
  pass_punctuation(mut _p, "(")!
  was := enter(mut _p)
  mut parameters: List[WrittenParameter] = []
  while !at_punctuation(_p, ")") {
    above := comments_above(mut _p)
    doc := documentation(mut _p)
    position := here(_p)
    mut group: List[WrittenParameter] = []
    if at_keyword(_p, "self")
      || at_keyword(_p, "mut") && keyword_ahead(_p, 1, "self") {
      mode := parse_mode(mut _p, false)
      advance(mut _p)
      group = grouped_parameters(
        [GroupedName { position, name: "self" }],
        doc,
        [],
        None,
        mode,
        None,
      )
    } else {
      mode := parse_mode(mut _p, true)
      mut names: List[GroupedName] = []
      loop {
        at := here(_p)
        given := expect_identifier(mut _p, "a parameter's name")!
        mut names.push(GroupedName { position: at, name: given })
        if !accept_punctuation(mut _p, ",") {
          break
        }
      }
      pass_punctuation(mut _p, ":")!
      declared := parse_type(mut _p)!
      mut default: Option[WrittenExpression] = None
      if accept_punctuation(mut _p, "=") {
        default = Some(parse_expression_here(mut _p)!)
      }
      group = grouped_parameters(names, doc, [], declared, mode, default)
    }
    more := accept_punctuation(mut _p, ",")
    comments := above + comments_within(mut _p)
    for parameter in group {
      if parameter.position == position {
        mut parameters.push(WrittenParameter { ...parameter, comments })
      } else {
        mut parameters.push(parameter)
      }
    }
    if !more {
      break
    }
  }
  pass_punctuation(mut _p, ")")!
  mut _p.head = was
  parameters
}

/// The value of a type definition: members after `|` with shared fields
/// after `with`, a type when its tokens form one whole type, or an
/// expression.
pub fn parse_type_value(mut _p: Parser) -> Result[WrittenExpression, ParseError] {
  position := here(_p)
  skip_newlines(mut _p)
  first_doc := documentation(mut _p)
  if at_punctuation(_p, "|") {
    mut members: List[WrittenExpression] = []
    mut doc := first_doc
    while accept_punctuation(mut _p, "|") {
      after := documentation(mut _p)
      mut members.push(parse_member(mut _p, doc + after)!)
      mut ahead := _p
      skip_newlines(mut ahead)
      doc = documentation(mut ahead)
      if at_punctuation(ahead, "|") {
        _p = ahead
      } else {
        doc = []
      }
    }
    mut shared: List[WrittenField] = []
    if accept_keyword(mut _p, "with") {
      (fields, _) := parse_fields(mut _p)!
      shared = fields
    }
    return expression(position, WrittenSumType { members, shared })
  }
  if len(first_doc) > 0 {
    return unexpected(_p, "`|` and a member, after a doc comment")
  }
  mut attempt := _p
  read := parse_type(mut attempt)
  match read {
    Ok(value) => if at_newline(attempt) || at_end(attempt) {
      _p = attempt
      value
    } else {
      parse_expression_here(mut _p)
    },
    Err(_) => parse_expression_here(mut _p),
  }
}

/// One member after the `|` of a sum that declares its members: a name with
/// a record, a tuple or one type, a name alone, or any other type.
fn parse_member(
  mut _p: Parser,
  _doc: List[String],
) -> Result[WrittenExpression, ParseError] {
  above := comments_above(mut _p)
  position := here(_p)
  declares := identifier_ahead(_p, 0)
    && !punctuation_ahead(_p, 1, ".")
    && !(punctuation_ahead(_p, 1, "[") && !peek_at(_p, 1).space_before)
  if !declares {
    if len(_doc) > 0 {
      return unexpected(
        _p,
        "the name of a member the sum declares, after its doc comment",
      )
    }
    member := parse_list_type(mut _p)!
    leave_comments(mut _p, above)
    return member
  }
  given := expect_identifier(mut _p, "a member's name")!
  mut payload: Option[WrittenExpression] = None
  if at_punctuation(_p, "(") {
    payload = Some(parse_tuple_type(mut _p)!)
  } else if at_punctuation(_p, "{") {
    at := here(_p)
    (fields, open) := parse_fields(mut _p)!
    payload = expression(at, WrittenRecordType { fields, open })
  }
  comments := above + comments_within(mut _p)
  expression(
    position,
    WrittenDeclared { name: given, doc: _doc, comments, payload },
  )
}
