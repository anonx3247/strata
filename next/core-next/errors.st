//! `Error` and `panic` (SPEC.md 7.5).

pub trait Error {
}

/// Stops the task with a message: for a state the code holds impossible.
pub fn panic(_message: String) -> Never {
  value_of(strata_panic(word_of(_message)))
}
