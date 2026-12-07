//! Functions and laws written once over a bound, used at types that hold each other in lists: a list held inside its own type's group is the library's list, so one generic law serves every kind of item.

type Expression = { form: Form, note: Option[Expression] }

type Form =
  | Number { value: Int }
  | Sum { terms: List[Expression] }
  | Sequence { statements: List[Statement], result: Expression }

type Statement =
  | Evaluate { value: Expression }
  | Skip

type Node =
  | ExpressionNode(Expression)
  | StatementNode(Statement)

/// A kind of node: a value that is made a `Node` and read back from one.
contract Child: Eq {
  /// A value read back from the node made of it is the value.
  law reads_back(value, otherwise: Self)
    holds otherwise.or_from(value.node()) == value
  fn node(self) -> Node
  /// The value a node holds when it is of this kind, else `self`.
  fn or_from(self, _node: Node) -> Self
}

impl Child for Expression {
  fn node(self) -> Node {
    ExpressionNode(self)
  }
  fn or_from(self, _node: Node) -> Expression {
    match _node {
      ExpressionNode(found) => found,
      _ => self,
    }
  }
}

impl Child for Statement {
  fn node(self) -> Node {
    StatementNode(self)
  }
  fn or_from(self, _node: Node) -> Statement {
    match _node {
      StatementNode(found) => found,
      _ => self,
    }
  }
}

/// `change` applied to an item; a result of another kind leaves the item as it was.
fn through[T: Child](change: (Node) -> Node, item: T) -> T {
  item.or_from(change(item.node()))
}

fn through_all[T: Child](change: (Node) -> Node, items: List[T]) -> List[T] {
  mut changed: List[T] = []
  for item in items {
    mut changed.push(through(change, item))
  }
  changed
}

fn map_form(form: Form, change: (Node) -> Node) -> Form {
  match form {
    Number { value } => Number { value },
    Sum { terms } => Sum { terms: through_all(change, items: terms) },
    Sequence { statements, result } => Sequence {
      statements: through_all(change, items: statements),
      result: through(change, item: result),
    },
  }
}

/// An item passed through the identity is itself, for every kind of item.
law through_identity[T: Child](_item: T)
  holds through(change: child -> child, item: _item) == _item
  by simplify

/// Items passed through the identity are themselves: one law for every kind of item.
law through_all_identity[T: Child](_items: List[T])
  holds through_all(change: child -> child, items: _items) == _items
  by {
    match _items {
      [] => compute,
      [head, ..rest] => {
        through_all_identity(rest)
        simplify by through_identity
      },
    }
  }

/// The generic law at two types of one group, each list a field of the group.
law map_form_identity(_form: Form)
  holds map_form(form: _form, change: child -> child) == _form
  by {
    match _form {
      _ => simplify by through_all_identity, through_identity,
    }
  }

/// The generic law called at a type.
law expressions_through_identity(_items: List[Expression])
  holds through_all(change: child -> child, items: _items) == _items
  by through_all_identity(_items)
