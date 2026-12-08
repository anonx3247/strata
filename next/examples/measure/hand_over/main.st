use std.io.{Console}

use std.time.{Clock}

fn buffer(bytes: Int) -> String {
  mut text := "0123456789abcdef"
  while text.byte_len().to_int() < bytes {
    text = text + text
  }
  text
}

fn copied(inbox: Receiver[String], outbox: Sender[Int]) {
  for text in inbox {
    outbox.send(text.byte_len().to_int()) except return
  }
}

fn owned_taken(inbox: Receiver[Owned[String]], outbox: Sender[Int]) {
  for text in inbox {
    outbox.send(text.held().byte_len().to_int()) except return
  }
}

fn measured(text: String) -> Int {
  text.byte_len().to_int()
}

fn main(cap console: Console, cap clock: Clock) {
  rounds := 200
  for size in [4096, 1048576, 16777216] {
    scope {
      (text_tx, text_rx) := channel()
      (size_tx, size_rx) := channel()
      spawn copied(inbox: text_rx, outbox: size_tx)
      text := buffer(bytes: size)
      start := clock.now()
      mut seen := 0
      for _ in 0..rounds {
        text_tx.send(text) except break
        seen += size_rx.recv() or 0
      }
      console.print(f"{size} bytes as a copy: {(clock.now() - start) / 200} ns a hand-over ({seen / rounds})")
      text_tx.close()
    }
    scope {
      (text_tx, text_rx) := channel()
      (size_tx, size_rx) := channel()
      spawn owned_taken(inbox: text_rx, outbox: size_tx)
      mut spent: s64 = 0
      mut seen := 0
      for round in 0..rounds {
        one := owned(buffer(bytes: size + round - round))
        start := clock.now()
        text_tx.send(move one) except break
        seen += size_rx.recv() or 0
        spent += clock.now() - start
      }
      console.print(f"{size} bytes as `Owned`, moved: {spent / 200} ns a hand-over ({seen / rounds})")
      text_tx.close()
    }
    text := buffer(bytes: size)
    start := clock.now()
    seen := frozen text as shared {
      mut total := 0
      for _ in 0..rounds {
        total += scope {
          reader := spawn measured(text: shared)
          await reader
        }
      }
      total
    }
    console.print(f"{size} bytes frozen once, then read by a task: {(clock.now() - start) / 200} ns a hand-over, the freeze and a spawn each included ({seen / rounds})")
  }
}
