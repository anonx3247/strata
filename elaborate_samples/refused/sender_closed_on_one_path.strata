// expect: holds something to close
fn f(flag: Bool) -> Int {
  (tx, rx) := channel()
  if flag {
    tx.close()
  }
  rx.recv() or 0
}
