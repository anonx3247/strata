//! A supervised task that panics (SPEC.md 9.2): its `await` gives the panic, the task it started stops, and its sibling goes on.

use std.io.Console

fn checked(numbers: List[Int], index: Int) -> Int {
  numbers[index]
}

fn sum(numbers: List[Int]) -> Int {
  mut total := 0
  for number in numbers {
    total += number
  }
  total
}

fn waits_below(numbers: List[Int]) -> Int {
  scope {
    (never_tx, never_rx) := channel()
    waiting: Task[Int] = spawn {
      never_rx.recv() or 0
    }
    wrong := checked(numbers, index: 10)
    never_tx.send(wrong) except {}
    never_tx.close()
    await waiting
  }
}

fn main(cap console: Console) {
  numbers := [1, 2, 3]
  scope {
    failing: Task[Result[Int, Panic]] = supervised spawn checked(
      numbers,
      index: 5,
    )
    below: Task[Result[Int, Panic]] = supervised spawn waits_below(numbers)
    fine: Task[Result[Int, Panic]] = supervised spawn sum(numbers)
    sibling: Task[Int] = spawn sum(numbers)
    match await failing {
      Ok(value) => console.print(f"no panic: {value}"),
      Err(failure) => console.print(f"the task panicked: {failure.message}"),
    }
    match await below {
      Ok(value) => console.print(f"no panic: {value}"),
      Err(failure) => console.print(
        f"a task with a task below it panicked: {failure.message}",
      ),
    }
    match await fine {
      Ok(value) => console.print(f"a supervised task that ends well: {value}"),
      Err(failure) => console.print(f"a panic: {failure.message}"),
    }
    console.print(f"the sibling: {await sibling}")
  }
}
