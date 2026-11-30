// expect: is expected, found `Cell[Circle]`
type Shape =
  | Circle { r: Int }
  | Empty
type Cell[T] = { get: () -> T, set: (T) -> () }
fn f(cell: Cell[Circle]) -> Cell[Shape] {
  cell
}
