//! Laws and their proofs, a trait's laws, supertraits.

trait Sized {
  fn size(self) -> Int
}

trait Stack: Sized {
  fn push(mut self, _item: Int)
  fn is_empty(self) -> Bool {
    self.size() == 0
  }
  /// A stack is never smaller than nothing.
  law never_negative(a: Self)
    holds a.size() >= 0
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
      >= x by { arithmetic }
    }
  }

law append_length[T](a: List[T], b: List[T])
  holds len(a + b) == len(a) + len(b)

fn checked(numbers: List[Int]) -> Int {
  assert len(numbers + numbers) == len(numbers) + len(numbers) by append_length(a: numbers, b: numbers)
  len(numbers)
}

trait Combine: Eq {
  fn combine(self, _other: Self) -> Self
  /// Combining is associative.
  law combine_associative(_a: Self, _b: Self, _c: Self)
    holds _a.combine(_b).combine(_c) == _a.combine(_b.combine(_c))
}

/// A generic law names the laws of its bounds.
law combine_four[T: Combine](_a: T, _b: T, _c: T, _d: T)
  holds _a.combine(_b).combine(_c).combine(_d) == _a.combine(_b.combine(_c.combine(_d)))
  by {
    simplify by combine_associative
    simplify by Combine.combine_associative
    Combine.combine_associative(_a, _b, _c)
    combine_associative(_b, _c, _d)
  }
