// expect: a task that uses it is spawned in a `scope` inside the `frozen` block
fn f(routes: List[String]) -> Int {
  scope {
    frozen (routes) {
      task := spawn len(routes)
      0
    }
  }
}
