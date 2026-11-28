extern c fn use_german_numbers() -> I32

fn main() {
  print(f"set: {use_german_numbers()}")
  x := parse_float("1.5") ?? 0.0
  print(x * 3.0)
  print(f"{x:.2}")
  print(parse_float("2.25"))
  print(parse_float("-0.125e1"))
  print(parse_float("12.5e-3"))
  print(parse_float("1e400"))
  print(parse_float(".5"))
  print(0.1 + (parse_float("0.2") ?? 0.0))
}
