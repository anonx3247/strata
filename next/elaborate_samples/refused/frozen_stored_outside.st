// expect: is frozen: it can't leave its `frozen` block, and here it would be stored in `outside`
fn f(rows: List[List[Int]]) -> Int {
  mut outside: List[List[Int]] = []
  frozen rows as shared {
    outside = shared
  }
  outside.len()
}
