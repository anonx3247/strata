// expect: already gave its answer: a `Reply`'s `send` takes it
fn f() -> Int {
  (reply, answer) := reply_channel()
  reply.send(1)
  reply.send(2)
  answer.recv() or 0
}
