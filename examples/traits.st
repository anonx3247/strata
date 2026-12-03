/// A line for a receipt. Anything that can be described and priced gets
/// `summary` for free; implementing it requires `Describe` and `Priced`.
trait Summary: Describe + Priced {
  fn summary(self) -> String {
    f"{self.describe()}: {self.price()}c"
  }
}

/// A human-readable one-liner, never empty: the result's type says so.
trait Describe {
  fn describe(self) -> NonEmptyString
}

// Traits describe what a *type* can do; the implementation is chosen by the
// type of the value. A type can implement any number of traits: the
// relationships form a graph, not a hierarchy.

/// Something with a price in cents.
trait Priced {
  fn price(self) -> Natural
}

type Bundle = { items: NonEmpty[Item], discount: Int where 0 <= it && it <= 50 }

type Item = { name: NonEmptyString, cents: Natural }

/// A stock-keeping unit: a separate type, so it can't be confused with any
/// other string.
distinct type Sku = String
  where matches(it, "[A-Z]{3}-[0-9]{1,4}")

type Money = { cents: Int }

/// A starting value. A method without `self` is called on a type:
/// `Money.empty()`, or `T.empty()` in generic code.
trait Empty: Combine {
  fn empty() -> Self
  law identity(a: Self): Self.empty().combine(a) == a
}

/// Combining two values of the same kind into one.
trait Combine {
  fn combine(self, other: Self) -> Self
  law associative(a: Self, b: Self, c: Self):
    a.combine(b).combine(c) == a.combine(b.combine(c))
}

/// Wrong on purpose: averaging is not associative, and `verify` says so.
type Midpoint = { at: Int }

/// A queue with room for a fixed number of items. Its models say what any
/// implementation means: the items it holds, oldest first, and its room.
/// The contracts are written over them, so each implementation is proven
/// against them and code taking a `Bounded` is proven through them alone.
trait Bounded {
  model items: List[Int]
  model room: Positive
  invariant len(self.items) <= self.room
  ensures self.room == old self.room

  /// How many items it holds.
  fn size(self) -> Natural
    ensures it == len(self.items)
  /// How many it can hold.
  fn capacity(self) -> Positive
    ensures it == self.room
  /// Adds `x` at the back if there is room, and says whether it did.
  fn put(mut self, x: Int) -> Bool
    ensures it == (old len(self.items) < self.room)
    ensures self.items == if it {
      old self.items + [x]
    } else {
      old self.items
    }
}

/// A `Bounded` queue kept in a list.
type Slots = { held: List[Int], limit: Positive }

/// A type can also have methods of its own, with no trait. One without
/// `self` is called on the type: `Item.free("napkin")`.
impl Item {
  fn free(name: NonEmptyString) -> Item {
    Item { name, cents: 0 }
  }

  fn discounted(self, percent: Int where 0 <= it && it <= 100) -> Item {
    Item { ..self, cents: self.cents * (100 - percent) / 100 }
  }
}

impl Priced for Item {
  fn price(self) -> Natural {
    self.cents
  }
}

impl Describe for Item {
  fn describe(self) -> NonEmptyString {
    self.name
  }
}

impl Summary for Item {}

impl Priced for Bundle {
  fn price(self) -> Natural {
    sum(self.items.map(price)) * (100 - self.discount) / 100
  }
}

impl Describe for Bundle {
  fn describe(self) -> NonEmptyString {
    "bundle of " + join(self.items.map(describe), ", ")
  }
}

impl Summary for Bundle {}

/// Traits can be implemented for built-in types too.
impl Describe for Int {
  fn describe(self) -> NonEmptyString {
    f"the number {self}"
  }
}

impl Describe for Sku {
  fn describe(self) -> NonEmptyString {
    f"SKU {self.value}"
  }
}

impl Combine for Money {
  fn combine(self, other: Self) -> Self {
    Money { cents: self.cents + other.cents }
  }
}

/// One implementation for every list, whatever its elements.
impl[T] Combine for List[T] {
  fn combine(self, other: Self) -> Self {
    self + other
  }
}

impl Empty for Money {
  fn empty() -> Money {
    Money { cents: 0 }
  }
}

impl[T] Empty for List[T] {
  fn empty() -> List[T] {
    []
  }
}

/// Like `combine_all`, but an empty list is fine: it gives `T.empty()`.
fn combine_any[T: Empty](xs: List[T]) -> T {
  fold(xs, T.empty(), (acc, x) -> acc.combine(x))
}

impl Combine for Midpoint {
  fn combine(self, other: Self) -> Self {
    Midpoint { at: (self.at + other.at) / 2 }
  }
}

/// Generic code states what it needs from a type, nothing more.
fn receipt[T: Summary](lines: List[T]) -> List[String] {
  lines.map(summary)
}

fn total[T: Priced](xs: List[T]) -> Natural {
  sum(xs.map(price))
}

fn combine_all[T: Combine](first: T, rest: List[T]) -> T {
  fold(rest, first, (acc, x) -> acc.combine(x))
}

impl Bounded for Slots {
  model items = self.held
  model room = self.limit

  fn size(self) -> Natural {
    len(self.held)
  }

  fn capacity(self) -> Positive {
    self.limit
  }

  fn put(mut self, x: Int) -> Bool {
    if len(self.held) >= self.limit {
      return false
    }
    mut self.held.push(x)
    true
  }
}

/// The room left in any `Bounded` queue. Never negative: the trait's
/// invariant holds for every value of it.
fn room_left(q: Bounded) -> Natural {
  q.capacity() - q.size()
}

test "a full queue refuses more" {
  mut q := Slots { held: [], limit: 2 }
  assert mut q.put(1)
  assert mut q.put(2)
  assert !mut q.put(3)
  assert q.held == [1, 2] && room_left(q) == 0
}

test "default methods, supertraits and generic bounds" {
  tea := Item { name: "tea", cents: 450 }
  cake := Item { name: "cake", cents: 300 }
  assert tea.summary() == "tea: 450c"
  assert receipt([tea, cake]) == ["tea: 450c", "cake: 300c"]
  b := Bundle { items: [tea, cake], discount: 10 }
  assert b.summary() == "bundle of tea, cake: 675c"
  assert total([tea, cake]) == 750
  assert 42.describe() == "the number 42"
  assert Item.free("napkin").price() == 0
  assert tea.discounted(20).summary() == "tea: 360c"
  assert Sku("TEA-7").describe() == "SKU TEA-7"
}

test "one generic function, several implementations" {
  assert combine_all(
    Money { cents: 1 },
    [Money { cents: 2 }, Money { cents: 3 }],
  ) == Money { cents: 6 }
  assert combine_all([1], [[2, 3], [4]]) == [1, 2, 3, 4]
  let no_money: List[Money] = []
  assert combine_any(no_money) == Money.empty()
  assert combine_any([[1], [2, 3]]) == [1, 2, 3]
}
