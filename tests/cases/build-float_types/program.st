fn halve(x: F32) -> F32 {
  x * 0.5
}

type Port = Int where 0 < it && it < 65536

fn small(n: Int where 0 <= it && it < 200) -> U8 {
  u8(n)
}

fn port32(p: Port) -> I32 {
  i32(p)
}

fn count(xs: List[Int]) -> I64 {
  i64(len(xs))
}

fn shadowed(n: Int where 0 <= it && it < 200) -> Bool {
  n := n + 100
  u8(n) is Ok
}

fn scale(x: F32 where -1.0 <= it && it <= 1.0) -> F32 {
  x * 0.5 + 0.25
}

fn square(x: F16) -> F16 {
  x * x
}

fn narrowed_fits(x: F32 where -1000.0 <= it && it <= 1000.0) -> Bool
  ensures it {
  f16(x) is Ok
}

fn bf_step(z: BF16 where 0.0 <= it && it <= 1.0) -> BF16 {
  z * z + 1.0
}

fn widen(h: F16) -> Float {
  f64(h) * 2.0
}

fn main() {
  let a: F32 = 1.5
  let b: F32 = 0.1
  print(a + b)
  print(a * b)
  print(halve(a))
  print(-a)
  print(a < b)
  print(a == 1.5)
  print(b)
  let h: F16 = 0.1
  print(h)
  print(h + h)
  let w: F16 = 60000.0
  print(w)
  let z: BF16 = 3.14159
  print(z)
  print(z * z)
  print([a, b])
  print(f"{h} and {z}")
  print(f64(b))
  print(f32(h))
  print(f16(a))
  let big: Float = 100000.0
  print(f16(big))
  let n: U8 = 200
  print(i32(n))
  print(i8(n))
  print(f16(n))
  print(truncated_i64(w))
  print(small(150))
  print(port32(8080))
  print(count([1, 2, 3]))
  print(i64(0))
  print(shadowed(199))
  let b: U8 = 7
  print(f64(b))
  print(w * w)
}
