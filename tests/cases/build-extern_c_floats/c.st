extern c fn scale32(x: F32, k: F32) -> F32

extern c fn add16(a: F16, b: F16) -> F16

extern c fn widen_round(x: BF16) -> BF16

pub fn floats() -> String {
  let x: F32 = 1.25
  let h: F16 = 0.5
  let z: BF16 = 1.5
  f"{scale32(x, 4.0)} {add16(h, 0.25)} {widen_round(z)}"
}
