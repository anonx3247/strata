type P = { x: Int }
type Q = { y: String }
type C = { x: Int, z: Int }

fn show(v: List[Int] | List[String]) -> String {
  match v {
    List[Int] => f"ints {len(v)} {v[0] + 1}",
    List[String] => f"strings {len(v)} {v[0]}",
  }
}

fn widen(v: List[Int] | String) -> List[Int] | List[String] | String {
  v
}

fn wide(v: List[Int] | List[String] | String) -> String {
  match v {
    String => "text " + v,
    List[String] => f"strings {len(v)}",
    List[Int] => f"ints {len(v)}",
  }
}

fn dm(a: Int, b: Int) -> (Int, Int) {
  (a / b, a % b)
}

fn kind(u: Int | (Int, Int)) -> String {
  match u {
    Int => f"int {u}",
    (Int, Int) => f"pair {u.0} {u.1}",
  }
}

fn field_x(c: P | Q | C) -> String {
  match c {
    Q => c.y,
    _ => f"{c.x}",
  }
}

fn rest(c: P | Q | C) -> String {
  match c {
    Q => "q",
    other => f"x {other.x}",
  }
}

fn main() {
  // two members with the head `List`
  let a: List[Int] | List[String] = [41, 2]
  let b: List[Int] | List[String] = ["x", "y", "z"]
  print(show(a))
  print(show(b))
  print(show([7]))
  print(show(["w"]))
  print(wide(widen([1, 2, 3])))
  print(wide(widen("t")))
  print(wide(["s"]))
  // a call's tuple as a union's value
  let u: Int | (Int, Int) = dm(8, 3)
  print(u)
  print(kind(u))
  print(kind(dm(9, 2)))
  print(kind(4))
  // members of one sum with other type arguments
  let o: Option[Int] = Some(1)
  let f: Option[Float] = Some(2.5)
  let n: Option[Int] = None
  xs := [o, f, n]
  print(xs)
  print(xs[0] == xs[1])
  print(xs[0] == xs[0])
  print(xs + [o])
  let i: Int | String = 1
  ys := [i, "s"]
  let three: Int = 3
  print(ys + [three])
  print(ys + ["t"])
  // a `_` arm and a name's arm: the members the arms above left
  print(field_x(P { x: 1 }))
  print(field_x(Q { y: "q" }))
  print(field_x(C { x: 3, z: 4 }))
  print(rest(C { x: 5, z: 6 }))
}
