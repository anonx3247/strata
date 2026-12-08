//! Forms the lab backend prints with more than one lab form: a match on a tuple of known members, a refined type in a dict, an `is` that binds before `&&`, text from bytes, a `break` out of two loops, a default that reads a parameter, a pattern of a structural record, an alternative that binds, a refined record, a range's `len`, `contains`, `all` and `any`.

use std.io.Console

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
  mut ids.insert(key: "first", value: 4)
  Store { ids }
}

fn first_word(_words: Option[List[String]]) -> String {
  if _words is Some(pieces) && pieces.len() > 0 {
    pieces[0]
  } else {
    "none"
  }
}

fn both_hold(left, right: Option[Int]) -> Bool {
  left is Some(a) && right is Some(b) && a < b
}

fn first_pair(rows: List[List[Int]], wanted: Int) -> Int {
  mut found := -1
  mut seen := 0
  for row in rows {
    for value in row {
      seen += 1
      if value == wanted {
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

type Scan = { pub starts: List[Int], pub ends: List[Int] } where it.starts.len()
  == it.ends.len()

fn scanned(_count: Int) -> Scan {
  mut starts: List[Int] = []
  mut ends: List[Int] = []
  mut position := 0
  while position < _count
    invariant starts.len() == ends.len()
    invariant (0..starts.len()).all(i -> starts[i] <= ends[i]) {
    mut starts.push(position)
    mut ends.push(position + 1)
    position += 1
  }
  Scan { starts, ends }
}

fn width(_scan: Scan) -> Int {
  match _scan {
    { starts, ends } => ends.len().to_int() + starts.len().to_int(),
  }
}

fn number_of(_term: Term) -> Int {
  match _term {
    Sort(n) | Variable(n) => n,
    Pair(a, b) => a + b,
  }
}

fn main(cap console: Console) {
  console.print(f"{sum_of_sorts()}")
  console.print(f"{stored().ids.len()}")
  console.print(first_word(Some(["one", "two"])))
  console.print(first_word(Some([])))
  console.print(first_word(None))
  console.print(
    f"{both_hold(left: 1, right: 2)} {both_hold(left: 3, right: 2)} {both_hold(left: None, right: 2)}",
  )
  console.print(
    f"{first_pair(rows: [[1, 2], [3, 4], [5, 6]], wanted: 4)} {first_pair(rows: [[1, 2]], wanted: 9)}",
  )
  console.print(f"{countdown([3, 2, 0, 5])}")
  console.print(f"{boxed(width: 3)} {boxed(width: 3, height: 1)}")
  console.print(f"{norm({ x: 3, y: 4 })}")
  console.print(f"{scanned(3).ends[2]} {width(scanned(2))}")
  console.print(
    f"{(2..5).len()} {(2..5).contains(4)} {(2..5).contains(5)} {(0..4).all(i -> i < 4)} {(0..4).any(i -> i > 4)}",
  )
  console.print(
    f"{number_of(Sort(3))} {number_of(Variable(4))} {number_of(Pair(5, 6))}",
  )
  console.print("ab".repeat(3))
  console.print(f"{12 & 10} {12 | 3} {12 ^ 10} {3 << 2} {12 >> 2}")
  match text_of_bytes([104, 105, 32, 195, 169]) {
    Ok(text) => console.print(text),
    Err(problem) => console.print(f"not UTF-8 at {problem.at}"),
  }
  match text_of_bytes([104, 255]) {
    Ok(text) => console.print(text),
    Err(problem) => console.print(f"not UTF-8 at {problem.at}"),
  }
}
