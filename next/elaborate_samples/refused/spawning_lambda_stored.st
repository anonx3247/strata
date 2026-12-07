// expect: `start` is only called or given to a call
fn f() -> Int {
  scope {
    start := (_n: Int) -> spawn _n + 1
    starts := [start]
    starts.len()
  }
}
