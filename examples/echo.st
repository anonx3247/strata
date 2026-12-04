// An echo server and its client, over TCP on this machine.
// `strata run --file examples/echo.strata` starts the server on a free port, sends it lines, and shows a read that loses a race to a timer; `test` checks the echo on a mock connection, and on a real one.

from std.net use Net, Stream, Listener, TcpStream, NetError, Port

from std.time use SystemClock, Clock, ms

/// A connection that reads from `input` and keeps what is written.
mock Wire = { input: List[String], written: String = "" }

fn main(net: Net, clock: SystemClock) -> Result[(), NetError] {
  (served, answers) := round_trip(net, ["hello", "wörld"])!
  print(f"served {served} lines: {answers}")
  print(quiet(net, clock)!)
  print(net.connect("127.0.0.1", 1))
  Ok(())
}

/// The server answers the first connection; the client sends two lines.
fn round_trip(
  net: Net,
  lines: List[String],
) -> Result[(Natural, List[String]), NetError] {
  listener := net.listen("127.0.0.1", 0)!
  port := listener.port() except e {
    listener.close()
    return Err(e)
  }
  (served, answers) := scope {
    server := spawn serve_one(listener)
    client := spawn ask(net, port, lines)
    (await server, await client)
  }
  listener.close()
  match (served, answers) {
    (Ok(n), Ok(xs)) => Ok((n, xs)),
    (Err(e), _) => Err(e),
    (_, Err(e)) => Err(e),
  }
}

/// Answers one connection, then closes it.
fn serve_one(listener: Listener) -> Result[Natural, NetError] {
  mut conn := listener.accept()!
  n := echo_lines(mut conn)
  mut conn.close()
  n
}

/// Sends each line back with `echo: ` in front, until the other end
/// finishes. Returns how many lines it answered.
fn echo_lines(mut conn: Stream) -> Result[Natural, NetError] {
  mut n := 0
  loop {
    match (mut conn.read_line(4096))! {
      Some(line) => {
        (mut conn.write(f"echo: {line}\n"))!
        n += 1
      },
      None => {
        break
      },
    }
  }
  Ok(n)
}

/// Connects, sends `lines`, says it is done, and reads every answer.
fn ask(
  net: Net,
  port: Port,
  lines: List[String],
) -> Result[List[String], NetError] {
  mut conn := net.connect("127.0.0.1", port)!
  for l in lines {
    (mut conn.write(l + "\n"))!
  }
  (mut conn.finish())!
  mut got: List[String] = []
  loop {
    match (mut conn.read_line(4096))! {
      Some(l) => mut got.push(l),
      None => {
        break
      },
    }
  }
  mut conn.close()
  Ok(got)
}

/// `quiet_read` on a listener of its own.
fn quiet(net: Net, clock: SystemClock) -> Result[String, NetError] {
  listener := net.listen("127.0.0.1", 0)!
  r := match listener.port() {
    Ok(port) => quiet_read(net, clock, port),
    Err(e) => Err(e),
  }
  listener.close()
  r
}

/// Waits `wait` for a line nobody sends: the timer wins the race, and the
/// read is cancelled without having taken anything.
fn quiet_read(
  net: Net,
  clock: SystemClock,
  port: Port,
) -> Result[String, NetError] {
  mut conn := net.connect("127.0.0.1", port)!
  r := race {
    next_line(conn) as line => f"read {line}",
    clock.sleep(ms(50)) => "timed out",
  }
  mut conn.close()
  Ok(r)
}

/// A line from `conn`, for a task (a task's arguments are its own copies).
fn next_line(conn: TcpStream) -> Result[Option[String], NetError] {
  mut c := conn
  mut c.read_line(4096)
}

impl Stream for Wire {
  fn read_line(mut self, limit: Natural) -> Result[Option[String], NetError] {
    if len(self.input) == 0 {
      return Ok(None)
    }
    first := self.input[0]
    self.input = drop(self.input, 1)
    Ok(Some(first))
  }

  fn write(mut self, text: String) -> Result[(), NetError] {
    self.written += text
    Ok(())
  }
}

test "each line comes back" {
  mut w := Wire { input: ["a", "b c"] }
  assert echo_lines(mut w) == Ok(2)
  assert w.written == "echo: a\necho: b c\n"
}

test "over a real connection" (net: Net) {
  assert round_trip(net, ["x"]) == Ok((1, ["echo: x"]))
}

test "a quiet connection times out" (net: Net, clock: SystemClock) {
  assert quiet(net, clock) == Ok("timed out")
}
