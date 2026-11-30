//! Capabilities' marks, spreads, type tests, `match … as`, `where` arms, places.

trait Console {
  fn print(mut self, _line: String)
}

type Failure =
  | NotFound { path: String }
  | Denied
  | TimedOut(s64)

type Settings = { host: String, port: s64 = 80, retries: s64 = 3 }

type Counter = { count: s64, label: String }

fn report(_line: String, cap console: Console) {
}

fn run(cap console: Console) {
  report("started", cap console)
}

fn connect(host: String, port: s64, retries: s64 = 1) -> s64 {
  port + retries + byte_len(host)
}

fn connect_with(settings: Settings) -> s64 {
  connect(...settings)
}

fn connect_default(host: String) -> s64 {
  port: s64 = 8080
  connect(host, port)
}

fn explain(failure: Failure) -> String {
  match failure {
    missing: NotFound => missing.path,
    Denied => "denied",
    TimedOut(seconds) => f"timed out after {seconds}",
  }
}

fn code(failure: Failure) -> s64 {
  match failure as whole {
    NotFound { .. } => 404,
    Denied | TimedOut(_) => if whole is Denied { 403 } else { 408 },
  }
}

fn sign(number: s64) -> s64 {
  match number {
    0 => 0,
    where it > 0 => 1,
    _ => -1,
  }
}

fn bump(mut counter: Counter) {
  mut counter.count = counter.count + 1
  mut counter.count += 1
}

fn renamed(counter: Counter, label: String) -> Counter {
  Counter { ...counter, label }
}

fn tally(words: List[String]) -> Dict[String, s64] {
  mut counts: Dict[String, s64] = Dict {}
  for word in words {
    seen := counts.get(word) or 0
    mut counts[word] = seen + 1
  }
  counts
}

fn pairs(counts: Dict[String, s64]) -> s64 {
  mut sum: s64 = 0
  for (word, count) in counts {
    sum += count + byte_len(word)
  }
  sum
}

fn nested(grid: List[List[s64]]) -> s64 {
  grid[0][1] + len(grid[0][0..1])
}

fn either(left: Option[s64], right: Option[s64]) -> Option[s64] {
  if left is Some(value) {
    value
  } else {
    right
  }
}

fn count_some(values: List[Option[s64]]) -> s64 {
  mut found: s64 = 0
  for value in values {
    if value is None {
      continue
    }
    found += 1
  }
  found
}

fn try_all(values: List[Result[s64, Failure]]) -> s64 ! Failure {
  mut sum: s64 = 0
  for value in values {
    sum += value!
  }
  sum
}

fn recover(value: Result[s64, Failure]) -> s64 {
  value except failure {
    code(failure)
  }
}

fn label(value: Result[s64, Failure]) -> String {
  number := value except {
    NotFound { path } => return path,
    Denied => 0,
    TimedOut(seconds) => seconds,
  }
  f"fine: {number}"
}

fn compose(first: (s64) -> s64, second: (s64) -> s64) -> (s64) -> s64 {
  value -> second(first(value))
}

fn typed_lambda() -> s64 {
  double := (value: s64) -> value * 2
  double(value: 21)
}
