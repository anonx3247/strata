//! Guards, type tests, `is`, distinct types, methods, constants, records, tuples, contracts.

use std.io.Console

distinct type Meters = Int

type Positive = Int where it > 0

pub type Money = { cents: Int }

type NotFound = { path: String }

type Problem =
  | NotFound
  | Denied
  | Timeout { after: Int }

let limit: Int = 100

impl Add for Money {
  fn add(self, other: Money) -> Money {
    Money { cents: self.cents + other.cents }
  }
}

impl Money {
  pub fn doubled(self) -> Money {
    self + self
  }
  pub fn raise(mut self, _by: Int) {
    self = Money { cents: self.cents + _by }
  }
}

fn sign(_value: Int) -> String {
  match _value {
    0 => "zero",
    n where n < 0 => "negative",
    n where n > limit => "large",
    _ => "positive",
  }
}

fn explain(_problem: Problem) -> String {
  match _problem {
    found: NotFound => f"no {found.path}",
    Denied => "denied",
    Timeout { after } => f"late by {after}",
  }
}

fn half(_value: Positive where it % 2 == 0) -> Int
  ensures it * 2 == _value {
  _value / 2
}

fn bump(mut counter: Int, step: Int = 1) {
  counter += step
}

fn sum_and_count(_values: List[Int]) -> (Int, Int) {
  mut sum := 0
  for value in _values {
    sum += value
  }
  (sum, _values.len().to_int())
}

fn length_of(_value: Option[Int]) -> Int {
  if _value is Some(inner) {
    inner
  } else {
    -1
  }
}

fn main(cap console: Console) {
  console.print(f"{sign(0)} {sign(-4)} {sign(500)} {sign(7)}")
  console.print(explain(NotFound { path: "a.txt" }))
  console.print(explain(Denied))
  console.print(explain(Timeout { after: 3 }))
  distance := Meters(40)
  console.print(f"{distance.value + 2}")
  mut money := Money { cents: 5 }.doubled()
  mut money.raise(3)
  console.print(f"{money.cents}")
  console.print(f"{half(8)}")
  mut counter := 0
  bump(mut counter)
  bump(mut counter, step: 10)
  console.print(f"{counter}")
  (sum, count) := sum_and_count([1, 2, 3])
  console.print(f"{sum} over {count}")
  loose := { x: 1, y: 2 }
  console.print(f"{loose.x + loose.y}")
  console.print(f"{length_of(4)} {length_of(None)}")
  flag := sum > 5 && count != 0 || false
  console.print(f"{flag}")
}

law half_doubles(n: Positive)
  requires n % 2 == 0
  holds half(n) * 2 == n

test sign_of_zero {
  assert sign(0) == "zero"
}
