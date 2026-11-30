from std.process use Process

// The cost of a `Shared` box against plain values: `strata build cost.strata
// --release --no-verify`, then `./cost KIND N`.

type Doc = { title: String, lines: List[String], edits: Int }

type Account = { name: String, tags: List[String], age: Int }

fn doc() -> Doc {
  Doc { title: "notes", lines: [], edits: 0 }
}

/// Plain value: change a field and push a line, `n` times.
fn plain_write(n: Int) -> Int {
  mut d := doc()
  for i in 0..n {
    d.edits += 1
    mut d.lines.push("x")
  }
  d.edits + len(d.lines)
}

/// The same through a box.
fn box_write(n: Int) -> Int {
  mut s := shared(doc())
  for i in 0..n {
    mut s.mutate(mut d -> {
      d.edits += 1
      mut d.lines.push("x")
    })
  }
  d := s.snapshot()
  d.edits + len(d.lines)
}

/// The same through a box with a second handle (another pane).
fn box_write_shared(n: Int) -> Int {
  mut s := shared(doc())
  other := s
  for i in 0..n {
    mut s.mutate(mut d -> {
      d.edits += 1
      mut d.lines.push("x")
    })
  }
  d := other.snapshot()
  d.edits + len(d.lines)
}

/// Reading a field, `n` times.
fn plain_read(n: Int) -> Int {
  d := Doc { ..doc(), edits: 3 }
  mut total := 0
  for i in 0..n {
    total += d.edits
  }
  total
}

fn box_read(n: Int) -> Int {
  s := shared(Doc { ..doc(), edits: 3 })
  mut total := 0
  for i in 0..n {
    total += s.snapshot().edits
  }
  total
}

/// A snapshot kept across each write: the write copies the document.
fn box_write_kept(n: Int) -> Int {
  mut s := shared(doc())
  mut kept := s.snapshot()
  for i in 0..n {
    kept = s.snapshot()
    mut s.mutate(mut d -> {
      d.edits += 1
      mut d.lines.push("x")
    })
  }
  kept.edits + s.snapshot().edits
}

fn accounts() -> List[Account] {
  mut xs := []
  for i in 0..100 {
    mut xs.push(Account { name: "a", tags: [], age: 0 })
  }
  xs
}

fn tag(mut a: Account) {
  a.age += 1
  mut a.tags.push("t")
}

/// Lending one element of a list to a function that changes it.
fn lend(n: Int) -> Int {
  mut xs := accounts()
  for i in 0..n {
    tag(mut xs[i % 100])
  }
  xs[0].age + len(xs[0].tags)
}

/// The same written in place.
fn in_place(n: Int) -> Int {
  mut xs := accounts()
  for i in 0..n {
    k := i % 100
    xs[k].age += 1
    xs[k].tags = xs[k].tags + ["t"]
  }
  xs[0].age + len(xs[0].tags)
}

fn main(process: Process) -> Int {
  args := process.args()
  kind := get(args, 0) ?? "plain_write"
  n := parse_int(get(args, 1) ?? "1000") ?? 1000
  r := match kind {
    "plain_write" => plain_write(n),
    "box_write" => box_write(n),
    "box_write_shared" => box_write_shared(n),
    "plain_read" => plain_read(n),
    "box_read" => box_read(n),
    "box_write_kept" => box_write_kept(n),
    "lend" => lend(n),
    "in_place" => in_place(n),
    _ => 0,
  }
  print(r)
  0
}
