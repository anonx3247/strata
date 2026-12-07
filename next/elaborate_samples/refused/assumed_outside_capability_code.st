// expect: `assumed` is written only in capability code
fn half(_n: Int) -> Int
  assumed ensures it * 2 == _n {
  _n / 2
}
