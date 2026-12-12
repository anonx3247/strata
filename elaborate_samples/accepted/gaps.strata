//! What the port of the compiler met first: each was refused, and is taken now.

pub type Scan = {
  pub tokens: List[Int],
  pub starts: List[Int],
  pub end: Int,
} where it.tokens.len() == it.starts.len()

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

fn bind(mut xs: List[Option[Int]], index, bound: Int) {
  xs[index] = Some(bound)
  ()
}

fn read(_text: String) -> Result[List[Int], String] {
  Ok([_text.byte_len().to_int()])
}

fn narrowed(_text: String) -> Result[Int, String] {
  values := read(_text)
  if values is Ok(_) {
    return values!.len().to_int()
  }
  0
}

fn floor(n: Int, small: s64) -> Int {
  (0).max(n) + Int((0).max(small)) + (1).max(2)
}

fn sorted_up(_xs: List[Int]) -> Bool {
  (0.._xs.len()).all(index -> _xs[index] >= 0)
    && (0..3).any(index -> index == 2)
}

fn padded(_count: Int) -> String {
  "0".repeat(_count)
}

fn mixed(_word: Int) -> Int {
  (_word & 255 ^ _word >> 8 | 1) << 2
}

fn mark(mut store: Store, id: Int) {
  store.marks[id] = true
  store.ids["a"] = id
  ()
}

fn half(_value: Int) -> Result[Int, String] {
  if _value % 2 == 0 {
    _value / 2
  } else {
    "odd"
  }
}

law half_doubles(value: Int)
  requires half(value) is Ok
  holds half(value)! * 2 == value

law scan_ends(position: Int)
  holds scan(position).end == position + 1
  by ?proof
