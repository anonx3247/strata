//! False laws, and true ones with proofs that don't hold up: the kernel proves none of them.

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
law append_swaps[T](a, b: List[T])
  holds a + b == b + a
  by {
    match a {
      [] => simplify,
      [head, ..rest] => {
        append_swaps(a: rest, b)
        simplify
      },
    }
  }

/// False by one.
law length_off_by_one[T](a, b: List[T])
  holds (a + b).len() == a.len() + b.len() + 1
  by {
    match a {
      [] => arithmetic,
      [head, ..rest] => {
        length_off_by_one(a: rest, b)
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
  by calc {
    double(_x)
    == _x by arithmetic
    == _x + _x by arithmetic
  }

fn main() {}

fn larger(a, b: Int) -> Int {
  if a <= b {
    b
  } else {
    a
  }
}

/// False: the larger of two numbers is not always the first.
law larger_is_the_first(a, b: Int)
  holds larger(a, b) == a
  by simplify

/// False: the second item is not the first.
law second_is_the_first(a, b: Int)
  holds [a, b].get(1) == Some(a)
  by compute

/// False: two shapes are not always the same.
law any_two_are_same(a, b: Option[Int])
  holds a == b
  by simplify

contract Twice: Eq {
  /// A value changed twice is itself.
  law same_twice(value: Self)
    holds value.again().again() == value
  fn again(self) -> Self
}

type Step =
  | Up
  | Down

impl Twice for Step {
  fn again(self) -> Step {
    Up
  }
}

/// False: the bound's law says nothing of one change.
law once_is_same[T: Twice](_value: T)
  holds _value.again() == _value
  by simplify

/// False: `Step`'s impl doesn't keep the contract's law, so no law over the bound holds at `Step`.
law up_twice(_value: Step)
  holds _value.again().again() == _value
  by once_is_same(_value)

/// False, `by auto`: neither the kernel's `auto` nor the ladder proves it.
law above_itself(a: Int)
  holds a > a
  by auto

/// A false `assert` with a written proof.
fn narrowed(low: Int, high: Int) -> Int {
  assert high - low >= 0 by arithmetic
  high - low
}

/// A record whose `==` is its own: any two are equal.
type Loose = { tag: Int }

impl Eq for Loose {
  fn eq(self, other: Loose) -> Bool {
    true
  }
}

fn agree(a, b: Loose) -> Bool {
  a == b
}

/// False: `==` on `Loose` says nothing of the tags.
law loose_equal_tags(a, b: Loose)
  requires a == b
  holds a.tag == b.tag
  by simplify

/// False, through `==` as a value: the structural equality is not `Loose`'s.
law loose_agree_tags(a, b: Loose)
  requires agree(a, b)
  holds a.tag == b.tag
  by simplify

/// False at run time: a float that is no number differs from itself.
law float_equals_itself(x: f64)
  holds x == x
  by compute

type Reading = { value: f64 }

/// False at run time, for a record holding a float.
law reading_equals_itself(reading: Reading)
  holds reading == reading
  by compute

/// False, by a call of itself at the same value: no smaller value, no induction.
law endless(n: Int)
  requires n >= 0
  holds n + 1 <= n
  by {
    endless(n)
    arithmetic
  }

/// False, by a call of itself with nothing below: the integers have no least one.
law no_floor(n: Int)
  holds n + 1 <= n
  by {
    no_floor(n: n - 1)
    arithmetic
  }
