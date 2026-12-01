// expect: a `send` arm binds what the send gave
fn f(results: Sender[Int]) -> Int {
  select {
    results.send(1) => 1,
  }
}
