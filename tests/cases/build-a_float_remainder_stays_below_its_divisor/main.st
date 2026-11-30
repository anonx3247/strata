fn main() {
  tiny := parse_float("0.00000000000000000001") or 0.0
  r := -tiny % 1.0
  print(r)
  print(r < 1.0)
  print(-tiny % -2.0)
  print(-7.5 % 2.0)
}
