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
    Red => names.len(),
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
  requires n == names.len() + 123456789
  ensures it >= 0 {
  match _colour {
    Red => names.len(),
    Green => extra or 0,
    Mixed(amount, _) => amount * amount + n,
  }
}

fn main() {
}
