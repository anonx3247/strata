use std.io.Console

type Shape =
  | Square(s64)
  | Named(String)

fn describe(_shape: Shape) -> String {
  match _shape {
    Square(side) => f"square {side}",
    Named(name) => f"named {name}",
  }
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
  results: []Result[String, s64] = ["x", "y"].map(Ok)
  console.print(f"{results.len()}")
}
