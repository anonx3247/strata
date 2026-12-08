// expect: needs a type that meets `Priced`, and `String` does not
contract Priced {
  fn price(self) -> Int
}
fn total[T: Priced](items: List[T]) -> Int {
  0
}
fn f() -> Int {
  total(items: ["a"])
}
