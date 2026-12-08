//! A record with a field of a contract's type: the field's value is called, changed and released as the type it is.

use std.io.Console

contract Source {
  fn pull(mut self) -> Option[Int]
}

type Counter = { at: Int }

impl Source for Counter {
  fn pull(mut self) -> Option[Int] {
    self.at += 1
    Some(self.at)
  }
}

type Wrapped = { source: Source }

impl Source for Wrapped {
  fn pull(mut self) -> Option[Int] {
    mut self.source.pull()
  }
}

fn main(cap console: Console) {
  mut wrapped := Wrapped { source: Counter { at: 0 } }
  console.print(f"{(mut wrapped.pull()) or 0} {(mut wrapped.pull()) or 0}")
  before := wrapped
  console.print(f"{(mut wrapped.pull()) or 0}")
  mut twice := Wrapped { source: before }
  console.print(f"{(mut twice.pull()) or 0} {(mut twice.pull()) or 0} {(mut wrapped.pull()) or 0}")
  sources: List[Source] = [Counter { at: 10 }, twice, wrapped]
  console.print(f"{sources.len()}")
}
