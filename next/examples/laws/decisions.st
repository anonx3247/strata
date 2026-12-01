//! Laws over what the kernel decides and computes: the order of integers as a value, tuples, texts, patterns inside patterns, core's list methods, and a type's own `==`.

fn larger(_a: Int, _b: Int) -> Int {
  if _a <= _b {
    _b
  } else {
    _a
  }
}

law larger_of_literals(_a: Int)
  holds larger(3, 5) == 5
  by compute

law larger_is_at_least(_a: Int, _b: Int)
  holds _a <= larger(_a, _b)
  by {
    if _a <= _b {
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

law swapped_twice(_a: Int, _b: Int)
  holds swapped(swapped((_a, _b))) == (_a, _b)
  by compute

fn second_of(_items: List[Int]) -> Option[Int] {
  get(_items, 1)
}

law second_of_three(_a: Int, _b: Int, _c: Int)
  holds second_of([_a, _b, _c]) == Some(_b)
  by compute

law second_of_one(_a: Int)
  holds second_of([_a]) == None
  by compute

type Shape =
  | Circle(Int)
  | Square(Int)
  | Empty

fn both_circles(_a: Shape, _b: Shape) -> Bool {
  match (_a, _b) {
    (Circle(_), Circle(_)) => true,
    _ => false,
  }
}

law circles_are_circles(_r: Int, _s: Int)
  holds both_circles(Circle(_r), Circle(_s))
  by compute

law empty_is_no_circle(_a: Shape)
  holds both_circles(Empty, _a) == false
  by compute

fn greeting() -> String {
  "hello"
}

law greeting_is_hello(_a: Int)
  holds greeting() == "hello"
  by compute

fn is_same(_a: Shape, _b: Shape) -> Bool {
  _a == _b
}

law same_as_itself(_a: Shape)
  holds is_same(_a, _a)
  by simplify

law mapped_pair[T, U](_a: T, _b: T, _change: (T) -> U)
  holds map([_a, _b], _change) == [_change(_a), _change(_b)]
  by compute
