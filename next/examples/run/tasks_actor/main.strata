//! std's actor (SPEC.md 9.6): a counter served by one task, asked for its count with a `Reply`; the server ends when its handle is closed and gives back its final state.

use std.io.Console
use std.actor.actor

type Request =
  | Add(Int)
  | Get(Reply[Int])

fn main(cap console: Console) {
  scope {
    (counter, server) := actor(
      initial: 0,
      update: (count: Int, request: Request) -> match request {
        Add(amount) => count + amount,
        Get(reply) => {
          reply.send(count)
          count
        },
      },
    )
    final := spawn server.run()
    for amount in 1..5 {
      counter.send(Add(amount)) except break
    }
    console.print(f"the count so far: {counter.ask(Get) or -1}")
    counter.send(Add(100)) except {}
    counter.close()
    console.print(f"the server ends with {await final}")
  }
}
