// `a + b` may write past the end of `a`'s buffer; every list that shares it
// keeps its own elements.

fn main() {
  xs := [1, 2] + [3]
  ys := xs + [4]
  zs := xs + [5]
  ws := ys + [6]
  vs := ys + [7]
  mut d := Dict[Int, List[Int]] {}
  mut d.insert(0, [10] + [11])
  kept := get(d, 0) or []
  mut d.insert(0, (get(d, 0) or []) + [12])
  mut d.insert(0, (get(d, 0) or []) + [13])
  also := (get(d, 0) or []) + [14]
  mut grown: List[Int] = []
  mut snapshots: List[List[Int]] = []
  for i in 0..5 {
    grown = grown + [i]
    mut snapshots.push(grown)
    _ := grown + [100 + i]
  }
  print(xs)
  print(ys)
  print(zs)
  print(ws)
  print(vs)
  print(kept)
  print(get(d, 0) or [])
  print(also)
  print(snapshots)
}
