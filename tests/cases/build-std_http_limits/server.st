from std.net use Net, NetError
from std.fs use Disk, Files
from std.time use SystemClock, ms
from std.http use Request, Response, ServerLimits, ok_text, serve_limited

fn handle(req: Request) -> Response {
  ok_text("up")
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
  limits := ServerLimits { connections: 2, read: ms(400), write: ms(400) }
  print(f"server stopped: {serve_limited(listener, handle, clock, limits)}")
  listener.close()
  Ok(())
}
