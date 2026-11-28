fn main() {
  (tx, rx) := channel()
  r := race {
    {
      tx.send(1) except return
      tx.close()
      1
    } as a => a,
    2 as b => b,
  }
  tx.close()
  print(r)
  print(f"left: {rx.recv()}")
}
