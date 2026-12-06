//! `race` (SPEC.md 9.5): the first arm to end wins, and the others are cancelled at their next function entry or loop back edge.

use std.io.Console
use std.time.{Clock, VirtualClock, ms}

fn spin(_from: Int) -> Int {
  mut count := _from
  loop {
    count += 1
  }
  count
}

fn after_sleep(value: Int, length: s64, cap clock: Clock) -> Int {
  mut clock.sleep(ms(length))
  value
}

fn main(cap console: Console) {
  clock := VirtualClock.start()
  first: Int = race {
    spin(0) as count => count,
    after_sleep(value: 42, length: 0, cap clock) as value => value,
  }
  console.print(f"the quick arm wins over the spinner: {first}")
  second: Int = race {
    after_sleep(value: 1, length: 500, cap clock) as value => value,
    clock.after(ms(100)) => -1,
  }
  console.print(f"the deadline wins: {second}")
  third: Int = race {
    after_sleep(value: 3, length: 30, cap clock) as value => value,
    after_sleep(value: 2, length: 20, cap clock) as value => value,
    clock.after(ms(100)) => -1,
  }
  console.print(f"the shorter sleep wins: {third}")
}
