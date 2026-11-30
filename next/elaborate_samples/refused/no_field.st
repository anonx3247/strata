// expect: has no field `z`
type Point = { x: s64, y: s64 }
fn f(point: Point) -> s64 {
  point.z
}
