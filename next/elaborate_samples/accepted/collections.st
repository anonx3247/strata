//! Lists, dicts, lambdas, loops and mutability.

fn total(numbers: List[Int]) -> Int {
  mut sum: Int = 0
  for number in numbers {
    sum += number
  }
  sum
}

fn count_up(limit: Int) -> List[Int] {
  mut numbers: List[Int] = []
  mut index: Int = 0
  while index < limit {
    mut numbers.push(index)
    index += 1
  }
  numbers
}

fn squares(numbers: List[Int]) -> List[Int] {
  numbers.map(number -> number * number)
}

fn evens(numbers: List[Int]) -> List[Int] {
  [number for number in numbers where number % 2 == 0]
}

fn lengths(words: List[String]) -> Dict[String, Int] {
  mut found: Dict[String, Int] = Dict {}
  for word in words {
    mut found.insert(word, byte_len(word))
  }
  found
}

fn replace_first(mut numbers: List[Int], value: Int) {
  if len(numbers) > 0 {
    mut numbers[0] = value
  }
}

fn bump(mut counter: Int) {
  counter += 1
}

fn bumped() -> Int {
  mut counter: Int = 0
  bump(mut counter)
  counter
}

fn range_sum(limit: Int) -> Int {
  mut sum: Int = 0
  for index in 0..limit {
    sum += index
  }
  sum
}

fn first_or(numbers: List[Int], fallback: Int) -> Int {
  numbers.get(0) or fallback
}

fn second(numbers: List[Int]) -> Int {
  numbers[1]
}

fn apply(_change: (Int) -> Int, to: Int) -> Int {
  _change(to)
}

fn add_one(to: Int) -> Int {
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

fn any_size(value: u8) -> Int {
  Int(value)
}

fn machine(value: Int) -> s64 ! OutOfRange {
  s64(value)
}

fn negative() -> s8 {
  -128
}

fn greeting(name: String, times: Int) -> String {
  f"hello {name}, {times} times"
}
