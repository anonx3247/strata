// expect: `Iterator[String]` is expected, found `Steps`
type Steps = { left: Int }
impl Iterator[Int] for Steps {
  fn next(mut self) -> Option[Int] {
    None
  }
}
fn f() -> Iterator[String] {
  Steps { left: 1 }
}
