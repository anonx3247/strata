extern c fn not_utf8() -> String

fn main() {
  s := not_utf8()
  print(len(chars(s)))
  print(s.code_points().len())
  mut points := []
  for c in s.code_points() {
    points = points + [c]
  }
  print(points)
  print(chars(s).map(c -> byte_len(c)))
  print(ord(chars(s)[5]))
}
