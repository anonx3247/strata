// expect: `Shape` has no field `r`
type Shape =
  | Circle { r: s64 }
  | Empty
fn f(start: Shape) -> s64 {
  mut shape := start
  if !(shape is Circle) {
    return 0
  }
  shape = Empty
  shape.r
}
