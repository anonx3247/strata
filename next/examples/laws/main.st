//! Laws with written proofs, proven by the kernel from this text.

type Tree[T] =
  | Leaf
  | Node { left: Tree[T], value: T, right: Tree[T] }

fn mirror[T](_tree: Tree[T]) -> Tree[T] {
  match _tree {
    Leaf => Leaf,
    Node { left, value, right } => Node { left: mirror(right), value, right: mirror(left) },
  }
}

fn size[T](_tree: Tree[T]) -> Int {
  match _tree {
    Leaf => 0,
    Node { left, right, .. } => size(left) + 1 + size(right),
  }
}

fn map_tree[T, U](_tree: Tree[T], _change: (T) -> U) -> Tree[U] {
  match _tree {
    Leaf => Leaf,
    Node { left, value, right } => Node { left: map_tree(left, _change), value: _change(value), right: map_tree(right, _change) },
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
  holds map_tree(_tree, x -> x) == _tree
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
law append_associative[T](_a, _b, _c: List[T])
  holds (_a + _b) + _c == _a + (_b + _c)
  by {
    match _a {
      [] => simplify,
      [head, ..rest] => {
        append_associative(rest, _b, _c)
        simplify
      },
    }
  }

/// The length of two lists appended is the sum of their lengths.
law append_length[T](_a, _b: List[T])
  holds len(_a + _b) == len(_a) + len(_b)
  by {
    match _a {
      [] => arithmetic,
      [head, ..rest] => {
        append_length(rest, _b)
        simplify
        arithmetic
      },
    }
  }

type Shape =
  | Circle { radius: Int }
  | Rectangle { width: Int, height: Int }
  with { label: String }

fn renamed(_shape: Shape, _label: String) -> Shape {
  match _shape {
    Circle { radius, .. } => Circle { label: _label, radius },
    Rectangle { width, height, .. } => Rectangle { label: _label, width, height },
  }
}

/// A renamed shape has the name given.
law renamed_label(_shape: Shape, _label: String)
  holds renamed(_shape, _label).label == _label
  by {
    match _shape {
      Circle { .. } => compute,
      Rectangle { .. } => compute,
    }
  }

trait Combine: Eq {
  fn combine(self, _other: Self) -> Self
  /// Combining is associative.
  law combine_associative(_a: Self, _b: Self, _c: Self)
    holds _a.combine(_b).combine(_c) == _a.combine(_b.combine(_c))
}

/// Four values combined from the left are the four combined from the right: from the trait's law alone, for every type.
law combine_four[T: Combine](_a, _b, _c, _d: T)
  holds _a.combine(_b).combine(_c).combine(_d) == _a.combine(_b.combine(_c.combine(_d)))
  by {
    simplify
  }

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
  holds or_zero(Some(_x)) == _x
  by compute

/// With no proof, the kernel's `auto` is asked.
law double_of_zero()
  holds double(0) == 0

fn main() {
}
