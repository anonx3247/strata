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

/// A number, after a function held in a local is called with it.
pub fn through_a_value(n: Int) -> Int
  ensures it == n {
  held := spin
  _ := held(n)
  n
}

/// What a function gives for a number.
pub fn applied(f: (Int) -> Int, n: Int) -> Int {
  f(n)
}

/// A number, after a lambda given to `applied`.
pub fn applies_a_lambda(n: Int) -> Int
  ensures it == n {
  _ := applied(f: x -> x + x, n)
  n
}

/// A number, after `spin` given to `applied`.
pub fn applies_spin(n: Int) -> Int
  ensures it == n {
  _ := applied(f: spin, n)
  n
}

/// A thing with a size.
pub contract Sized {
  fn size(self) -> Int
}

/// A size found at once.
pub type Plain = { held: Int }

/// A size found by a loop with no measure.
pub type Slow = { held: Int }

impl Sized for Plain {
  fn size(self) -> Int {
    self.held
  }
}

impl Sized for Slow {
  fn size(self) -> Int {
    spin(n: self.held)
  }
}

/// A number, after the size of anything with one: `Slow`'s impl is not known to end.
pub fn size_of[T: Sized](thing: T, n: Int) -> Int
  ensures it == n {
  _ := thing.size()
  n
}

law absurd(n: Int)
  holds loops(n) == 0 && 1 == 2

law fourfold_is_even(n: Int)
  holds fourfold(n) == 2 * doubled(n)

fn main() {
  _ := fourfold(n: 1)
}
