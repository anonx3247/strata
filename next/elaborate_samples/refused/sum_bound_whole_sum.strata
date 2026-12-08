// expect: needs a type that meets `s64 | f64`, and `s64 | f64` does not
fn same[T: s64 | f64](value: T) -> T {
  value
}
fn f(value: s64 | f64) -> s64 | f64 {
  same(value)
}
