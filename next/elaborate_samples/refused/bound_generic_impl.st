// expect: needs a type that meets `Priced`
contract Priced {
  fn price(self) -> Int
}
type Box[T] = { held: T }
impl[T: Priced] Priced for Box[T] {
  fn price(self) -> Int {
    self.held.price()
  }
}
fn total[T: Priced](item: T) -> Int {
  item.price()
}
fn f() -> Int {
  total(item: Box { held: "text" })
}
