fn slow(n: Int) -> List[Int] {
  mut s := []
  for i in 0..n {
    s = s + [i % 7]
  }
  s
}

fn main() {
  (tx, rx) := channel(4)
  scope {
    t := spawn slow(100)
    tx.send(t) except { () }
  }
  tx.close()
  mut total := 0
  for h in rx {
    total += len(await h)
  }
  print(total)
}
