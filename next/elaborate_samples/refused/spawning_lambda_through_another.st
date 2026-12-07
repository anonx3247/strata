// expect: `later` is only called or given to a call
fn f() -> Int {
  scope {
    start := (_n: Int) -> spawn _n + 1
    later := () -> start(1)
    keep := later
    await keep()
  }
}
