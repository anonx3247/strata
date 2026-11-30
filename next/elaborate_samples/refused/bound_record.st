// expect: needs a type that meets
type Point = { x: Int }
fn due[T: { total: Int, .. }](document: T) -> Int {
  document.total
}
fn f() -> Int {
  due(document: Point { x: 1 })
}
