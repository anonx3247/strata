//! Function values: named functions, lambdas, `return` in a lambda, constructors as functions.

type Shape =
  | Circle { r: Int }
  | Square(Int)

fn area(_shape: Shape) -> Int {
  match _shape {
    Circle { r } => 3 * r * r,
    Square(side) => side * side,
  }
}

fn areas(shapes: List[Shape]) -> List[Int] {
  shapes.map(area)
}

fn squares(sides: List[Int]) -> List[Shape] {
  sides.map(Square)
}

fn positives(numbers: List[Int]) -> List[Int] {
  numbers.map(number -> {
    if number < 0 {
      return 0
    }
    number
  })
}

fn firsts(lists: List[List[Int]]) -> List[Option[Int]] {
  lists.map(list -> {
    head := list.first()?
    Some(head + 1)
  })
}

fn total(shapes: List[Shape]) -> Int {
  shapes.fold(start: 0, combine: (sum, shape) -> sum + area(shape))
}

fn counter() -> Int {
  mut count := 0
  step := 2
  add := (value: Int) -> value + step + count
  count = add(value: 1)
  count
}

fn compose[A, B, C](first: (A) -> B, second: (B) -> C) -> (A) -> C {
  value -> second(first(value))
}

fn largest[T](items: List[T], fallback: T, bigger: (T, T) -> Bool) -> T {
  mut best := fallback
  for item in items {
    if bigger(item, best) {
      best = item
    }
  }
  best
}

fn largest_number(numbers: List[Int]) -> Int {
  largest(items: numbers, fallback: 0, bigger: (left, right) -> left > right)
}

fn pairs(names: List[String]) -> List[(usize, String)] {
  names.enumerate().filter(pair -> pair.0 > 0)
}

fn swap(pair: (Int, String)) -> (String, Int) {
  (number, name) := pair
  (name, number)
}

fn text_of(shape: Shape, numbers: List[Int]) -> String {
  f"{shape} {numbers} {shape.debug()} {shape.debug()} {numbers.text()}"
}
