// expect: is frozen: it can't leave its `frozen` block
fn f(routes: List[String]) -> List[String] {
  frozen routes as shared {
    shared
  }
}
