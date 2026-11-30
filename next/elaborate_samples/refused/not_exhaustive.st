// expect: the match does not cover `Empty`
type Shape =
  | Circle { r: s64 }
  | Empty
fn f(shape: Shape) -> s64 {
  match shape {
    Circle { r } => r,
  }
}
