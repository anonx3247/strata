lemma double_le(a: Int, b: Int)
  requires a <= b
  ensures a + a <= b + b

/// Every kind of proof material a view hides, at every kind of place.
fn every_kind(n: Int, xs: List[Int]) -> Int
  requires n >= 0
  ensures it >= 0
  decreases n {
  assert 0 + 0 <= n + n by double_le(0, n)
  mut i := 0
  mut s := 0
  while i < n
    invariant i <= n
    invariant s >= 0
    decreases n - i {
    assert s + s >= 0 + 0 by double_le(0, s)
    s += 1
    // after the first step
    assert s >= 1 by {
      double_le(0, s)
    }
    i += 1
  }
  for x in xs
    invariant s >= 0 {
    if x > 0 {
      s += x
      assert s + s >= 0 + 0 by double_le(0, s)
    }
  }
  if n == 0 {
    assert s + s >= 0 + 0 by double_le(0, s)
    s
  } else {
    s + every_kind(n - 1, xs)
  }
}
