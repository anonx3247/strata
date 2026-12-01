//! Ownership asked for (SPEC.md 10.7, to try; 12.9).

/// A value with one owner and no count: never copied, only moved with `move`.
pub type Owned[T] = { value: T }

/// Makes a value owned.
pub fn owned[T](_value: T) -> Owned[T] {
  Owned { value: _value }
}

impl[T] Owned[T] {
  /// The value, read without taking it.
  pub fn held(self) -> T {
    self.value
  }
}
