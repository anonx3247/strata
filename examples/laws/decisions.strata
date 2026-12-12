//! Laws over what the kernel decides and computes: the order of integers as a value, tuples, texts, patterns inside patterns, core's list methods, and a type's own `==`.

fn larger(a, b: Int) -> Int {
  if a <= b {
    b
  } else {
    a
  }
}

law larger_of_literals(_a: Int)
  holds larger(a: 3, b: 5) == 5
  by compute

law larger_is_at_least(a, b: Int)
  holds a <= larger(a, b)
  by {
    if a <= b {
      simplify
      arithmetic
    } else {
      simplify
      arithmetic
    }
  }

law literal_past_a_word(_a: Int)
  holds 18446744073709551616 + 1 == 18446744073709551617
  by compute

fn swapped(_pair: (Int, Int)) -> (Int, Int) {
  (first, second) := _pair
  (second, first)
}

law swapped_twice(a, b: Int)
  holds swapped(swapped((a, b))) == (a, b)
  by compute

fn second_of(_items: List[Int]) -> Option[Int] {
  _items.get(1)
}

law second_of_three(a, b, c: Int)
  holds second_of([a, b, c]) == Some(b)
  by compute

law second_of_one(_a: Int)
  holds second_of([_a]) == None
  by compute

type Shape =
  | Circle(Int)
  | Square(Int)
  | Empty

fn both_circles(a, b: Shape) -> Bool {
  match (a, b) {
    (Circle(_), Circle(_)) => true,
    _ => false,
  }
}

law circles_are_circles(r, s: Int)
  holds both_circles(a: Circle(r), b: Circle(s))
  by compute

law empty_is_no_circle(_a: Shape)
  holds both_circles(a: Empty, b: _a) == false
  by compute

fn greeting() -> String {
  "hello"
}

law greeting_is_hello(_a: Int)
  holds greeting() == "hello"
  by compute

fn is_same(a, b: Shape) -> Bool {
  a == b
}

law same_as_itself(_a: Shape)
  holds is_same(a: _a, b: _a)
  by simplify

law mapped_pair[T, U](a, b: T, change: (T) -> U)
  holds [a, b].map(change) == [change(a), change(b)]
  by compute

fn total(_items: List[Int]) -> Int {
  mut sum := 0
  for item in _items {
    sum += item
  }
  sum
}

law total_of_three(a, b, c: Int)
  holds total([a, b, c]) == a + b + c
  by {
    simplify
    arithmetic
  }

fn sum_and_count(_items: List[Int]) -> (Int, Int) {
  mut sum := 0
  mut count := 0
  for item in _items {
    sum += item
    count += 1
  }
  (sum, count)
}

law count_of_two(a, b: Int)
  holds sum_and_count([a, b]).1 == 2
  by compute

law sum_of_two(a, b: Int)
  holds sum_and_count([a, b]).0 == a + b
  by {
    simplify
    arithmetic
  }

fn positives(_items: List[Int]) -> Int {
  mut count := 0
  for item in _items {
    if item > 0 {
      count += 1
    }
  }
  count
}

law positives_of_three(_a: Int)
  holds positives([3, -1, 4]) == 2
  by compute

fn with_doubles(_items: List[Int]) -> List[Int] {
  mut made := [0]
  for item in _items {
    mut made.push(item + item)
  }
  made
}

law with_doubles_of_two(_a: Int)
  holds with_doubles([1, 2]) == [0, 2, 4]
  by compute
