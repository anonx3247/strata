//! The size of a task's stack is the program's (SPEC.md 9.10): `task_stack` under `[run]` in strata.toml gives every task 64 MiB here, enough for 200000 calls inside each other.

use std.io.Console

fn depth(levels: Int) -> Int {
  if levels == 0 {
    0
  } else {
    1 + depth(levels: levels - 1)
  }
}

fn main(cap console: Console) {
  deep := scope {
    task_ := spawn depth(levels: 200000)
    await task_
  }
  console.print(f"a task {deep} calls deep on the program's stack size")
}
