//! Capabilities' marks, spreads, type tests, `match … as`, `where` arms, places.

contract Console: Capability {
  fn print(mut self, _line: String)
}

type Failure =
  | NotFound { path: String }
  | Denied
  | TimedOut(Int)

type Settings = { host: String, port: Int = 80, retries: Int = 3 }

type Counter = { count: Int, label: String }

fn report(line: String, cap console: Console) {
  mut console.print(line)
}

fn run(cap console: Console) {
  report(line: "started", cap console)
}

fn connect(host: String, port: Int, retries: Int = 1) -> Int {
  port + retries + host.byte_len().to_int()
}

fn connect_with(settings: Settings) -> Int {
  connect(host: settings.host, port: settings.port, retries: settings.retries)
}

fn connect_default(host: String) -> Int {
  port := 8080
  connect(host, port)
}

fn explain(failure: Failure) -> String {
  match failure {
    missing: NotFound => missing.path,
    Denied => "denied",
    TimedOut(seconds) => f"timed out after {seconds}",
  }
}

fn code(failure: Failure) -> Int {
  match failure as whole {
    NotFound { .. } => 404,
    Denied | TimedOut(_) => if whole is Denied {
      403
    } else {
      408
    },
  }
}

fn sign(number: Int) -> Int {
  match number {
    0 => 0,
    where it > 0 => 1,
    _ => -1,
  }
}

fn bump(mut counter: Counter) {
  counter.count += 1
  counter.count += 1
}

fn renamed(counter: Counter, label: String) -> Counter {
  Counter { ...counter, label }
}

fn tally(words: List[String]) -> Dict[String, Int] {
  mut counts: Dict[String, Int] = Dict {}
  for word in words {
    seen := counts.get(word) or 0
    counts[word] = seen + 1
    ()
  }
  counts
}

fn pairs(counts: Dict[String, Int]) -> Int {
  mut sum := 0
  for (word, count) in counts {
    sum += count + word.byte_len().to_int()
  }
  sum
}

fn nested(grid: List[List[Int]]) -> Int {
  grid[0][1] + grid[0][0..1].len().to_int()
}

fn either(left, right: Option[Int]) -> Option[Int] {
  if left is Some(value) {
    value
  } else {
    right
  }
}

fn count_some(values: List[Option[Int]]) -> Int {
  mut found := 0
  for value in values {
    if value is None {
      continue
    }
    found += 1
  }
  found
}

fn try_all(values: List[Result[Int, Failure]]) -> Result[Int, Failure] {
  mut sum := 0
  for value in values {
    sum += value!
  }
  sum
}

fn recover(value: Result[Int, Failure]) -> Int {
  value except failure { code(failure) }
}

fn label(value: Result[Int, Failure]) -> String {
  number := value except {
    NotFound { path } => return path,
    Denied => 0,
    TimedOut(seconds) => seconds,
  }
  f"fine: {number}"
}

fn compose(first, second: (Int) -> Int) -> (Int) -> Int {
  value -> second(first(value))
}

fn typed_lambda() -> Int {
  double := (value: Int) -> value * 2
  double(value: 21)
}

/// An integration test's capabilities are the real ones.
integration test console_prints(cap console: Console) {
  console.print("printed")
}
