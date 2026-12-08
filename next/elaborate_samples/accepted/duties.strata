//! The duty to close (SPEC.md 9.3) and `Owned` values (10.7): what each path does with them.

type Pool = { senders: List[Sender[Int]], name: String }

fn closed_here() -> Int {
  (tx, rx) := channel()
  tx.close()
  rx.recv() or 0
}

fn returned() -> Sender[Int] {
  (tx, rx) := channel()
  _ := rx.recv()
  tx
}

fn given_to_a_task() -> Int {
  (tx, rx) := channel()
  scope {
    spawn {
      tx.send(1) except return
    }
    rx.recv() or 0
  }
}

fn closed_on_both_paths(flag: Bool) -> Int {
  (tx, rx) := channel()
  if flag {
    tx.close()
  } else {
    _ := tx.send(1)
    tx.close()
  }
  rx.recv() or 0
}

fn borrowed(results: Sender[Int]) {
  _ := results.send(1)
}

fn early_exit(text: String) -> Result[Int, String] {
  (tx, rx) := channel()
  size := measured(text)!
  _ := tx.send(size)
  tx.close()
  rx.recv() or Ok(0)
}

fn measured(_text: String) -> Result[Int, String] {
  _text.byte_len().to_int()
}

fn answered(reply: Reply[Int]) {
  reply.send(1)
}

fn each_gets_a_copy(urls: List[String]) -> Int {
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

fn checksum(_buffer: Owned[List[Int]]) -> Int {
  _buffer.held().len().to_int()
}

fn handed_on(
  buffer: Owned[List[Int]],
  results: Sender[Owned[List[Int]]],
) -> Int {
  total := checksum(buffer)
  _ := results.send(move buffer)
  total
}

fn kept() -> Int {
  buffer := owned([1, 2, 3])
  other: Owned[List[Int]] = move buffer
  checksum(other)
}

/// A sender made outside a scope and captured by its one task: the capture is the block's last use, so the task has it.
fn given_to_one_task() -> Int {
  (tx, rx) := channel()
  scope {
    spawn {
      _ := tx.send(1)
    }
  }
  rx.recv() or 0
}

/// Each capture is a copy; the block closes its own after them.
fn copied_to_two_tasks() -> Int {
  (tx, rx) := channel()
  scope {
    spawn {
      _ := tx.send(1)
    }
    spawn {
      _ := tx.send(2)
    }
    tx.close()
  }
  (rx.recv() or 0) + (rx.recv() or 0)
}
