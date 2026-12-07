//! A lambda that spawns into the scope around it, bound to a name: called, and given to a call.

fn twice(run: (Int) -> Task[Int]) -> Int {
  await run(1) + await run(2)
}

fn f() -> Int {
  scope {
    start := (_n: Int) -> spawn _n + 1
    first := start(10)
    await first + twice(run: start)
  }
}
