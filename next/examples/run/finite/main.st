//! `len` of the finite collections, through their `Finite` impls and through a bound, and a list's `iter()` read by `next` (SPEC.md 12.7).

use std.io.Console

fn counted[C: Finite](collection: C) -> Natural {
  collection.len()
}

fn main(cap console: Console) {
  xs := [3, 1, 4, 1, 5]
  console.print(f"{xs.len()} {set(xs).len()} {dict([(1, 2), (3, 4)]).len()} {(2..7).len()}")
  console.print(f"{counted(collection: xs)}")
  mut values := xs.iter()
  mut total := 0
  loop {
    value := mut values.next() or break
    total += value
  }
  console.print(f"{total}")
}
