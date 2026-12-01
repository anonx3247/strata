//! Values held in blocks: shared, changed where they are when one place holds them, copied when another does.

type Point = { x: Int, y: Int }

type Tree =
  | Leaf
  | Node { left: Tree, item: String, right: Tree }

type Board = { cells: List[Int], names: List[String], origin: Point }

fn insert(_tree: Tree, _item: String) -> Tree {
  match _tree {
    Leaf => Node { left: Leaf, item: _item, right: Leaf },
    Node { left, item, right } => if _item < item {
      Node { left: insert(left, _item), item, right }
    } else {
      Node { left, item, right: insert(right, _item) }
    },
  }
}

fn listed(_tree: Tree, mut _items: List[String]) {
  match _tree {
    Leaf => {},
    Node { left, item, right } => {
      listed(left, mut _items)
      mut _items.push(item)
      listed(right, mut _items)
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

fn main() {
  mut cells := filled(100000)
  kept := cells
  doubled(mut cells)
  doubled(mut cells)
  print_line(f"{total(kept)} {total(cells)} {kept[7]} {cells[7]}")

  mut board := Board { cells: filled(4), names: ["a", "b"], origin: Point { x: 1, y: 2 } }
  before := board
  mut board.origin.x = 10
  mut board.cells[2] = 20
  mut board.names.push("c")
  mut board.names[0] = "z" + "z"
  print_line(f"{before.origin.x} {board.origin.x} {before.cells[2]} {board.cells[2]} {before.names.len()} {board.names.len()} {before.names[0]} {board.names[0]}")

  mut tree: Tree = Leaf
  for word in "the quick brown fox jumps over the lazy dog".split(" ") {
    tree = insert(tree, word)
  }
  mut words: List[String] = []
  listed(tree, mut words)
  print_line(join(words, " "))

  mut stack: List[String] = []
  for round in 0..1000 {
    mut stack.push(f"item {round}")
    if round % 3 == 0 {
      _ := mut stack.pop()
    }
  }
  print_line(f"{stack.len()} {stack.last() or "none"}")

  mut counts: Dict[String, List[Int]] = Dict {}
  for number in 0..2000 {
    key := f"k{number % 7}"
    mut seen := counts.get(key) or []
    mut seen.push(number)
    mut counts.insert(key, seen)
  }
  shared := counts
  mut counts.insert("k0", [])
  print_line(f"{(shared.get("k0") or []).len()} {(counts.get("k0") or []).len()} {(counts.get("k3") or []).len()}")

  functions := adders([1, 2, 3])
  mut results: List[Int] = []
  for function in functions {
    mut results.push(function(10))
  }
  print_line(f"{total(results)}")
}
