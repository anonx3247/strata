// expect: `shown` is both a method of the type's own and a method of `Shown`
contract Shown {
  fn shown(self) -> String
}
type Point = { x: Int }
impl Point {
  fn shown(self) -> String {
    "own"
  }
}
impl Shown for Point {
  fn shown(self) -> String {
    "contract"
  }
}
