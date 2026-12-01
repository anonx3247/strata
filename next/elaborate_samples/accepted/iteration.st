//! `for` over anything `Iterable`, a program's own iterator, the lazy adapters, alternatives that bind.

type Countdown = { from: Int }

type Steps = { left: Int }

impl Iterator[Int] for Steps {
  fn next(mut self) -> Option[Int] {
    if self.left <= 0 {
      return None
    }
    mut self.left -= 1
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
    total += name.byte_len()
  }
  for (name, age) in ages {
    total += age + name.byte_len()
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
  doubled := mapped(source: numbers.iter(), change: number -> number * 2)
  large := filtered(source: doubled, keep: number -> number > 2)
  mut first := taken(source: large, count: 3)
  collected(mut first)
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

/// A mock of a trait does nothing.
test mocked {
  mut steps := mock Iterator[Int]
  assert mut steps.next() == None
}

trait Sink {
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
