// expect: is expected, found `Result[Int, Panic]`
fn f() -> Int {
  scope {
    task := supervised spawn 1
    await task
  }
}
