//! `Real` (SPEC.md 7.3): exact rationals. A decimal literal is the number its digits write; arithmetic never rounds; a number with a finite decimal expansion is shown as it, any other as a fraction.

use std.io.Console

fn mean(_values: List[Real]) -> Real {
  mut total := 0.0
  for value in _values {
    total += value
  }
  total / Real(_values.len())
}

fn main(cap console: Console) {
  tenth := 0.1
  console.print(f"{tenth + 0.2} {tenth + 0.2 == 0.3} {tenth * 3.0 - 0.3}")
  third := 1.0 / 3.0
  console.print(f"{third} {third * 3.0} {third + third} {-third} {third - 0.5}")
  console.print(f"{6.02e23} {1e-3} {0.000_1} {2.50} {-7.25} {1.5e3}")
  console.print(f"{mean([1.5, 2.25, 4.0])} {mean([1.0, 2.0])}")
  half := -3.5
  console.print(f"{half.floor()} {half.ceiling()} {half.truncated()} {half.rounded()} {2.5.rounded()} {2.6.rounded()} {half.abs()}")
  console.print(f"{third < tenth} {tenth < third} {third.max(tenth)} {third.min(tenth)} {tenth <= 0.1} {tenth > 0.1}")
  console.print(f"{1.5 ** 3} {2.0 ** -2} {third ** 2} {Real((7: s64)) / 2.0} {Real((2: Int) ** 70) / 3.0}")
  console.print(f"{Int((4.0: Real))} {Int((4.5: Real))} {4.5.is_whole()} {(22.0 / 7.0).parts()}")
  big := 123456789012345678901234567890.125
  console.print(f"{big} {big * big}")
}
