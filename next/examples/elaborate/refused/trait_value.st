// expect: a trait used as a type: not built yet
trait Drawable {
  fn draw(self) -> String
}
fn f(shape: Drawable) -> String {
  shape.draw()
}
