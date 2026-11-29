from std.collections use SortedSet

/// Twice `x`: not more than `x` when `x` is negative, so `verify` finds a
/// counterexample and the check stays.
fn twice(x: Int) -> Int
  ensures it >= x {
  x * 2
}

fn main() {
  mut s: SortedSet[Int] = SortedSet {}
  mut s.insert(3)
  mut s.insert(1)
  print(f"{s.len()} {twice(4)}")
}
