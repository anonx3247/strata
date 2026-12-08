// expect: a task can't capture `count`, which is `mut`
fn f() -> Int {
  mut count := 0
  scope {
    task := spawn count + 1
    await task
  }
}
