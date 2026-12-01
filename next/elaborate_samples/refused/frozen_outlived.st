// expect: a task that uses it is spawned in a `scope` inside the `frozen` block
fn f(routes: List[String]) -> Int {
  scope {
    frozen routes as shared {
      task := spawn len(shared)
      0
    }
  }
}
