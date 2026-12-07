// expect: a value that holds a channel's end or a task's handle can't be frozen
fn f(answer: Reply[Int]) -> Int {
  frozen answer as shared {
    1
  }
}
