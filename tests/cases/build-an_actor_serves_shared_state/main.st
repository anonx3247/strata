from std.actor use actor

/// A counter's requests: one changes it, one asks for it.
type Request =
  | Add(Int)
  | Get(Reply[Int])

fn counted(count: Int, request: Request) -> Int {
  match request {
    Add(n) => count + n,
    Get(reply) => {
      reply.send(count) except { () }
      count
    },
  }
}

fn work(n: Int) -> Int {
  n * n
}

/// SPEC.md section 9.6's counter.
fn counter() -> (Option[Int], Int) {
  scope {
    (counter, server) := actor(0, counted)
    last := spawn server.run()
    counter.send(Add(3)) except { () }
    total := counter.ask((reply: Reply[Int]) -> Get(reply))
    counter.close()
    (total, await last)
  }
}

/// build-channels' `pool`, its total an actor's state: three workers add
/// the squares they take from a channel.
fn pool() -> Int {
  (tx, rx) := channel(4)
  scope {
    (total, server) := actor(0, counted)
    last := spawn server.run()
    spawn {
      for n in 1..=10 {
        tx.send(n) except break
      }
    }
    for _ in 0..3 {
      spawn {
        for n in rx {
          total.send(Add(work(n))) except break
        }
      }
    }
    tx.close()
    total.close()
    await last
  }
}

fn main() {
  (asked, last) := counter()
  print(f"asked {asked or -1}, final {last}")
  print(f"total {pool()}")
}
