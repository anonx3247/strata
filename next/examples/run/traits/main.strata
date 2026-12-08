//! A contract of the program: a default method that calls another method of the contract, impls that keep it or replace it, an impl for a generic type, methods called through a bound.

use std.io.Console

contract Shape {
  fn area(self) -> Int
  fn describe(self, _prefix: String) -> String {
    f"{_prefix} of area {self.area()}"
  }
}

type Circle = { radius: Int }

type Square = { side: Int }

type Stack[T] = { items: List[T] }

impl Shape for Circle {
  fn area(self) -> Int {
    3 * self.radius * self.radius
  }
}

impl Shape for Square {
  fn area(self) -> Int {
    self.side * self.side
  }
  fn describe(self, _prefix: String) -> String {
    f"{_prefix}: a square of side {self.side}"
  }
}

impl[T] Shape for Stack[T] {
  fn area(self) -> Int {
    self.items.len().to_int()
  }
}

fn total[T: Shape](_shapes: List[T]) -> Int {
  mut sum := 0
  for shape in _shapes {
    sum += shape.area()
  }
  sum
}

fn told[T: Shape](_shape: T) -> String {
  _shape.describe("told")
}

fn smaller[T: Ord](left, right: T) -> T {
  if left < right {
    left
  } else {
    right
  }
}

fn main(cap console: Console) {
  console.print(f"{Circle { radius: 1 }.area() + Circle { radius: 2 }.area()}")
  console.print(Circle { radius: 2 }.describe("shape"))
  console.print(Square { side: 3 }.describe("shape"))
  console.print(Stack { items: [1, 2, 3] }.describe("shape"))
  console.print(f"{total([Circle { radius: 1 }, Circle { radius: 2 }])}")
  console.print(told(Square { side: 3 }))
  console.print(f"{smaller(left: 4, right: 3)} {smaller(left: "a", right: "b")}")
}
