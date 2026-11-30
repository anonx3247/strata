//! `Capability` and `Resource` (SPEC.md 12.9).

/// A value that reaches the outside world. It has no methods: a trait under it is a capability trait.
pub trait Capability {
}

/// A value that must be closed.
pub trait Resource {
  fn close(self)
}
