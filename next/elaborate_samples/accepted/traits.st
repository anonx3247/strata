//! Traits, impls, own methods and operators on a program's types.

pub type Money = { pub cents: s64 }

trait Priced {
  fn price(self) -> Money
  fn doubled(self) -> Money {
    self.price() + self.price()
  }
}

impl Add for Money {
  fn add(self, other: Money) -> Money {
    Money { cents: self.cents + other.cents }
  }
}

impl Mul[s64, Money] for Money {
  fn mul(self, other: s64) -> Money {
    Money { cents: self.cents * other }
  }
}

impl Money {
  pub fn zero() -> Money {
    Money { cents: 0 }
  }
  pub fn is_zero(self) -> Bool {
    self.cents == 0
  }
  fn raise(mut self, amount: s64) {
    mut self.cents = self.cents + amount
  }
}

type Item = { name: String, cost: Money }

impl Priced for Item {
  fn price(self) -> Money {
    self.cost
  }
}

fn bill(items: List[Item]) -> Money {
  mut sum := Money.zero()
  for item in items {
    sum = sum + item.price() * 2
  }
  mut sum.raise(amount: 1)
  sum
}

fn free(item: Item) -> Bool {
  item.doubled().is_zero()
}

fn largest[T](items: List[T], fallback: T) -> T {
  items.get(0) or fallback
}

fn pick() -> s64 {
  largest(items: [1, 2, 3], fallback: 0)
}

/// Adding nothing changes nothing.
test adding_zero {
  money := Money { cents: 3 }
  assert money + Money.zero() == money
}
