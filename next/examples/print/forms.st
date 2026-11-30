//! Forms the printer writes: each sugar, each layout.

/// A reading of a sensor.
pub type Reading =
  /// A value, in millivolts.
  | Value { level: s64 } // the usual case
  | Missing { reason: String }
  | Broken { code: s64, detail: String }
  with {
    /// When it was taken.
    at: s64, // seconds
  }

type Pair = { left: s64, right: s64 }

type Wrapped[T] = { inner: T, count: s64 }

/// Keeps a value between two bounds.
pub fn clamp(_x, lo, hi: s64) -> s64
  requires lo <= hi
  ensures lo <= it <= hi {
  if _x < lo {
    lo
  } else if _x > hi {
    hi
  } else {
    _x
  }
}

fn divide(_n: s64, divisor: s64 where it != 0) -> (quotient: s64, remainder: s64)
  ensures quotient * divisor + remainder == _n {
  (_n / divisor, _n % divisor)
}

fn chains(a, b, c: s64) -> Bool {
  a < b <= c && a != c || !(a == b) && a + b * c - (a - b) > 0
}

fn middle(a, c: s64) -> Bool {
  a < a + c < c
}

fn handlers(values: List[s64], names: Dict[String, s64]) -> s64 ! String {
  // the first, or nothing
  first := values.get(0) or 0
  second := values.get(1) or {
    return "too short"
  }
  third := names.get("third") or { first + second }
  mut total := first + second + third
  total += 1
  total -= 2
  total *= 3
  loop {
    if total > 100 {
      break
    }
    total += total
  }
  while total > 0
    invariant total >= 0
    decreases total {
    total -= 7
  }
  total
}

fn collections(words: List[String]) -> Dict[String, s64] {
  sizes := Dict { word: byte_len(word) for word in words }
  fixed: Dict[String, s64] = Dict { "a": 1, "b": 2 }
  set: Set[s64] = Set { 1, 2, 3 }
  pairs := [(a, b) for a in words for b in words]
  text := f"{len(words)} words, \{braces\} and {sizes.len()}"
  sizes
}

fn lambdas(values: List[s64]) -> List[s64] {
  double := (value: s64) -> value * 2
  values.map(double).filter(value -> value > 2)
}

fn patterns(reading: Reading, pair: Pair, values: List[s64]) -> s64 {
  Pair { left, right: other } := pair
  (one, two) := (left, other)
  match reading {
    Value { level, .. } where level > 0 => level + one,
    Value { .. } => two,
    Missing { .. } => match values {
      [] => 0,
      [only] => only,
      [first, ..rest] => first + len(rest),
    },
    broken: Broken => broken.code,
  }
}

fn long_call(first_argument: s64, second_argument: s64, third_argument: s64) -> s64 {
  clamp(first_argument * second_argument + third_argument, lo: first_argument - second_argument, hi: third_argument)
}

fn update(mut grid: List[List[s64]], mut pair: Pair, row: s64) {
  mut grid[row] = [1]
  mut pair.left = 2
  mut pair.right += 3
}

test clamps_high {
  assert clamp(5, lo: 0, hi: 3) == 3
}

law clamp_is_idempotent(x, lo, hi: s64)
  requires lo <= hi
  holds clamp(clamp(x, lo, hi), lo, hi) == clamp(x, lo, hi)

let limit: s64 = 100
