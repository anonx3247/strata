// expect: `!` and `except` are for a `Result`, and this is a `Option[Int]`: `?` passes `None` on, `or` gives a value in its place
fn first(values: []Int) -> Int? {
  Some(values.get(0)! + 1)
}
