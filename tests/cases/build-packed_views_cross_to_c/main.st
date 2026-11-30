extern c fn lab_byte_sum[T: Machine](xs: Packed[T], n: I64) -> I64
  requires n.to_int() <= byte_len(xs)

extern c fn lab_fill[T: Machine](mut xs: Packed[T], n: I64, b: U8)
  requires n.to_int() <= byte_len(xs)

extern c fn open(path: String, flags: I32) -> I32

fn sum_of[T: Machine](xs: Packed[T]) -> I64 {
  n := byte_len(xs)
  if n >= 1000000000 {
    return 0
  }
  lab_byte_sum(xs, n.to_i64())
}

fn fill_with[T: Machine](mut xs: Packed[T], b: U8) {
  n := byte_len(xs)
  if n < 1000000000 {
    lab_fill(mut xs, n.to_i64(), b)
  }
}

fn set_first(mut v: Packed[U8]) {
  if len(v) > 0 {
    v[0] = 42
  }
}

fn main() {
  let one: Float = 1.0
  a := packed(4, one)
  print(sum_of(a))
  bytes := to_packed([1, 2, 3, 250].map(x -> x.to_u8()))
  print(sum_of(bytes))
  words := to_packed([1, 2].map(x -> x.to_i32()))
  print(sum_of(words))
  v := bytes[1..3]
  print(v)
  print(sum_of(v))
  mut b := packed(6, 0.to_u8())
  kept := b
  set_first(mut b[2..4])
  print(b)
  print(kept)
  fill_with(mut b[3..6], 7)
  print(b)
  mut w := b[0..3]
  w[0] = 9
  print(w)
  print(b)
  match view_as(bytes, 0, 4, 0.to_i32()) {
    Some(x) => print(x),
    None => print("misaligned"),
  }
  match view_as(bytes, 1, 3, 0.to_i16()) {
    Some(x) => print(x),
    None => print("misaligned"),
  }
  fd := open("main.strata", 0)
  match map_file(fd) {
    Some(m) => {
      print(len(m) > 8)
      print(sum_of(m[0..8]) == sum_of(to_packed(to_list(m[0..8]))))
    },
    None => print("no map"),
  }
}
