// expect: a variable can't be named `s64`: it is the name of a built-in type, which no binder or definition takes
fn doubled(value: Int) -> Int {
  s64 := value * 2
  s64
}
