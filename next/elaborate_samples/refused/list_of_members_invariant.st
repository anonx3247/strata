// expect: is expected, found
type Shape =
  | Circle { r: Int }
  | Empty
type Box[T] = { held: T }
fn f(box: Box[Circle]) -> Box[Shape] {
  box
}
