//! Records, sums, matches and narrowing.

/// A point of the plane.
pub type Point = { pub x: s64, pub y: s64 = 0 }

pub type Shape =
  /// A circle, by its radius.
  | Circle { r: s64 }
  | Square(s64)
  | Pair(s64, s64)
  | Empty

type Failure =
  | NotFound
  | Denied { reason: String }

distinct type Meters = s64

type Positive = s64 where it > 0

pub fn area(shape: Shape) -> s64 {
  match shape {
    Circle { r } => 3 * r * r,
    Square(side) => side * side,
    Pair(width, height) => width * height,
    Empty => 0,
  }
}

fn radius(shape: Shape) -> s64 {
  if shape is Circle {
    shape.r
  } else {
    0
  }
}

fn after_exit(shape: Shape) -> s64 {
  if !(shape is Circle) {
    return 0
  }
  shape.r
}

fn origin() -> Point {
  Point { x: 0 }
}

fn moved(point: Point, amount: s64) -> Point {
  Point { ...point, x: point.x + amount }
}

fn find(shapes: List[Shape], wanted: s64) -> Result[Shape, Failure] {
  for shape in shapes {
    if area(shape) == wanted {
      return shape
    }
  }
  NotFound
}

fn first_area(shapes: List[Shape]) -> s64 ! Failure {
  shape := find(shapes, wanted: 4)!
  area(shape)
}

fn area_or_zero(shapes: List[Shape]) -> s64 {
  shape := find(shapes, wanted: 4) except {
    return 0
  }
  area(shape)
}

fn half(value: Option[s64]) -> Option[s64] {
  number := value?
  number / 2
}

fn length(distance: Meters) -> s64 {
  distance.value
}

fn walk() -> Meters {
  length(distance: 3) + 4
}

fn twice(value: Positive) -> s64 {
  value + value
}

fn describe(shape: Shape) -> String {
  match shape {
    Circle { r } where r > 10 => "a large circle",
    Circle { .. } => "a circle",
    Square(_) | Pair(_, _) => f"a rectangle of area {area(shape)}",
    Empty => "nothing",
  }
}

fn tuple_parts() -> s64 {
  (low, high) := (1, 2)
  pair := (low, high)
  pair.0 + pair.1
}
