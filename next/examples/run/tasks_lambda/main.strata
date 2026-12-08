//! A `spawn` in a lambda's body goes to the scope the lambda is written in (SPEC.md 9.1), whatever scope is open where the lambda runs: `twice` runs the lambda inside a scope of its own, which ends while the two tasks still wait for a message that is sent only after `twice` has returned.

use std.io.Console

fn twice(run: () -> ()) {
  scope {
    run()
    run()
  }
}

fn tell(ready: Receiver[Int], done: Sender[Int]) {
  for number in ready {
    done.send(number * 10) except return
    return
  }
}

fn main(cap console: Console) {
  (go, ready) := channel(capacity: 2)
  (done, results) := channel(capacity: 2)
  scope {
    twice(run: () -> {
      _ := spawn tell(ready, done)
    })
    console.print("the scope inside `twice` ended with both tasks waiting")
    go.send(1) except {}
    go.send(2) except {}
    go.close()
    done.close()
  }
  mut total := 0
  for number in results {
    total += number
  }
  console.print(f"both tasks ended with the scope they were written in: {total}")
}
