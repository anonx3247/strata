use std.io.Console

/// A function over a sum bound runs for each member.
fn doubled[T: s64 | f64](value: T) -> T {
  value + value
}

fn main(cap console: Console) {
  console.print(f"{doubled(value: (21: s64))}")
  console.print(f"{doubled(value: (1.25: f64))}")
}
