//! A blocking call (SPEC.md 9.7, 9.13): `sleep` of the C library runs on a helper thread while its task is parked, so the carrier's other task goes on.

use std.io.{Console}

extern c blocking fn sleep(_seconds: s64) -> s64

fn work(naps: Bool, done: Sender[String]) {
  if naps {
    _ := sleep(1)
    done.send("the sleeper is back") except return
  } else {
    mut total := 0
    for number in 0..1000 {
      total += number
    }
    done.send(f"the counter is done: {total}") except return
  }
}

fn main(cap console: Console) {
  scope {
    (done_tx, done_rx) := channel()
    for naps in [true, false] {
      spawn(on: Here) work(naps, done: done_tx)
    }
    done_tx.close()
    for line in done_rx {
      console.print(line)
    }
  }
}
