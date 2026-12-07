// expect: can't be used as a type: its method `same` takes a `Self` other than its receiver
contract Comparable {
  fn same(self, other: Self) -> Bool
}
fn f(left: Comparable) -> Bool {
  true
}
