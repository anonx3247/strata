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

fn through(change: (Node) -> Node, expression: Expression) -> Expression {
  match change(ExpressionNode(expression)) {
    ExpressionNode(changed) => changed,
    _ => expression,
  }
}

fn through_statement(
  change: (Node) -> Node,
  statement: Statement,
) -> Statement {
  match change(StatementNode(statement)) {
    StatementNode(changed) => changed,
    _ => statement,
  }
}

fn through_optional(
  change: (Node) -> Node,
  item: Option[Expression],
) -> Option[Expression] {
  match item {
    Some(expression) => through(change, expression),
    None => None,
  }
}

fn through_all(
  change: (Node) -> Node,
  items: List[Expression],
) -> List[Expression] {
  mut changed: List[Expression] = []
  for item in items {
    mut changed.push(through(change, expression: item))
  }
  changed
}

fn through_statements(
  change: (Node) -> Node,
  items: List[Statement],
) -> List[Statement] {
  mut changed: List[Statement] = []
  for item in items {
    mut changed.push(through_statement(change, statement: item))
  }
  changed
}

fn map_form(form: Form, change: (Node) -> Node) -> Form {
  match form {
    Number { value } => Number { value },
    Negate { operand } => Negate {
      operand: through(change, expression: operand),
    },
    Sum { terms } => Sum { terms: through_all(change, items: terms) },
    Sequence { statements, result } => Sequence {
      statements: through_statements(change, items: statements),
      result: through(change, expression: result),
    },
  }
}

fn map_children(node: Node, change: (Node) -> Node) -> Node {
  match node {
    ExpressionNode(expression) => ExpressionNode(
      Expression {
        form: map_form(form: expression.form, change),
        note: through_optional(change, item: expression.note),
      },
    ),
    StatementNode(statement) => StatementNode(
      match statement {
        Evaluate { value } => Evaluate {
          value: through(change, expression: value),
        },
        Skip => Skip,
      },
    ),
  }
}

law through_optional_identity(_item: Option[Expression])
  holds through_optional(change: child -> child, item: _item) == _item
  by {
    match _item {
      _ => compute,
    }
  }

law through_all_identity(_items: List[Expression])
  holds through_all(change: child -> child, items: _items) == _items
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
  holds through_statements(change: child -> child, items: _items) == _items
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
  holds map_form(form: _form, change: child -> child) == _form
  by {
    match _form {
      _ => simplify by through_all_identity, through_statements_identity,
    }
  }

/// Mapping the identity over a node's children changes nothing (SPEC.md 3.1's `map_identity`, on this tree).
law map_identity(_node: Node)
  holds map_children(node: _node, change: child -> child) == _node
  by {
    match _node {
      ExpressionNode(expression) => {
        match expression {
          { form, note } => simplify by map_form_identity, through_optional_identity,
        }
      },
      StatementNode(statement) => {
        match statement {
          _ => compute,
        }
      },
    }
  }
