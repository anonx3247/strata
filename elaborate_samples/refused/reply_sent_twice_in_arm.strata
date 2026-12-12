// expect: already gave its answer: a `Reply`'s `send` takes it
type Request =
  | Get(Reply[Int])

fn serve(request: Request) {
  match request {
    Get(reply) => {
      reply.send(1)
      reply.send(2)
    },
  }
}
