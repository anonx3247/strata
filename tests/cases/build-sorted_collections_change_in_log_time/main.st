from std.collections use SortedSet, SortedDict

fn main() {
  mut s: SortedSet[Int] = SortedSet {}
  mut d: SortedDict[Int, Int] = SortedDict {}
  for i in 0..20000 {
    mut s.insert((i * 7919) % 1000003)
    mut d.insert(i % 5000, i)
  }
  mut removed := 0
  for i in 0..20000 / 2 {
    if mut s.remove((i * 7919) % 1000003) {
      removed += 1
    }
  }
  print(f"{s.len()} {removed} {d.len()}")
}
