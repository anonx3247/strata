//! Contracts, named results, generics, closures, structural records, conversions, constants.

/// The largest count a page holds.
pub let page_size: s64 = 50
let lowest: s8 = -128

pub type Pair[A, B] = { pub first: A, pub second: B }

pub type Change[T] =
  | Keep
  | Replace(T)

type Tree =
  | Leaf
  | Node { left: Tree, value: s64, right: Tree }

type Entry =
  | File { size: s64 }
  | Folder { entries: List[Entry] }
  with { name: String }

distinct type UserId = s64

pub fn clamp(_x: s64, low: s64, high: s64) -> s64
  requires low <= high
  ensures low <= it <= high {
  if _x < low {
    low
  } else if _x > high {
    high
  } else {
    _x
  }
}

fn divide(_n: s64, divisor: s64) -> (quotient: s64, remainder: s64)
  requires divisor != 0
  ensures quotient * divisor + remainder == _n {
  (_n / divisor, _n % divisor)
}

fn swap[A, B](pair: Pair[A, B]) -> Pair[B, A] {
  Pair { first: pair.second, second: pair.first }
}

fn patched(before: s64, change: Change[s64]) -> s64 {
  match change {
    Keep => before,
    Replace(value) => value,
  }
}

fn replace_with_three() -> s64 {
  patched(before: 1, change: 3)
}

fn sum(_tree: Tree) -> s64 {
  match _tree {
    Leaf => 0,
    Node { left, value, right } => sum(left) + value + sum(right),
  }
}

fn size(_entry: Entry) -> s64 {
  match _entry {
    File { size, .. } => size,
    Folder { entries, .. } => entries.fold(0, (total, inner) -> total + size(inner)),
  }
}

fn origin() -> ({ x: s64, y: s64 }) {
  { x: 0, y: 0 }
}

fn across(point: { x: s64, .. }) -> s64 {
  point.x
}

fn use_open() -> s64 {
  across(point: origin())
}

fn user(id: s64) -> UserId {
  UserId(id)
}

fn same_user(left: UserId, right: UserId) -> Bool {
  left == right
}

fn adder(amount: s64) -> (s64) -> s64 {
  value -> value + amount
}

fn add_three(value: s64) -> s64 {
  add := adder(amount: 3)
  add(value)
}

fn maker() -> (s64) -> Option[s64] {
  Some
}

fn nothing() -> Option[String] {
  None
}

fn text_or_empty(value: Option[String]) -> String {
  if value is Some(text) && byte_len(text) > 0 {
    text
  } else {
    ""
  }
}

fn count_to(limit: s64) -> s64 {
  mut index: s64 = 0
  loop {
    if index >= limit {
      break
    }
    index += 1
  }
  index
}

fn widen(small: u8, medium: u32) -> s64 {
  s64(small) + s64(medium) + s64(page_size)
}

fn narrow(value: s64) -> u8 {
  u8(value) except 0
}

fn literal_conversion() -> u8 {
  u8(5)
}

fn flags(left: Bool, right: Bool) -> Bool {
  mut done := false
  done = left && !right || (left ==> right)
  done
}

fn words() -> Set[String] {
  Set { "a", "b" }
}

fn ages() -> Dict[String, s64] {
  Dict { "ada": 36, "alan": 41 }
}

fn age(name: String) -> s64 {
  ages()[name]
}

fn joined(parts: List[String]) -> String {
  join(parts, ", ") + "."
}

fn head_and_rest(numbers: List[s64]) -> s64 {
  match numbers {
    [] => 0,
    [only] => only,
    [first, ..rest] => first + len(rest),
  }
}

fn classify(number: s64) -> String {
  match number {
    0 => "zero",
    1 | 2 => "small",
    _ => "large",
  }
}

fn pipeline(numbers: List[s64]) -> s64 {
  numbers.filter(number -> number > 0).map(number -> number * 2).fold(0, (total, number) -> total + number)
}

fn bytes_of(text: String) -> s64 {
  mut total: s64 = 0
  mut offset: s64 = 0
  while offset < text.byte_len()
    invariant offset >= 0 {
    total += s64(text.byte_at(offset))
    offset += 1
  }
  total
}

fn fail() -> Never {
  panic("unreachable")
}

/// Clamping is idempotent.
law clamp_twice(x: s64, low: s64, high: s64)
  requires low <= high
  holds clamp(clamp(x, low, high), low, high) == clamp(x, low, high)

fn entry_name(entry: Entry) -> String {
  entry.name
}

type Job =
  | Queued
  | Running { worker: s64 }
  with { id: s64 }

fn queued() -> Job {
  Queued { id: 1 }
}

fn worker(job: Job) -> s64 {
  match job {
    Queued => job.id,
    Running { worker, .. } => worker,
  }
}

/// A queued job keeps its id.
test queued_id {
  job := queued()
  assert job.id == 1
}
