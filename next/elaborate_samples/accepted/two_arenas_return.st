//! A `return` that leaves two arenas at once (SPEC.md 10.3): its value is copied out of each.

fn out_of_two_arenas(flag: Bool) -> Int {
  arena () {
    arena () {
      if flag {
        return 1
      }
    }
  }
  0
}
