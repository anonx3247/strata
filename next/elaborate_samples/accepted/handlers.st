//! Handlers: `!`, `?`, `or`, `except` in each form, and the errors some arms leave.

type Failure =
  | NotFound { path: String }
  | Denied
  | TimedOut(Int)

fn load(path: String) -> Result[String, Failure] {
  if path.byte_len() == 0 {
    return NotFound { path }
  }
  path
}

fn size(path: String) -> Result[Int, Failure] {
  text := load(path)!
  text.byte_len().to_int()
}

fn size_or_zero(path: String) -> Int {
  size(path) except 0
}

fn described(path: String) -> String {
  load(path) except failure {
    match failure {
      NotFound { path: missing } => missing,
      Denied => "denied",
      TimedOut(seconds) => f"{seconds}",
    }
  }
}

fn found(path: String) -> Result[String, Denied | TimedOut] {
  load(path) except {
    NotFound { path: missing } => missing,
  }
}

fn found_or_late(path: String) -> Result[String, TimedOut] {
  text := found(path) except {
    Denied => "denied",
  }
  text!
}

fn first(numbers: List[Int]) -> Option[Int] {
  number := numbers.first()?
  number + 1
}

fn first_or(numbers: List[Int], fallback: Int) -> Int {
  numbers.first() or fallback
}

fn loop_until(numbers: List[Option[Int]]) -> Int {
  mut sum := 0
  for number in numbers {
    sum += number or break
  }
  sum
}
