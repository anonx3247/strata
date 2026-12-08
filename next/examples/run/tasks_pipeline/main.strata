//! A pipeline of three tasks over two channels, each ended by the close of its sender (SPEC.md 9.3): words go in, their lengths come out, and the last stage adds them up.

use std.io.Console

fn produce(words: List[String], out: Sender[String]) {
  for word in words {
    out.send(word) except return
  }
}

fn measure(texts: Receiver[String], out: Sender[(String, Int)]) {
  for text in texts {
    out.send((text, text.byte_len().to_int())) except return
  }
}

fn main(cap console: Console) {
  words := ["a", "pipeline", "of", "three", "tasks"]
  total: Int = scope {
    (word_tx, word_rx) := channel()
    (size_tx, size_rx) := channel(capacity: 2)
    spawn produce(words, out: word_tx)
    spawn measure(texts: word_rx, out: size_tx)
    mut sum := 0
    for pair in size_rx {
      console.print(f"{pair.0}: {pair.1}")
      sum += pair.1
    }
    sum
  }
  console.print(f"total {total}")
}
