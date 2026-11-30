// expect: this call can't change it
trait Console {
  fn print(mut self, _line: String)
}
fn f(cap console: Console) {
  mut console.print("hello")
}
