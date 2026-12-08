/// A body over a sum bound uses what each member has: both members add.
fn doubled[T: s64 | f64](value: T) -> T {
  value + value
}

fn uses() -> (s64, f64) {
  (doubled(value: (3: s64)), doubled(value: 1.5))
}
