//! Calls of functions that only build a value: `fix` writes each as its literal, by the bare name where it can import it, and as `shapes.Dot` where this module has a `Dot` of its own.

use std.io.Console
use shapes.{point, circle, dot, origin}

type Mark =
  | Dot
  | Dash

fn main(cap console: Console) {
  x := 3
  round := circle(point(x, y: 4), radius: 2)
  small := dot(point(x: 1, y: x + 1))
  marks := [Dot, Dash]
  console.print(f"{round == small} {marks.len()} {origin().x}")
}
