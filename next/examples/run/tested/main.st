//! Tests that `next test` runs: each by name, with its description.

fn double(_value: Int) -> Int {
  _value * 2
}

fn main() {
  print_line(f"{double(4)}")
}

/// Doubling adds a number to itself.
test doubling {
  assert double(3) == 6
  assert double(0) == 0
}

/// This one fails.
test wrong_doubling {
  assert double(3) == 7
}

test no_description {
  assert double(-1) == -2
}
