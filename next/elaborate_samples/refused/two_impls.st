// expect: two impls of `Priced` apply to one type
contract Priced {
  fn price(self) -> s64
}
type Item = { cost: s64 }
impl Priced for Item {
  fn price(self) -> s64 {
    self.cost
  }
}
impl Priced for Item {
  fn price(self) -> s64 {
    0
  }
}
