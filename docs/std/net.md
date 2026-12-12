# std.net

TCP connections and listeners, and name lookup (SPEC.md 13.1), over the C library's binding std.posix. A read, a write or an accept waits through the carrier's poller, and a lookup or a connect runs on a helper thread (SPEC.md 9.13), so a task waiting on the network frees its carrier.

An IPv4 address: its four bytes, the first the highest.

```
pub type Address = { pub bytes: s64 where 0 <= it < 4294967296 }
```

An open TCP connection.

```
pub type Connection = { pub descriptor: s64 where it >= 0 }
```

A socket listening for connections, and the port it listens on.

```
pub type Listener = { pub descriptor: s64 where it >= 0, pub port: Int }
```

Why a network operation failed: the C library's errors a program tells apart, and any other by its `errno` number.

```
pub type NetError =
  /// No host has the name.
  | NameNotFound
  /// The name service could not answer.
  | NameServerFailed
  /// Another socket has the address and port.
  | AddressInUse
  /// The address is not one of this machine's.
  | AddressNotAvailable
  /// Nothing listens on the port.
  | ConnectionRefused
  /// The other side reset the connection.
  | ConnectionReset
  /// The other side closed the connection before a write.
  | ConnectionClosed
  /// This machine gave up the connection.
  | ConnectionAborted
  /// The socket is not connected.
  | NotConnected
  /// The deadline passed, or the operating system's own.
  | TimedOut
  /// No route leads to the host.
  | HostUnreachable
  /// No route leads to the network.
  | NetworkUnreachable
  /// The network is down.
  | NetworkDown
  /// The program may not use the address or port.
  | PermissionDenied
  /// The program or the machine has as many open descriptors as it may.
  | TooManyOpenFiles
  /// Another error, by its `errno` number.
  | OtherErrno { pub number: Int }
```

TCP connections and listeners.

```
pub contract Net: Capability {
  /// The IPv4 addresses of a host name, or of an address written as text.
  fn lookup(self, _host: String) -> []Address ! NetError
  /// A connection to a port of a host.
  fn connect(self, host: String, port: Int) -> Connection ! NetError
  /// A listener on a port of a host's address; port 0 asks for any free port.
  fn listen(self, host: String, port: Int) -> Listener ! NetError
  /// The next connection a listener gets, waiting at most until a deadline.
  fn accept(self, listener: Listener, until: Deadline?) -> Connection ! NetError
  /// The next bytes a connection gets, at most `most`, waiting at most until a deadline: empty at the connection's end.
  fn read(
    self,
    connection: Connection,
    most: Int,
    until: Deadline?,
  ) -> String ! NetError
  /// Sends a text whole, waiting at most until a deadline.
  fn write(
    self,
    connection: Connection,
    text: String,
    until: Deadline?,
  ) -> () ! NetError
  /// Closes a connection.
  fn close(self, _connection: Connection)
  /// Closes a listener.
  fn close_listener(self, _listener: Listener)
}
```

The network of the machine, which the runtime gives `main`.

```
pub type SystemNet =
  | TheSystemNet
```
