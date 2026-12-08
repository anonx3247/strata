//! Methods a contract gives without a receiver: called on a type parameter, on `Self` in a default, and on a type by name where the result says which type.

use std.io.Console

contract Bounded {
  fn least() -> Self
  fn greatest() -> Self
  fn label(self) -> String
  fn ends() -> (Self, Self) {
    (Self.least(), Self.greatest())
  }
  fn found(wanted: Bool) -> Option[Self] {
    if wanted {
      Some(Self.greatest())
    } else {
      None
    }
  }
}

impl Bounded for u8 {
  fn least() -> u8 {
    0
  }
  fn greatest() -> u8 {
    255
  }
  fn label(self) -> String {
    f"u8 {self}"
  }
}

impl Bounded for Bool {
  fn least() -> Bool {
    false
  }
  fn greatest() -> Bool {
    true
  }
  fn label(self) -> String {
    f"Bool {self}"
  }
}

fn span[T: Bounded](_like: T) -> String {
  f"{T.least().label()} to {T.greatest().label()}"
}

fn top[T: Bounded]() -> T {
  T.greatest()
}

fn main(cap console: Console) {
  console.print(span((7: u8)))
  byte: u8 = top()
  flag: Bool = top()
  console.print(span(flag))
  console.print(f"{byte} {flag}")
  found: Option[u8] = u8.found(wanted: true)
  missing: Option[Bool] = Bool.found(wanted: false)
  console.print(f"{found} {missing}")
}
