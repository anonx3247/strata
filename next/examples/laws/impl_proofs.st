//! An impl proves a law of its contract with a written proof, where `auto` alone would not find one.

/// The items, each put back in its place.
fn rebuilt(items: []Int) -> []Int {
  match items {
    [] => [],
    [head, ..rest] => [head] + rebuilt(items: rest),
  }
}

law rebuilt_is_same(items: []Int)
  holds rebuilt(items) == items
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        rebuilt_is_same(items: rest)
        simplify
      },
    }
  }

type Shelf = { items: []Int }

/// A value with a copy of itself that is the same value.
contract Copied: Eq {
  law copy_is_same(value: Self)
    holds value.copy() == value
  fn copy(self) -> Self
}

impl Copied for Shelf {
  law copy_is_same by {
    match value {
      _ => simplify by rebuilt_is_same,
    }
  }
  fn copy(self) -> Shelf {
    Shelf { items: rebuilt(items: self.items) }
  }
}

/// Each item's copy.
fn all_copied[T: Copied](items: []T) -> []T {
  match items {
    [] => [],
    [head, ..rest] => [head.copy()] + all_copied(items: rest),
  }
}

law all_copied_is_same[T: Copied](items: []T)
  holds all_copied(items) == items
  by {
    match items {
      [] => compute,
      [head, ..rest] => {
        all_copied_is_same(items: rest)
        simplify
      },
    }
  }

law shelves_copied(shelves: []Shelf)
  holds all_copied(items: shelves) == shelves
  by simplify by all_copied_is_same
