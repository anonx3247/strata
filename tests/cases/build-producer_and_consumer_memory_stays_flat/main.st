/// A producer makes strings that a consumer frees, on other threads.
fn main() {
  (tx, rx) := channel(64)
  total := scope {
    spawn {
      for i in 0..3_000_000 {
        tx.send(f"item {i}") except break
      }
      tx.close()
    }
    t := spawn {
      mut n := 0
      for s in rx {
        n += byte_len(s)
      }
      n
    }
    tx.close()
    await t
  }
  print(total)
}
