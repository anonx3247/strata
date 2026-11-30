use std.time

/// A Metal device and its command queue.
extern c type Gpu

/// A buffer of 32-bit floats the CPU and the GPU share.
extern c type GpuBuffer

extern c fn lab_gpu_open() -> Option[Gpu]

extern c fn lab_gpu_close(g: Gpu)

extern c fn lab_gpu_buffer(g: Gpu, floats: I64) -> GpuBuffer

extern c fn lab_gpu_buffer_free(b: GpuBuffer)

extern c fn lab_gpu_live_buffers() -> I64

extern c fn lab_gpu_write(b: GpuBuffer, xs: Packed[Float], n: I64)
  requires n.to_int() <= len(xs)

extern c fn lab_gpu_read(b: GpuBuffer, mut xs: Packed[Float], n: I64)
  requires n.to_int() <= len(xs)

extern c fn lab_gpu_matmul(
  g: Gpu,
  a: GpuBuffer,
  b: GpuBuffer,
  c: GpuBuffer,
  m: I64,
  k: I64,
  n: I64,
)
  blocking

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

impl Release for Gpu {
  fn release(self) {
    lab_gpu_close(self)
  }
}

impl Release for GpuBuffer {
  fn release(self) {
    lab_gpu_buffer_free(self)
  }
}

/// An n×n matrix, row-major, of small values that change from element to element.
fn matrix(n: Int where it >= 0 && it < 4096) -> Packed[Float] {
  let zero: Float = 0.0
  mut a := packed(n * n, zero)
  mut i := 0
  while i < len(a) {
    a[i] = float(i % 7) - 3.0
    i += 1
  }
  a
}

fn total(a: Packed[Float]) -> Float {
  mut s: Float = 0.0
  mut i := 0
  while i < len(a) {
    s += a[i]
    i += 1
  }
  s
}

/// `a` times `b`, both n×n, by Accelerate's BLAS.
fn blas_matmul(a: Packed[Float], b: Packed[Float], n: Int where it >= 0 && it < 4096) -> Packed[Float] {
  let zero: Float = 0.0
  mut c := packed(n * n, zero)
  w := n.to_i32()
  cblas_dgemm(101, 111, 111, w, w, w, 1.0, a, w, b, w, 0.0, mut c, w)
  c
}

/// `a` times `b`, both n×n, on the GPU in 32-bit floats; the buffers freed by their last holder.
fn gpu_matmul(g: Gpu, a: Packed[Float], b: Packed[Float], n: Int where it >= 0 && it < 4096) -> Packed[Float] {
  size := (n * n).to_i64()
  ga := lab_gpu_buffer(g, size)
  gb := lab_gpu_buffer(g, size)
  gc := lab_gpu_buffer(g, size)
  lab_gpu_write(ga, a, size)
  lab_gpu_write(gb, b, size)
  lab_gpu_matmul(g, ga, gb, gc, n.to_i64(), n.to_i64(), n.to_i64())
  let zero: Float = 0.0
  mut c := packed(n * n, zero)
  lab_gpu_read(gc, mut c, size)
  c
}

/// `a` times `b`, both n×n, by three loops over packed arrays (i, k, j order).
fn loop_matmul(a: Packed[Float], b: Packed[Float], n: Int where it >= 0 && it < 4096) -> Packed[Float]
  requires len(a) == n * n && len(b) == n * n {
  let zero: Float = 0.0
  mut c := packed(n * n, zero)
  mut i := 0
  while i < n {
    mut k := 0
    while k < n {
      x := a[i * n + k]
      mut j := 0
      while j < n {
        c[i * n + j] = c[i * n + j] + x * b[k * n + j]
        j += 1
      }
      k += 1
    }
    i += 1
  }
  c
}

fn main(clock: time.SystemClock) {
  gpu := lab_gpu_open() or {
    print("no Metal device")
    return
  }
  for n in [64, 512, 2048] {
    a := matrix(n)
    b := matrix(n)
    if n < 2048 {
      for _ in 0..3 {
        start := clock.now()
        c := loop_matmul(a, b, n)
        end := clock.now()
        print(f"loop {n} {(end.value - start.value) / 1000} us {total(c)}")
      }
    }
    for _ in 0..5 {
      start := clock.now()
      c := blas_matmul(a, b, n)
      end := clock.now()
      print(f"blas {n} {(end.value - start.value) / 1000} us {total(c)}")
    }
    for _ in 0..5 {
      start := clock.now()
      c := gpu_matmul(gpu, a, b, n)
      end := clock.now()
      print(f"mps {n} {(end.value - start.value) / 1000} us {total(c)} live buffers {lab_gpu_live_buffers()}")
    }
  }
}
