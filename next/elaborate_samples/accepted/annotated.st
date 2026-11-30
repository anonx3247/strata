//! Every expression written with its type, as `view --types` writes them: narrowed variables too.

type Shape =
  | Circle { r: s64 }
  | Square(s64)
  | Empty

fn radius(shape: Shape) -> s64 {
  if (shape: Shape) is Circle {
    ((shape: Circle).r: s64)
  } else {
    (area((shape: Square | Empty)): s64)
  }
}

fn area(_shape: Shape) -> s64 {
  match (_shape: Shape) {
    Circle { r } => (((_shape: Circle).r: s64) * (r: s64): s64),
    Square(side) => (side: s64),
    Empty => (0: s64),
  }
}

fn after(shape: Shape) -> s64 {
  if !((shape: Shape) is Circle) {
    return (0: s64)
  }
  ((shape: Circle).r: s64)
}

fn some(value: Option[s64]) -> s64 {
  if (value: Option[s64]) is Some(number) {
    (number: s64)
  } else {
    (other((value: None[s64])): s64)
  }
}

fn other(_value: Option[s64]) -> s64 {
  match (_value: Option[s64]) {
    Some(_) => (unwrap((_value: Some[s64])): s64),
    None => (0: s64),
  }
}

fn unwrap(_value: Option[s64]) -> s64 {
  (0: s64)
}
