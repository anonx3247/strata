// Shared boxes (core.shared): one document in two panes, and a graph whose
// edges are weak links into a store of nodes.

type Doc = { title: String, lines: List[String], edits: Int }

type Pane = { doc: Shared[Doc], scroll: Int }

/// Types into the pane's document: the other pane sees it.
fn type_line(mut pane: Pane, line: String) {
  mut pane.doc.mutate(mut d -> {
    mut d.lines.push(line)
    d.edits += 1
  })
}

/// The lines a pane shows, from its scroll position.
fn visible(pane: Pane, rows: Int) -> List[String] {
  lines := pane.doc.snapshot().lines
  lines.drop(pane.scroll).take(rows)
}

fn panes() {
  doc := shared(Doc { title: "notes", lines: [], edits: 0 })
  mut left := Pane { doc, scroll: 0 }
  mut right := Pane { doc, scroll: 1 }
  saved := left.doc.snapshot()
  type_line(mut left, "one")
  type_line(mut right, "two")
  type_line(mut left, "three")
  print(visible(left, 2))
  print(visible(right, 2))
  print(same(left.doc, right.doc))
  print((saved.lines, left.doc.snapshot().edits))
  // a snapshot is an ordinary value: changing it changes no pane
  mut copy := right.doc.snapshot()
  copy.title = "draft"
  print((copy.title, left.doc.snapshot().title))
  // the box is busy while `mutate` runs: its value is the variable's
  n := mut left.doc.mutate(mut d -> {
    d.title = d.title + "!"
    len(d.lines)
  })
  print((n, right.doc.snapshot().title))
}

type Node = { name: String, edges: List[Weak[Node]] }

/// Every node held strongly, once; edges are weak links between them.
type Graph = { nodes: List[Shared[Node]] }

fn add_node(mut g: Graph, name: String) -> Shared[Node] {
  n := shared(Node { name, edges: [] })
  mut g.nodes.push(n)
  n
}

fn link(mut from: Shared[Node], to: Shared[Node]) {
  w := to.weak()
  mut from.mutate(mut n -> mut n.edges.push(w))
}

/// The names reachable from `start`, breadth first. An edge to a removed
/// node reads `None` and is skipped.
fn reachable(start: Shared[Node]) -> List[String] {
  mut seen: List[Shared[Node]] = [start]
  mut queue := [start]
  mut out := []
  while len(queue) > 0 {
    n := queue[0]
    queue = queue.drop(1)
    node := n.snapshot()
    mut out.push(node.name)
    for e in node.edges {
      match e.shared() {
        Some(m) => if !seen.any(s -> same(s, m)) {
          mut seen.push(m)
          mut queue.push(m)
        },
        None => (),
      }
    }
  }
  out
}

fn remove_named(mut g: Graph, name: String) {
  g.nodes = g.nodes.filter(n -> n.snapshot().name != name)
}

fn graph() {
  mut g := Graph { nodes: [] }
  mut a := add_node(mut g, "a")
  mut b := add_node(mut g, "b")
  c := add_node(mut g, "c")
  link(mut a, b)
  link(mut b, c)
  link(mut b, a)
  mut c2 := c
  link(mut c2, a)
  print(reachable(a))
  // `b` is still held here; drop the store's and ours, and its edges go
  remove_named(mut g, "b")
  print(reachable(a))
  b = add_node(mut g, "d")
  print(reachable(a))
  print(len(g.nodes))
  lost := a.snapshot().edges[0]
  print(lost.shared() is None)
}

fn main() {
  panes()
  graph()
}
