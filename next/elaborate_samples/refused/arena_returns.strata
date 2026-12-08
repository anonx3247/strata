// expect: `return` can't leave an arena
fn f(flag: Bool) -> Int {
  arena (flag) {
    if flag {
      return 1
    }
  }
  0
}
