from std.actor use actor

/// The thread this runs on.
extern c fn thread_number() -> I64

/// Counts the calls made on this thread.
extern c fn count_call() -> I64

/// Sleeps.
extern c fn wait_ms(ms: I64)
  blocking

/// The thread this runs on.
pub fn this_thread() -> I64 {
  thread_number()
}

/// The thread a task placed by `place` runs on, and the one of a task it
/// spawns `Here`.
pub fn threads(place: Placement) -> (I64, I64) {
  scope {
    t := spawn(on: place) {
      inner := scope {
        await spawn(on: Here) thread_number()
      }
      (thread_number(), inner)
    }
    await t
  }
}

/// A library's requests, served on a thread of its own.
pub type Request =
  | Call(Reply[(I64, I64)])

fn served(calls: Int, request: Request) -> Int {
  match request {
    Call(reply) => {
      wait_ms(2.to_i64())
      reply.send((thread_number(), count_call())) except { () }
      calls + 1
    },
  }
}

/// Three calls to an actor spawned on its own thread: each on that thread,
/// which keeps the library's count.
pub fn own_thread() -> (List[(I64, I64)], Int) {
  scope {
    (library, server) := actor(0, served)
    last := spawn(on: OwnThread) server.run()
    mut answers := []
    for _ in 0..3 {
      match library.ask((reply: Reply[(I64, I64)]) -> Call(reply)) {
        Some(a) => mut answers.push(a),
        None => (),
      }
    }
    library.close()
    (answers, await last)
  }
}
