//! A server and a client in one program over `Net` (SPEC.md 13.1): the server's task waits in `accept` and `read` through the carrier's poller, so the client on the same carrier goes on.

use std.io.Console
use std.net.{Net, NetError, Listener, AddressInUse, TimedOut, NameNotFound, ConnectionRefused}
use std.time.{Clock, ms}

/// A few of Net's errors in words.
fn said(_error: NetError) -> String {
  match _error {
    AddressInUse => "the address is in use",
    TimedOut => "the deadline passed",
    NameNotFound => "no host has the name",
    ConnectionRefused => "nothing listens there",
    _ => "another error",
  }
}

fn serve(listener: Listener, cap net: Net) -> String {
  match net.accept(listener, until: None) {
    Ok(connection) => {
      heard := net.read(connection, most: 100, until: None) except ""
      _ := net.write(connection, text: f"echo: {heard}", until: None)
      net.close(connection)
      heard
    },
    Err(problem) => said(problem),
  }
}

fn main(cap console: Console, cap net: Net, cap clock: Clock) {
  match net.lookup("localhost") {
    Ok(addresses) => console.print(f"localhost has an address: {addresses.len() > 0}"),
    Err(problem) => console.print(said(problem)),
  }
  listener := match net.listen(host: "127.0.0.1", port: 0) {
    Ok(made) => made,
    Err(problem) => {
      console.print(said(problem))
      return
    },
  }
  match net.listen(host: "127.0.0.1", port: listener.port) {
    Ok(_) => console.print("two listeners on one port"),
    Err(problem) => console.print(f"listen on the same port: {said(problem)}"),
  }
  match net.accept(listener, until: Some(clock.after(ms(20)))) {
    Ok(_) => console.print("a connection came from nowhere"),
    Err(problem) => console.print(f"accept: {said(problem)}"),
  }
  scope {
    server := spawn(on: Here) serve(listener, cap net)
    match net.connect(host: "127.0.0.1", port: listener.port) {
      Ok(connection) => {
        _ := net.write(connection, text: "hello", until: None)
        reply := net.read(connection, most: 100, until: None) except "nothing"
        console.print(f"the client heard: {reply}")
        ended := net.read(connection, most: 100, until: None) except "an error"
        console.print(f"then the connection ended: {ended == ""}")
        net.close(connection)
      },
      Err(problem) => console.print(said(problem)),
    }
    console.print(f"the server heard: {await server}")
  }
  net.close_listener(listener)
  match net.connect(host: "127.0.0.1", port: listener.port) {
    Ok(_) => console.print("a closed listener took a connection"),
    Err(problem) => console.print(f"connect after closing: {said(problem)}"),
  }
}
