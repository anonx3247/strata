// expect: a task spawned in an arena ends inside it
fn one() -> Int {
  1
}

fn f() -> Int {
  scope {
    arena {
      made: Task[Int] = spawn one()
      0
    }
  }
}
