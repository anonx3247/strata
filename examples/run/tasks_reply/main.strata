//! An actor by hand (SPEC.md 9.3, 9.6): one task owns a count and serves requests from a channel; a request that needs an answer carries a `Reply`, and a `Reply` dropped unanswered gives its asker `None`.

use std.io.Console

type Request =
  | Add(Int)
  | Get(Reply[Int])
  | Ignore(Reply[Int])

fn serve(requests: Receiver[Request]) -> Int {
  mut count := 0
  for request in requests {
    match request {
      Add(amount) => {
        count += amount
      },
      Get(reply) => reply.send(count),
      Ignore(_) => {},
    }
  }
  count
}

fn main(cap console: Console) {
  scope {
    (request_tx, request_rx) := channel()
    server: Task[Int] = spawn serve(requests: request_rx)
    for amount in 1..5 {
      request_tx.send(Add(amount)) except break
    }
    (reply, answer) := reply_channel()
    request_tx.send(Get(reply)) except {}
    console.print(f"the count so far: {answer.recv() or -1}")
    (ignored, nothing) := reply_channel()
    request_tx.send(Ignore(ignored)) except {}
    console.print(f"a reply dropped unanswered: {nothing.recv() or -1}")
    request_tx.close()
    console.print(f"the server ends with {await server}")
  }
}
