// expect: a task's handle can't be stored outside its scope
fn f() -> Int {
  mut handles: List[Task[Int]] = []
  scope {
    mut handles.push(spawn 1)
  }
  len(handles)
}
