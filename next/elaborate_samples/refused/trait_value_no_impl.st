// expect: `Drawable` is expected, found `String`
contract Drawable {
  fn draw(self) -> String
}
fn shown(shape: Drawable) -> String {
  shape.draw()
}
fn f() -> String {
  shown(shape: "three")
}
