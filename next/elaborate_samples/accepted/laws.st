//! Laws and their proofs, a trait's laws, supertraits.

trait Sized {
  fn size(self) -> Int
}

trait Stack: Sized {
  /// A stack is never smaller than nothing.
  law never_negative(a: Self)
    holds a.size() >= 0
  fn push(mut self, _item: Int)
  fn is_empty(self) -> Bool {
    self.size() == 0
  }
}

trait Ordered: Ord {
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
  numbers.len()
}
