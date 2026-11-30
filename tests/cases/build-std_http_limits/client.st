from std.net use Net, TcpStream
from std.fs use Disk, Files
from std.time use SystemClock, Clock, ms, seconds
from std.http use HttpError, Response, fetch

fn port(clock: SystemClock, disk: Disk) -> Int {
  for _ in 0..500 {
    match disk.read("port") {
      Ok(text) => return parse_int(text) or 0,
      Err(_) => clock.sleep(ms(10)),
    }
  }
  0
}

fn shown(r: Result[Response, HttpError]) -> String {
  match r {
    Ok(resp) => f"{resp.status} {resp.body}",
    Err(e) => f"error {e}",
  }
}

fn call(clock: SystemClock, net: Net, url: String) -> String {
  race {
    shown(fetch(net, url)) as s => s,
    clock.sleep(seconds(5)) => "timed out",
  }
}

/// The first line `c` reads.
fn first_line(c: TcpStream) -> String {
  mut s := c
  match mut s.read_line(200) {
    Ok(Some(l)) => l,
    Ok(None) => "closed by the server",
    Err(e) => f"error {e}",
  }
}

/// What an idle connection reads: the server closes it.
fn idle_end(clock: SystemClock, c: TcpStream) -> String {
  race {
    first_line(c) as r => r,
    clock.sleep(seconds(5)) => "still open",
  }
}

fn main(clock: SystemClock, net: Net, disk: Disk) {
  p := port(clock, disk)
  base := f"http://127.0.0.1:{p}"
  // two connections that send nothing take both places
  mut held: List[TcpStream] = []
  for _ in 0..2 {
    match net.connect("127.0.0.1", p) {
      Ok(c) => mut held.push(c),
      Err(e) => print(f"error {e}"),
    }
  }
  clock.sleep(ms(100))
  print(f"while both places are taken: {call(clock, net, base + "/")}")
  for c in held {
    print(f"an idle connection: {idle_end(clock, c)}")
    mut c2 := c
    mut c2.close()
  }
}
