//! A panic in a task that is not supervised ends the program (SPEC.md 9.2): exit code 3, with the message and the calls that led to it.

use std.io.Console

fn third(_numbers: List[Int]) -> Int {
  _numbers[2]
}

fn main(cap console: Console) {
  console.print("before the panic")
  scope {
    short: Task[Int] = spawn third([1, 2])
    console.print(f"never printed: {await short}")
  }
}
