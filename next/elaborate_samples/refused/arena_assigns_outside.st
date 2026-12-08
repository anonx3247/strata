// expect: an arena changes nothing outside it: `total` is bound outside the arena
fn f(rows: List[Int]) -> Int {
  mut total := 0
  arena (rows) {
    total = rows.len()
  }
  total
}
