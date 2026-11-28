type Mod = Mod { n: Int }

impl Eq for Mod {
  fn eq(self, other: Mod) -> Bool {
    self.n % 3 == other.n % 3
  }
}

fn main() {
  a := Mod { n: 1 }
  b := Mod { n: 4 }
  print(f"{a == b}")
  print(f"{[a] == [b]}")
  print(f"{(a, 1) == (b, 1)}")
  print(f"{Some(a) == Some(b)}")
  print(f"{Dict { 1: a } == Dict { 1: b }}")
}
