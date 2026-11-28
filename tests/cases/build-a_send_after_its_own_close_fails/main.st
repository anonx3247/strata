fn main() {
  (tx, rx) := channel(4)
  scope {
    spawn {
      tx.send(1) except return
      tx.close()
    }
    tx.close()
    tx.send(2) except return
  }
  for v in rx {
    print(v)
  }
}
