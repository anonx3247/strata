// expect: `move` gives an `Owned` value away
fn f(numbers: List[Int]) -> List[Int] {
  other := move numbers
  other
}
