//! A type whose field is its module's own.

pub type Sealed = { inside: s64 }

pub fn sealed(_value: s64) -> Sealed {
  Sealed { inside: _value * 2 }
}
