//! A test whose verdict depends on the order two tasks run in. A seed gives one order (SPEC.md 9.7), so `next test --seed N` gives one verdict.

use std.io.Console

fn say(out: Sender[Int], number: Int) {
  out.send(number) except return
}

fn main(cap console: Console) {
  console.print("seeded")
}

/// The first task spawned is the first heard: true of some orders only.
test the_first_spawned_is_heard_first {
  scope {
    (numbers_tx, numbers_rx) := channel()
    spawn say(out: numbers_tx, number: 1)
    spawn say(out: numbers_tx, number: 2)
    first := numbers_rx.recv() or 0
    second := numbers_rx.recv() or 0
    assert first + second == 3
    assert first == 1
  }
}
