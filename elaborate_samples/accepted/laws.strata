//! Laws and their proofs, a contract's laws, supercontracts.

contract Sized {
  fn size(self) -> Int
}

contract Stack: Sized {
  /// A stack is never smaller than nothing.
  law never_negative(a: Self)
    holds a.size() >= 0
  fn push(mut self, _item: Int)
  fn is_empty(self) -> Bool {
    self.size() == 0
  }
}

contract Ordered: Ord {
  fn smaller(self, other: Self) -> Bool {
    self < other || self == other
  }
}

fn double(_x: Int) -> Int {
  _x + _x
}

/// Doubling is adding twice.
law double_adds(x: Int)
  holds double(x) == x + x
  by {
    unfold double
    simplify
  }

law doubles_grow(x: Int)
  requires x >= 0
  holds double(x) >= x
  by {
    double_adds(x)
    lemma grows: x + x >= x by arithmetic
    calc {
      double(x)
      == x + x by double_adds(x)
      >= x by arithmetic
    }
  }

law append_length[T](a, b: List[T])
  holds (a + b).len() == a.len() + b.len()

fn checked(numbers: List[Int]) -> Int {
  assert (numbers + numbers).len()
    == numbers.len() + numbers.len() by append_length(a: numbers, b: numbers)
  numbers.len().to_int()
}

contract Combine: Eq {
  /// Combining is associative.
  law combine_associative(a, b, c: Self)
    holds a.combine(b).combine(c) == a.combine(b.combine(c))
  fn combine(self, _other: Self) -> Self
}

/// A generic law names the laws of its bounds.
law combine_four[T: Combine](a, b, c, d: T)
  holds a.combine(b).combine(c).combine(d) == a.combine(b.combine(c.combine(d)))
  by {
    simplify by combine_associative
    simplify by combine_associative
    combine_associative(a, b, c)
    combine_associative(a: b, b: c, c: d)
  }
