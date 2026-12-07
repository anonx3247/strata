/// A sum as a bound: the parameter is one of the members.
fn same[T: s64 | f64](value: T) -> T {
  value
}

fn scalar[S: Scalar](value: S) -> S {
  value
}

fn nested[T: Bool | (s64 | String)](value: T) -> T {
  value
}

fn passed_on[T: s64 | f64](value: T) -> T {
  scalar(value: same(value))
}

fn uses() -> (s64, f64, Int, u8, Bool, s64 | String) {
  wide: s64 | String = 3
  (same(value: (3: s64)), same(value: 2.5), scalar(value: 7), scalar(value: (1: u8)), nested(value: true), nested(value: wide))
}
