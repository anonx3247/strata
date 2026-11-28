from std.collections use SortedDict, SortedSet

type Shop = { name: String, total: Int }

impl Shop {
  fn line(self, x: Int) -> String {
    f"{self.name}: {self.total + x}"
  }
}

fn one(x: Int) -> Result[Int, Int] {
  if x > 0 {
    Ok(x)
  } else {
    Err(x)
  }
}

fn two(x: Int) -> Result[Int, Int | String] {
  v := one(x)!
  if v > 100 {
    return Err("big")
  }
  Ok(v + 1)
}

fn act(x: Int) -> Result[(), String] {
  if x > 0 {
    Ok(())
  } else {
    Err("negative")
  }
}

fn main() {
  // `!` makes the failure the function's
  match two(-5) {
    Ok(v) => print(v),
    Err(e) => match e {
      Int => print(f"int {e + 1}"),
      String => print(f"string {e}"),
    },
  }
  print(two(-7))
  print(two(500))
  print(two(3))
  // the pattern `Ok(())`
  for x in [1, -1] {
    match act(x) {
      Ok(()) => print("ok"),
      Err(e) => print(e),
    }
  }
  // a method called on its type
  s := Shop { name: "corner", total: 10 }
  print(Shop.line(s, 5))
  print(s.line(1))
  // the same entries in trees of other shapes
  mut a: SortedDict[Int, Int] = SortedDict {}
  mut b: SortedDict[Int, Int] = SortedDict {}
  for i in 0..8 {
    mut a.insert(i, i)
    mut b.insert(7 - i, 7 - i)
  }
  print(a == b)
  mut c: SortedDict[Int, Int] = SortedDict {}
  mut c.insert(1, 1)
  print(a == c)
  mut p: SortedSet[Int] = SortedSet {}
  mut q: SortedSet[Int] = SortedSet {}
  for i in 0..8 {
    mut p.insert(i)
    mut q.insert(7 - i)
  }
  print(p == q)
  print(p != q)
}
