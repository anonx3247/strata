//! `len` of the finite collections, through their `Finite` impls and through a bound (SPEC.md 12.7).

use std.io.Console

fn counted[C: Finite](collection: C) -> Natural {
  collection.len().to_int()
}

fn main(cap console: Console) {
  xs := [3, 1, 4, 1, 5]
  console.print(f"{xs.len()} {set(xs).len()} {dict([(1, 2), (3, 4)]).len()} {(2..7).len()}")
  console.print(f"{counted(collection: xs)}")
}
