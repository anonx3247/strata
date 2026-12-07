//! A law proven by the kernel, kept, and found again when what its proof read changes: `tools/kernel-check.sh` verifies this package, changes `rebuilt` and `Shelf`'s `copy` so the laws are false, and verifies again.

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

/// A law that reads `rebuilt` through another law only.
law rebuilt_twice(items: []Int)
  holds rebuilt(items: rebuilt(items)) == items
  by simplify by rebuilt_is_same

type Shelf = { items: []Int }

/// A value with a copy of itself that is the same value.
contract Copied: Eq {
  law copy_is_same(value: Self)
    holds value.copy() == value
  fn copy(self) -> Self
}

impl Copied for Shelf {
  fn copy(self) -> Shelf {
    Shelf { items: self.items }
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

/// A law that reads `Shelf`'s impl through a generic law only.
law shelves_copied(shelves: []Shelf)
  holds all_copied(items: shelves) == shelves
  by simplify by all_copied_is_same
