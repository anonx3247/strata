/// A `match` over a type parameter bound by a sum names each member.
fn kind[T: s64 | f64](value: T) -> String {
  match T {
    s64 => "an integer",
    f64 => "a float",
  }
}
