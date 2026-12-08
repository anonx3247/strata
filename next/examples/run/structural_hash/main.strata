//! `x.hash()` written as a call, on types with no impl of `Hash` of their own: the structural hash, the one a `Dict` uses.

use std.io.Console

type Pair = { count: Int, name: String }

type Shape =
  | Dot
  | Circle { radius: Int }

fn main(cap console: Console) {
  pair := Pair { count: 1, name: "x" }
  same := Pair { count: 1, name: "x" }
  other := Pair { count: 2, name: "x" }
  console.print(f"{pair.hash() == same.hash()} {pair.hash() == other.hash()}")
  console.print(f"{"text".hash() == "text".hash()} {(4: u8).hash() == (4: u8).hash()} {4.hash() == 4.hash()}")
  console.print(f"{(1, "a").hash() == (1, "a").hash()}")
  shape: Shape = Circle { radius: 3 }
  round: Shape = Circle { radius: 3 }
  console.print(f"{shape.hash() == round.hash()} {Dot.hash() == Dot.hash()}")
}
