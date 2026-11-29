fn take3(rx: Receiver[Int]) -> Int {
  mut total := 0
  for v in rx {
    total += v
    if v == 3 {
      break
    }
  }
  total
}

fn main() {
  scope {
    (tx, rx) := channel()
    spawn {
      mut i := 0
      loop {
        tx.send(i) except break
        i += 1
      }
      print(f"producer stopped after {i}")
    }
    tx.close()
    print(take3(rx))
  }
  (a, b) := channel(1)
  match a.send(1) {
    Ok(_) => print("sent"),
    Err(NoReceiver) => print("no receiver"),
  }
  a.close()
  print(b.recv())
}
