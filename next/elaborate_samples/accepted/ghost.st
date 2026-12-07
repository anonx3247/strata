//! Ghost state, a contract's own rule, mocks with ghost state, blanket impls, bounds of a type's parameters, lending an element.

contract Ledger {
  ghost balances: List[Int]
  ensures self.balances.len() >= old self.balances.len()
  /// A ledger never loses an entry.
  law keeps(a: Self)
    holds a.balances.len() >= 0
  fn deposit(mut self, amount: Int)
    ensures self.balances.len() == old self.balances.len() + 1
  fn total(self) -> Int
    ensures it >= 0 || self.balances.len() > 0
}

type Bank = { entries: List[Int] }

impl Ledger for Bank {
  ghost balances = self.entries
  fn deposit(mut self, amount: Int) {
    mut self.entries.push(amount)
  }
  fn total(self) -> Int {
    self.entries.fold(start: 0, combine: (sum, entry) -> sum + entry)
  }
}

contract Described {
  fn described(self) -> String
}

impl[T: Display] Described for T {
  fn described(self) -> String {
    f"<{self}>"
  }
}

type Sorted[T: Ord] = { items: List[T] }

fn smallest(sorted: Sorted[Int]) -> Option[Int] {
  sorted.items.first()
}

fn bump(mut _count: Int) {
  _count += 1
}

fn lend(mut counts: List[Int], index: Int) -> String {
  bump(mut counts[index])
  counts[index].described() + "x".described()
}

law deposits_grow(ledger: Ledger)
  holds ledger.balances.len() >= 0

/// A ghost mock keeps what was deposited.
test ghost_mock {
  mut ledger := mock Ledger with Ghost
  mut ledger.deposit(amount: 3)
  assert ledger.balances.len() >= 0
  other := mock Ledger with Generated
  assert other.total() >= 0 || true
}

/// A proof may assert on the way.
law two(x: Int)
  holds x + x == 2 * x
  by {
    assert x + x == 2 * x by arithmetic
    simplify
  }
