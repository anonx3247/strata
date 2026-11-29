type Tree =
  | Leaf
  | Node { left: Tree, value: Int, right: Tree }

fn size(t: Tree) -> Int {
  match t {
    Leaf => 0,
    Node { left, right, .. } => size(left) + 1 + size(right),
  }
}

/// A tree's size is never negative: by induction on the tree, its
/// recursive calls giving the fact for the subtrees. A written proof: the
/// kernel checks it.
lemma size_natural(t: Tree)
  ensures size(t) >= 0 {
  match t {
    Leaf => simplify(),
    Node { left, right, .. } => {
      assert size(left) >= 0 by size_natural(left)
      assert size(right) >= 0 by size_natural(right)
      auto()
    },
  }
}

fn total_plain(ts: List[Tree]) -> Int where it >= 0 {
  mut s := 0
  mut i := 0
  while i < len(ts)
    invariant s >= 0 {
    s += size(ts[i])
    i += 1
  }
  s
}

fn total(ts: List[Tree]) -> Int where it >= 0 {
  mut s := 0
  mut i := 0
  while i < len(ts)
    invariant s >= 0 {
    t := ts[i]
    assert size(t) >= 0 by size_natural(t)
    s += size(t)
    i += 1
  }
  s
}

fn main() {
  print(total([Node { left: Leaf, value: 2, right: Node { left: Leaf, value: 3, right: Leaf } }]))
}
