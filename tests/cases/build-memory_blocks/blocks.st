/// Requests served each in an arena: `continue`, `break`, outer `mut`
/// variables assigned and changed in place inside.
fn served(xs: List[String]) -> (Int, List[String], String) {
  mut count := 0
  mut names: List[String] = []
  mut last := ""
  for x in xs {
    arena {
      if x == "skip" {
        continue
      }
      if x == "stop" {
        break
      }
      count += 1
      mut names.push(x + "!")
      last = repeat(x, 3)
    }
  }
  (count, names, last)
}

/// A `return` from inside an arena: its value copied out.
fn found(xs: List[String]) -> String {
  for x in xs {
    arena {
      y := x + x
      if starts_with(x, "b") {
        return y
      }
    }
  }
  ""
}

type Reply = { status: Int, body: String, tags: List[String] }

fn answer(tags: List[String], i: Int) -> Reply {
  Reply { status: 200, body: f"r{i}", tags }
}

/// Arenas that await a task, hold values made outside (`tags`) in values
/// made inside, and nest.
fn awaited(tags: List[String], n: Int) -> Int {
  mut done := 0
  for i in 0..n {
    r := arena {
      reply := scope {
        h := spawn answer(tags, i)
        await h
      }
      kept := [reply, Reply { ..reply, body: "" }]
      inner := arena {
        [t + "?" for t in tags]
      }
      Reply { ..reply, tags: inner + kept[1].tags }
    }
    done += r.status + byte_len(r.body) + len(r.tags)
  }
  done
}

/// Settings every task reads.
type Site = { name: String, pages: Dict[String, String], tags: List[String] }

fn site(n: Int) -> Site {
  mut pages: Dict[String, String] = Dict {}
  for i in 0..n {
    mut pages.insert(f"p{i}", repeat("ab", i))
  }
  Site { name: "site", pages, tags: [f"t{i}" for i in 0..n] }
}

fn bytes_of(s: Site, prefix: String) -> Int {
  mut total := 0
  for (k, v) in s.pages {
    if starts_with(k, prefix) {
      total += byte_len(v)
    }
  }
  total
}

/// Tasks reading one frozen site; the block's value and an outer variable
/// it assigns copied out of the snapshot.
fn frozen_reads(s: Site) -> (Int, List[String], String) {
  mut first := ""
  total := frozen s as fs {
    t := scope {
      hs := [spawn bytes_of(fs, f"p{k}") for k in 0..4]
      mut sum := 0
      for h in hs {
        sum += await h
      }
      sum
    }
    first = fs.tags[0]
    (t, fs.tags[0..3])
  }
  (total.0, total.1, first)
}

/// A value reached twice is frozen once: the pair's two parts are one.
fn frozen_shared(xs: List[String]) -> Int {
  pair := (xs, xs)
  frozen pair as p {
    scope {
      h := spawn len(p.0) + len(p.1)
      await h
    }
  }
}

/// A `break` and a `return` out of a frozen block.
fn frozen_exits(s: Site) -> String {
  for i in 0..3 {
    frozen s as fs {
      if i == 1 {
        return fs.name + "!"
      }
    }
  }
  ""
}

/// Tasks capturing a value from outside their scope (shared by the scope
/// under STRATA_SHARE_CAPTURES=on).
fn fanned(s: Site) -> Int {
  scope {
    hs := [spawn bytes_of(s, f"p{k}") for k in 0..8]
    mut sum := 0
    for h in hs {
      sum += await h
    }
    sum
  }
}

fn main() {
  print(served(["a", "skip", "b", "stop", "c"]))
  print(found(["a", "bc", "d"]))
  print(awaited(["x", "y"], 50))
  s := site(40)
  print(frozen_reads(s))
  print(frozen_shared(["a", "b", "c"]))
  print(frozen_exits(s))
  print(fanned(s))
  print(fanned(site(60)))
  print(bytes_of(s, "p1"))
}
