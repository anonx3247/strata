//! A `requires` and a parameter's refinement are checked at the call (SPEC.md 7.6): a call that proves them runs no check, and one that does not stops the program when they are false.

use std.io.Console

fn half(_n: Int) -> Int
  requires _n % 2 == 0 {
  _n / 2
}

fn picked(xs: List[Int], at: Int) -> Int {
  xs[at]
}

fn first(xs: List[Int]) -> Int {
  if xs.len() > 0 {
    xs[0]
  } else {
    0
  }
}

fn main(cap console: Console) {
  values := [4, 5, 6]
  console.print(f"{half(4)} {first(xs: values)} {picked(xs: values, at: 1)}")
  console.print(f"{picked(xs: values, at: 7)}")
}
