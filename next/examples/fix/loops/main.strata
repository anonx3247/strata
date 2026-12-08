//! Loops that need invariants.

use std.io.Console

fn total(xs: List[Int]) -> Int {
  mut sum := 0
  mut i := 0
  while i < xs.len().to_int() {
    sum = sum + xs[i]
    i += 1
  }
  sum
}

fn count_down(_n: Int where it >= 0) -> Int
  ensures it == 0 {
  mut left := _n
  while left > 0 {
    left -= 1
  }
  left
}

fn main(cap console: Console) {
  console.print(f"{total(xs: [1, 2, 3])} {count_down(4)}")
}
