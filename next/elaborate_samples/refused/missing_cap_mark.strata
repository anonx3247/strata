// expect: write `cap` before this argument
contract Console: Capability {
  fn print(mut self, _line: String)
}
fn g(cap console: Console) {
}
fn f(cap console: Console) {
  g(console)
}
