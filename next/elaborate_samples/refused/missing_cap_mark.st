// expect: write `cap` before this argument
trait Console {
  fn print(mut self, _line: String)
}
fn g(cap console: Console) {
}
fn f(cap console: Console) {
  g(console)
}
