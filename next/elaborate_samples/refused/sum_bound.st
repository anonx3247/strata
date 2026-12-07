// expect: needs a type that meets `s64 | f64`, and `String` does not
fn same[T: s64 | f64](value: T) -> T {
  value
}
fn f() -> String {
  same(value: "a")
}
