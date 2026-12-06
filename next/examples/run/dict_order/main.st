//! Equal dicts and sets built in different orders give their keys in one order (SPEC.md 7.2, the laws `equal_dicts_same_order` and `equal_sets_same_order`).

use std.io.Console

type Point = { x: Int, y: Int }

type Shape =
  | Dot
  | Circle(Int)
  | Box(Point)

fn main(cap console: Console) {
  mut a: Dict[Int, String] = Dict {}
  mut b: Dict[Int, String] = Dict {}
  for i in 0..200 {
    mut a.insert(key: i, value: f"{i}")
    mut b.insert(key: 199 - i, value: f"{199 - i}")
  }
  console.print(f"int keys same order: {a.keys() == b.keys()}")
  console.print(f"int values same order: {a.values() == b.values()}")
  mut c: Dict[String, Int] = Dict {}
  mut d: Dict[String, Int] = Dict {}
  for i in 0..100 {
    mut c.insert(key: f"k{i}", value: i)
    mut d.insert(key: f"k{99 - i}", value: 99 - i)
  }
  console.print(f"text keys same order: {c.keys() == d.keys()}")
  mut p: Set[Point] = Set {}
  mut q: Set[Point] = Set {}
  for i in 0..50 {
    mut p.insert(Point { x: i, y: 1 })
    mut q.insert(Point { x: 49 - i, y: 1 })
  }
  console.print(f"record set same order: {p.to_list() == q.to_list()}")
  mut s: Set[Shape] = Set {}
  mut t: Set[Shape] = Set {}
  mut s.insert(Dot)
  mut s.insert(Circle(3))
  mut s.insert(Box(Point { x: 1, y: 2 }))
  mut t.insert(Box(Point { x: 1, y: 2 }))
  mut t.insert(Circle(3))
  mut t.insert(Dot)
  console.print(f"sum set same order: {s.to_list() == t.to_list()}")
  mut u: Set[[]String] = Set {}
  mut v: Set[[]String] = Set {}
  mut u.insert(["a", "b"])
  mut u.insert(["c"])
  mut v.insert(["c"])
  mut v.insert(["a", "b"])
  console.print(f"list set same order: {u.to_list() == v.to_list()}")
  console.print(f"lookups: {a.get(17) or ""} {c.get("k42") or 0} {p.contains(Point { x: 3, y: 1 })} {s.len()}")
}
