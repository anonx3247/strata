//! `!`, `?`, `or` and `except`.

type Failure =
  | Empty
  | Negative { value: s64 }

fn checked(_value: s64) -> s64 ! Failure {
  if _value < 0 {
    return Err(Negative { value: _value })
  }
  if _value == 0 {
    return Err(Empty)
  }
  Ok(_value)
}

fn doubled(_value: s64) -> s64 ! Failure {
  value := checked(_value)!
  Ok(value * 2)
}

fn first_positive(_values: List[s64]) -> s64? {
  _values.find(v -> v > 0)
}

fn next_after(_values: List[s64]) -> s64? {
  first := first_positive(_values)?
  Some(first + 1)
}

fn describe(_failure: Failure) -> String {
  match _failure {
    Empty => "empty",
    Negative { value } => f"negative {value}",
  }
}

fn main() {
  print_line(f"{doubled(4) except 0}")
  print_line(f"{doubled(-3) except 0}")
  shown := doubled(-3) except e { describe(e) |> byte_len_of }
  print_line(f"{shown}")
  print_line(f"{next_after([-1, 0, 6]) or 0}")
  print_line(f"{next_after([-1]) or 0}")
  match doubled(0) {
    Ok(value) => print_line(f"ok {value}"),
    Err(failure) => print_line(describe(failure)),
  }
}

fn byte_len_of(_text: String) -> s64 {
  _text.byte_len()
}
