//! What lab.h doesn't say.

from lab use LabCounter

/// A counter is freed when its last holder drops it.
impl Release for LabCounter {
  fn release(self) {
    lab_counter_free(self)
  }
}

/// Never negative.
extern c fn lab_live() -> I64
  ensures it >= 0
