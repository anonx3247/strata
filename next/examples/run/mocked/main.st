//! Tests that take capabilities: each gets a do-nothing mock (SPEC.md 6.10).

use std.io.{Console}

use std.fs.{Files}

fn greet(_name: String, cap console: Console) -> Int {
  console.print("hello, " + _name)
  _name.byte_len()
}

fn saved(_path: String, cap files: Files) -> Bool {
  match files.write(_path, "kept") {
    Ok(_) => true,
    Err(_) => false,
  }
}

fn main(cap console: Console) {
  _ := greet("world", cap console)
}

/// A mocked console prints nothing, and the function still gives its value.
test greets_a_mock(cap console: Console) {
  assert greet("you", cap console) == 3
}

/// A mocked `Files` writes nothing and says it did; it reads nothing, and says so with an error of zeros.
test files_do_nothing(cap files: Files) {
  assert saved("nowhere.txt", cap files)
  assert !files.exists("nowhere.txt")
  message := match files.read("nowhere.txt") {
    Ok(_) => "read",
    Err(problem) => problem.message,
  }
  assert message == ""
}

/// `mock T` makes one in a test's body.
test a_mock_written_out {
  console := mock Console
  assert greet("abc", cap console) == 3
}
