//! Decimal literals: an `f64` or an `f32` where one is expected, a `Real` otherwise.

let pi: f64 = 3.141592653589793

fn area(radius: f64) -> f64 {
  pi * radius * radius
}

fn half(value: f32) -> f32 {
  value * 0.5
}

fn exact() -> Real {
  third := 1.5
  third + 0.25
}

fn closer(left, right: f64) -> Bool {
  left < right && -left <= 0.0
}

fn rounded(value: Int) -> f64 {
  converted: Result[f64, OutOfRange] = f64(value)
  match converted {
    Ok(held) => held / 2.0,
    Err(_) => 0.0,
  }
}

fn narrowed(value: f64) -> Result[f32, OutOfRange] {
  f32(value)
}

fn shown(value: f64) -> String {
  f"{value} and {area(radius: 1.0)}"
}
