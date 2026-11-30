use std.time

/// `c = alpha a b + beta c`, row-major, untransposed: `a` is m×k with rows
/// `lda` apart, `b` k×n with rows `ldb` apart, `c` m×n with rows `ldc` apart.
extern c fn cblas_dgemm(
  order: I32,
  transpose_a: I32,
  transpose_b: I32,
  m: I32,
  n: I32,
  k: I32,
  alpha: Float,
  a: Packed[Float],
  lda: I32,
  b: Packed[Float],
  ldb: I32,
  beta: Float,
  mut c: Packed[Float],
  ldc: I32,
)
  requires m.to_int() > 0 && n.to_int() > 0 && k.to_int() > 0
  requires k <= lda && n <= ldb && n <= ldc
  requires (m.to_int() - 1) * lda.to_int() + k.to_int() <= len(a)
  requires (k.to_int() - 1) * ldb.to_int() + n.to_int() <= len(b)
  requires (m.to_int() - 1) * ldc.to_int() + n.to_int() <= len(c)

/// A w×w matrix, row-major, of small values that change from element to element.
fn matrix(w: Int where it > 0 && it < 4096, seed: Int) -> Packed[Float]
  ensures len(it) == w * w {
  mut a := packed(w * w, 0.0)
  mut i := 0
  while i < len(a) {
    a[i] = float((i + seed) % 7) - 3.0
    i += 1
  }
  a
}

/// The elements of the square `size`×`size` block at row `top`, column `left`
/// of the w×w matrix `a`, from its first to its last: a view of `a`.
fn block(a: Packed[Float], w: Int, top: Int, left: Int, size: Int) -> Packed[Float]
  requires 0 < size && 0 <= top && 0 <= left && top + size <= w && left + size <= w
  requires len(a) == w * w
  ensures len(it) == (size - 1) * w + size {
  first := top * w + left
  last := (top + size - 1) * w + left + size
  a[first..last]
}

/// The same block copied into a compact size×size matrix.
fn block_copy(a: Packed[Float], w: Int, top: Int, left: Int, size: Int) -> Packed[Float]
  requires 0 < size && 0 <= top && 0 <= left && top + size <= w && left + size <= w
  requires len(a) == w * w
  ensures len(it) == size * size {
  mut out := packed(size * size, 0.0)
  mut r := 0
  while r < size {
    mut col := 0
    while col < size {
      out[r * size + col] = a[(top + r) * w + left + col]
      col += 1
    }
    r += 1
  }
  out
}

fn total(a: Packed[Float]) -> Float {
  mut s := 0.0
  mut i := 0
  while i < len(a) {
    s += a[i]
    i += 1
  }
  s
}

fn main(clock: time.SystemClock) {
  w := 1024
  size := 256
  (top, left) := (100, 300)
  a := matrix(w, 0)
  b := matrix(w, 3)
  first := top * w + left
  last := (top + size - 1) * w + left + size
  for _ in 0..5 {
    start := clock.now()
    mut c := packed(w * w, 0.0)
    cblas_dgemm(101, 111, 111, size.to_i32(), size.to_i32(), size.to_i32(), 1.0, block(a, w, top, left, size), w.to_i32(), block(b, w, top, left, size), w.to_i32(), 0.0, mut c[first..last], w.to_i32())
    end := clock.now()
    print(f"view {size} in {w}: {(end.value - start.value) / 1000} us, block total {total(block(c, w, top, left, size))}")
  }
  for _ in 0..5 {
    start := clock.now()
    mut c := packed(size * size, 0.0)
    s := size.to_i32()
    cblas_dgemm(101, 111, 111, s, s, s, 1.0, block_copy(a, w, top, left, size), s, block_copy(b, w, top, left, size), s, 0.0, mut c, s)
    end := clock.now()
    print(f"copy {size} in {w}: {(end.value - start.value) / 1000} us, block total {total(c)}")
  }
}
