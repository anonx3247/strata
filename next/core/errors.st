//! `Error` and `panic` (SPEC.md 7.5).

/// A type of errors.
pub trait Error {
}

/// Stops the task: for a state the code holds impossible.
pub fn panic(_message: String) -> Never {
  ?primitive
}
