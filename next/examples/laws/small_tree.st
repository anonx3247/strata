//! A small tree shaped like the compiler's: types that hold each other, in lists and options, a `map_children` that changes a node's direct children, and its `map_identity`.

type Expression = { form: Form, note: Option[Expression] }

type Form =
  | Number { value: Int }
  | Negate { operand: Expression }
  | Sum { terms: List[Expression] }
  | Sequence { statements: List[Statement], result: Expression }

type Statement =
  | Evaluate { value: Expression }
  | Skip

type Node =
  | ExpressionNode(Expression)
  | StatementNode(Statement)

fn through(_change: (Node) -> Node, _expression: Expression) -> Expression {
  match _change(ExpressionNode(_expression)) {
    ExpressionNode(changed) => changed,
    _ => _expression,
  }
}

fn through_statement(_change: (Node) -> Node, _statement: Statement) -> Statement {
  match _change(StatementNode(_statement)) {
    StatementNode(changed) => changed,
    _ => _statement,
  }
}

fn through_optional(_change: (Node) -> Node, _item: Option[Expression]) -> Option[Expression] {
  match _item {
    Some(expression) => Some(through(_change, expression)),
    None => None,
  }
}

fn through_all(_change: (Node) -> Node, _items: List[Expression]) -> List[Expression] {
  mut changed: List[Expression] = []
  for item in _items {
    mut changed.push(through(_change, item))
  }
  changed
}

fn through_statements(_change: (Node) -> Node, _items: List[Statement]) -> List[Statement] {
  mut changed: List[Statement] = []
  for item in _items {
    mut changed.push(through_statement(_change, item))
  }
  changed
}

fn map_form(_form: Form, _change: (Node) -> Node) -> Form {
  match _form {
    Number { value } => Number { value },
    Negate { operand } => Negate { operand: through(_change, operand) },
    Sum { terms } => Sum { terms: through_all(_change, terms) },
    Sequence { statements, result } => Sequence {
      statements: through_statements(_change, statements),
      result: through(_change, result),
    },
  }
}

fn map_children(_node: Node, _change: (Node) -> Node) -> Node {
  match _node {
    ExpressionNode(expression) => ExpressionNode(Expression {
      form: map_form(expression.form, _change),
      note: through_optional(_change, expression.note),
    }),
    StatementNode(statement) => StatementNode(match statement {
      Evaluate { value } => Evaluate { value: through(_change, value) },
      Skip => Skip,
    }),
  }
}

law through_optional_identity(_item: Option[Expression])
  holds through_optional(child -> child, _item) == _item
  by {
    match _item {
      _ => compute,
    }
  }

law through_all_identity(_items: List[Expression])
  holds through_all(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        through_all_identity(rest)
        simplify
      },
    }
  }

law through_statements_identity(_items: List[Statement])
  holds through_statements(child -> child, _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        through_statements_identity(rest)
        simplify
      },
    }
  }

law map_form_identity(_form: Form)
  holds map_form(_form, child -> child) == _form
  by {
    match _form {
      _ => {
        simplify by through_all_identity, through_statements_identity
      },
    }
  }

/// Mapping the identity over a node's children changes nothing (SPEC.md 3.1's `map_identity`, on this tree).
law map_identity(_node: Node)
  holds map_children(_node, child -> child) == _node
  by {
    match _node {
      ExpressionNode(expression) => match expression {
        Expression { form, note } => {
          simplify by map_form_identity, through_optional_identity
        },
      },
      StatementNode(statement) => match statement {
        _ => compute,
      },
    }
  }
