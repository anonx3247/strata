/// Impls over a sum bound stand for one impl per member: these two meet no type in common.
contract Shown {
  fn shown(self) -> String
}

impl[T: s64 | f64] Shown for T {
  fn shown(self) -> String {
    "a number"
  }
}

impl Shown for String {
  fn shown(self) -> String {
    self
  }
}
