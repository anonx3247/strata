fn main() {
  (tx, rx) := channel(4)
  scope {
    spawn {
      tx.send(1) except { () }
      tx.close()
    }
    tx.close()
    tx.send(2) except { () }
  }
  for v in rx {
    print(v)
  }
}
