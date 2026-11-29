fn main() {
  (tx, rx) := channel(4)
  scope {
    spawn {
      tx.send(1)
      tx.close()
    }
    tx.close()
    tx.send(2)
  }
  for v in rx {
    print(v)
  }
}
