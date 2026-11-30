type Counter = { n: Int }

fn read(c: Shared[Counter]) -> Int {
  c.snapshot().n
}

fn stable(c: Shared[Counter]) -> Int
  ensures it == 0 {
  a := c.snapshot().n
  b := c.snapshot().n
  a - b
}

fn bump(mut c: Shared[Counter]) {
  mut c.mutate(mut x -> {
    x.n += 1
  })
}

fn changed(mut c: Shared[Counter]) -> Int
  ensures it == 0 {
  a := c.snapshot().n
  bump(mut c)
  b := c.snapshot().n
  a - b
}

fn after_put(mut c: Shared[Counter]) -> Int
  ensures it == 1 {
  a := c.snapshot().n
  mut c.mutate(mut x -> {
    x.n = a + 1
  })
  c.snapshot().n - a
}

type Positive = { n: Int where it > 0 }

fn stays_positive(mut c: Shared[Positive]) {
  mut c.mutate(mut x -> {
    x.n -= 1
  })
}

fn snapshot_positive(c: Shared[Positive]) -> Int
  ensures it > 0 {
  c.snapshot().n
}

fn main() {
  mut c := shared(Counter { n: 1 })
  print(stable(c))
  bump(mut c)
  print(read(c))
}
