//! Sums, shared fields, matches, generics and closures.

type Shape =
  | Circle { radius: Int }
  | Rectangle { width: Int, height: Int }
  | Dot
  with { label: String }

type Tree[T] =
  | Leaf
  | Node { left: Tree[T], value: T, right: Tree[T] }

type Point = { x: Int, y: Int }

fn area(_shape: Shape) -> Int {
  match _shape {
    Circle { radius, .. } => 3 * radius * radius,
    Rectangle { width, height, .. } => width * height,
    Dot { .. } => 0,
  }
}

fn size[T](_tree: Tree[T]) -> Int {
  match _tree {
    Leaf => 0,
    Node { left, right, .. } => size(left) + 1 + size(right),
  }
}

fn insert(tree: Tree[Int], value: Int) -> Tree[Int] {
  match tree {
    Leaf => Node { left: Leaf, value, right: Leaf },
    Node { left, value: value_, right } => if value < value_ {
      Node { left: insert(tree: left, value), value: value_, right }
    } else {
      Node { left, value: value_, right: insert(tree: right, value) }
    },
  }
}

fn total(_tree: Tree[Int]) -> Int {
  match _tree {
    Leaf => 0,
    Node { left, value, right } => total(left) + value + total(right),
  }
}

fn apply_twice(change: (Int) -> Int, start: Int) -> Int {
  change(change(start))
}

fn moved(_point: Point, step: Int = 1) -> Point {
  Point { ..._point, x: _point.x + step }
}

fn main() {
  shapes: List[Shape] = [
    Circle { label: "circle", radius: 2 },
    Rectangle { label: "rectangle", width: 3, height: 4 },
    Dot { label: "dot" },
  ]
  for shape in shapes {
    print_line(f"{shape.label}: {area(shape)}")
  }
  mut tree: Tree[Int] = Leaf
  for value in [5, 2, 8, 1] {
    tree = insert(tree, value)
  }
  print_line(f"size {size(tree)}, total {total(tree)}")
  offset := 10
  add := (n: Int) -> n + offset
  print_line(f"{apply_twice(change: add, start: 1)}")
  point := moved(moved(Point { x: 1, y: 2 }), step: 5)
  print_line(f"{point.x}, {point.y}")
  if shapes[0] is Circle {
    print_line("first is a circle")
  }
}
