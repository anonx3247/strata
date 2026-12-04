//! `Error` and `panic` (SPEC.md 7.5).

use runtime.{word_of, value_of, runtime_panic}

pub trait Error {}

/// Stops the task with a message: for a state the code holds impossible.
pub fn panic(_message: String) -> Never {
  word_of(_message) |> runtime_panic |> value_of
}
