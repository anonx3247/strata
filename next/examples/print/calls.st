//! More forms: calls, pipes, patterns, generics, traits.

type Failure =
  | NotFound
  | Denied { reason: String }
  | Late(Int)

distinct type Meters = Int

type Box[T] = { inner: T }

trait Sized {
  fn size(self) -> Int
}

trait Named: Sized {
  fn name(self) -> String
  fn label(self) -> String {
    "a name"
  }
}

impl[T] Sized for Box[T] {
  fn size(self) -> Int {
    1
  }
}

fn pick[T](first: T, second: T, prefer_first: Bool) -> T {
  if prefer_first {
    first
  } else {
    second
  }
}

fn step(_value: Int) -> Int {
  _value + 1
}

fn scale(_value: Int, factor: Int = 2) -> Int {
  _value * factor
}

fn piped(start: Int) -> Int {
  step(start) |> step |> scale(factor: 3) |> step
}

fn nested(start: Int) -> Int {
  scale(step(step(start)), factor: 3) + step(scale(step(start)))
}

fn puns(factor: Int, value: Int) -> Int {
  scale(value, factor) - scale(value, factor: factor + 1)
}

fn lookup(names: Dict[String, Int], key: String) -> Int ! Failure {
  names.get(key) or {
    return NotFound
  }
}

fn handled(names: Dict[String, Int]) -> Int {
  first := lookup(names, key: "a") except 0
  second := lookup(names, key: "b") except failure {
    match failure {
      NotFound => 1,
      Denied { reason } => byte_len(reason),
      Late(delay) => delay,
    }
  }
  third := lookup(names, key: "c") except {
    NotFound => 1,
    Denied { .. } | Late(_) => 2,
  }
  first + second + third
}

fn propagated(names: Dict[String, Int]) -> Int ! Failure {
  value := lookup(names, key: "a")!
  other := lookup(names, key: "b")! + 1
  value + other
}

fn optional(values: List[Int]) -> Option[Int] {
  first := values.get(0)?
  values.get(first)? + 1
}

fn tested(failure: Failure) -> Int {
  if failure is Denied {
    return 1
  }
  match failure as whole {
    late: Late => 2,
    _ => 0,
  }
}

fn tuples(pair: (Int, String)) -> Int {
  (count, text) := pair
  swapped := (text, count)
  swapped.1 + pair.0 + byte_len(swapped.0)
}

fn structural(point: { x: Int, y: Int }) -> ({ x: Int, y: Int }) {
  moved := { x: point.x + 1, y: point.y }
  moved
}

fn updated(box: Box[Int]) -> Box[Int] {
  Box { ...box, inner: box.inner + 1 }
}

fn literals() -> String {
  negative: Int = -5
  large: Int = 1_000_000
  hexadecimal: Int = 0xff
  escaped := "a \"quoted\" line\n\ttab \\ back \u{e9}"
  f"{negative} {large} {hexadecimal} {escaped}"
}

fn loops(values: List[Int], pairs: List[(Int, Int)]) -> Int {
  mut total: Int = 0
  for (left, right) in pairs {
    if left > right {
      continue
    }
    total += left * right
  }
  for index in 0..3 {
    for value in values {
      if value == index {
        break break
      }
    }
  }
  total
}

fn sliced(values: List[Int]) -> List[Int] {
  values[1..3] + values[0..2]
}

fn logic(a, b: Bool) -> Bool {
  (a ==> b) && (a <=> b) || !a
}

fn meters(distance: Meters) -> Meters {
  Meters(distance.value + 1)
}

fn unfinished(value: Int) -> Int {
  ?later
}
