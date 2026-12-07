// expect: parameter `other` is a `s64`
contract Scaled {
  fn scaled(self, other: s64) -> Self
}
type Item = { cost: s64 }
impl Scaled for Item {
  fn scaled(self, other: String) -> Item {
    self
  }
}
