/// Waits, unmarked.
extern c fn hold_carrier(ms: I64)

/// A task that holds its carrier for 80 ms while another task there is
/// ready to run.
pub fn stall() -> Int {
  scope {
    held := spawn(on: Here) {
      hold_carrier(80.to_i64())
      1
    }
    ready := spawn(on: Here) 2
    await held + await ready
  }
}
