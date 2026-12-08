//! Arenas inside each other (SPEC.md 10.3): each names what it reads, and its value leaves by copy into the enclosing arena or the task's heap. The loop around an arena decides when to stop; the arena only computes.

use std.io.Console

fn first_above(rows: List[List[Int]], limit: Int) -> List[Int] {
  for row in rows {
    found := arena (row, limit) {
      mut hit: List[Int] = []
      for cell in row {
        if hit.len() == 0 {
          squares := arena (cell) {
            [cell * cell, cell]
          }
          if squares[0] > limit {
            hit = squares
          }
        }
      }
      hit
    }
    if found.len() > 0 {
      return found
    }
  }
  []
}

fn main(cap console: Console) {
  rows := [[1, 2, 3], [4, 5, 6], [7, 8, 9]]
  found := first_above(rows, limit: 30)
  console.print(f"the first square above 30: {found[0]}, of {found[1]}")
  none := first_above(rows, limit: 100)
  console.print(f"none above 100: {len(none)} items")
  names: List[String] = ["read", "only"]
  mut lengths: List[Int] = []
  mut rounds := 0
  while true {
    rounds += 1
    if rounds > 5 {
      break
    }
    if rounds == 2 {
      continue
    }
    length := arena (names, rounds) {
      label := f"{names[0]} {names[1]} {rounds}"
      label.byte_len().to_int()
    }
    mut lengths.push(length)
  }
  console.print(f"{len(names)} names read, {len(lengths)} lengths kept, the last {lengths[3]}")
}
