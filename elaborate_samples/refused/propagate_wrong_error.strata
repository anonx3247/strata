// expect: `Denied` is expected, found `NotFound`
type Failure =
  | NotFound
  | Denied
fn g() -> Result[s64, NotFound] {
  1
}
fn f() -> Result[s64, Denied] {
  g()!
}
