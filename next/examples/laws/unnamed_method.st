//! A law over a bound, used by `simplify` at an impl, when the law's statement names one of the contract's two methods.

/// The items, each put back in its place.
fn put_back(items: []Int) -> []Int {
  match items {
    [] => [],
    [head, ..rest] => [head] + put_back(items: rest),
  }
}

law put_back_is_same(items: []Int)
  holds put_back(items) == items
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        put_back_is_same(items: rest)
        simplify
      },
    }
  }

type Crate = { items: []Int }

/// A value with a count, and a tidied form that is the same value.
contract Tidy: Eq {
  law tidied_is_same(value: Self)
    holds value.tidied() == value
  fn count(self) -> Int
  fn tidied(self) -> Self
}

impl Tidy for Crate {
  law tidied_is_same by {
    match value {
      _ => simplify by put_back_is_same,
    }
  }
  fn count(self) -> Int {
    self.items.len().to_int()
  }
  fn tidied(self) -> Crate {
    Crate { items: put_back(items: self.items) }
  }
}

/// Each item tidied.
fn all_tidied[T: Tidy](items: []T) -> []T {
  match items {
    [] => [],
    [head, ..rest] => [head.tidied()] + all_tidied(items: rest),
  }
}

law all_tidied_is_same[T: Tidy](items: []T)
  holds all_tidied(items) == items
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        all_tidied_is_same(items: rest)
        simplify
      },
    }
  }

law crates_tidied(crates: []Crate)
  holds all_tidied(items: crates) == crates
  by simplify by all_tidied_is_same
