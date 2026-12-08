//! `!`, `?`, `or` and `except`.

use std.io.Console

type Failure =
  | Empty
  | Negative { value: Int }

fn checked(_value: Int) -> Result[Int, Failure] {
  if _value < 0 {
    return Negative { value: _value }
  }
  if _value == 0 {
    return Empty
  }
  _value
}

fn doubled(_value: Int) -> Result[Int, Failure] {
  value := checked(_value)!
  value * 2
}

fn first_positive(_values: List[Int]) -> Option[Int] {
  _values.find(v -> v > 0)
}

fn next_after(_values: List[Int]) -> Option[Int] {
  first := first_positive(_values)?
  first + 1
}

fn describe(_failure: Failure) -> String {
  match _failure {
    Empty => "empty",
    Negative { value } => f"negative {value}",
  }
}

fn main(cap console: Console) {
  console.print(f"{doubled(4) except 0}")
  console.print(f"{doubled(-3) except 0}")
  shown := doubled(-3) except e { byte_len_of(describe(e)) }
  console.print(f"{shown}")
  console.print(f"{next_after([-1, 0, 6]) or 0}")
  console.print(f"{next_after([-1]) or 0}")
  match doubled(0) {
    Ok(value) => console.print(f"ok {value}"),
    Err(failure) => console.print(describe(failure)),
  }
}

fn byte_len_of(_text: String) -> Int {
  _text.byte_len().to_int()
}
