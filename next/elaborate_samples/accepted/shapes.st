//! Records, sums, matches and narrowing.

/// A point of the plane.
pub type Point = { pub x: Int, pub y: Int = 0 }

pub type Shape =
  /// A circle, by its radius.
  | Circle { r: Int }
  | Square(Int)
  | Pair(Int, Int)
  | Empty

type Failure =
  | NotFound
  | Denied { reason: String }

distinct type Meters = Int

type Positive = Int where it > 0

pub fn area(shape: Shape) -> Int {
  match shape {
    Circle { r } => 3 * r * r,
    Square(side) => side * side,
    Pair(width, height) => width * height,
    Empty => 0,
  }
}

fn radius(shape: Shape) -> Int {
  if shape is Circle {
    shape.r
  } else {
    0
  }
}

fn after_exit(shape: Shape) -> Int {
  if !(shape is Circle) {
    return 0
  }
  shape.r
}

fn origin() -> Point {
  Point { x: 0 }
}

fn moved(point: Point, amount: Int) -> Point {
  Point { ...point, x: point.x + amount }
}

fn find(shapes: List[Shape], wanted: Int) -> Result[Shape, Failure] {
  for shape in shapes {
    if area(shape) == wanted {
      return shape
    }
  }
  NotFound
}

fn first_area(shapes: List[Shape]) -> Result[Int, Failure] {
  shape := find(shapes, wanted: 4)!
  area(shape)
}

fn area_or_zero(shapes: List[Shape]) -> Int {
  shape := find(shapes, wanted: 4) except { return 0 }
  area(shape)
}

fn half(value: Option[Int]) -> Option[Int] {
  number := value?
  number / 2
}

fn length(distance: Meters) -> Int {
  distance.value
}

fn walk() -> Meters {
  length(distance: 3) + 4
}

fn twice(value: Positive) -> Int {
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

fn tuple_parts() -> Int {
  (low, high) := (1, 2)
  pair := (low, high)
  pair.0 + pair.1
}
