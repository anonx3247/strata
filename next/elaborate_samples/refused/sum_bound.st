// expect: a sum as a bound (SPEC.md 6.7): not built yet
fn twice[T: s64 | (f64 | Int)](value: T) -> T {
  value
}
