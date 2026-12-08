//! `for` over anything `Iterable`, a program's own iterator, the lazy adapters, alternatives that bind.

type Countdown = { from: Int }

type Steps = { left: Int }

impl Iterator[Int] for Steps {
  fn next(mut self) -> Option[Int] {
    if self.left <= 0 {
      return None
    }
    self.left -= 1
    self.left
  }
}

impl Iterable[Int] for Countdown {
  fn iter(self) -> Iterator[Int] {
    Steps { left: self.from }
  }
}

type Shape =
  | Circle(Int)
  | Square(Int)
  | Empty

fn sum(countdown: Countdown) -> Int {
  mut total := 0
  for step in countdown {
    total += step
  }
  for step in countdown.iter() {
    total += step
  }
  total
}

fn all_kinds(
  numbers: List[Int],
  names: Set[String],
  ages: Dict[String, Int],
) -> Int {
  mut total := 0
  for number in numbers {
    total += number
  }
  for name in names {
    total += name.byte_len().to_int()
  }
  for (name, age) in ages {
    total += age + name.byte_len().to_int()
  }
  for index in 0..3 {
    total += index
  }
  for index in 1..=3 {
    total += index
  }
  total
}

fn lazy(numbers: List[Int]) -> List[Int] {
  mut first := numbers
    .iter()
    .map(number -> number * 2)
    .filter(number -> number > 2)
    .take(3)
  mut first.collect()
}

fn size(shape: Shape) -> Int {
  match shape {
    Circle(length) | Square(length) => length,
    Empty => 0,
  }
}

fn hashed(shape: Shape, name: String) -> u64 {
  shape.hash() ^ name.hash()
}

/// A mock of a contract does nothing.
test mocked {
  mut steps := mock Iterator[Int]
  assert mut steps.next() == None
}

contract Sink {
  fn put(mut self, _item: Int)
  fn count(self) -> Int
  fn last(self) -> Option[Int]
  fn flush(mut self) -> Result[(), String]
}

/// A do-nothing mock gives each result's zero.
test zeros {
  mut sink := mock Sink
  mut sink.put(1)
  assert sink.count() == 0
  assert sink.last() == None
}

/// A contract above `Iterable` goes through its own values: the item type is the one the contract writes for the contract above it.
contract Summed[T]: Iterable[T] {
  fn count_where(self, _keep: (T) -> Bool) -> Int {
    mut count := 0
    for item in self {
      if _keep(item) {
        count += 1
      }
    }
    count
  }
}

/// A `for` over a type parameter takes its item type from the bound.
fn total_of[C: Iterable[Int]](items: C) -> Int {
  mut total := 0
  for item in items {
    total += item
  }
  total
}
