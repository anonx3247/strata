//! Forms the printer writes: each sugar, each layout.

/// A reading of a sensor.
pub type Reading =
  // the usual case
  /// A value, in millivolts.
  | Value { level: Int }
  | Missing
  | Broken { code: Int, detail: String }
  with {
    /// When it was taken.
    at: Int, // seconds
  }

type Pair = { left: Int, right: Int }

type Wrapped[T] = { inner: T, count: Int }

/// Keeps a value between two bounds.
pub fn clamp(x, lo, hi: Int) -> Int
  requires lo <= hi
  ensures lo <= it <= hi {
  if x < lo {
    lo
  } else if x > hi {
    hi
  } else {
    x
  }
}

fn divide(n: Int, divisor: Int where it != 0) -> (quotient: Int, remainder: Int)
  ensures quotient * divisor + remainder == n {
  (n / divisor, n % divisor)
}

fn chains(a, b, c: Int) -> Bool {
  a < b <= c && a != c || a != b && a + b * c - (a - b) > 0
}

fn middle(a, c: Int) -> Bool {
  a < a + c < c
}

fn handlers(
  values: List[Int],
  names: Dict[String, Int],
) -> Result[Int, String] {
  // the first, or nothing
  first := values.get(0) or 0
  second := values.get(1) or { return "too short" }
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

fn collections(words: List[String]) -> Dict[String, usize] {
  sizes := Dict { word: word.byte_len() for word in words }
  fixed := Dict { "a": 1, "b": 2 }
  set := Set { 1, 2, 3 }
  pairs := [(a, b) for a in words for b in words]
  text := f"{words.len()} words, \{braces\} and {sizes.len()}"
  sizes
}

fn lambdas(values: List[Int]) -> List[Int] {
  double := (value: Int) -> value * 2
  values.map(double).filter(value -> value > 2)
}

fn patterns(reading: Reading, pair: Pair, values: List[Int]) -> Int {
  { left, right: other } := pair
  (one, two) := (left, other)
  match reading {
    Value { level, .. } where level > 0 => level + one,
    Value { .. } => two,
    Missing { .. } => match values {
      [] => 0,
      [only] => only,
      [first, ..rest] => first + rest.len().to_int(),
    },
    broken: Broken => broken.code,
  }
}

fn long_call(first_argument, second_argument, third_argument: Int) -> Int {
  clamp(
    x: first_argument * second_argument + third_argument,
    lo: first_argument - second_argument,
    hi: third_argument,
  )
}

fn update(mut grid: List[List[Int]], mut pair: Pair, row: Int) {
  grid[row] = [1]
  pair.left = 2
  pair.right += 3
}

test clamps_high {
  assert clamp(x: 5, lo: 0, hi: 3) == 3
}

law clamp_is_idempotent(x, lo, hi: Int)
  requires lo <= hi
  holds clamp(x: clamp(x, lo, hi), lo, hi) == clamp(x, lo, hi)

let limit: Int = 100

contract Made {
  fn made() -> Self
  fn size(self) -> Int
}

impl Made for Pair {
  fn made() -> Pair {
    Pair { left: 0, right: 0 }
  }
  fn size(self) -> Int {
    2
  }
}

type Single = { only: Int }

impl Made for Single {
  fn made() -> Single {
    Single { only: 0 }
  }
  fn size(self) -> Int {
    1
  }
}

fn fresh[T: Made](_count: Int) -> T {
  T.made()
}

fn size_of[T: Made](_made: T) -> Int {
  _made.size()
}

/// A call whose type only its place settles keeps the type written around
/// it where the place gives none: the two calls differ by it alone.
fn sizes() -> Int {
  pair: Pair = fresh(1)
  size_of((fresh(1): Pair)) + size_of((fresh(1): Single)) + pair.size()
}

fn larger[T: Made](_left: T, right: T) -> T {
  if _left.size() < right.size() {
    right
  } else {
    _left
  }
}

type Held[T] = { held: T, spare: T? }

/// Where the place gives the type, none is written around such a call: a
/// binding with a type that names a type parameter, a field of a record of
/// that type, the value of an option, the result, and an argument beside
/// another that settles the type parameter.
fn settled[T: Made](_count: Int) -> Held[T] {
  first: T = fresh(_count)
  spare: T? = Some(fresh(_count))
  both := larger(first, right: fresh(_count))
  if both.size() > _count {
    return Held { held: fresh(_count), spare }
  }
  Held { held: larger(fresh(1), right: first), spare: Some(fresh(2)) }
}
