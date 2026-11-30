use std.array
use std.time

/// An n×n matrix of small values that change from element to element.
fn matrix(n: Int where it >= 0 && it < 4096) -> array.Array {
  mut xs: List[Float] = []
  mut i := 0
  while i < n * n {
    mut xs.push(float(i % 7) - 3.0)
    i += 1
  }
  array.from_list(xs).reshape([n.to_i64(), n.to_i64()])
}

fn main(clock: time.SystemClock) {
  for n in [64, 512] {
    a := matrix(n)
    b := matrix(n)
    repeats := if n == 64 { 5 } else { 3 }
    for _ in 0..repeats {
      start := clock.now()
      c := a.matmul(b)
      end := clock.now()
      print(f"{n} {(end.value - start.value) / 1000} us {c.sum()}")
    }
  }
}
