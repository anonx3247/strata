//! Lists, dicts, loops and string building.

fn squares(_count: s64) -> List[s64] {
  mut result: List[s64] = []
  for i in 0.._count {
    mut result.push(i * i)
  }
  result
}

fn joined(_values: List[s64]) -> String {
  mut text := ""
  mut first := true
  for value in _values {
    if !first {
      text = text + ", "
    }
    text = text + f"{value}"
    first = false
  }
  text
}

fn count_words(_text: String) -> Dict[String, s64] {
  mut counts: Dict[String, s64] = Dict {}
  for word in _text.split(" ") {
    seen := counts.get(word) or 0
    mut counts.insert(word, seen + 1)
  }
  counts
}

fn main() {
  values := squares(5)
  print_line(joined(values))
  print_line(f"{values.len()} values, the last is {values[4]}")
  even := values.filter(v -> v % 2 == 0).map(v -> v + 1)
  print_line(joined(even))
  mut i := 0
  mut sum := 0
  while i < values.len() {
    i += 1
    if values[i - 1] == 4 {
      continue
    }
    if values[i - 1] > 9 {
      break
    }
    sum += values[i - 1]
  }
  print_line(f"sum {sum}")
  counts := count_words("a b a c a b")
  print_line(f"a {counts["a"]}, b {counts["b"]}, c {counts.get("c") or 0}, d {counts.get("d") or 0}")
  mut row: List[s64] = [3, 4]
  mut row[0] = 9
  print_line(joined(row))
  pair: (s64, String) = (3, "three")
  print_line(f"{pair.0} is {pair.1}")
  print_line("tab\there, quote \" and \\ done".uppercase())
}
