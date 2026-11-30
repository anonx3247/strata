// expect: changes its receiver: write `mut` before the call
fn f() {
  mut numbers: List[s64] = []
  numbers.push(1)
}
