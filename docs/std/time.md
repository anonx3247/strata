# std.time

Time (SPEC.md 9.7, 13.1): a clock gives the time, sleeps, and the deadline a `select`'s or a `race`'s `after` arm waits for.

A length of time, in nanoseconds.

```
pub type Duration = { pub nanoseconds: s64 }
```

A length of time from milliseconds.

```
pub fn ms(_count: s64) -> Duration
```

A length of time from seconds.

```
pub fn seconds(_count: s64) -> Duration
```

The time, sleeps and deadlines.

```
pub contract Clock: Capability {
  /// The time now, in nanoseconds from a start the clock chooses.
  fn now(self) -> s64
  /// Waits for a length of time.
  fn sleep(mut self, _length: Duration)
  /// The time a length of time from now: what an `after` arm waits for.
  fn after(self, _length: Duration) -> Deadline
}
```

The clock the runtime gives `main`.

```
pub type SystemClock =
  | TheSystemClock
```

A clock that moves to its next deadline only when every task waits (SPEC.md 9.7): a test of timers takes no real time.

```
pub type VirtualClock =
  | TheVirtualClock
```

Makes the run's clock virtual, and gives it.

```
pub fn virtual_clock() -> VirtualClock
```
