// expect: a `return` that crosses two arenas at once: not built yet
fn f(flag: Bool) -> Int {
  arena {
    arena {
      if flag {
        return 1
      }
    }
  }
  0
}
