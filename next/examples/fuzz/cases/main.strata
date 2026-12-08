//// What `next verify` runs on generated values: the checks no rung decides.

type Point = { x: Int, y: Int where it >= 0 }

type Colour =
  | Red
  | Green
  | Mixed(Int, Bool)

/// C's absolute value of a long.
extern c pure fn labs(_number: s64) -> s64
  requires _number > -1000000
  ensures it >= 0

/// C's absolute value again, with a promise it does not keep.
extern c pure fn llabs(_number: s64) -> s64
  ensures it > 0

/// Its `ensures` holds, and no rung reads the `match`.
fn shade(_colour: Colour, names: List[String], extra: Option[Natural]) -> Int
  ensures it >= 0 {
  match _colour {
    Red => names.len().to_int(),
    Green => extra or 0,
    Mixed(amount, _) => amount * amount,
  }
}

/// Reads past the end of most lists.
fn over(xs: List[Int], p: Point) -> Int {
  xs[p.y]
}

/// No generated number meets its `requires`.
fn rare(
  _colour: Colour,
  names: List[String],
  extra: Option[Natural],
  n: Int,
) -> Int
  requires n == names.len().to_int() + 123456789
  ensures it >= 0 {
  match _colour {
    Red => names.len().to_int(),
    Green => extra or 0,
    Mixed(amount, _) => amount * amount + n,
  }
}

/// What a colour holds: negative for some mixes.
fn amount_of(_colour: Colour) -> Int {
  match _colour {
    Red => 1,
    Green => 2,
    Mixed(amount, _) => amount,
  }
}

/// Its one `ensures` fails on a mix of a negative amount: the run refutes it.
fn tint(_colour: Colour) -> Int
  ensures it >= 0 {
  match _colour {
    Red => 1,
    Green => 2,
    Mixed(amount, _) => amount,
  }
}

/// Its `assert` fails on a mix of a negative amount.
fn sure(_colour: Colour) -> Int {
  amount := amount_of(_colour)
  assert amount >= 0
  amount
}

/// Half of a number that is not negative.
fn half(n: Int) -> Int
  requires n >= 0 {
  n / 2
}

/// Its call of `half` fails that `requires` on a mix of a negative amount.
fn halved(_colour: Colour) -> Int {
  half(n: amount_of(_colour))
}

/// Counts up to a number too large to reach in a second.
fn slow(_colour: Colour, n: Natural) -> Int {
  mut passes := 0
  while passes < n * 1000000000 {
    passes += 1
  }
  half(n: amount_of(_colour) * amount_of(_colour) + passes)
}

extern c fn getpid() -> s32

/// A number, after asking the system something: not pure, so never run.
fn outside(n: Int) -> Int
  ensures it == n {
  if getpid() > 0 {
    n
  } else {
    0
  }
}

/// Reaches `outside` through a local that holds it: never run either.
fn through_a_local(xs: []Int, i: Int) -> Int {
  held := outside
  held(n: i) + xs[i]
}

fn main() {
}
