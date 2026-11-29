fn total(xs: List[Int | String]) -> Int {
  mut n := 0
  for x in xs {
    n += match x {
      Int => x,
      String => x.byte_len(),
    }
  }
  n
}

fn main() {
  let ys: List[Int] = [1, 2, 3]
  let zs: List[Int | String] = ys
  print(zs)
  let xs: List[Int | String] = ["ab"]
  print(xs + ys)
  print(total(ys))
  print(total(xs + ys))
  let ws: List[String] = ["cde"]
  print(total(ws))
}
