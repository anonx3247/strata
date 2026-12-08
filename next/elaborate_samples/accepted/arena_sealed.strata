//! A sealed arena (SPEC.md 10.3): it reads its inputs, changes only what it binds, nests with its own inputs, and awaits the tasks it spawns in a scope of its own.

fn doubled(value: Int) -> Int {
  value * 2
}

fn sealed(rows: List[Int], limit: Int) -> Int {
  arena (rows, limit) {
    mut kept: List[Int] = []
    for row in rows {
      if row > limit {
        mut kept.push(row)
      }
    }
    inner := arena (kept) {
      kept.len().to_int() * 10
    }
    scope {
      made: Task[Int] = spawn doubled(value: inner)
      await made
    }
  }
}
