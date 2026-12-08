//! Blocks that cross an arena's edge (SPEC.md 10.3), round after round: an outer variable given another value inside, a value made outside and let go of inside, and a task's value awaited inside. Each block is tallied in the heap it is in, so each arena's memory goes back at its end and no block is left when the program ends.

use std.io.Console

fn last_label(rounds: Int) -> String {
  mut last := "none"
  mut round := 0
  while round < rounds {
    arena {
      last = f"round {round}"
    }
    round += 1
  }
  last
}

fn lengths(rounds: Int) -> Int {
  mut total := 0
  mut round := 0
  while round < rounds {
    label := f"round {round}"
    arena {
      inner := f"{label}!"
      total += inner.byte_len().to_int()
    }
    round += 1
  }
  total
}

fn label(round: Int) -> String {
  f"round {round}"
}

fn awaited(rounds: Int) -> Int {
  mut total := 0
  mut round := 0
  while round < rounds {
    now := round
    scope {
      made: Task[String] = spawn label(round: now)
      arena {
        text: String = await made
        total += text.byte_len().to_int()
      }
    }
    round += 1
  }
  total
}

fn main(cap console: Console) {
  console.print(f"an outer variable changed inside: {last_label(rounds: 3000)}")
  console.print(f"a value let go of inside: {lengths(rounds: 3000)}")
  console.print(f"a task's value awaited inside: {awaited(rounds: 3000)}")
}
