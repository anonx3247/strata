# std.actor

Actors (SPEC.md 9.6): one task owns a state and serves the requests that reach it on a channel, one at a time.

The handle of an actor: it sends requests to the server. It is a `Resource`: whoever holds one closes it, and the server ends once every copy is closed.

```
pub type Actor[R] = { requests: Sender[R] }
```

The server of an actor: the requests that reach it, its state, and what each request makes of the state. Its caller spawns `run`.

```
pub type Server[S, R] = { requests: Receiver[R], state: S, update: (S, R) -> S }
```

An actor's two parts, its handle and its server, whose state starts at `initial`.

```
pub fn actor[S, R](initial: S, update: (S, R) -> S) -> (Actor[R], Server[S, R])
```

The state after each request in turn: what `run` gives back.

```
pub fn folded[S, R](initial: S, update: (S, R) -> S, requests: []R) -> S
```
