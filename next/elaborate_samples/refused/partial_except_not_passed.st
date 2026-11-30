// expect: `String` is expected, found `Ok[String
type Failure =
  | NotFound
  | Denied
fn load() -> String ! Failure {
  "text"
}
fn f() -> String {
  load() except {
    NotFound => "none",
  }
}
