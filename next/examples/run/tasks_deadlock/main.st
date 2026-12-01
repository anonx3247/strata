//! A deadlock is a panic (SPEC.md 9.7): two tasks each wait for the other's value, and the program says what each waits on.

use std.io.{Console}

fn echo(requests: Receiver[Int], answers: Sender[Int]) {
  for request in requests {
    answers.send(request) except return
  }
}

fn main(cap console: Console) {
  console.print("before the deadlock")
  scope {
    (request_tx, request_rx) := channel()
    (answer_tx, answer_rx) := channel()
    spawn echo(requests: request_rx, answers: answer_tx)
    // the answer is awaited before the request is sent
    answer := answer_rx.recv() or 0
    request_tx.send(answer) except {}
    request_tx.close()
  }
  console.print("never printed")
}
