//! `assumed` in capability code: an impl of a capability contract for a concrete type.

contract Clock: Capability {
  fn now(self) -> Int
}

type SystemClock = { start: Int }

impl Clock for SystemClock {
  fn now(self) -> Int
    assumed ensures it >= self.start {
    self.start
  }
}
