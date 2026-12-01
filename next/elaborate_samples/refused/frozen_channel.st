// expect: a value that holds a channel's end or a task's handle can't be frozen
fn f(results: Sender[Int]) -> Int {
  frozen results as shared {
    1
  }
}
