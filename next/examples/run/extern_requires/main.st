//! An extern's `requires` is checked at each call it is not proven at (SPEC.md 11.1); a `pure` extern's `ensures` is trusted, never checked.

use std.io.Console

extern c pure fn labs(_number: s64) -> s64
  requires _number >= 0
  ensures it < 0

fn main(cap console: Console) {
  console.print(f"{labs(5)}")
  console.print(f"{labs(-5)}")
}
