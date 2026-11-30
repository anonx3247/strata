// expect: functions have no `==`
fn f(left: (s64) -> s64, right: (s64) -> s64) -> Bool {
  left == right
}
