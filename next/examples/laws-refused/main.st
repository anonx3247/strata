//! False laws, and true ones with proofs that don't hold up: the kernel proves none of them.

type Tree[T] =
  | Leaf
  | Node { left: Tree[T], value: T, right: Tree[T] }

fn mirror[T](_tree: Tree[T]) -> Tree[T] {
  match _tree {
    Leaf => Leaf,
    Node { left, value, right } => Node { left: mirror(right), value, right: mirror(left) },
  }
}

fn double(_x: Int) -> Int {
  _x + _x
}

/// False: a mirrored tree is another tree.
law mirror_is_identity[T](_tree: Tree[T])
  holds mirror(_tree) == _tree
  by {
    match _tree {
      Leaf => compute,
      Node { left, value, right } => {
        mirror_is_identity(left)
        mirror_is_identity(right)
        simplify
      },
    }
  }

/// False: appending is not commutative.
law append_swaps[T](_a, _b: List[T])
  holds _a + _b == _b + _a
  by {
    match _a {
      [] => simplify,
      [head, ..rest] => {
        append_swaps(rest, _b)
        simplify
      },
    }
  }

/// False by one.
law length_off_by_one[T](_a, _b: List[T])
  holds len(_a + _b) == len(_a) + len(_b) + 1
  by {
    match _a {
      [] => arithmetic,
      [head, ..rest] => {
        length_off_by_one(rest, _b)
        simplify
        arithmetic
      },
    }
  }

/// False: doubling changes a number.
law double_is_same(_x: Int)
  holds double(_x) == _x
  by {
    unfold double
    arithmetic
  }

/// False for a negative number: the law lacks its `requires`.
law negative_grows(_x: Int)
  holds _x <= double(_x)
  by arithmetic

/// False, and `auto` says so by proving nothing.
law off_by_one(_x: Int)
  holds _x == _x + 1
  by auto

/// False, with no proof: the kernel's `auto` is asked and fails.
law off_by_two(_x: Int)
  holds _x == _x + 2

/// True, and proven by no oracle: none is connected.
law square_is_not_negative(_x: Int)
  holds _x * _x >= 0
  by nonlinear

/// True, with a proof that names a law that is not proven.
law wrong_fact(_x: Int)
  holds double(_x) + 0 == _x + _x
  by off_by_one(_x)

/// True, with a chain whose link is false.
law broken_chain(_x: Int)
  holds double(_x) == _x + _x
  by {
    calc {
      double(_x)
      == _x by arithmetic
      == _x + _x by arithmetic
    }
  }

fn main() {
}

fn larger(_a: Int, _b: Int) -> Int {
  if _a <= _b {
    _b
  } else {
    _a
  }
}

/// False: the larger of two numbers is not always the first.
law larger_is_the_first(_a: Int, _b: Int)
  holds larger(_a, _b) == _a
  by simplify

/// False: the second item is not the first.
law second_is_the_first(_a: Int, _b: Int)
  holds get([_a, _b], 1) == Some(_a)
  by compute

/// False: two shapes are not always the same.
law any_two_are_same(_a: Option[Int], _b: Option[Int])
  holds _a == _b
  by simplify
