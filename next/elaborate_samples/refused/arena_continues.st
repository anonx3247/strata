// expect: `continue` can't leave an arena
fn f(rows: List[Int]) -> Int {
  for row in rows {
    arena {
      continue
    }
  }
  0
}
