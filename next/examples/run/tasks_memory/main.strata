//! Arenas and frozen values (SPEC.md 10.3, 10.4): an arena reads the inputs it names and its result leaves it by copy; a frozen value is read by several tasks without a copy.

use std.io.Console

fn squares(count: Int) -> List[Int] {
  mut made: List[Int] = []
  for number in 0..count {
    mut made.push(number * number)
  }
  made
}

fn sum(_numbers: List[Int]) -> Int {
  mut total := 0
  for number in _numbers {
    total += number
  }
  total
}

fn longest(words: List[String], at_least: Int) -> Int {
  mut count := 0
  for word in words {
    if word.byte_len().to_int() >= at_least {
      count += 1
    }
  }
  count
}

fn main(cap console: Console) {
  mut kept: List[String] = []
  mut served := 0
  for request in 0..50 {
    if request % 7 != 0 {
      served += arena (request) {
        sum(squares(count: request))
      }
      if request % 10 == 0 {
        made := arena (request) {
          squares(count: request).len()
        }
        mut kept.push(f"request {request}: {made} squares")
      }
    }
  }
  console.print(f"served {served}, kept {kept.len()}: {kept[0]}")
  last: List[Int] = arena {
    made := squares(count: 10)
    [made[9], made[8]]
  }
  console.print(f"an arena's value: {last[0]} and {last[1]}")
  words := ["frozen", "values", "are", "read", "by", "any", "task"]
  counts: List[Int] = frozen (words) {
    scope {
      tasks: List[Task[Int]] = [(spawn longest(
        words: words,
        at_least: size,
      )) for size in [3, 4, 5, 6]]
      await tasks
    }
  }
  console.print(
    f"words of 3, 4, 5 and 6 bytes or more: {counts[0]} {counts[1]} {counts[2]} {counts[3]}",
  )
}
