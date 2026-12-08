// expect: and this `return` neither closes it nor returns it
fn f(flag: Bool) -> Int {
  (tx, rx) := channel()
  if flag {
    return 1
  }
  tx.close()
  rx.recv() or 0
}
