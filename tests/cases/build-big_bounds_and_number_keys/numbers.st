fn id_of(s: String) -> Option[U64] {
  Some(match s {
    "" => 0,
    _ => 12345678901234567890,
  })
}

fn main() {
  // ranges with a big bound
  lo := 1 << 70
  mut n := 0
  for i in lo..lo + 3 {
    print(i)
    n += 1
  }
  print(n)
  mut m := 0
  for i in lo - 2..lo {
    m += i - lo
  }
  print(m)
  print(range(lo, lo + 2))
  print(len(range(-lo, -lo + 3)))
  print(range(3, 6))
  // big integers as keys
  mut s: Set[Int] = Set {}
  for k in 0..3000 {
    mut s.insert(lo + k)
  }
  print(len(s))
  print(s.contains(lo + 2999))
  print(s.contains(lo + 3000))
  // `0.0` and `-0.0` are one key
  let z: Float = 0.0
  let mz: Float = -0.0
  print(z == mz)
  mut xs: List[Float] = [mz]
  for k in 1..20 {
    mut xs.push(1.5 * float(k))
  }
  print(set(xs).contains(z))
  print(len(set(xs + [z])))
  let small: List[Float] = [mz, 2.0]
  print(set(small).contains(z))
  let both: List[Float] = [z, mz]
  print(len(set(both)))
  mut d: Dict[Float, String] = Dict {}
  for k in 1..20 {
    mut d.insert(float(k), "n")
  }
  mut d.insert(z, "zero")
  print(d.get(mz))
  print(compare(z, mz))
  // a sized number in a constructor's field
  print(id_of(""))
  print(id_of("a"))
}
