//! `derive` of core's structural contracts: the type keeps the structural `==`, hash and text, and the `derive` line is stored as its impl.

use std.io.Console

derive Eq, Debug for
type Point = { x: Int, y: Int }

derive Eq, Hash, Debug, Display for
type Shape[T] =
  | Dot(T)
  | Line { from: T, to: T }

fn main(cap console: Console) {
  first := Point { x: 1, y: 2 }
  second := Point { x: 1, y: 2 }
  third := Point { x: 2, y: 1 }
  console.print(f"{first == second} {first == third}")
  console.print(first.debug())
  line: Shape[Point] = Line { from: first, to: third }
  dot: Shape[Point] = Dot(second)
  console.print(f"{line == dot} {dot == Dot(first)}")
  console.print(line.debug())
  console.print(dot.text())
}
