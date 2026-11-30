//! One of each form of the grammar of SPEC.md section 2.
//! The parser's tests read it.

use std.time as t
use std.io.Console
use std.collections.{Queue, Stack as Pile}

/// The circle constant.
pub let pi: f64 = 3.141592653589793
let lowest: s64 = -1
let greeting: String = "hello"
pub let table: List[u32] = comptime crc_table()

// a comment above a type
type Point = {
  /// Across.
  x: f64 = 0.0, // a comment on x
  pub y: f64 = 0.0,
}

type Open = { x: f64, .. }

type Shape =
  /// A circle, by its radius.
  | Circle { r: f64 } // round
  | Square(f64)
  | Pair(f64, f64)
  | Empty
  with { id: u32 = 0 }

type Error = NotFound | Denied
type Maybe[T] = T?
type Names = []String
type Loaded = Config ! NotFound | Denied
type Nested = []User?
type Positive = s64 where it > 0
type Mixed = (s64 where it > 0) | String
type Handler = (mut state: State, Request) -> Response ! Error
type Thunk = () -> ()
type Pairs[K: Eq + Hash, V = String] = Dict[K, (V, s64)]
type Grid[R: s64, C: s64] = Matrix[R, C + 1]
type Unit = ()
distinct type Meters = f64

derive Json, Toml for
pub type Order = { id: s64, total: Cents }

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

fn divide(_n: s64, divisor: s64) -> (quotient: s64, remainder: s64)
  requires divisor != 0
  ensures quotient * divisor + remainder == _n
  ensures remainder >= 0 {
  (_n / divisor, _n % divisor)
}

fn search[T: Ord](
  /// Where to look.
  items: []T,
  target: T, // what to find
  mut steps: s64,
  cap console: Console,
  comptime width: s64 = 8,
) -> s64?
  assumed requires sorted(items)
  decreases len(items), steps {
  mut low: s64 = 0
  mut high := len(items)
  while low < high
    invariant 0 <= low <= high
    decreases high - low {
    middle := low + (high - low) / 2
    if items[middle] == target {
      return Some(middle)
    } else if items[middle] < target {
      low = middle + 1
    } else {
      high = middle
    }
    steps += 1
  }
  None
}

fn operators(a, b, c: s64, flags: u8, ok: Bool) -> Bool {
  sum := a + b - c * a / b % c
  power := -a ** 2 ** b
  masked := flags & 0xff | flags ^ 0b1010 << 2 >> 1
  ranges := [a..b, a..=b, ..b, a..]
  logic := ok && !ok || a == b ==> a != b <=> a < b <= c
  chain := a > b >= c
  same := gcd(a, b) == gcd(b, c) == 1
  shown := f"{a} plus {b} is {a + b}, \{braces\}"
  piped := sum |> double |> max(5, _) |> clamp(lo: 0, hi: 9)
  typed := (a: s64) + 1
  tuple := (a, b)
  first := tuple.0
  unit := ()
  list := [a, b, c]
  squares := [x * x for x in list where x > 0]
  pairs := [(x, y) for x in list for y in list]
  lengths := Dict { w: len(w) for w in words }
  ages := Dict { "ada": 36, "alan": 41 }
  seen := Set { 1, 2, 3 }
  point := Point { x: 1.0, y: 2.0 }
  moved := Point { ...point, y: 3.0 }
  loose := { x: 1, y: 2 }
  generic := Pair[s64, String?] { first: 1, second: None }
  cell := grid[a, b]
  slice := list[1..]
  double := x -> x * 2
  add := (x: s64, mut y: s64) -> x + y
  nothing := () -> ()
  sum is s64 && point is Point { x, .. } && logic
}

fn handlers(text: String, queue: Queue) -> s64 ! Error {
  port := setting("port") or 8080
  host := setting("host") or { return Err(NotFound) }
  config := load(text) except e {
    return Err(e)
  }
  code := run(config) except {
    NotFound => 0,
    Denied => 1,
  }
  value := parse(text)!
  item := queue.first()?
  next := mut queue.pop() except { return Ok(0) }
  header := read(text) except Header { module, entries: [] }
  low := lowest(text) or -1
  name := comptime m.name or ""
  for line in lines(text) {
    send(line) except break
    check(line) or continue
  }
  value + item
}

fn calls(mut items: List[s64], options: Options, cap console: Console) {
  send(to: admin, message)
  grow(items: mut items)
  grow(mut items)
  report(cap console)
  connect(host, port: 80, ...options)
  mut items.push(2)
  take(move items)
  f((mut items.pop()), 1)
  _ := items.len()
}

fn statements(mut grid: List[List[s64]], mut p: Point, xs: List[s64]) {
  x := 1
  (a, b) := (1, 2)
  Point { x: px, y } := p
  mut (c, d) := (3, 4)
  mut total: s64 = 0
  total = 3
  total += a
  total -= b
  total *= c
  total /= d
  total %= 7
  mut grid[0][1] = total
  mut p.x += 1.0
  loop {
    if total > 10 {
      break
    }
    total += 1
  }
  comptime for field in fields(Point) {
    dbg field
  }
  for (index, value) in xs.enumerate() {
    for other in xs {
      if other == value {
        break break
      }
      continue
    }
  }
  assert total >= 0
  assert total * 2 >= total by arithmetic
  dbg total
}

fn patterns(shape: Shape, values: List[s64], result: s64 ! Error) -> s64 {
  kind := match shape {
    Circle { r } => 1,
    Square(side) => 2,
    Pair(_, _) => 3,
    Empty => 4,
  }
  size := match values as all {
    [] => 0,
    [only] => only,
    [first, ..] | [_, first, ..] => first,
    [first, ..rest] => first + len(rest),
  }
  sign := match kind {
    0 => "zero",
    1 | 2 | 3 => "small",
    -1 => "negative",
    where it < 0 => "below",
    n where n > 100 => "large",
    _ => "other",
  }
  shown := match result {
    Ok(v) => v,
    Err(e: NotFound) => 0,
    Err(shapes.Missing) => 1,
    Err(_) => 2,
  }
  match (kind, size) {
    (1, mut n) => n,
    (_, { x, y: 0, .. }) => x,
    ("text", true) => 1,
    _ => shown,
  }
}

fn tasks(urls: List[String], pool: Pool) -> List[Page] {
  scope {
    pages := await [spawn fetch(url) for url in urls]
    worker := supervised spawn(stack: 65536, on: pool) { crunch() }
    answer := select {
      inbox.recv() as Some(message) => handle(message),
      timer.tick() => idle(),
    }
    fastest := race {
      fetch(urls[0]) as page => page,
      supervised fetch(urls[1]) => default_page(),
    }
    pages
  }
}

fn memory(big: Table) -> s64 {
  arena {
    scratch := build(big)
    frozen scratch as view {
      total(view)
    }
  }
}

trait Area {
  /// The area, in square units.
  fn area(self) -> f64
  fn describe(self) -> String {
    f"an area of {self.area()}"
  }
}

trait Ledger: Eq + Debug {
  /// What each account holds.
  ghost balances: Dict[Account, s64]
  ensures len(self.balances) >= old len(self.balances)
  fn deposit(mut self, account: Account, amount: s64)
    requires amount > 0
    ensures self.balances[account] == old self.balances[account] + amount
  /// Nothing is lost.
  law total_kept(a: Self)
    holds sum(a.balances.values()) >= 0
}

impl Area for Circle {
  fn area(self) -> f64 {
    3.14159 * self.r * self.r
  }
}

impl Summary for Item

impl[T: Eq] Ledger for Bank[T] {
  ghost balances = self.accounts
  fn deposit(mut self, account: Account, amount: s64) {
    mut self.accounts[account] += amount
  }
  law total_kept by auto
}

impl Point {
  pub fn origin() -> Point {
    Point { x: 0.0, y: 0.0 }
  }
}

/// A clamped value never passes the upper bound.
test clamps_high {
  assert clamp(5, lo: 0, hi: 3) == 3
}

test prints(cap console: Console) {
  mut db := mock Db
  ledger := mock Ledger with Ghost
  values := mock Source with Generated
  console.print("done")
}

extern c blocking fn sqlite3_step(statement: Statement) -> s32
extern c pure fn abs(_n: s32) -> s32
  ensures it >= 0

/// Appending is associative.
law append_associative[T](a, b, c: List[T])
  holds (a + b) + c == a + (b + c)
  by {
    match a {
      [] => simplify,
      [head, ..rest] => {
        append_associative(rest, b, c)
        simplify
      },
    }
  }

law agrees[T: Eq + Hash](a, b: T)
  requires a == b
  holds a.hash() == b.hash()

law push_grows(xs: List[s64], x: s64)
  holds {
    mut ys := xs
    mut ys.push(x)
    len(ys) == len(xs) + 1
  }
  by simplify by push_length

law steps(a, b: s64, xs: List[s64])
  requires a > 0
  holds a * b >= b || b < 0
  by {
    simplify once by mul_commutes, mul_monotone
    unfold double, shapes.area
    witness a + 1
    assume b >= 0
    lemma positive: a * b >= 0 by nonlinear
    calc {
      a * b
      == b * a by mul_commutes(a, b)
      >= b by { arithmetic }
    }
    if b > 0 { bits } else { compute }
    positive
    assume
  }
