# std.http

HTTP/1.1 over `Net` (SPEC.md 13.2): a client, and a server with a `Router` whose handlers each run in a supervised task of their own, under limits on a request's size and deadlines on its reading and writing. One request per connection; bodies are text.

A header line: its name and its value.

```
pub type Header = { pub name: String, pub value: String }
```

A request: its method, its path, its headers and its body.

```
pub type Request = {
  pub method: String,
  pub path: String,
  pub headers: []Header,
  pub body: String,
}
```

A response: its status, its headers and its body.

```
pub type Response = { pub status: Int, pub headers: []Header, pub body: String }
```

The bounds a server holds each request to: the bytes of its head and of its body, the time to read it and to write its response, and how many connections `serve` takes before it returns (none: no end).

```
pub type Limits = {
  pub head_bytes: Int where it > 0,
  pub body_bytes: Int where it >= 0,
  pub read_time: Duration,
  pub write_time: Duration,
  pub connections: Int?,
}
```

The limits a server has unless it is given others: 8 KB of head, 1 MB of body, 10 seconds to read a request and 10 to write its response, no end.

```
pub fn default_limits() -> Limits
```

A route: requests with this method and path go to its handler.

```
pub type Route = {
  pub method: String,
  pub path: String,
  pub handler: (Request) -> Response,
}
```

The routes of a server, tried in order.

```
pub type Router = { pub routes: []Route }
```

A response with a status and a text body, and no other header.

```
pub fn text_response(status: Int, body: String) -> Response
```

The reason phrase of a status.

```
pub fn reason(_status: Int) -> String
```

The value of a header, by its name in any case.

```
pub fn header_value(headers: []Header, name: String) -> String?
```

Why a request could not be made, or a message read.

```
pub type HttpError =
  | NetError
  /// The head is longer than the limit.
  | HeadTooLarge
  /// The body is longer than the limit.
  | BodyTooLarge
  /// The connection ended before the head did.
  | EndedInHead
  /// The connection ended before the body did.
  | EndedInBody
  /// `Content-Length` is not a number.
  | LengthNotANumber
```

Sends a request to a port of a host and gives its response, reading and writing until a deadline.

```
pub fn request(
  host: String,
  port: Int,
  request: Request,
  until: Deadline,
  cap net: Net,
) -> Response ! HttpError
```

A `GET` of a path from a port of a host.

```
pub fn get(
  host: String,
  port: Int,
  path: String,
  until: Deadline,
  cap net: Net,
) -> Response ! HttpError
```

Serves the connections a listener gets, each in a supervised task of its own that reads the router frozen (SPEC.md 10.4), until it has taken `limits.connections` of them: how many it served.

```
pub fn serve(
  listener: Listener,
  router: Router,
  limits: Limits,
  cap net: Net,
  cap clock: Clock,
) -> Int
```
