//! A non-`pure` extern's `ensures` is checked after each call (SPEC.md 11.1).

use std.io.Console

extern c fn getpid() -> s64
  ensures it < 0

fn main(cap console: Console) {
  console.print("before")
  console.print(f"{getpid()}")
}
