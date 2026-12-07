//! `select` (SPEC.md 9.4): a receive, a send and a clock's `after`, on a virtual clock so that the timers take no real time.

use std.io.Console
use std.time.{Clock, VirtualClock, ms}

fn slow(out: Sender[Int], cap clock: Clock) {
  mut clock.sleep(ms(50))
  out.send(7) except return
}

fn main(cap console: Console) {
  clock := VirtualClock.start()
  scope {
    (jobs_tx, jobs_rx) := channel()
    (results_tx, results_rx) := channel(capacity: 1)
    spawn slow(out: jobs_tx, cap clock)
    mut rounds := 0
    mut done := false
    while !done {
      rounds += 1
      select {
        jobs_rx.recv() as job => match job {
          Some(number) => console.print(f"round {rounds}: job {number}"),
          None => {
            console.print(f"round {rounds}: no more jobs")
            done = true
          },
        },
        results_tx.send(rounds) as sent => match sent {
          Ok(_) => console.print(f"round {rounds}: sent"),
          Err(_) => console.print(f"round {rounds}: nobody listens"),
        },
        clock.after(ms(20)) => console.print(f"round {rounds}: 20 ms passed"),
      }
    }
    results_tx.close()
    console.print(f"buffered: {results_rx.recv() or 0}")
  }
}
