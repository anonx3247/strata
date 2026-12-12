// expect: already gave its answer: a `Reply`'s `send` takes it
fn answer(replies: []Reply[Int]) {
  answer_twice := (reply: Reply[Int]) -> {
    reply.send(1)
    reply.send(2)
  }
  for reply in replies {
    answer_twice(reply)
  }
}
