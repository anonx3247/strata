use std.io.Console

type Shape =
  | Square(s64)
  | Named(String)
  | Circle { radius: s64 }
  | Box { height: s64, width: s64 }

fn describe(_shape: Shape) -> String {
  match _shape {
    Square(side) => f"square {side}",
    Named(name) => f"named {name}",
    Circle { radius } => f"circle {radius}",
    Box { height, width } => f"box {height} {width}",
  }
}

/// A shape from a function of its sides.
fn from_sides(build: (height: s64, width: s64) -> Shape) -> Shape {
  build(height: 2, width: 3)
}

fn main(cap console: Console) {
  numbers: []s64 = [1, 2, 3]
  found := numbers.map(Some)
  console.print(f"{found.len()} {found[0] or 0} {found[2] or 0}")
  for shape in numbers.map(Square) {
    console.print(describe(shape))
  }
  for shape in ["a", "b"].map(Named) {
    console.print(describe(shape))
  }
  for shape in numbers.map(Circle) {
    console.print(describe(shape))
  }
  console.print(describe(from_sides(build: Box)))
  results: []Result[String, s64] = ["x", "y"].map(Ok)
  console.print(f"{results.len()}")
}
