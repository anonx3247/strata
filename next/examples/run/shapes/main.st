//! Sums, shared fields, matches, generics and closures.

type Shape =
  | Circle { radius: s64 }
  | Rectangle { width: s64, height: s64 }
  | Dot
  with { label: String }

type Tree[T] =
  | Leaf
  | Node { left: Tree[T], value: T, right: Tree[T] }

type Point = { x: s64, y: s64 }

fn area(_shape: Shape) -> s64 {
  match _shape {
    Circle { radius, .. } => 3 * radius * radius,
    Rectangle { width, height, .. } => width * height,
    Dot { .. } => 0,
  }
}

fn size[T](_tree: Tree[T]) -> s64 {
  match _tree {
    Leaf => 0,
    Node { left, right, .. } => size(left) + 1 + size(right),
  }
}

fn insert(_tree: Tree[s64], _value: s64) -> Tree[s64] {
  match _tree {
    Leaf => Node { left: Leaf, value: _value, right: Leaf },
    Node { left, value, right } => if _value < value {
      Node { left: insert(left, _value), value, right }
    } else {
      Node { left, value, right: insert(right, _value) }
    },
  }
}

fn total(_tree: Tree[s64]) -> s64 {
  match _tree {
    Leaf => 0,
    Node { left, value, right } => total(left) + value + total(right),
  }
}

fn apply_twice(_change: (s64) -> s64, _start: s64) -> s64 {
  _change(_change(_start))
}

fn moved(_point: Point, step: s64 = 1) -> Point {
  Point { ..._point, x: _point.x + step }
}

fn main() {
  shapes := [
    Circle { label: "circle", radius: 2 },
    Rectangle { label: "rectangle", width: 3, height: 4 },
    Dot { label: "dot" },
  ]
  for shape in shapes {
    print_line(f"{shape.label}: {area(shape)}")
  }
  mut tree: Tree[s64] = Leaf
  for value in [5, 2, 8, 1] {
    tree = insert(tree, value)
  }
  print_line(f"size {size(tree)}, total {total(tree)}")
  offset := 10
  add := (n: s64) -> n + offset
  print_line(f"{apply_twice(add, 1)}")
  point := moved(moved(Point { x: 1, y: 2 }), step: 5)
  print_line(f"{point.x}, {point.y}")
  if shapes[0] is Circle {
    print_line("first is a circle")
  }
}
