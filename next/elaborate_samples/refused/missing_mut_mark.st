// expect: write `mut` before this argument
fn bump(mut counter: s64) {
  counter += 1
}
fn f() {
  mut counter: s64 = 0
  bump(counter)
}
