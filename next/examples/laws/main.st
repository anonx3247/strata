//! Laws with written proofs, proven by the kernel from this text.

type Tree[T] =
  | Leaf
  | Node { left: Tree[T], value: T, right: Tree[T] }

fn mirror[T](_tree: Tree[T]) -> Tree[T] {
  match _tree {
    Leaf => Leaf,
    Node { left, value, right } => Node {
      left: mirror(right),
      value,
      right: mirror(left),
    },
  }
}

fn size[T](_tree: Tree[T]) -> Int {
  match _tree {
    Leaf => 0,
    Node { left, right, .. } => size(left) + 1 + size(right),
  }
}

fn map_tree[T, U](tree: Tree[T], change: (T) -> U) -> Tree[U] {
  match tree {
    Leaf => Leaf,
    Node { left, value, right } => Node {
      left: map_tree(tree: left, change),
      value: change(value),
      right: map_tree(tree: right, change),
    },
  }
}

/// Mirroring twice gives the tree back.
law mirror_twice[T](_tree: Tree[T])
  holds mirror(mirror(_tree)) == _tree
  by {
    match _tree {
      Leaf => compute,
      Node { left, value, right } => {
        mirror_twice(left)
        mirror_twice(right)
        simplify
      },
    }
  }

/// Mapping the identity changes nothing.
law map_identity[T](_tree: Tree[T])
  holds map_tree(tree: _tree, change: x -> x) == _tree
  by {
    match _tree {
      Leaf => compute,
      Node { left, value, right } => {
        map_identity(left)
        map_identity(right)
        simplify
      },
    }
  }

/// A mirrored tree has as many nodes.
law mirror_keeps_size[T](_tree: Tree[T])
  holds size(mirror(_tree)) == size(_tree)
  by {
    match _tree {
      Leaf => compute,
      Node { left, value, right } => {
        mirror_keeps_size(left)
        mirror_keeps_size(right)
        simplify
        arithmetic
      },
    }
  }

/// Appending is associative.
law append_associative[T](a, b, c: List[T])
  holds a + b + c == a + (b + c)
  by {
    match a {
      [] => simplify,
      [head, ..rest] => {
        append_associative(a: rest, b, c)
        simplify
      },
    }
  }

/// The length of two lists appended is the sum of their lengths.
law append_length[T](a, b: List[T])
  holds (a + b).len() == a.len() + b.len()
  by {
    match a {
      [] => arithmetic,
      [head, ..rest] => {
        append_length(a: rest, b)
        simplify
        arithmetic
      },
    }
  }

type Shape =
  | Circle { radius: Int }
  | Rectangle { width: Int, height: Int }
  with { label: String }

fn renamed(shape: Shape, label: String) -> Shape {
  match shape {
    Circle { radius, .. } => Circle { label, radius },
    Rectangle { width, height, .. } => Rectangle { label, width, height },
  }
}

/// A renamed shape has the name given.
law renamed_label(shape: Shape, label: String)
  holds renamed(shape, label).label == label
  by {
    match shape {
      Circle { .. } => compute,
      Rectangle { .. } => compute,
    }
  }

contract Combine: Eq {
  /// Combining is associative.
  law combine_associative(a, b, c: Self)
    holds a.combine(b).combine(c) == a.combine(b.combine(c))
  fn combine(self, _other: Self) -> Self
}

/// Four values combined from the left are the four combined from the right: from the contract's law alone, for every type.
law combine_four[T: Combine](a, b, c, d: T)
  holds a.combine(b).combine(c).combine(d) == a.combine(b.combine(c.combine(d)))
  by simplify

fn double(_x: Int) -> Int {
  _x + _x
}

/// Doubling is adding twice.
law double_adds(_x: Int)
  holds double(_x) == _x + _x
  by {
    unfold double
    simplify
  }

/// A number that isn't negative is at most its double: a fact, a lemma and a chain.
law doubles_grow(_x: Int)
  requires _x >= 0
  holds _x <= double(_x)
  by {
    double_adds(_x)
    lemma grows: _x <= _x + _x by arithmetic
    calc {
      _x
      <= _x + _x by grows
      == double(_x) by simplify
    }
  }

/// A natural number's refinement is a hypothesis.
law successor_is_positive(_n: Natural)
  holds _n + 1 >= 1
  by arithmetic

fn negated(_flag: Bool) -> Bool {
  if _flag {
    false
  } else {
    true
  }
}

/// Negating twice changes nothing: a proof by `if`.
law negated_twice(_flag: Bool)
  holds negated(negated(_flag)) == _flag
  by {
    if _flag {
      simplify
    } else {
      simplify
    }
  }

fn or_zero(_value: Option[Int]) -> Int {
  match _value {
    Some(found) => found,
    None => 0,
  }
}

/// Core's `Option` is a sum like any other.
law or_zero_of_some(_x: Int)
  holds or_zero(_x) == _x
  by compute

/// With no proof, the kernel's `auto` is asked.
law double_of_zero()
  holds double(0) == 0

fn main() {}

/// A law `by auto` that the kernel's `auto` leaves open: the ladder proves it.
law positive_product(a, b: Int)
  requires a > 0 && b > 0
  holds a * b > 0
  by auto

/// An `assert` with a written proof, about the parameters: the kernel proves it.
fn spread(low, high: Int) -> Int
  requires high >= low {
  assert high - low >= 0 by arithmetic
  high - low
}

/// Induction over an integer: the proof calls the law at a smaller value from 0 up, which the kernel reads as strong induction.
law doubled_at_least(n, start: Int)
  requires n >= 0 && start >= 0
  holds n + n + start >= n
  by {
    if n <= 0 {
      arithmetic
    } else {
      doubled_at_least(n: n - 1, start)
      arithmetic
    }
  }
