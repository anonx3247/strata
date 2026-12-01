// expect: is used after it was closed or given to a task
fn f() -> Int {
  (tx, rx) := channel()
  tx.close()
  _ := tx.send(1)
  rx.recv() or 0
}
