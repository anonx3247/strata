//! A program with holes: `next holes` lists them, and `build`, `run` and `test` refuse it.

use core.interim.print_line

/// The total of the prices, with tax.
fn total(prices: List[Int], rate: Int) -> Int
  requires rate >= 0 {
  mut sum := 0
  for price in prices {
    sum += ?taxed
  }
  label: String = ?label
  sum
}

fn untouched() -> Int {
  3
}

fn main() {
  print_line(f"{total(prices: [1, 2], rate: 2)}")
}

/// A test that reaches the hole.
test totals_two {
  assert total(prices: [1, 2], rate: 2) == 3
}
