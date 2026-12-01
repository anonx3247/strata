// expect: holds something to close, and a path out of this block neither closes it
fn f() -> Int {
  (tx, rx) := channel()
  _ := tx.send(1)
  rx.recv() or 0
}
