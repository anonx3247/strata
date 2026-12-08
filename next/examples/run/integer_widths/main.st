use std.io.Console

/// Any width from 1 to 128 is a type: `u37` is `Unsigned[37]`, with the operators written once for every width.
fn odd_width(x: u37, y: u37) -> Bool {
  x * y + y > x.wrapping_sub(y)
}

/// `Signed[12]` and `s12` are one type.
fn same(x: Signed[12]) -> s12 {
  x
}

fn main(cap console: Console) {
  a: s8 = -100
  b: s8 = 27
  c: u37 = 1000
  console.print(f"{a + b} {a.wrapping_sub(b)} {(-a).max(b)} {a < b}")
  console.print(f"{u8.checked(255)} {u8.checked(256)}")
  console.print(f"{odd_width(x: c, y: 3)} {same(x: 2000) == 2000} {s64(a) * 3}")
  n: usize = 3
  console.print(f"{n + n} {n.max(10)} {u64(n)}")
}
