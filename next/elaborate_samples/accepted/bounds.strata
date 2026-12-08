//! Bounds on type parameters: methods and operators through a bound, generic impls.

contract Priced {
  fn price(self) -> Int
}

contract Named {
  fn name(self) -> String
}

contract Labelled: Named {
  fn label(self) -> String {
    self.name() + "!"
  }
}

type Item = { cost: Int, title: String }

type Invoice = { id: Int, total: Int, paid: Bool }

type Box[T] = { held: T }

impl Priced for Item {
  fn price(self) -> Int {
    self.cost
  }
}

impl Named for Item {
  fn name(self) -> String {
    self.title
  }
}

impl Labelled for Item

impl[T: Priced] Priced for Box[T] {
  fn price(self) -> Int {
    self.held.price()
  }
}

impl[T: Priced] Priced for List[T] {
  fn price(self) -> Int {
    self.fold(start: 0, combine: (sum, item) -> sum + item.price())
  }
}

fn largest[T: Ord](items: List[T], fallback: T) -> T {
  mut best := fallback
  for item in items {
    if item > best {
      best = item
    }
  }
  best
}

fn total[T: Priced](items: List[T]) -> Int {
  mut sum := 0
  for item in items {
    sum += item.price()
  }
  sum
}

fn described[T: Priced + Labelled](item: T) -> String {
  f"{item.label()} costs {item.price()}"
}

fn same[T: Eq](left, right: T) -> Bool {
  left == right
}

fn sum_of[T: Add](left, right: T) -> T {
  left + right
}

fn shown[T: Display](value: T) -> String {
  f"<{value}>"
}

fn uses() -> Int {
  item := Item { cost: 3, title: "tea" }
  boxed := Box { held: item }
  invoice := Invoice { id: 1, total: 10, paid: false }
  mut all := total(items: [item, item]) + total(items: [boxed]) + [item].price()
  all += largest(items: [1, 2, 3], fallback: 0) + sum_of(left: 1, right: 2)
  if same(left: "a", right: "b") && same(left: item, right: item) {
    all += invoice.total
  }
  all + described(item).byte_len().to_int() + shown(value: 4).byte_len().to_int()
}

/// Something with the same price costs as much.
law price_agrees[T: Priced + Eq](a, b: T)
  requires a == b
  holds a.price() == b.price()
