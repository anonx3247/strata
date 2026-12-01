// expect: a lambda that spawns into the scope around it can't leave that scope
fn f() -> Int {
  scope {
    start := (_n: Int) -> spawn _n + 1
    await start(1)
  }
}
