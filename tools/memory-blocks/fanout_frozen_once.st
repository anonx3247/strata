/// A large value many tasks read: pages and tags.
type Site = { name: String, pages: Dict[String, String], tags: List[String] }

fn site(n: Int) -> Site {
  mut pages: Dict[String, String] = Dict {}
  for i in 0..n {
    mut pages.insert(f"p{i}", repeat(f"<p>page {i} text</p>", 100))
  }
  Site { name: "site", pages, tags: [f"tag{i}" for i in 0..n] }
}

/// A small read of the site: one page's size and a tag test.
fn work(s: Site, k: Int) -> Int {
  page := get(s.pages, f"p{k}") ?? ""
  byte_len(page) + len(s.tags.filter(t -> ends_with(t, f"{k % 10}")))
}

/// `tasks` tasks reading `s`, each capturing it.
fn fan(s: Site, tasks: Int) -> Int {
  scope {
    hs := [spawn work(s, k) for k in 0..tasks]
    mut sum := 0
    for h in hs {
      sum += await h
    }
    sum
  }
}

fn main() {
  s := site(2000)
  mut total := 0
  total += frozen s as fs {
    mut t := 0
    for _ in 0..20 {
      t += fan(fs, 64)
    }
    t
  }
  print(total)
}
