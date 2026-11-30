// expect: tasks (`scope`): not built yet
fn f() {
  scope {
    spawn g()
  }
}
fn g() {
}
