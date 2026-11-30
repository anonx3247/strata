//! Channels (SPEC.md 9.3, 12.8).

/// The end of a channel that sends. It is a `Resource`: whoever holds one closes it.
pub type Sender[T] = ?primitive

/// The end of a channel that receives.
pub type Receiver[T] = ?primitive

/// A sender for one answer. It carries no duty to close.
pub type Reply[T] = ?primitive

/// What `send` gives once no copy of the receiver is left.
pub type ChannelEnded =
  | NoReceiver

/// A time on a clock, in nanoseconds: what a `select`'s or a `race`'s `clock.after(d)` arm waits for.
pub type Deadline = { pub at: s64 }

/// A channel's two ends. With no capacity a `send` waits until a `recv` takes the value.
pub fn channel[T](capacity: Natural = 0) -> (Sender[T], Receiver[T]) {
  ?primitive
}

impl[T] Sender[T] {
  /// Waits until the value is taken or there is room. `Err(NoReceiver)` once every copy of the receiver is gone.
  pub fn send(self, _value: T) -> Result[(), NoReceiver] {
    ?primitive
  }
}

impl[T] Resource for Sender[T] {
  fn close(self) {
    ?primitive
  }
}

impl[T] Receiver[T] {
  /// Waits for a value. `None` once every copy of the sender is closed and nothing is left.
  pub fn recv(self) -> Option[T] {
    ?primitive
  }
}

impl[T] Iterator[T] for Receiver[T] {
  fn next(mut self) -> Option[T] {
    ?primitive
  }
}

impl[T] Reply[T] {
  /// Gives the one answer. It takes the `Reply`: a second answer is a use after a move.
  pub fn send(self, _value: T) {
    ?primitive
  }
}
