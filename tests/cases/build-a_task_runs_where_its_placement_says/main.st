use c

fn main() {
  me := c.this_thread()
  n := carriers()
  print(f"carriers: {n >= 1}")
  (here, here_inner) := c.threads(Here)
  print(f"Here: on the spawner's thread {here == me}, its own Here spawn too {here_inner == me}")
  (own, own_inner) := c.threads(OwnThread)
  print(f"OwnThread: a new thread {own != me}, its Here spawn elsewhere {own_inner != own}")
  (zero, _) := c.threads(Carrier(0))
  print(f"Carrier(0): the program's thread {zero == me}")
  (wrapped, _) := c.threads(Carrier(n.wrap_u32()))
  print(f"Carrier(carriers()): carrier 0 {wrapped == me}")
  (answers, served) := c.own_thread()
  first := match get(answers, 0) {
    Some(a) => a.0,
    None => me,
  }
  print(f"served {served} on one thread: {answers.all(a -> a.0 == first) && first != me}")
  print(f"its count: {answers.map(a -> a.1)}")
}
