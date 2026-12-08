//! A contract used as a type: any value whose type implements it, its methods called through its table.

contract Drawable {
  fn draw(self) -> String
  fn twice(self) -> String {
    self.draw() + self.draw()
  }
}

contract Counter {
  fn count(self) -> Int
  fn bump(mut self)
}

type Circle = { r: Int }

type Square = { side: Int }

type Tally = { seen: Int }

impl Drawable for Circle {
  fn draw(self) -> String {
    f"circle {self.r}"
  }
}

impl Drawable for Square {
  fn draw(self) -> String {
    f"square {self.side}"
  }
}

impl Counter for Tally {
  fn count(self) -> Int {
    self.seen
  }
  fn bump(mut self) {
    self.seen += 1
  }
}

fn shown(shape: Drawable) -> String {
  shape.draw() + shape.twice()
}

fn all(shapes: List[Drawable]) -> List[String] {
  [shape.draw() for shape in shapes]
}

fn pictures() -> List[String] {
  shapes: List[Drawable] = [Circle { r: 1 }, Square { side: 2 }]
  all(shapes) + [shown(shape: Circle { r: 3 })]
}

fn counted(mut counter: Counter) -> Int {
  mut counter.bump()
  counter.count()
}

fn uses() -> Int {
  mut tally := Tally { seen: 0 }
  counted(counter: mut tally)
}
