// expect: `?` and `or` are for an `Option`, and this is a `Result[f64, OutOfRange]`: `!` passes its error on, `except` handles it
fn halved(value: Int) -> f64 ! OutOfRange {
  Ok(f64(value)? / 2.0)
}
