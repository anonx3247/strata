//! Floats (SPEC.md 7.3, 12.4): finite values only, each operation rounded to its format, shown as the shortest decimal that reads back; conversions to and from the other numbers; the math functions.

use std.io.Console

fn hypotenuse[T: Float + Add + Mul](_a, _b: T) -> T {
  (_a * _a + _b * _b).sqrt()
}

fn shown[T: Display](_converted: T ! OutOfRange) -> String {
  match _converted {
    Ok(value) => f"{value}",
    Err(_) => "out of range",
  }
}

fn main(cap console: Console) {
  tenth: f64 = 0.1
  console.print(f"{tenth + 0.2} {tenth * 3.0} {1.0 / 3.0 + tenth - tenth} {tenth - 0.1} {-tenth * 0.0}")
  single: f32 = 0.1
  console.print(f"{single + 0.2} {single * 3.0} {f64(single)} {Real(single)}")
  half: f16 = 0.1
  brain: bf16 = 0.1
  console.print(f"{half} {half + 0.2} {f64(half)} {brain} {brain + 0.2} {f32(brain)}")
  console.print(f"{1e300 * 1e-300} {6.02e23 * tenth} {1e21 * 10.0 * tenth} {1e-7 * tenth} {5e-324 + tenth - tenth} {123456.789 * tenth}")
  console.print(f"{(2.0: f64).sqrt()} {(2.0: f32).sqrt()} {(2.0: f16).sqrt()} {hypotenuse((3.0: f64), 4.0)} {hypotenuse(half, half)}")
  one: f64 = 1.0
  console.print(f"{one.exp()} {one.exp().ln()} {(0.0 * one).sin()} {(0.0 * one).cos()} {one.atan() * 4.0} {(-2.5 * one).abs()} {(2.5 * one).floor()} {(2.5 * one).ceiling()} {one.min(2.0)} {one.max(2.0)}")
  console.print(f"{tenth < 0.2} {tenth == 0.1} {tenth + 0.2 == 0.3} {single < 0.2} {Real(tenth) == 0.1}")
  console.print(f"{f64((7: s64))} {f32((16777217: s64))} {f64((9007199254740993: s64))} {shown(f64((2: Int) ** 1024))} {shown(f64((2: Int) ** 1023))}")
  console.print(f"{shown(f32(1e39 * one))} {shown(f32(tenth))} {shown(f16(65520.0 * one))} {shown(f16(65519.0 * one))} {shown(bf16(tenth))}")
  console.print(f"{shown(truncated_s64(3.7 * one))} {shown(rounded_s64(3.7 * one))} {shown(rounded_s64(2.5 * one))} {shown(floor_s64(-3.7 * one))} {shown(ceiling_s64(-3.7 * one))} {shown(truncated_u8(300.0 * one))} {shown(truncated_u8(-0.5 * one))} {truncated_int(1e30 * one)}")
  third: Real = 1.0 / 3.0
  console.print(f"{shown(f64(third))} {shown(f32(third))} {shown(f16(third))}")
}
