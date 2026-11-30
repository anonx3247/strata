from std.time use SystemClock
from std.net use Net, NetError
from std.fs use Disk, Files
from std.http use Request, Response, ok_text, serve

fn lines(n: Int) -> String {
  mut s := "a\n"
  mut k := 1
  while k < n {
    s = s + s
    k = k * 2
  }
  s
}

fn handle(_req: Request) -> Response {
  ok_text(lines(131072) + "é\r\n\nlast")
}

fn main(clock: SystemClock, net: Net, disk: Disk) -> Result[(), NetError] {
  listener := net.listen("127.0.0.1", 0)!
  port := match listener.port() {
    Ok(p) => p,
    Err(e) => {
      listener.close()
      return Err(e)
    },
  }
  mut d := disk
  match mut d.write("port.tmp", f"{port}") {
    _ => (),
  }
  match mut d.rename("port.tmp", "port") {
    _ => (),
  }
  print(f"server stopped: {serve(listener, handle, clock)}")
  listener.close()
  Ok(())
}
