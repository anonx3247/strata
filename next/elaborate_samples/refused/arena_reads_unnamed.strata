// expect: an arena reads only what it names: write `limit` among its inputs
fn f(rows: List[Int], limit: Int) -> Int {
  arena (rows) {
    rows.len() + limit
  }
}
