//! Every expression written with its type, as `view --types` writes them: narrowed variables too.

type Shape =
  | Circle { r: s64 }
  | Square(s64)
  | Empty

fn radius(shape: Shape) -> s64 {
  if shape is Circle {
    shape.r
  } else {
    area(shape)
  }
}

fn area(_shape: Shape) -> s64 {
  match _shape {
    Circle { r } => _shape.r * r,
    Square(side) => side,
    Empty => 0,
  }
}

fn after(shape: Shape) -> s64 {
  if !(shape is Circle) {
    return 0
  }
  shape.r
}

fn some(value: Option[s64]) -> s64 {
  if value is Some(number) {
    number
  } else {
    other(value)
  }
}

fn other(_value: Option[s64]) -> s64 {
  match _value {
    Some(_) => unwrap(_value),
    None => 0,
  }
}

fn unwrap(_value: Option[s64]) -> s64 {
  0
}
