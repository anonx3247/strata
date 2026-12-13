# std

The standard library: the modules below, over core. Each page is `strata doc std MODULE` as markdown: a module's doc, then each public definition's doc and interface.

Planned, not built: json, toml, regex, unicode, sqlite, orm and agent; web pages through `serve_app` later. core covers collections and arrays.

| Module | |
|---|---|
| [std.actor](actor.md) | Actors (SPEC.md 9.6): one task owns a state and serves the requests that reach it on a channel, one at a time. |
| [std.cli](cli.md) | Command-line options read into a record, and commands into a sum, by `derive CommandLine` (SPEC.md 13.2). |
| [std.fs](fs.md) | Files and folders (SPEC.md 13.1), over the runtime. |
| [std.http](http.md) | HTTP/1.1 over `Net` (SPEC.md 13.2): a client, and a server with a `Router` whose handlers each run in a supervised task of their own, under limits on a request's size and deadlines on its reading and writing. One request per connection; bodies are text. |
| [std.io](io.md) | Standard input, output and error (SPEC.md 13.1), over the runtime. |
| [std.net](net.md) | TCP connections and listeners, and name lookup (SPEC.md 13.1), over the C library's binding std.posix. A read, a write or an accept waits through the carrier's poller, and a lookup or a connect runs on a helper thread (SPEC.md 9.13), so a task waiting on the network frees its carrier. |
| [std.posix](posix.md) | The binding of posix, generated from its header. |
| [std.process](process.md) | The program's arguments, environment and exit, and the programs it runs (SPEC.md 13.1), over the runtime. |
| std.term, std.term.keys, .style, .editor, .draw, .highlight | The terminal as a capability (raw mode, keys, size), a pure key decoder, styled text and cursor commands, a line editor as a state machine with its drawing, and a Strata highlighter. `strata doc std term.editor` gives each module's reference. |
| [std.time](time.md) | Time (SPEC.md 9.7, 13.1): a clock gives the time, sleeps, and the deadline a `select`'s or a `race`'s `after` arm waits for. |
