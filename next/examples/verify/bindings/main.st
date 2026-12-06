/// A number below ten.
pub type Small = Int where it < 10

/// Fifty, bound as a `Small`.
pub fn bind_fifty() -> Int {
  s: Small = 50
  s
}

/// Any number, bound as a `Small`.
pub fn bind_any(n: Int) -> Int {
  s: Small = n
  s
}

/// A number below five, bound as a `Small`.
pub fn bind_low(n: Int where it < 5) -> Int {
  s: Small = n
  s
}

fn main() {
  _ := bind_low(n: 1)
}
