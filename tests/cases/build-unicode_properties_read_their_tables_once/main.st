use std.unicode

fn main() {
  mut a := 0
  mut w := 0
  mut n := 0
  for c in 0..40000 {
    if unicode.is_alphabetic(c * 3) {
      a += 1
    }
    if unicode.is_white_space(c * 3) {
      w += 1
    }
    if unicode.is_alphanumeric(c * 3) {
      n += 1
    }
  }
  print(f"{a} {w} {n}")
  for t in [unicode.perl_word(), unicode.perl_space(), unicode.perl_digit()] {
    print(f"{len(t)} {sum(t.map(r -> r.0 + 7 * r.1))}")
  }
}
