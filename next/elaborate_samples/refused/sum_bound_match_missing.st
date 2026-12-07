// expect: f64
fn kind[T: s64 | f64](value: T) -> String {
  match T {
    s64 => "an integer",
  }
}
