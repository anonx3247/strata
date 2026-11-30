from std.time use SystemClock, Clock, ms

/// One round: a receiver's `select` waits on `a` (unbuffered) and `b`. A
/// sender's `select` sends on `a`, then sends on `b`. Whether the sender's
/// `select` said its value was sent while it was left in `a`, with no one
/// to take it.
fn stranded(clock: SystemClock) -> Bool {
  (a, a_rx) := channel()
  (b, b_rx) := channel(1)
  sent := scope {
    spawn {
      select {
        a_rx.recv() as x => (),
        b_rx.recv() as y => (),
      }
    }
    s := spawn {
      r := select {
        a.send(1) as sent => sent is Ok,
        clock.after(ms(300)) => false,
      }
      b.send(7) except { () }
      a.close()
      b.close()
      r
    }
    a.close()
    b.close()
    await s
  }
  sent && a_rx.recv() is Some
}

fn main(clock: SystemClock) {
  mut n := 0
  for _ in 0..20 {
    if stranded(clock) {
      n += 1
    }
  }
  print(f"sent but left in the channel: {n} of 20")
}
