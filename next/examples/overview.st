use std.io.{Console, IoError}
use std.fs.Files
use std.process.Process

/// Counts the lines of each file named on the command line.
fn main(cap console: Console, cap files: Files, cap process: Process) -> Result[(), IoError] {
  for path in process.arguments() {
    text := files.read(path)!
    console.print(f"{path}: {text.lines().len()} lines")
  }
}

fn mean(_xs: NonEmpty[f64]) -> f64 {
  _xs.fold(0.0, (sum, x) -> sum + x) / f64(_xs.len())
}

