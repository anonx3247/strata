from std.time use SystemClock
from std.net use Net, NetError, Listener
from std.http use Request, Response, Router, HttpError, ok_text, ok_json, send, fetch, serve, header

fn routes() -> Router {
  mut r := Router.new()
  mut r.get("/hello/:name", req -> ok_text(f"hello {req.param("name") or "?"}"))
  mut r.post("/echo", req -> ok_text(f"{req.body} ({req.query})"))
  mut r.get("/list", _ -> ok_json([1, 2, 3]))
  r
}

fn handle(req: Request) -> Response {
  routes().handle(req)
}

fn calls(net: Net, port: Int) -> List[String] {
  base := f"http://127.0.0.1:{port}"
  [
    shown(tried(() -> fetch(net, base + "/hello/ada%20l"))),
    shown(tried(() -> send(net, "POST", base + "/echo?x=1&y=a+b", [("content-type", "text/plain")], "é body"))),
    shown(tried(() -> fetch(net, base + "/list"))),
    shown(tried(() -> fetch(net, base + "/nope"))),
    shown(tried(() -> fetch(net, "ftp://x"))),
  ]
}

/// `call`, made again up to 4 times while connecting fails: on a loaded
/// machine a connect to 127.0.0.1 has failed with "Operation timed out".
fn tried(call: () -> Result[Response, HttpError]) -> Result[Response, HttpError] {
  mut r := call()
  mut left := 4
  while left > 0 && connect_failed(r) {
    r = call()
    left -= 1
  }
  r
}

/// Whether `r` is a connect that failed.
fn connect_failed(r: Result[Response, HttpError]) -> Bool {
  match r {
    Err(Failed { message }) => starts_with(message, "connect:"),
    _ => false,
  }
}

fn shown(r: Result[Response, HttpError]) -> String {
  match r {
    Ok(resp) => f"{resp.status} {header(resp.headers, "content-type") or ""} {resp.body}",
    Err(e) => f"error {e}",
  }
}

fn main(clock: SystemClock, net: Net) -> Result[(), NetError] {
  listener := net.listen("127.0.0.1", 0)!
  port := match listener.port() {
    Ok(p) => p,
    Err(e) => {
      listener.close()
      return Err(e)
    },
  }
  out := race {
    serve(listener, handle, clock) as e => [f"server stopped: {e}"],
    calls(net, port) as xs => xs,
  }
  for line in out {
    print(line)
  }
  listener.close()
  Ok(())
}
