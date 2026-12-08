//! A file operation that fails inside an arena, round after round (SPEC.md 10.3): the reason the runtime keeps for the failure is in no arena, so the next failure, in another arena, lets go of nothing an arena had.

use std.io.Console
use std.fs.Files

fn main(cap console: Console, cap files: Files) {
  mut failures := 0
  mut longest := 0
  mut round := 0
  while round < 3000 {
    arena {
      match files.read(f"/nonexistent/{round}") {
        Ok(text) => {},
        Err(problem) => {
          failures += 1
          if problem.message.byte_len().to_int() > longest {
            longest = problem.message.byte_len().to_int()
          }
        },
      }
    }
    round += 1
  }
  console.print(f"{failures} reads failed; the longest reason has {longest} bytes")
}
