type Cents = Int where it >= 0

type Box[T] = Box { value: T }

type Tree[T] = Leaf | Node { left: Tree[T], value: T, right: Tree[T] }

fn make(n: Int) -> Box[Cents] {
  Box { value: n }
}

fn grow(n: Int) -> Tree[Cents] {
  Node { left: Leaf, value: 1, right: Node { left: Leaf, value: n, right: Leaf } }
}

fn main() {
  print(make(5).value)
  let t: Tree[Cents] = grow(2)
  print(t)
  let bs: List[Box[Cents]] = [make(1), make(2)]
  print(len(bs))
  print(grow(0 - 3))
}
