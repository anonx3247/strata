// expect: already gave its answer: a `Reply`'s `send` takes it
fn answer(reply: Reply[Int]) {
  reply.send(1)
  reply.send(2)
}
