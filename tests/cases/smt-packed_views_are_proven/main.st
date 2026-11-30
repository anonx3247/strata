pub fn past_the_end(a: Packed[Float]) -> Packed[Float] {
  a[0..len(a) + 1]
}

fn inside(a: Packed[Float] where len(it) >= 4) -> Float {
  v := a[1..4]
  v[2]
}

pub fn outside(a: Packed[Float] where len(it) >= 4) -> Float {
  v := a[1..4]
  v[3]
}

fn main() {
  print(inside(packed(5, 1.0)))
}

fn fill(mut v: Packed[Float]) {
  if len(v) > 0 {
    v[0] = 1.0
  }
}

pub fn lend_past_the_end(mut a: Packed[Float]) {
  fill(mut a[1..len(a) + 1])
}

pub fn lend_inside(mut a: Packed[Float] where len(it) >= 2) {
  fill(mut a[1..2])
}
