// expect: an arena changes nothing outside it: `kept` is bound outside the arena
fn f(rows: List[Int]) -> Int {
  mut kept: List[Int] = []
  arena (rows, kept) {
    mut kept.push(rows.len().to_int())
  }
  kept.len().to_int()
}
