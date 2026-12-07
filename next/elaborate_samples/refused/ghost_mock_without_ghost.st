// expect: declares none
contract Priced {
  fn price(self) -> Int
}
test t {
  item := mock Priced with Ghost
  assert item.price() == 0
}
