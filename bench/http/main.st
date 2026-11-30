from std.net use Net, NetError
from std.http use Request, Response, ok_text, serve

fn hello(request: Request) -> Response {
  ok_text("hello")
}

fn main(net: Net) -> Result[(), NetError] {
  listener := net.listen("127.0.0.1", 18624)!
  stopped := serve(listener, hello)
  listener.close()
  print(f"stopped: {stopped}")
  Ok(())
}
