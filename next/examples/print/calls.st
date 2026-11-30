//! More forms: calls, pipes, patterns, generics, traits.

type Failure =
  | NotFound
  | Denied { reason: String }
  | Late(s64)

distinct type Meters = s64

type Box[T] = { inner: T }

trait Sized {
  fn size(self) -> s64
}

trait Named: Sized {
  fn name(self) -> String
  fn label(self) -> String {
    "a name"
  }
}

impl[T] Sized for Box[T] {
  fn size(self) -> s64 {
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

fn step(_value: s64) -> s64 {
  _value + 1
}

fn scale(_value: s64, factor: s64 = 2) -> s64 {
  _value * factor
}

fn piped(start: s64) -> s64 {
  step(start) |> step |> scale(factor: 3) |> step
}

fn nested(start: s64) -> s64 {
  scale(step(step(start)), factor: 3) + step(scale(step(start)))
}

fn puns(factor: s64, value: s64) -> s64 {
  scale(value, factor) - scale(value, factor: factor + 1)
}

fn lookup(names: Dict[String, s64], key: String) -> s64 ! Failure {
  names.get(key) or {
    return NotFound
  }
}

fn handled(names: Dict[String, s64]) -> s64 {
  first := lookup(names, key: "a") except 0
  second := lookup(names, key: "b") except failure {
    match failure {
      NotFound => 1,
      Denied { reason } => s64(byte_len(reason)) except 0,
      Late(delay) => delay,
    }
  }
  third := lookup(names, key: "c") except {
    NotFound => 1,
    Denied { .. } | Late(_) => 2,
  }
  first + second + third
}

fn propagated(names: Dict[String, s64]) -> s64 ! Failure {
  value := lookup(names, key: "a")!
  other := lookup(names, key: "b")! + 1
  value + other
}

fn optional(values: List[s64]) -> Option[s64] {
  first := values.get(0)?
  values.get(first)? + 1
}

fn tested(failure: Failure) -> s64 {
  if failure is Denied {
    return 1
  }
  match failure as whole {
    late: Late => 2,
    _ => 0,
  }
}

fn tuples(pair: (s64, String)) -> s64 {
  (count, text) := pair
  swapped := (text, count)
  swapped.1 + pair.0 + byte_len(swapped.0)
}

fn structural(point: { x: s64, y: s64 }) -> ({ x: s64, y: s64 }) {
  moved := { x: point.x + 1, y: point.y }
  moved
}

fn updated(box: Box[s64]) -> Box[s64] {
  Box { ...box, inner: box.inner + 1 }
}

fn literals() -> String {
  negative: s64 = -5
  large: s64 = 1_000_000
  hexadecimal: s64 = 0xff
  escaped := "a \"quoted\" line\n\ttab \\ back \u{e9}"
  f"{negative} {large} {hexadecimal} {escaped}"
}

fn loops(values: List[s64], pairs: List[(s64, s64)]) -> s64 {
  mut total: s64 = 0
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

fn sliced(values: List[s64]) -> List[s64] {
  values[1..3] + values[0..2]
}

fn logic(a, b: Bool) -> Bool {
  (a ==> b) && (a <=> b) || !a
}

fn meters(distance: Meters) -> Meters {
  Meters(distance.value + 1)
}

fn unfinished(value: s64) -> s64 {
  ?later
}
