//! Contracts, named results, generics, closures, structural records, conversions, constants.

/// The largest count a page holds.
pub let page_size: Int = 50

let lowest: s8 = -128

pub type Pair[A, B] = { pub first: A, pub second: B }

pub type Change[T] =
  | Keep
  | Replace(T)

type Tree =
  | Leaf
  | Node { left: Tree, value: Int, right: Tree }

type Entry =
  | File { size: Int }
  | Folder { entries: List[Entry] }
  with { name: String }

distinct type UserId = Int

pub fn clamp(x, low, high: Int) -> Int
  requires low <= high
  ensures low <= it <= high {
  if x < low {
    low
  } else if x > high {
    high
  } else {
    x
  }
}

fn divide(n: Int, divisor: Int where it != 0) -> (quotient: Int, remainder: Int)
  ensures quotient * divisor + remainder == n {
  (n / divisor, n % divisor)
}

fn swap[A, B](pair: Pair[A, B]) -> Pair[B, A] {
  Pair { first: pair.second, second: pair.first }
}

fn patched(before: Int, change: Change[Int]) -> Int {
  match change {
    Keep => before,
    Replace(value) => value,
  }
}

fn replace_with_three() -> Int {
  patched(before: 1, change: 3)
}

fn sum(_tree: Tree) -> Int {
  match _tree {
    Leaf => 0,
    Node { left, value, right } => sum(left) + value + sum(right),
  }
}

fn size(_entry: Entry) -> Int {
  match _entry {
    File { size, .. } => size,
    Folder { entries, .. } => entries.fold(
      start: 0,
      combine: (total, inner) -> total + size(inner),
    ),
  }
}

fn origin() -> ({ x: Int, y: Int }) {
  { x: 0, y: 0 }
}

fn across(point: { x: Int, .. }) -> Int {
  point.x
}

fn use_open() -> Int {
  across(point: origin())
}

fn user(id: Int) -> UserId {
  id
}

fn same_user(left, right: UserId) -> Bool {
  left == right
}

fn adder(amount: Int) -> (Int) -> Int {
  value -> value + amount
}

fn add_three(value: Int) -> Int {
  add := adder(amount: 3)
  add(value)
}

fn maker() -> (Int) -> Option[Int] {
  Some
}

fn nothing() -> Option[String] {
  None
}

fn text_or_empty(value: Option[String]) -> String {
  if value is Some(text) && text.byte_len() > 0 {
    text
  } else {
    ""
  }
}

fn count_to(limit: Int) -> Int {
  mut index := 0
  loop {
    if index >= limit {
      break
    }
    index += 1
  }
  index
}

fn widen(small: u8, medium: u32) -> s64 {
  s64(small) + s64(medium) + (s64(page_size) except 0)
}

fn narrow(value: s64) -> u8 {
  u8(value) except 0
}

fn literal_conversion() -> u8 {
  5
}

fn flags(left, right: Bool) -> Bool {
  mut done := false
  done = left && !right || (left ==> right)
  done
}

fn words() -> Set[String] {
  Set { "a", "b" }
}

fn ages() -> Dict[String, Int] {
  Dict { "ada": 36, "alan": 41 }
}

fn age(name: String) -> Int {
  ages()[name]
}

fn joined(parts: List[String]) -> String {
  join(parts, separator: ", ") + "."
}

fn head_and_rest(numbers: List[Int]) -> Int {
  match numbers {
    [] => 0,
    [only] => only,
    [first, ..rest] => first + rest.len().to_int(),
  }
}

fn classify(number: Int) -> String {
  match number {
    0 => "zero",
    1 | 2 => "small",
    _ => "large",
  }
}

fn pipeline(numbers: List[Int]) -> Int {
  [number * 2 for number in numbers where number > 0].fold(
    start: 0,
    combine: (total, number) -> total + number,
  )
}

fn bytes_of(text: String) -> Int {
  mut total := 0
  mut offset := 0
  while offset < text.byte_len().to_int()
    invariant offset >= 0 {
    total += Int(text.byte_at(offset))
    offset += 1
  }
  total
}

fn fail() -> Never {
  panic("unreachable")
}

/// Clamping is idempotent.
law clamp_twice(x, low, high: Int)
  requires low <= high
  holds clamp(x: clamp(x, low, high), low, high) == clamp(x, low, high)

fn entry_name(entry: Entry) -> String {
  entry.name
}

type Job =
  | Queued
  | Running { worker: Int }
  with { id: Int }

fn queued() -> Job {
  Queued { id: 1 }
}

fn worker(job: Job) -> Int {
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
