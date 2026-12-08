//! An arena that keeps parts of its input (SPEC.md 10.3): each name of a List[String] input is stored in a list the body builds, round after round. The input and its names are counted nowhere while the arena runs, so no count is left on them.

use std.io.Console

fn main(cap console: Console) {
  names: List[String] = [f"name {1}", f"name {2}", f"name {3}"]
  mut total := 0
  mut round := 0
  while round < 1000 {
    total += arena (names) {
      mut kept: List[String] = []
      for name in names {
        mut kept.push(name)
      }
      kept.len().to_int()
    }
    round += 1
  }
  console.print(f"{total} {names[0]}")
}
