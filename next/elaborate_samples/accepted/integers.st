//! `Int`: the type of an integer literal with no expected type, its refinements, and the conversions.

fn count(words: List[String]) -> Int {
  mut total := 0
  for word in words {
    total += byte_len(word)
  }
  total
}

fn first_or_empty(words: List[String]) -> String {
  if len(words) > 0 {
    words[0]
  } else {
    ""
  }
}

fn indexed(numbers: List[Int], small: u8, wide: s64) -> Int {
  numbers[small] + numbers[wide] + numbers[1 + 1]
}

fn halves(numbers: List[Int]) -> List[Int] {
  numbers[0..len(numbers) / 2]
}

fn up_to(limit: Int) -> Int {
  mut sum := 0
  for index in 0..=limit {
    sum += index
  }
  sum
}

fn natural(value: Int) -> Natural {
  value.abs()
}

fn positive(value: Positive, other: NonZero) -> Int {
  value + other - 1
}

fn machine(value: Int) -> s64 ! OutOfRange {
  s64(value)
}

fn wide(value: u32) -> Int {
  Int(value) * 2 ** 40
}

fn mixed(left: Int, right: s64) -> Int {
  left + Int(right)
}

fn non_empty(words: NonEmpty[String], name: NonEmptyString) -> Int {
  len(words) + byte_len(name)
}

fn literals() -> (Int, List[Int], Option[Int]) {
  big := 123456789012345678901234567890
  list := [1, 2, 3]
  maybe := Some(-4)
  (big, list, maybe)
}

fn minimum(left: Int, right: Int) -> Int {
  left.min(right).max(0)
}
