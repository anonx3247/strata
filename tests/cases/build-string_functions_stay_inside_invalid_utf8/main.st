extern c fn not_utf8(which: I64) -> String

fn main() {
  spaced := not_utf8(0)
  print(byte_len(trim(spaced)))
  cut := not_utf8(1)
  print(byte_len(f"{cut:.3}"))
  print(to_upper(cut).bytes())
  print(is_alpha(not_utf8(2)))
}
