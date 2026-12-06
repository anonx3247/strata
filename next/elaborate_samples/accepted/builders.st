type Point = { x: Int, y: Int }

distinct type Width = Int

type Shape =
  | Square(Int)
  | Dot

/// Computes a field.
fn on_diagonal(_at: Int) -> Point {
  Point { x: _at, y: _at }
}

/// Fills a field the type gives no default for.
fn on_axis(x: Int) -> Point {
  Point { x, y: 0 }
}

/// Checks its parameter.
fn square(_side: Int where it > 0) -> Shape {
  Square(_side)
}

/// Converts from another type.
fn width(_of: Int) -> Width {
  Width(_of)
}

/// Gives a parameter a default the type doesn't have.
fn point_from(x: Int, y: Int = 1) -> Point {
  Point { x, y }
}
