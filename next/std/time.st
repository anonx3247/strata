//! Time (SPEC.md 9.7, 13.1): a clock gives the time, sleeps, and the deadline a `select`'s or a `race`'s `after` arm waits for.

use core.runtime.{runtime_time_now, runtime_time_sleep, runtime_time_virtual}

use core.channel.{Deadline}

/// A length of time, in nanoseconds.
pub type Duration = { pub nanoseconds: s64 }

/// A length of time from milliseconds.
pub fn ms(_count: s64) -> Duration {
  Duration { nanoseconds: _count * 1000000 }
}

/// A length of time from seconds.
pub fn seconds(_count: s64) -> Duration {
  Duration { nanoseconds: _count * 1000000000 }
}

/// The time, sleeps and deadlines.
pub trait Clock: Capability {
  /// The time now, in nanoseconds from a start the clock chooses.
  fn now(self) -> s64
  /// Waits for a length of time.
  fn sleep(mut self, _length: Duration)
  /// The time a length of time from now: what an `after` arm waits for.
  fn after(self, _length: Duration) -> Deadline
}

/// The clock the runtime gives `main`.
pub type SystemClock =
  | TheSystemClock

impl Clock for SystemClock {
  fn now(self) -> s64 {
    runtime_time_now()
  }
  fn sleep(mut self, _length: Duration) {
    _ := runtime_time_sleep(runtime_time_now() + _length.nanoseconds)
  }
  fn after(self, _length: Duration) -> Deadline {
    Deadline { at: runtime_time_now() + _length.nanoseconds }
  }
}

/// A clock that moves to its next deadline only when every task waits (SPEC.md 9.7): a test of timers takes no real time.
pub type VirtualClock =
  | TheVirtualClock

/// Makes the run's clock virtual, and gives it.
pub fn virtual_clock() -> VirtualClock {
  _ := runtime_time_virtual()
  TheVirtualClock
}

impl Clock for VirtualClock {
  fn now(self) -> s64 {
    runtime_time_now()
  }
  fn sleep(mut self, _length: Duration) {
    _ := runtime_time_sleep(runtime_time_now() + _length.nanoseconds)
  }
  fn after(self, _length: Duration) -> Deadline {
    Deadline { at: runtime_time_now() + _length.nanoseconds }
  }
}
