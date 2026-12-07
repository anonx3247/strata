use std.io.Console

/// A function over a sum bound runs for each member.
fn doubled[T: s64 | f64](value: T) -> T {
  value + value
}

/// A `match` over the bound's members keeps the arm of the member it is compiled for.
fn kind[T: s64 | f64](value: T) -> String {
  match T {
    s64 => "an integer",
    f64 => "a float",
  }
}

fn main(cap console: Console) {
  console.print(f"{doubled(value: (21: s64))}")
  console.print(f"{doubled(value: (1.25: f64))}")
  console.print(kind(value: (1: s64)))
  console.print(kind(value: (1.5: f64)))
}
