fn main() {
  mut xs: List[U8] = []
  mut xs.grow(1048576)
  mut i := 0
  while i < 1048576 {
    mut xs.push((i % 251).to_u8())
    i += 1
  }
  print(len(xs))
}
