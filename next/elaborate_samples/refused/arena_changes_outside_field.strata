// expect: an arena changes nothing outside it: `kept` is bound outside the arena
type Kept = { rows: List[Int] }

fn f(rows: List[Int]) -> Int {
  mut kept := Kept { rows: [] }
  arena (rows, kept) {
    mut kept.rows.push(rows.len())
  }
  kept.rows.len()
}
