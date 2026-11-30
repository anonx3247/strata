//! Forms the lab backend prints with more than one lab form: a match on a tuple of known members, a refined type in a dict, an `is` that binds before `&&`, text from bytes, a `break` out of two loops, a default that reads a parameter, a pattern of a structural record.

type Term =
  | Sort(Int)
  | Variable(Int)
  | Pair(Int, Int)

type Place = Int where it >= 0

type Store = { ids: Dict[String, Place] }

fn sum_of_sorts() -> Int {
  narrow := (Sort(1), Sort(2))
  match narrow {
    (Sort(a), Sort(b)) => a + b,
  }
}

fn stored() -> Store {
  mut ids: Dict[String, Place] = Dict {}
  mut ids.insert("first", 4)
  Store { ids }
}

fn first_word(_words: List[String]?) -> String {
  if _words is Some(pieces) && pieces.len() > 0 {
    pieces[0]
  } else {
    "none"
  }
}

fn both_hold(_left: Int?, _right: Int?) -> Bool {
  _left is Some(a) && _right is Some(b) && a < b
}

fn first_pair(_rows: List[List[Int]], _wanted: Int) -> Int {
  mut found := -1
  mut seen := 0
  for row in _rows {
    for value in row {
      seen += 1
      if value == _wanted {
        found = seen
        break break
      }
    }
  }
  found
}

fn countdown(_values: List[Int]) -> Int {
  mut rest := _values
  mut total := 0
  while rest.first() is Some(head) && head > 0 {
    total += head
    rest = rest.drop(1)
  }
  total
}

fn boxed(width: Int, height: Int = width * 2) -> Int {
  width * height
}

fn norm(_point: { x: Int, y: Int }) -> Int {
  match _point {
    { x, y } => x * x + y * y,
  }
}

fn main() {
  print_line(f"{sum_of_sorts()}")
  print_line(f"{stored().ids.len()}")
  print_line(first_word(Some(["one", "two"])))
  print_line(first_word(Some([])))
  print_line(first_word(None))
  print_line(f"{both_hold(Some(1), Some(2))} {both_hold(Some(3), Some(2))} {both_hold(None, Some(2))}")
  print_line(f"{first_pair([[1, 2], [3, 4], [5, 6]], 4)} {first_pair([[1, 2]], 9)}")
  print_line(f"{countdown([3, 2, 0, 5])}")
  print_line(f"{boxed(width: 3)} {boxed(width: 3, height: 1)}")
  print_line(f"{norm({ x: 3, y: 4 })}")
  match text_of_bytes([104, 105, 32, 195, 169]) {
    Ok(text) => print_line(text),
    Err(problem) => print_line(f"not UTF-8 at {problem.at}"),
  }
  match text_of_bytes([104, 255]) {
    Ok(text) => print_line(text),
    Err(problem) => print_line(f"not UTF-8 at {problem.at}"),
  }
}
