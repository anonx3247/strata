// expect: a lambda that spawns into the scope around it can't be captured by a task
fn f() -> Int {
  scope {
    start := (_n: Int) -> spawn _n + 1
    outer := spawn await start(1)
    await outer
  }
}
