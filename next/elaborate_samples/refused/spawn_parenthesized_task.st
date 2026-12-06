// expect: expected the spawn option `stack` or `on` after `spawn(`, found `twice`
fn twice(value: s64) -> s64 {
  value * 2
}

fn main() {
  scope {
    _ := spawn (twice)(4)
  }
}
