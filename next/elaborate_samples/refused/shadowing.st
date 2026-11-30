// expect: `x` is already a variable here
fn f(x: s64) -> s64 {
  x := x + 1
  x
}
