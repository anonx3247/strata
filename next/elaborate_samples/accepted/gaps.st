//! What the port of the compiler met first: each was refused, and is taken now.

pub type Scan = { pub tokens: List[Int], pub starts: List[Int], pub end: Int }
  where len(it.tokens) == len(it.starts)

type Document =
  | Line(String)
  | Words(String)

type Store = { marks: List[Bool], ids: Dict[String, Int] }

fn scan(_position: Int) -> Scan {
  tokens: List[Int] = []
  starts: List[Int] = []
  Scan { tokens, starts, end: _position + 1 }
}

fn both(_items: List[Document]) -> List[Document] {
  [Line("")] + _items
}

fn bind(mut _xs: List[Option[Int]], _index: Int, _bound: Int) {
  mut _xs[_index] = _bound
}

fn read(_text: String) -> Result[List[Int], String] {
  Ok([byte_len(_text)])
}

fn narrowed(_text: String) -> Result[Int, String] {
  values := read(_text)
  if values is Ok(_) {
    return Ok(len(values!))
  }
  Ok(0)
}

fn floor(_n: Int, _small: s64) -> Int {
  max(0, _n) + Int(max(0, _small)) + max(1, 2)
}

fn sorted_up(_xs: List[Int]) -> Bool {
  all(0..len(_xs), index -> _xs[index] >= 0) && any(0..3, index -> index == 2)
}

fn padded(_count: Int) -> String {
  repeat("0", _count)
}

fn mixed(_word: Int) -> Int {
  ((_word & 255) ^ (_word >> 8) | 1) << 2
}

fn mark(mut store: Store, id: Int) {
  mut store.marks[id] = true
  mut store.ids["a"] = id
}

fn half(_value: Int) -> Result[Int, String] {
  if _value % 2 == 0 {
    Ok(_value / 2)
  } else {
    Err("odd")
  }
}

law half_doubles(value: Int)
  requires half(value) is Ok
  holds half(value)! * 2 == value

law scan_ends(position: Int)
  holds scan(position).end == position + 1
  by ?proof
