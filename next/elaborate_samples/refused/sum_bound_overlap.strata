// expect: two impls of `Shown` apply to one type
contract Shown {
  fn shown(self) -> String
}
impl[T: s64 | f64] Shown for T {
  fn shown(self) -> String {
    "a number"
  }
}
impl Shown for f64 {
  fn shown(self) -> String {
    "a float"
  }
}
