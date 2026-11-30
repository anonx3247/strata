// expect: is thrown away: write `_ := …`
fn g() -> s64 {
  1
}
fn f() {
  g()
  g()
}
