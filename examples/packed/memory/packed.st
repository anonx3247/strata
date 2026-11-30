fn main() {
  mut a := packed(1048576, 0.to_u8())
  mut i := 0
  while i < len(a) {
    a[i] = (i % 251).to_u8()
    i += 1
  }
  print(len(a))
}
