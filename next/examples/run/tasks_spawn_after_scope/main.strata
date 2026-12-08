//! A lambda that spawns, kept by a callee past the end of the scope it was written in (SPEC.md 9.1): the checker doesn't refuse it yet (GAPS.md), so its `spawn` stops the program with a panic that names the problem.

use std.io.Console

fn kept(start: () -> ()) -> () -> () {
  start
}

fn work() -> Int {
  1
}

fn main(cap console: Console) {
  mut later: () -> () = () -> {}
  scope {
    later = kept(start: () -> {
      _ := spawn work()
    })
    later()
    console.print("a spawn inside its scope runs")
  }
  console.print("the scope ended")
  later()
  console.print("never printed")
}
