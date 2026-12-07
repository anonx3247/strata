//! Arenas inside each other (SPEC.md 10.3): a `return` that leaves two arenas at once copies its value out of both; a `break` and a `continue` leave one; an outer `mut` variable the body only reads is not copied at the arena's end, and one it changes is.

use std.io.Console

fn first_above(rows: List[List[Int]], limit: Int) -> List[Int] {
  for row in rows {
    arena () {
      for cell in row {
        arena () {
          squares := [cell * cell, cell]
          if squares[0] > limit {
            return squares
          }
        }
      }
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
  mut names: List[String] = ["read", "only"]
  mut lengths: List[Int] = []
  mut rounds := 0
  while true {
    arena () {
      rounds += 1
      if rounds > 5 {
        break
      }
      if rounds == 2 {
        continue
      }
      label := f"{names[0]} {names[1]} {rounds}"
      mut lengths.push(label.byte_len())
    }
  }
  console.print(f"{len(names)} names read, {len(lengths)} lengths kept, the last {lengths[3]}")
}
