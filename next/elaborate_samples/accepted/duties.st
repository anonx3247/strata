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
  _text.byte_len()
}

fn answered(reply: Reply[Int]) {
  reply.send(1)
}

fn each_gets_a_copy(urls: List[String]) -> Int {
  (tx, rx) := channel()
  scope {
    for url in urls {
      spawn {
        tx.send(url.byte_len()) except return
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
  _buffer.held().len()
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
