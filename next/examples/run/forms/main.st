//! Guards, type tests, `is`, distinct types, methods, constants, records, tuples, contracts.

distinct type Meters = s64

type Positive = s64 where it > 0

pub type Money = { cents: s64 }

type NotFound = { path: String }

type Problem =
  | NotFound
  | Denied
  | Timeout { after: s64 }

let limit: s64 = 100

impl Add for Money {
  fn add(self, other: Money) -> Money {
    Money { cents: self.cents + other.cents }
  }
}

impl Money {
  pub fn doubled(self) -> Money {
    self + self
  }
  pub fn raise(mut self, _by: s64) {
    self = Money { cents: self.cents + _by }
  }
}

fn sign(_value: s64) -> String {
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

fn half(_value: Positive) -> s64
  requires _value % 2 == 0
  ensures it * 2 == _value {
  _value / 2
}

fn bump(mut counter: s64, step: s64 = 1) {
  counter = counter + step
}

fn sum_and_count(_values: List[s64]) -> (s64, s64) {
  mut sum := 0
  for value in _values {
    sum += value
  }
  (sum, _values.len())
}

fn length_of(_value: s64?) -> s64 {
  if _value is Some(inner) {
    inner
  } else {
    -1
  }
}

fn main() {
  print_line(f"{sign(0)} {sign(-4)} {sign(500)} {sign(7)}")
  print_line(explain(NotFound { path: "a.txt" }))
  print_line(explain(Denied))
  print_line(explain(Timeout { after: 3 }))
  distance := Meters(40)
  print_line(f"{distance.value + 2}")
  mut money := Money { cents: 5 }.doubled()
  mut money.raise(3)
  print_line(f"{money.cents}")
  print_line(f"{half(8)}")
  mut counter: s64 = 0
  bump(mut counter)
  bump(mut counter, step: 10)
  print_line(f"{counter}")
  (sum, count) := sum_and_count([1, 2, 3])
  print_line(f"{sum} over {count}")
  loose := { x: (1: s64), y: (2: s64) }
  print_line(f"{loose.x + loose.y}")
  print_line(f"{length_of(Some(4))} {length_of(None)}")
  flag := sum > 5 && !(count == 0) || false
  print_line(f"{flag}")
}
