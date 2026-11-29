// A dict's lists grown by concatenation: each list read out of the dict is
// extended past its end (`list_concat`), so a step makes a new header but
// no new buffer, and each list's buffer is copied O(log n) times.

fn main() {
  mut d := Dict[Int, List[Int]] {}
  for i in 0..2000 {
    mut d.insert(i % 10, (get(d, i % 10) ?? []) + [i])
  }
  print(len(get(d, 0) ?? []))
}
