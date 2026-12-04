//! Lists, dicts, loops and string building.

fn squares(_count: Int) -> List[Int] {
  mut result: List[Int] = []
  for i in 0.._count {
    mut result.push(i * i)
  }
  result
}

fn joined(_values: List[Int]) -> String {
  mut text := ""
  mut first := true
  for value in _values {
    if !first {
      text += ", "
    }
    text += f"{value}"
    first = false
  }
  text
}

fn count_words(_text: String) -> Dict[String, Int] {
  mut counts: Dict[String, Int] = Dict {}
  for word in _text.split(" ") {
    seen := counts.get(word) or 0
    mut counts.insert(key: word, value: seen + 1)
  }
  counts
}

fn main() {
  values := squares(5)
  print_line(joined(values))
  print_line(f"{values.len()} values, the last is {values[4]}")
  even := [v + 1 for v in values where v % 2 == 0]
  print_line(joined(even))
  cubes := [n * n * n for n in 1..=3]
  kept: Set[Int] = Set { 4, 5, 6 }
  sizes: Dict[String, Int] = Dict { "s": 1, "m": 2 }
  print_line(
    f"{joined(cubes)}; {joined([n for n in kept where n > 4])}; {[name for (name, size) in sizes where size > 1]}; {[(x, y) for x in 0..2 for y in 0..2 where x != y]}",
  )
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
  print_line(
    f"a {counts["a"]}, b {counts["b"]}, c {counts.get("c") or 0}, d {counts.get("d") or 0}",
  )
  mut row := [3, 4]
  mut row[0] = 9
  print_line(joined(row))
  doubled := values.flat_map(v -> [v, v])
  print_line(
    f"{doubled.len()} {doubled.first() or 0} {doubled.last() or 0} {"a".compare("b")} {values[1..3].len()}",
  )
  pair := (3, "three")
  print_line(f"{pair.0} is {pair.1}")
  shown: Set[String] = Set { "x" }
  print_line(f"{row} {counts} {shown} {[("a", 1)]}")
  print_line("tab\there, quote \" and \\ done".uppercase())
}
