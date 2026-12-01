// expect: a do-nothing mock has nothing to give here: `shape` gives a `Shape`, which has no zero
type Shape =
  | Circle(Int)
  | Square(Int)
trait Drawing {
  fn shape(self) -> Shape
}
test t {
  drawing := mock Drawing
  assert drawing.shape() is Circle(_)
}
