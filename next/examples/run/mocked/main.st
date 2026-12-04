//! Tests that take capabilities: each gets a do-nothing mock (SPEC.md 6.10), and an `integration test` gets the real ones.

use std.io.Console
use std.fs.Files

fn greet(name: String, cap console: Console) -> Int {
  console.print("hello, " + name)
  name.byte_len()
}

fn saved(path: String, cap files: Files) -> Bool {
  match files.write(path, text: "kept") {
    Ok(_) => true,
    Err(_) => false,
  }
}

fn main(cap console: Console) {
  _ := greet(name: "world", cap console)
}

/// A mocked console prints nothing, and the function still gives its value.
test greets_a_mock(cap console: Console) {
  assert greet(name: "you", cap console) == 3
}

/// A mocked `Files` writes nothing and says it did; it reads nothing, and says so with an error of zeros.
test files_do_nothing {
  files := mock Files
  assert saved(path: "nowhere.txt", cap files)
  assert !files.exists("nowhere.txt")
  message := match files.read("nowhere.txt") {
    Ok(_) => "read",
    Err(problem) => problem.message,
  }
  assert message == ""
}

/// An integration test's `Files` is the real one, in the folder the test runs in.
integration test files_are_real(cap files: Files) {
  assert files.exists("strata.toml")
  assert !files.exists("nowhere.txt")
}

/// `mock T` makes one in a test's body.
test a_mock_written_out {
  console := mock Console
  assert greet(name: "abc", cap console) == 3
}

trait Ledger: Capability {
  fn names(self) -> List[String]
  fn seen(self) -> Set[Int]
  fn table(self) -> Dict[String, Int]
  fn pair(self) -> (Int, String)
}

/// A do-nothing method gives an empty list, set or dict, and a tuple of zeros.
test collections_are_empty {
  ledger := mock Ledger
  assert ledger.names().len() == 0
  assert ledger.seen().len() == 0
  assert ledger.table().len() == 0
  assert ledger.pair() == (0, "")
}
