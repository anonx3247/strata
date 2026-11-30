// expect: a method called through a trait value (`print`): not built yet
trait Console {
  fn print(mut self, _line: String)
}
fn f(cap console: Console) {
  mut console.print("hello")
}
