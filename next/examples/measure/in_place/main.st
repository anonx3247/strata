//! Hot loops that change a value where it is (SPEC.md 10.1), for `next/tools/count-operations.sh`: the count operations each loop still runs, for a million steps.

use std.io.{Console}

use std.process.{Process}

type Point = { x: Int, y: Int }

type Board = { cells: List[Int], origin: Point }

fn main(cap console: Console, cap process: Process) {
  what := process.arguments()[0]
  steps := 1000000
  if what == "push" {
    mut cells: List[Int] = []
    for index in 0..steps {
      mut cells.push(index)
    }
    console.print(f"push: {len(cells)} items")
  }
  if what == "set" {
    mut cells: List[Int] = []
    for index in 0..1000 {
      mut cells.push(index)
    }
    for step in 0..steps {
      mut cells[step % 1000] = cells[step % 1000] + 1
    }
    console.print(f"set: {cells[0]}")
  }
  if what == "field" {
    mut point := Point { x: 0, y: 0 }
    for step in 0..steps {
      mut point.x = point.x + step
    }
    console.print(f"field: {point.x}")
  }
  if what == "nested" {
    mut board := Board { cells: [0, 0, 0, 0], origin: Point { x: 0, y: 0 } }
    for step in 0..steps {
      mut board.origin.x = board.origin.x + 1
      mut board.cells[step % 4] = step
    }
    console.print(f"nested: {board.origin.x} {board.cells[3]}")
  }
  if what == "text" {
    mut total := 0
    words := ["count", "operations", "left", "in", "hot", "paths"]
    for step in 0..steps {
      total += words[step % 6].byte_len()
    }
    console.print(f"text: {total}")
  }
  if what == "dict" {
    mut seen: Dict[Int, Int] = Dict {}
    for step in 0..steps {
      mut seen.insert(key: step % 1000, value: step)
    }
    console.print(f"dict: {len(seen)} keys")
  }
}
