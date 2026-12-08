//! Scopes, tasks, channels, `select`, `race`, arenas and frozen values.

type Request =
  | Add(Int)
  | Get(Reply[Int])

fn sum(_numbers: List[Int]) -> Int {
  _numbers.fold(start: 0, combine: (total, number) -> total + number)
}

fn both(left, right: List[Int]) -> Int {
  scope {
    first: Task[Int] = spawn sum(left)
    second: Task[Int] = spawn sum(right)
    await first + await second
  }
}

fn all(parts: List[List[Int]]) -> List[Int] {
  scope {
    tasks: List[Task[Int]] = [(spawn sum(part)) for part in parts]
    await tasks
  }
}

fn pair(left, right: List[Int]) -> (Int, Int) {
  scope {
    first: Task[Int] = spawn(stack: stack_size_from_mebibytes(1), on: Here) sum(left)
    second: Task[Int] = spawn(on: Carrier(1)) sum(right)
    await (first, second)
  }
}

fn guarded(numbers: List[Int]) -> Int {
  scope {
    task: Task[Result[Int, Panic]] = supervised spawn sum(numbers)
    match await task {
      Ok(total) => total,
      Err(failure) => failure.message.byte_len().to_int(),
    }
  }
}

fn early(numbers: List[Int]) -> Int {
  scope {
    task: Task[Option[Int]] = spawn Some(
      {
        if numbers.len() == 0 {
          return Some(0)
        }
        first := numbers.first()?
        first + 1
      },
    )
    (await task) or 0
  }
}

fn produce(urls: List[String]) -> Int {
  (tx, rx) := channel()
  scope {
    for url in urls {
      spawn {
        tx.send(url.byte_len().to_int()) except return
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

fn choose(
  jobs: Receiver[Int],
  results: Sender[Int],
  timeout: Deadline,
  last: Int,
) -> Int {
  select {
    jobs.recv() as job => job or 0,
    results.send(last) as sent => {
      sent except { return 0 }
      last
    },
    timeout => -1,
  }
}

fn fastest(primary, mirror: List[Int], timeout: Deadline) -> Int {
  race {
    sum(primary) as total => total,
    supervised sum(mirror) as attempt => attempt except 0,
    timeout => -1,
  }
}

fn in_arena(requests: List[List[Int]]) -> Int {
  mut served := 0
  for request in requests {
    if request.len() > 0 {
      served += arena (request) {
        sum(request)
      }
    }
  }
  served
}

fn shared_routes(routes: List[String], connections: List[Int]) -> Int {
  frozen (routes) {
    scope {
      tasks: List[Task[Int]] = [(spawn connection
        + routes.len().to_int()) for connection in connections]
      sum(await tasks)
    }
  }
}

contract Ledger: Capability {
  fn add(mut self, _amount: Int)
}

contract Sky: Capability {
  fn height(self) -> Int
}

/// A capability that changes state of its own goes to one task of a scope; one that changes none goes to several.
fn lends(cap ledger: Ledger, cap sky: Sky) -> Int {
  total: Int = scope {
    spawn mut ledger.add(1)
    first: Task[Int] = spawn sky.height()
    second: Task[Int] = spawn sky.height()
    await first + await second
  }
  mut ledger.add(total)
  sky.height()
}
