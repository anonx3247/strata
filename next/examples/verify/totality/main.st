/// Seven, by way of `pong`.
pub fn ping(n: Int) -> Int
  ensures it == 7 {
  pong(n)
}

/// Seven, by way of `ping`.
pub fn pong(n: Int) -> Int
  ensures it == 7 {
  ping(n)
}

/// Zero, after a loop with no measure.
pub fn spin(n: Int) -> Int
  ensures it == 0 {
  mut left := n
  while left != 0 {
    left -= 2
  }
  left
}

/// Zero, by way of `spin`.
pub fn calls_spin(n: Int) -> Int
  ensures it == 0 {
  spin(n)
}

/// A number that differs from itself, were it ever given.
pub fn loops(n: Int) -> Int
  ensures it != it {
  loops(n)
}

/// Twice a number.
pub fn doubled(n: Int) -> Int
  ensures it == n + n {
  2 * n
}

/// Four times a number, by way of `doubled`.
pub fn fourfold(n: Int) -> Int
  ensures it == 4 * n {
  doubled(n: doubled(n))
}

law absurd(n: Int)
  holds loops(n) == 0 && 1 == 2

law fourfold_is_even(n: Int)
  holds fourfold(n) == 2 * doubled(n)

fn main() {
  _ := fourfold(n: 1)
}
