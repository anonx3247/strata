// expect: a task's handle can't be captured by another task
fn f() -> Int {
  scope {
    first := spawn 1
    second := spawn await first
    await second
  }
}
