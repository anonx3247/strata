//! An arena in a loop, round after round (SPEC.md 10.3): what a round's body binds is let go of before that round's arena ends, by the body's end, by a `break` out of a loop inside it, and by a `return`.

use std.io.Console

fn lengths(rounds: Int) -> Int {
  mut total := 0
  mut round := 0
  while round < rounds {
    arena {
      mut rows: List[List[String]] = []
      mut at := 0
      while at < 50 {
        mut rows.push([f"row {at}", f"of {round}"])
        at += 1
      }
      for row in rows {
        total += row[0].byte_len().to_int()
      }
    }
    round += 1
  }
  total
}

fn first_long(rounds: Int) -> String {
  mut round := 0
  while round < rounds {
    arena {
      mut names: List[String] = []
      mut at := 0
      while at < 50 {
        mut names.push(f"name {at * round}")
        at += 1
      }
      for name in names {
        if name.byte_len() > 8 {
          return name
        }
      }
    }
    round += 1
  }
  "none"
}

fn rounds_until(limit: Int) -> Int {
  mut seen := 0
  mut round := 0
  while true {
    arena {
      mut names: List[String] = []
      mut at := 0
      while at < 50 {
        mut names.push(f"name {at + round}")
        at += 1
      }
      mut long := 0
      for name in names {
        if name.byte_len() > 6 {
          long += 1
        }
      }
      seen += long
      if seen > limit {
        break
      }
    }
    round += 1
  }
  round
}

fn main(cap console: Console) {
  console.print(f"lengths: {lengths(rounds: 2000)}")
  console.print(f"the first long name: {first_long(rounds: 2000)}")
  console.print(f"rounds: {rounds_until(limit: 20000)}")
}
