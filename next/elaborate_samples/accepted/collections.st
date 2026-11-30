//! Lists, dicts, lambdas, loops and mutability.

fn total(numbers: List[s64]) -> s64 {
  mut sum: s64 = 0
  for number in numbers {
    sum += number
  }
  sum
}

fn count_up(limit: s64) -> List[s64] {
  mut numbers: List[s64] = []
  mut index: s64 = 0
  while index < limit {
    mut numbers.push(index)
    index += 1
  }
  numbers
}

fn squares(numbers: List[s64]) -> List[s64] {
  numbers.map(number -> number * number)
}

fn evens(numbers: List[s64]) -> List[s64] {
  [number for number in numbers where number % 2 == 0]
}

fn lengths(words: List[String]) -> Dict[String, s64] {
  mut found: Dict[String, s64] = Dict {}
  for word in words {
    mut found.insert(word, byte_len(word))
  }
  found
}

fn replace_first(mut numbers: List[s64], value: s64) {
  if len(numbers) > 0 {
    mut numbers[0] = value
  }
}

fn bump(mut counter: s64) {
  counter += 1
}

fn bumped() -> s64 {
  mut counter: s64 = 0
  bump(mut counter)
  counter
}

fn range_sum(limit: s64) -> s64 {
  mut sum: s64 = 0
  for index in 0..limit {
    sum += index
  }
  sum
}

fn first_or(numbers: List[s64], fallback: s64) -> s64 {
  numbers.get(0) or fallback
}

fn second(numbers: List[s64]) -> s64 {
  numbers[1]
}

fn apply(_change: (s64) -> s64, to: s64) -> s64 {
  _change(to)
}

fn add_one(to: s64) -> s64 {
  apply(value -> value + 1, to)
}

fn compare(left: String, right: String) -> Bool {
  left < right || left == right
}

fn small(value: s64) -> u8 ! OutOfRange {
  u8(value)
}

fn wide(value: u8) -> s64 {
  s64(value)
}

fn negative() -> s8 {
  -128
}

fn greeting(name: String, times: s64) -> String {
  f"hello {name}, {times} times"
}
