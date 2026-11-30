from std.net use Net, NetError, Listener, Stream
from std.time use SystemClock, Clock, seconds
from std.http use BadUrl, Request, Response, Router, HttpError, ok_text, send, serve, header, header_values

fn cookies(_: Request) -> Response {
  Response {
    status: 200,
    headers: [("set-cookie", "a=1; Expires=Mon, 01 Jan 2035 00:00:00 GMT"), ("set-cookie", "b=2")],
    body: "two cookies",
  }
}

fn routes() -> Router {
  mut r := Router.new()
  mut r.get("/files/:name", req -> ok_text(f"file {req.param("name") ?? "?"}"))
  mut r.get("/cookies", cookies)
  mut r.get("/accept", req -> ok_text(f"{header_values(req.headers, "accept")} {header(req.headers, "accept") ?? ""}"))
  r
}

fn handle(req: Request) -> Response {
  routes().handle(req)
}

/// What the server sends back for `request`, written as is, up to the end
/// of the stream, its line ends shown as `|`.
fn raw(net: Net, port: Int, request: String) -> String {
  match net.connect("127.0.0.1", port) {
    Ok(c) => {
      mut s := c
      out := match mut s.write(request) {
        Ok(_) => rest(mut s),
        Err(e) => f"error {e}",
      }
      mut s.close()
      replace(replace(out, chr(13) + "\n", "|"), "\n", "|")
    },
    Err(e) => f"error {e}",
  }
}

/// Everything the stream sends, up to its end.
fn rest(mut s: Stream) -> String {
  mut out := ""
  loop {
    match mut s.read_text(4096) {
      Ok(t) => if t == "" {
        break
      } else {
        out += t
      },
      Err(e) => {
        out += f"error {e}"
        break
      },
    }
  }
  out
}

fn shown(r: Result[Response, HttpError]) -> String {
  match r {
    Ok(resp) => f"{resp.status} {header(resp.headers, "content-length") ?? "-"} [{resp.body}]",
    Err(e) => match e {
      BadUrl { url: _, message } => f"bad url: {message}",
      _ => f"error {e}",
    },
  }
}

fn calls(clock: SystemClock, net: Net, port: Int) -> List[String] {
  base := f"http://127.0.0.1:{port}"
  close := "connection: close" + chr(13) + "\n" + chr(13) + "\n"
  line_end := chr(13) + "\n"
  [
    raw(net, port, "GET /files/a%2Fb HTTP/1.1" + line_end + close),
    raw(net, port, "GET /files/..%2F..%2Fetc HTTP/1.1" + line_end + close),
    raw(net, port, "GET /files/../x HTTP/1.1" + line_end + close),
    raw(net, port, "GET /cookies HTTP/1.1" + line_end + close),
    raw(net, port, "HEAD /cookies HTTP/1.1" + line_end + close),
    raw(net, port, "GET /accept HTTP/1.1" + line_end + "accept: a" + line_end + "accept: b" + line_end + close),
    race {
      shown(send(net, "HEAD", base + "/cookies", [], "")) as s => s,
      clock.sleep(seconds(5)) => "timed out",
    },
    shown(send(net, "GET", base + "/files/x" + chr(13) + "\nx-evil: 1", [], "")),
    shown(send(net, "GET", base + "/files/a b", [], "")),
  ]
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
    calls(clock, net, port) as xs => xs,
  }
  for line in out {
    print(line)
  }
  listener.close()
  Ok(())
}
