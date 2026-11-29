fn main() {
  mut n := 0
  mut words := 0
  for i in 0..300000 {
    if matches(f"abc_{i}", "[a-z]+(_[a-z0-9]+)*") {
      n += 1
    }
    if matches(f"日本{i % 7}", "\w+\d") {
      words += 1
    }
  }
  print(f"{n} {words}")
  print(matches("ab_", "[a-z]+(_[a-z0-9]+)*"))
  print(matches("", "a*"))
  print(matches("x", "\bx\b"))
}
