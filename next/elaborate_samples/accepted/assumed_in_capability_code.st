//! `assumed` in capability code: an impl of a capability trait for a concrete type.

trait Clock: Capability {
  fn now(self) -> Int
}

type SystemClock = { start: Int }

impl Clock for SystemClock {
  fn now(self) -> Int
    assumed ensures it >= self.start {
    self.start
  }
}
