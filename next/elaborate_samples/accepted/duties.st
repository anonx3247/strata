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

fn early_exit(text: String) -> Int ! String {
  (tx, rx) := channel()
  size := measured(text)!
  _ := tx.send(size)
  tx.close()
  rx.recv() or 0
}

fn measured(_text: String) -> Int ! String {
  byte_len(_text)
}

fn answered(reply: Reply[Int]) {
  reply.send(1)
}

fn each_gets_a_copy(urls: List[String]) -> Int {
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

fn checksum(_buffer: Owned[List[Int]]) -> Int {
  len(_buffer.held())
}

fn handed_on(buffer: Owned[List[Int]], results: Sender[Owned[List[Int]]]) -> Int {
  total := checksum(buffer)
  _ := results.send(move buffer)
  total
}

fn kept() -> Int {
  buffer := owned([1, 2, 3])
  other := move buffer
  checksum(other)
}
