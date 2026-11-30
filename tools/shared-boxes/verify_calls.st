type Counter = { n: Int }

type Pos = Counter where it.n > 0

fn read(c: Shared[Counter]) -> Int {
  c.snapshot().n
}

fn bump(mut c: Shared[Counter]) {
  mut c.mutate(mut x -> {
    x.n += 1
  })
}

fn reads_twice(mut c: Shared[Counter]) -> Int
  ensures it == 0 {
  a := read(c)
  bump(mut c)
  read(c) - a
}

fn reads_same(c: Shared[Counter]) -> Int
  ensures it == 0 {
  read(c) - read(c)
}

fn sneaky(c: Shared[Counter]) {
  mut d := c
  bump(mut d)
}

fn through_copy(c: Shared[Counter]) -> Int
  ensures it == 0 {
  a := read(c)
  sneaky(c)
  read(c) - a
}

fn zero(mut c: Shared[Pos]) {
  mut c.mutate(mut x -> {
    x.n = 0
  })
}

fn pos_read(c: Shared[Pos]) -> Int
  ensures it > 0 {
  c.snapshot().n
}

fn main() {
  mut c := shared(Counter { n: 1 })
  bump(mut c)
  print(read(c))
}
