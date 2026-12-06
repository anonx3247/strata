// expect: a `String` is none: go through its parts
fn count(text: String) -> Int {
  mut n := 0
  for c in text {
    n += 1
  }
  n
}
