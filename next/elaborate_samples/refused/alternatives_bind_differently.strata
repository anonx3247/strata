// expect: is bound here and not by the first alternative
type Shape =
  | Circle(Int)
  | Square(Int)
fn f(shape: Shape) -> Int {
  match shape {
    Circle(length) | Square(side) => 1,
  }
}
