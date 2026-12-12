//! Two tasks pass a number back and forth over two channels (SPEC.md 9.1, 9.3).

use std.io.Console

fn ponger(pings: Receiver[Int], pongs: Sender[Int]) {
  for ping in pings {
    pongs.send(ping + 1) except return
  }
}

fn main(cap console: Console) {
  total: Int = scope {
    (ping_tx, ping_rx) := channel()
    (pong_tx, pong_rx) := channel()
    spawn ponger(pings: ping_rx, pongs: pong_tx)
    mut value := 0
    for _ in 0..1000 {
      ping_tx.send(value) except break
      value = pong_rx.recv() or -1
    }
    ping_tx.close()
    value
  }
  console.print(f"after 1000 round trips: {total}")
}
