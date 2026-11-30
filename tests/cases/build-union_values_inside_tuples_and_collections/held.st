type K = Int | String | NoKey

type Row = { key: (String, K) }

fn first(x: (String, K)) -> String {
  x.0
}

fn made() -> (String, K) {
  ("made", 9)
}

fn main() {
  let pair: (String, K) = ("p", 7)
  print(pair)
  let pairs: List[(String, K)] = [("q", 8), ("r", "s")]
  print(pairs)
  let keys: Set[K] = Set[K] { 7 }
  print(keys)
  let table: Dict[String, K] = Dict[String, K] { "a": 1 }
  print(table)
  print(first(("f", 1)))
  print(made())
  print(Row { key: ("row", 2) })
  mut grown: List[(String, K)] = []
  mut grown.push(("pushed", 3))
  print(grown)
  mut set: Set[(String, K)] = Set[(String, K)] {}
  mut set.insert(("inserted", 4))
  print(contains(set, ("inserted", 4)))
  print(with(set, ("with", 5)))
  mut dict: Dict[(String, K), (Int, K)] = Dict[(String, K), (Int, K)] {}
  mut dict.insert(("e", 5), (1, "x" + "y"))
  mut dict.insert(("e", 5), (2, 6))
  print(get(dict, ("e", 5)) ?? (0, 0))
}
