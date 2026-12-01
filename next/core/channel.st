//! Channels (SPEC.md 9.3, 12.8), over the runtime's channels.

use runtime.{
  word_of,
  value_of,
  int_word,
  runtime_channel_new,
  runtime_channel_send,
  runtime_channel_receive,
  runtime_channel_received,
  runtime_sender_close,
}

/// The end of a channel that sends. It is a `Resource`: whoever holds one closes it.
pub type Sender[T] = { channel: s64 }

/// The end of a channel that receives.
pub type Receiver[T] = { channel: s64 }

/// A sender for one answer. It carries no duty to close.
pub type Reply[T] = { channel: s64 }

/// What `send` gives once no copy of the receiver is left.
pub type ChannelEnded =
  | NoReceiver

/// A time on a clock, in nanoseconds: what a `select`'s or a `race`'s `clock.after(d)` arm waits for.
pub type Deadline = { pub at: s64 }

/// A channel's two ends. With no capacity a `send` waits until a `recv` takes the value.
pub fn channel[T](capacity: Natural = 0) -> (Sender[T], Receiver[T]) {
  made := runtime_channel_new(int_word(capacity))
  (Sender { channel: made }, Receiver { channel: made })
}

impl[T] Sender[T] {
  /// Waits until the value is taken or there is room. `Err(NoReceiver)` once every copy of the receiver is gone.
  pub fn send(self, _value: T) -> Result[(), NoReceiver] {
    if runtime_channel_send(channel: self.channel, value: word_of(_value))
      == 0 {
      ()
    } else {
      NoReceiver
    }
  }
}

impl[T] Resource for Sender[T] {
  fn close(self) {
    _ := runtime_sender_close(self.channel)
  }
}

impl[T] Receiver[T] {
  /// Waits for a value. `None` once every copy of the sender is closed and nothing is left.
  pub fn recv(self) -> Option[T] {
    if runtime_channel_receive(self.channel) == 1 {
      Some(value_of(runtime_channel_received(self.channel)))
    } else {
      None
    }
  }
}

impl[T] Iterator[T] for Receiver[T] {
  fn next(mut self) -> Option[T] {
    self.recv()
  }
}

impl[T] Reply[T] {
  /// Gives the one answer. It takes the `Reply`: a second answer is a use after a move.
  pub fn send(self, _value: T) {
    _ := runtime_channel_send(channel: self.channel, value: word_of(_value))
    _ := runtime_sender_close(self.channel)
  }
}
