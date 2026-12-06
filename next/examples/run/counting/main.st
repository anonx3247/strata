//! Values held in blocks: shared, changed where they are when one place holds them, copied when another does.

use std.io.Console

type Point = { x: Int, y: Int }

type Tree =
  | Leaf
  | Node { left: Tree, item: String, right: Tree }

type Board = { cells: List[Int], names: List[String], origin: Point }

fn insert(tree: Tree, item: String) -> Tree {
  match tree {
    Leaf => Node { left: Leaf, item, right: Leaf },
    Node { left, item: item_, right } => if item < item_ {
      Node { left: insert(tree: left, item), item: item_, right }
    } else {
      Node { left, item: item_, right: insert(tree: right, item) }
    },
  }
}

fn listed(tree: Tree, mut items: List[String]) {
  match tree {
    Leaf => {},
    Node { left, item, right } => {
      listed(tree: left, mut items)
      mut items.push(item)
      listed(tree: right, mut items)
    },
  }
}

fn filled(_count: Int) -> List[Int] {
  mut cells: List[Int] = []
  for index in 0.._count {
    mut cells.push(index)
  }
  cells
}

fn doubled(mut _cells: List[Int]) {
  for index in 0.._cells.len() {
    mut _cells[index] = _cells[index] * 2
    ()
  }
}

fn total(_cells: List[Int]) -> Int {
  mut sum := 0
  for cell in _cells {
    sum += cell
  }
  sum
}

fn adders(_steps: List[Int]) -> List[(Int) -> Int] {
  mut made: List[(Int) -> Int] = []
  for step in _steps {
    mut made.push(value -> value + step + _steps.len())
  }
  made
}

fn main(cap console: Console) {
  mut cells := filled(100000)
  kept := cells
  doubled(mut cells)
  doubled(mut cells)
  console.print(f"{total(kept)} {total(cells)} {kept[7]} {cells[7]}")
  mut board := Board {
    cells: filled(4),
    names: ["a", "b"],
    origin: Point { x: 1, y: 2 },
  }
  before := board
  mut board.origin.x = 10
  mut board.cells[2] = 20
  mut board.names.push("c")
  mut board.names[0] = "z" + "z"
  console.print(
    f"{before.origin.x} {board.origin.x} {before.cells[2]} {board.cells[2]} {before.names.len()} {board.names.len()} {before.names[0]} {board.names[0]}",
  )
  mut tree := Leaf
  for word in "the quick brown fox jumps over the lazy dog".split(" ") {
    tree = insert(tree, item: word)
  }
  mut words: List[String] = []
  listed(tree, items: mut words)
  console.print(join(parts: words, separator: " "))
  mut stack: List[String] = []
  for round in 0..1000 {
    mut stack.push(f"item {round}")
    if round % 3 == 0 {
      _ := mut stack.pop()
    }
  }
  console.print(f"{stack.len()} {stack.last() or "none"}")
  mut counts: Dict[String, List[Int]] = Dict {}
  for number in 0..2000 {
    key := f"k{number % 7}"
    mut seen := counts.get(key) or []
    mut seen.push(number)
    mut counts.insert(key, value: seen)
  }
  shared := counts
  mut counts.insert(key: "k0", value: [])
  console.print(
    f"{(shared.get("k0") or []).len()} {(counts.get("k0") or []).len()} {(counts.get("k3") or []).len()}",
  )
  functions := adders([1, 2, 3])
  mut results: List[Int] = []
  for function in functions {
    mut results.push(function(10))
  }
  console.print(f"{total(results)}")
}
