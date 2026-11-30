// expect: is expected, found `Sink[Circle]`
type Shape =
  | Circle { r: Int }
  | Empty
type Sink[T] = { put: (T) -> () }
fn f(sink: Sink[Circle]) -> Sink[Shape] {
  sink
}
