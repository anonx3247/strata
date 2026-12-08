//! Blocks that cross an arena's edge (SPEC.md 10.3), round after round: an arena's value given to an outer variable, a value made outside and read inside, and a task spawned and awaited inside. Each arena's memory goes back at its end and no block is left when the program ends.

use std.io.Console

fn last_label(rounds: Int) -> String {
  mut last := "none"
  mut round := 0
  while round < rounds {
    last = arena (round) {
      f"round {round}"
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
    total += arena (label) {
      inner := f"{label}!"
      inner.byte_len().to_int()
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
    total += arena (now) {
      scope {
        made: Task[String] = spawn label(round: now)
        text: String = await made
        text.byte_len().to_int()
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
