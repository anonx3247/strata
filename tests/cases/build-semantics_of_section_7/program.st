fn pick(xs: List[Int], i: Int) -> Int {
  get(xs, i) ?? panic("index checked by the caller")
}

fn safe(xs: List[Int]) -> Int
  requires len(xs) > 0 {
  get(xs, 0) ?? panic("not empty")
}

fn shifts() {
  print(safe([4, 5]))
  let a: I8 = -128
  print(a >> 100)
  let b: U8 = 1
  print(b << 9)
  let c: I32 = 5
  let n: I32 = -1
  print(c << n)
  print(c >> n)
  print(1 << -3)
  print(-16 >> -2)
  print(-16 << -2)
  let x: U8 = 129
  print(x.rotate_left(1))
  print(x.rotate_right(1))
  print(x.rotate_left(-1))
}

fn count(xs: List[Int]) -> I64 {
  i64(len(xs)) except { panic("a length fits in I64") }
}

fn small(n: Int) -> U8
  requires 0 <= n && n < 200 {
  u8(n) except { panic("checked by requires") }
}

fn method_form(xs: List[Int]) -> Bool {
  (len(xs).i64() except { panic("fits") }) == wrap_i64(len(xs))
}

fn conversions() {
  print(count([1, 2, 3]))
  print(small(150))
  print(u8(300))
  print(i8(-128))
  print(truncated_i64(-3.7))
  print(rounded_i64(3.5))
  print(truncated_i64(1000000000000000000000.0))
  print(f64(12345678901234567890))
  print(method_form([1]))
}

fn main() {
  shifts()
  conversions()
  print(pick([1, 2], 5))
}
