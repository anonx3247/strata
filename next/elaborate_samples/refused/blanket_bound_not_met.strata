// expect: has no method `described`
contract Described {
  fn described(self) -> String
}
impl[T: Ord] Described for T {
  fn described(self) -> String {
    "ordered"
  }
}
type Point = { x: Int }
fn f(point: Point) -> String {
  point.described()
}
