//! A program: `main` takes its capabilities, and passes each on with its mark.

use std.io.{Console, IoError}
use std.fs.Files
use std.process.Process

fn greet(name: String, cap console: Console) {
  console.print(f"hello {name}")
}

fn first_line(path: String, cap files: Files) -> Result[String, IoError] {
  text := files.read(path)!
  text.split("\n").first() or Ok("")
}

fn report(cap io: { console: Console, files: Files }) {
  if io.files.exists("notes.txt") {
    io.console.print("checked")
  }
}

fn main(cap console: Console, cap files: Files, cap process: Process) {
  for argument in process.arguments() {
    greet(name: argument, cap console)
  }
  line := first_line(path: "notes.txt", cap files) except failure {
    console.print_error(failure.message)
    process.exit(1)
  }
  console.print(line)
  input := console.read_line() or ""
  files.write(path: "copy.txt", text: input) except failure {
    console.print_error(failure.message)
  }
}

/// A greeting reaches the console.
test greets(cap console: Console) {
  greet(name: "ada", cap console)
}
