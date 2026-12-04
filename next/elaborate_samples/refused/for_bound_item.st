// expect: no impl of `Add` takes `Int` and `String`
trait Lines: Iterable[String] {
  fn total(self) -> Int {
    mut total := 0
    for line in self {
      total += line
    }
    total
  }
}
