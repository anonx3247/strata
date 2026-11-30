from lab use Lab, limit, twice, title

fn main(lab: Lab) {
  print(f"{lab.name()}: {title()} {limit()} {twice()}")
  for i in 0..1000 {
    c := lab.counter_new() ?? return
    _ := lab.counter_add(c, 2)
    if i == 999 {
      print(lab.counter_add(c, 40))
    }
  }
  print(f"live {lab.live()}")
}
