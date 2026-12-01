// expect: a message can't hold a `Sender`
fn f(outer: Sender[Sender[Int]], inner: Sender[Int]) {
  _ := outer.send(inner)
}
