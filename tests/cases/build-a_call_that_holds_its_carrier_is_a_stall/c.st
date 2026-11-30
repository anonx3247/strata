from std.time use SystemClock, Clock, ms

/// Waits, unmarked.
extern c fn hold_carrier(ms: I64)

/// A task that holds its carrier for 80 ms while another task there waits
/// for a 5 ms timer: the timer is due long before the carrier is free.
pub fn stall(clock: SystemClock) -> Int {
  scope {
    held := spawn(on: Here) {
      hold_carrier(80.to_i64())
      1
    }
    timed := spawn(on: Here) {
      clock.sleep(ms(5))
      2
    }
    await held + await timed
  }
}
