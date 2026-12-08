//! Built with `--check-invariants`: a loop invariant that is not proven is checked at the loop's head, on entry and after each pass (SPEC.md 8.3): one that holds runs on, one that turns false stops the program. By default no invariant is checked at run time.

use std.io.Console

fn total(xs: List[Int]) -> Int {
  mut sum := 0
  for x in xs
    invariant sum >= 0 {
    sum = sum + x
  }
  sum
}

fn below(_n: Int) -> Int {
  mut count := 0
  while count < _n
    invariant count < 3 {
    count += 1
  }
  count
}

fn main(cap console: Console) {
  console.print(f"{total(xs: [1, 2, 3])} {below(2)}")
  console.print(f"{total(xs: [1, -5, 3])}")
}
