//! Tests that take capabilities (SPEC.md 6.10): `Files` is a temporary folder, `Clock` a virtual clock, any other a do-nothing mock; an `integration test` gets the real ones.

use std.io.Console
use std.fs.Files
use std.time.{Clock, seconds}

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

/// A tally: its ghost state is the amounts added.
trait Tally {
  ghost added: []Int
  fn add(mut self, amount: Int)
    ensures self.added == old self.added + [amount]
  fn count(self) -> Int
    ensures it == self.added.len()
  fn reset(mut self)
}

/// A journal: a capability whose ghost state is the amounts entered.
trait Journal: Capability {
  ghost entered: []Int
  fn enter(mut self, amount: Int)
    ensures self.entered == old self.entered + [amount]
}

fn enter_twice(amount: Int, cap journal: Journal) {
  journal.enter(amount)
  journal.enter(amount: amount + 1)
}

/// A capability is passed in place: what a function it is passed to enters, its caller reads.
test a_ghost_capability_changes_in_place {
  journal := mock Journal with Ghost
  enter_twice(amount: 4, cap journal)
  journal.enter(amount: 9)
  assert journal.entered == [4, 5, 9]
}

/// A ghost mock of the console keeps what was written.
test a_ghost_console_keeps_what_was_written {
  console := mock Console with Ghost
  assert greet(name: "you", cap console) == 3
  assert greet(name: "them", cap console) == 4
  assert console.written == ["hello, you", "hello, them"]
}

/// A ghost mock runs what each `ensures` determines: the next ghost values and the result; a method that says nothing changes nothing.
test a_ghost_mock_runs_its_ensures {
  mut tally := mock Tally with Ghost
  assert tally.count() == 0
  mut tally.add(amount: 4)
  mut tally.add(amount: 9)
  mut tally.reset()
  assert tally.added == [4, 9]
  assert tally.count() == 2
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

/// A die: what each method promises of its result.
trait Die {
  fn roll(self) -> Int
    ensures 1 <= it && it <= 6
  fn steps(self, from: s64) -> s64
    ensures it > from && (it - from) % 2 == 0
  fn heads(self) -> Bool
}

/// A generated mock gives, for each call, a result drawn to meet the method's `ensures`.
test a_generated_mock_meets_its_ensures {
  die := mock Die with Generated
  mut rolls: []Int = []
  for _ in 0..20 {
    rolled := die.roll()
    assert 1 <= rolled && rolled <= 6
    mut rolls.push(rolled)
  }
  assert rolls.any(rolled -> rolled != rolls[0])
  moved := die.steps(from: 10)
  assert moved > 10 && (moved - 10) % 2 == 0
  _ := die.heads()
}
