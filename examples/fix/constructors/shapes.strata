//! Shapes, with three functions that only build a value.

pub type Point = { pub x: Int, pub y: Int }

pub type Shape =
  | Circle { pub center: Point, pub radius: Int }
  | Dot(Point)

/// A point.
pub fn point(x, y: Int) -> Point {
  Point { x, y }
}

pub fn circle(_center: Point, radius: Int) -> Shape {
  Circle { center: _center, radius }
}

pub fn dot(_at: Point) -> Shape {
  Dot(_at)
}

/// Where both are 0.
pub fn origin() -> Point {
  point(x: 0, y: 0)
}
