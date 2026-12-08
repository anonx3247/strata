//! Tests that take capabilities (SPEC.md 6.10): `Files` is a temporary folder, `Clock` a virtual clock, any other a do-nothing mock; an `integration test` gets the real ones.

use std.io.Console
use std.fs.Files
use std.time.{Clock, seconds}

fn greet(name: String, cap console: Console) -> Int {
  console.print("hello, " + name)
  name.byte_len().to_int()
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

/// A plain test's `Files` is a temporary folder of its own: nothing is there before, and what the test writes it reads back.
test files_are_a_temporary_folder(cap files: Files) {
  assert !files.exists("strata.toml")
  assert saved(path: "kept.txt", cap files)
  text := match files.read("kept.txt") {
    Ok(read) => read,
    Err(problem) => problem.message,
  }
  assert text == "kept"
}

/// A plain test's `Clock` is virtual: an hour's sleep takes no real time, and moves the clock an hour.
test the_clock_is_virtual(cap clock: Clock) {
  start := clock.now()
  mut clock.sleep(seconds(3600))
  assert clock.now() - start == 3600000000000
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

contract Ledger: Capability {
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
