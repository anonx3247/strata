use std.io.{Console}

use std.process.{Process}

use std.time.{Clock}

fn waits(gate: Receiver[Int]) -> Int {
  gate.recv() or 0
}

fn nothing() -> Int {
  0
}

fn echo(pings: Receiver[Int], pongs: Sender[Int]) {
  for ping in pings {
    pongs.send(ping) except return
  }
}

fn text_echo(pings: Receiver[String], pongs: Sender[String]) {
  for ping in pings {
    pongs.send(ping) except return
  }
}

fn main(cap console: Console, cap process: Process, cap clock: Clock) {
  what := process.arguments()[0]
  count := 100000
  if what == "parked" {
    scope {
      (gate_tx, gate_rx) := channel()
      start := clock.now()
      for _ in 0..count {
        spawn(on: Here) waits(gate: gate_rx)
      }
      spawned := clock.now()
      _ := spawn(on: Here) nothing()
      console.print(f"{count} tasks spawned here in {(spawned - start) / 1000000} ms")
      gate_tx.close()
    }
  }
  if what == "spawn" {
    start := clock.now()
    mut total := 0
    for _ in 0..count {
      total += scope {
        task := spawn(on: Here) nothing()
        await task
      }
    }
    console.print(f"spawn, await and end here: {(clock.now() - start) / 100000} ns each ({total})")
  }
  if what == "here" || what == "anywhere" {
    scope {
      (ping_tx, ping_rx) := channel()
      (pong_tx, pong_rx) := channel()
      if what == "here" {
        spawn(on: Here) echo(pings: ping_rx, pongs: pong_tx)
      } else {
        spawn echo(pings: ping_rx, pongs: pong_tx)
      }
      start := clock.now()
      for round in 0..count {
        ping_tx.send(round) except break
        _ := pong_rx.recv()
      }
      console.print(f"round trip {what}: {(clock.now() - start) / 100000} ns")
      ping_tx.close()
    }
  }
  if what == "text" {
    scope {
      (ping_tx, ping_rx) := channel()
      (pong_tx, pong_rx) := channel()
      spawn(on: Here) text_echo(pings: ping_rx, pongs: pong_tx)
      mut text := "a text of some forty bytes, held in a block"
      text = text + "!"
      start := clock.now()
      for _ in 0..count {
        ping_tx.send(text) except break
        _ := pong_rx.recv()
      }
      console.print(f"round trip here of a 44-byte text, copied each way: {(clock.now() - start) / 100000} ns")
      ping_tx.close()
    }
  }
}
