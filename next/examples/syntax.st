pub fn clamp(_x, lo, hi: s64) -> s64
  requires lo <= hi
  ensures lo <= it <= hi {
  if _x < lo {
    lo
  } else if _x > hi {
    hi
  } else {
    _x
  }
}

fn divide(_n: s64, divisor: s64 where it != 0) -> (quotient: s64, remainder: s64)
  ensures quotient * divisor + remainder == _n {
  (_n / divisor, _n % divisor)
}

type Point = { x: f64 = 0.0, pub y: f64 = 0.0 }

type Shape =
  | Circle { r: f64 }
  | Square(f64)
  | Empty

distinct type Meters = f64

derive Json for
type Order = { id: s64, total: Cents }

contract Area {
  /// The area, in square units.
  fn area(self) -> f64
  fn describe(self) -> String {
    f"an area of {self.area()}"
  }
}

impl Area for Circle {
  fn area(self) -> f64 {
    3.14159 * self.r * self.r
  }
}

impl Summary for Item

/// A clamped value never passes the upper bound.
test clamps_high {
  assert clamp(5, lo: 0, hi: 3) == 3
}

extern c blocking fn sqlite3_step(statement: Statement) -> s32

// printing then reading gives back the stored tree, under every setting but `--core`, its ids matched by name in the module (section 3.1)
law stored_round_trip(t: Module where stored(it), view: Settings where !it.core)
  holds print(t, view) |> parse |> desugar |> elaborate_into(t, _) == Ok(t)

// text the printer wrote prints the same again
law printing_is_stable(t: Module where stored(it), view: Settings where !it.core)
  holds print(t, view) |> parse |> desugar |> elaborate_into(t, _) |> print(_!, view) == print(t, view)

// the printer chooses a sugar only where reading it back gives the same node
law sugar_choice(n: Node, context: Context, view: Settings, text: String)
  requires chosen_sugar(n, context, view) == Some(text)
  holds text |> parse_node |> desugar |> elaborate_in(context) == Ok(n)

// one tree for each text: two stored trees with the same ids for the same names never print the same under one setting
law print_injective(a: Module where stored(it), b: Module where stored(it), view: Settings where !it.core)
  requires print(a, view) == print(b, view) && same_names_same_ids(a, b)
  holds a == b

// each sugar's builder and reader are inverse (one pair per form)
law sugar_pairs(form: Sugar, n: Node)
  requires reads_as(form, n)
  holds build(form, read(form, n)) == n

