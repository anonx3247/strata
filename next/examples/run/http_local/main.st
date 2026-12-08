//! A local HTTP server and its client in one program (SPEC.md 13.2): the server serves four connections, each in a supervised task, then returns; a handler that panics gives a 500, and a body over the limit a 413.

use std.io.Console
use std.net.Net
use std.time.{Clock, seconds}
use std.http.{Limits, Request, Response, Route, Router, default_limits, text_response, get, request, serve}

fn hello(_request: Request) -> Response {
  text_response(status: 200, body: "hello from the server")
}

fn echo(_request: Request) -> Response {
  text_response(status: 200, body: f"you sent {_request.body}")
}

fn broken(_request: Request) -> Response {
  numbers := [1, 2, 3]
  text_response(status: 200, body: f"{numbers[_request.body.byte_len() + 5]}")
}

fn main(cap console: Console, cap net: Net, cap clock: Clock) {
  listener := match net.listen(host: "127.0.0.1", port: 0) {
    Ok(made) => made,
    Err(problem) => {
      console.print(problem.message)
      return
    },
  }
  router := Router {
    routes: [
      Route { method: "GET", path: "/", handler: hello },
      Route { method: "POST", path: "/echo", handler: echo },
      Route { method: "GET", path: "/broken", handler: broken },
    ],
  }
  limits := Limits { ...default_limits(), body_bytes: 16, connections: Some(5) }
  until := clock.after(seconds(5))
  scope {
    server := spawn(on: Here) serve(listener, router, limits, cap net, cap clock)
    port := listener.port
    for path in ["/", "/missing", "/broken"] {
      match get(host: "127.0.0.1", port, path, until, cap net) {
        Ok(response) => console.print(f"GET {path}: {response.status} {response.body}"),
        Err(problem) => console.print(f"GET {path}: {problem.message}"),
      }
    }
    for body in ["short", "a body longer than sixteen bytes"] {
      sent := Request { method: "POST", path: "/echo", headers: [], body }
      match request(host: "127.0.0.1", port, request: sent, until, cap net) {
        Ok(response) => console.print(f"POST /echo: {response.status} {response.body}"),
        Err(problem) => console.print(f"POST /echo: {problem.message}"),
      }
    }
    console.print(f"the server served {await server} connections")
  }
  net.close_listener(listener)
}
