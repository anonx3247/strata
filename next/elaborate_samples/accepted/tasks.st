//! Scopes, tasks, channels, `select`, `race`, arenas and frozen values.

type Request =
  | Add(Int)
  | Get(Reply[Int])

fn sum(_numbers: List[Int]) -> Int {
  _numbers.fold(0, (total, number) -> total + number)
}

fn both(left: List[Int], right: List[Int]) -> Int {
  scope {
    first := spawn sum(left)
    second := spawn sum(right)
    await first + await second
  }
}

fn all(parts: List[List[Int]]) -> List[Int] {
  scope {
    tasks := parts.map(part -> spawn sum(part))
    await tasks
  }
}

fn pair(left: List[Int], right: List[Int]) -> (Int, Int) {
  scope {
    first := spawn(stack: mebibytes(1), on: Here) sum(left)
    second := spawn(on: Carrier(1)) sum(right)
    await (first, second)
  }
}

fn guarded(numbers: List[Int]) -> Int {
  scope {
    task := supervised spawn sum(numbers)
    match await task {
      Ok(total) => total,
      Err(failure) => byte_len(failure.message),
    }
  }
}

fn early(numbers: List[Int]) -> Int {
  scope {
    task := spawn {
      if len(numbers) == 0 {
        return Some(0)
      }
      first := numbers.first()?
      first + 1
    }
    (await task) or 0
  }
}

fn produce(urls: List[String]) -> Int {
  (tx, rx) := channel()
  scope {
    for url in urls {
      spawn {
        tx.send(byte_len(url)) except return
      }
    }
    tx.close()
    mut total := 0
    for size in rx {
      total += size
    }
    total
  }
}

fn serve(requests: Receiver[Request]) -> Int {
  mut count := 0
  for request in requests {
    match request {
      Add(amount) => {
        count += amount
      },
      Get(reply) => reply.send(count),
    }
  }
  count
}

fn choose(jobs: Receiver[Int], results: Sender[Int], timeout: Deadline, last: Int) -> Int {
  select {
    jobs.recv() as job => job or 0,
    results.send(last) as sent => {
      sent except { return 0 }
      last
    },
    timeout => -1,
  }
}

fn fastest(primary: List[Int], mirror: List[Int], timeout: Deadline) -> Int {
  race {
    sum(primary) as total => total,
    supervised sum(mirror) as attempt => attempt except 0,
    timeout => -1,
  }
}

fn in_arena(requests: List[List[Int]]) -> Int {
  mut served := 0
  for request in requests {
    arena {
      if len(request) == 0 {
        continue
      }
      served += sum(request)
    }
  }
  served
}

fn shared_routes(routes: List[String], connections: List[Int]) -> Int {
  frozen routes as shared {
    scope {
      tasks := connections.map(connection -> spawn connection + len(shared))
      sum(await tasks)
    }
  }
}

trait Ledger: Capability {
  fn add(mut self, _amount: Int)
}

trait Sky: Capability {
  fn height(self) -> Int
}

/// A capability that changes state of its own goes to one task of a scope; one that changes none goes to several.
fn lends(cap ledger: Ledger, cap sky: Sky) -> Int {
  total := scope {
    spawn ledger.add(1)
    first := spawn sky.height()
    second := spawn sky.height()
    await first + await second
  }
  ledger.add(total)
  sky.height()
}
