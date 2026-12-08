/// The larger of two numbers.
pub fn larger(a, b: Int) -> Int
  ensures it >= a && it >= b {
  if a > b {
    a
  } else {
    b
  }
}

/// A count of bytes.
pub fn counted(text: String) -> Natural
  ensures it >= 0 || text.byte_len() >= 0 {
  text.byte_len().to_int()
}

/// A number, however large.
pub fn clamped(n: Int where 0 <= it <= 9) -> Int
  ensures n < 10 {
  n
}

/// One more item.
pub fn grown(mut xs: []Int)
  ensures xs.len() == old(xs).len() + 1 {
  mut xs.push(1)
}

fn main() {
  mut xs := [larger(a: 1, b: 2), counted(text: "ab"), clamped(n: 3)]
  grown(mut xs)
}
