//! A lambda that spawns, bound to a name (SPEC.md 9.1): its tasks go to the scope it is written in, whether it is called here or by `twice`, inside a scope of its own that ends while the tasks still wait.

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
  (go, ready) := channel(capacity: 3)
  (done, results) := channel(capacity: 3)
  scope {
    start := () -> {
      _ := spawn tell(ready, done)
    }
    start()
    twice(run: start)
    console.print("the scope inside `twice` ended with three tasks waiting")
    go.send(1) except {}
    go.send(2) except {}
    go.send(3) except {}
    go.close()
    done.close()
  }
  mut total := 0
  for number in results {
    total += number
  }
  console.print(f"the three tasks ended with the scope they were written in: {total}")
}
