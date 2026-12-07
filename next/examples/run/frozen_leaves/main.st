//! A value that leaves a `frozen` block is copied out before the block's region is freed (SPEC.md 10.4): a part of the frozen value given by a function, which the checker does not see, and a value built around one. The region's memory is used again by the lists made after the block.

use std.io.Console

fn pick(rows: [][]Int) -> []Int {
  rows[0]
}

type Chosen = { label: String, row: []Int }

fn choose(rows: [][]Int, at: Int) -> Chosen {
  Chosen { label: f"row {at}", row: rows[at] }
}

fn main(cap console: Console) {
  rows := [[1, 2, 3], [4, 5, 6]]
  kept: []Int = frozen rows as shared {
    pick(rows: shared)
  }
  chosen: Chosen = frozen rows as shared {
    choose(rows: shared, at: 1)
  }
  total: Int = frozen rows as shared {
    shared[0][0] + shared[1][2]
  }
  mut fill: [][]Int = []
  mut round := 0
  while round < 1000 {
    mut fill.push([7, 8, 9])
    round += 1
  }
  console.print(f"{kept[0]} {kept[1]} {kept[2]}")
  console.print(f"{chosen.label}: {chosen.row[0]} {chosen.row[1]} {chosen.row[2]}")
  console.print(f"{total} {fill.len()}")
}
