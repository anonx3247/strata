contract Add[Right = Self, Output = Self] {
  fn add(self, other: Right) -> Output
}

contract Index[K, V] {
  fn at(self, key: K) -> V
  fn set(mut self, key: K, value: V)
}

contract Eq {
  fn eq(self, other: Self) -> Bool
  law reflexive(a: Self) holds a == a
  law symmetric(a, b: Self) holds (a == b) == (b == a)
  law transitive(a, b, c: Self)
    requires a == b && b == c
    holds a == c
}

contract Ord: Eq {
  fn lt(self, other: Self) -> Bool
  fn le(self, other: Self) -> Bool {
    self < other || self == other
  }
  law irreflexive(a: Self) holds !(a < a)
  law transitive(a, b, c: Self)
    requires a < b && b < c
    holds a < c
  law total(a, b: Self) holds a < b || a == b || b < a
}

contract Hash: Eq {
  fn hash(self) -> u64
  law agrees_with_eq(a, b: Self)
    requires a == b
    holds a.hash() == b.hash()
}

// sorting keeps every element, and only those
law sorted_permutes[T: Ord](xs: List[T])
  holds len(xs.sorted()) == len(xs) && xs.all(x -> xs.sorted().count(x) == xs.count(x))

// concatenation keeps lengths
law append_len[T](a, b: List[T])
  holds len(a + b) == len(a) + len(b)

// mapping distributes over concatenation
law map_append[T, U](a, b: List[T], f: (T) -> U)
  holds (a + b).map(f) == a.map(f) + b.map(f)

// a dict holds what was inserted, and nothing else changed
law insert_then_get[K: Hash, V](d: Dict[K, V], k, other: K, v: V)
  holds d.inserted(k, v).get(other) == (if other == k { Some(v) } else { d.get(other) })

// a range has as many elements as its bounds say
law range_len(a, b: Int)
  requires a <= b
  holds len(range(a, b)) == b - a

// tokens come in the order of the text, and never overlap
law tokens_in_order(s: String where lex(it) is Ok, i: u32)
  requires i + 1 < len(lex(s)!)
  holds end_of(lex(s)![i]) <= start_of(lex(s)![i + 1])

// an identifier is never a keyword
law identifiers_are_not_keywords(t: Token where it is Identifier)
  holds !is_keyword(t.text)

// a string's value survives rendering
law strings_round_trip(v: String)
  holds string_value(render_string(v)) == v

// a number literal's value survives rendering
law numbers_round_trip(n: LiteralValue)
  holds literal_value(render_number(n)) == n

// the layout rules only ever drop newlines
law layout_drops_only_newlines(ts: Tokens)
  holds without_newlines(layout(ts)) == without_newlines(ts)

// lexing never fails on what the printer wrote
law printed_text_lexes(t: Module, view: Settings)
  holds lex(print(t, view)) is Ok

