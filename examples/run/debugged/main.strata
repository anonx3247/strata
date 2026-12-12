//! `dbg e` kept by `build --debug` (SPEC.md 2.8): it writes `e = value` to the standard error.

use std.io.Console

type Point = { x: s64, y: s64 }

fn total(_items: []s64) -> s64 {
  mut sum: s64 = 0
  for item in _items {
    sum += item
  }
  dbg sum
  sum
}

fn main(cap console: Console) {
  point := Point { x: 3, y: 4 }
  dbg point
  dbg point.x + point.y
  console.print(f"{total([1, 2, 3])}")
}
