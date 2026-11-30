extern c fn lab_sum(xs: Packed[Float], n: I64) -> Float
  requires n.to_int() <= len(xs)

extern c fn lab_scale(mut xs: Packed[Float], n: I64, k: Float)
  requires n.to_int() <= len(xs)

extern c fn lab_alignment(xs: Packed[Float]) -> I64

extern c fn lab_byte_sum(xs: Packed[U8], n: I64) -> I64
  requires n.to_int() <= len(xs)

/// A block C allocates, freed when its last holder lets go of it.
extern c type Buffer

extern c fn buffer_new(n: I64) -> Buffer

extern c fn buffer_free(b: Buffer)

extern c fn buffers_live() -> I64

impl Release for Buffer {
  fn release(self) {
    buffer_free(self)
  }
}

fn scoped() -> I64 {
  b := buffer_new(1)
  held := [b, b, b]
  buffers_live() + len(held).to_i64() * 0
}

fn main() {
  let one: Float = 1.0
  mut a := packed(10, one)
  a[3] = 5.0
  kept := a
  print(lab_sum(a, len(a).to_i64()))
  lab_scale(mut a, len(a).to_i64(), 2.0)
  print(a)
  print(kept)
  print(lab_alignment(a))
  bytes := to_packed([1, 2, 3, 250].map(x -> x.to_u8()))
  print(lab_byte_sum(bytes, 4))
  print(to_list(bytes))
  mut c: Packed[I32] = packed(3, 0.to_i32())
  c[1] = -7
  print(debug(c))
  mut flags := packed(2, false)
  flags[1] = true
  print(flags)
  print(scoped())
  mut i := 0
  while i < 1000 {
    _ := buffer_new(4)
    i += 1
  }
  print(buffers_live())
}
