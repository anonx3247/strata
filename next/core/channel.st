//! Channels (SPEC.md 9.3, 12.8), over the runtime's channels. An end is a block the runtime makes: a copy for another task is another holder, and the last place to let go of an end closes it. The laws of channels (9.16) are stated over `run_model` and tested on the C runtime by next/runtime/tests.

use runtime.{
  word_of,
  owned_of,
  int_word,
  copy_routine_of,
  runtime_channel_new,
  runtime_channel_receiver,
  runtime_channel_send,
  runtime_channel_receive,
  runtime_channel_received,
  runtime_sender_close,
}
use run_model.{
  Run,
  Time,
  ChannelId,
  SelectId,
  Message,
  received_none,
  send_failed,
  open_senders,
  receivers,
  buffered,
  received_at,
  operations_done,
  select_ended,
}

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
  sender: Sender[T] = owned_of(
    runtime_channel_new(capacity: int_word(capacity), reply: 0),
  )
  receiver: Receiver[T] = owned_of(runtime_channel_receiver())
  (sender, receiver)
}

/// A channel for one answer: the `Reply` a request carries, and the receiver its asker keeps.
pub fn reply_channel[T]() -> (Reply[T], Receiver[T]) {
  reply: Reply[T] = owned_of(runtime_channel_new(capacity: 1, reply: 1))
  receiver: Receiver[T] = owned_of(runtime_channel_receiver())
  (reply, receiver)
}

impl[T] Sender[T] {
  /// Waits until the value is taken or there is room. `Err(NoReceiver)` once every copy of the receiver is gone.
  pub fn send(self, _value: T) -> Result[(), NoReceiver] {
    if runtime_channel_send(
      sender: word_of(self),
      value: word_of(_value),
      copy: copy_routine_of(_value),
    )
      == 0 {
      ()
    } else {
      NoReceiver
    }
  }
}

impl[T] Resource for Sender[T] {
  fn close(self) {
    _ := runtime_sender_close(word_of(self))
  }
}

impl[T] Receiver[T] {
  /// Waits for a value. `None` once every copy of the sender is closed and nothing is left.
  pub fn recv(self) -> Option[T] {
    if runtime_channel_receive(word_of(self)) == 1 {
      Some(owned_of(runtime_channel_received()))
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
  /// Gives the one answer. It takes the `Reply`: a second answer is a use after a move. An answer to an asker that has gone is dropped.
  pub fn send(self, _value: T) {
    _ := runtime_channel_send(
      sender: word_of(self),
      value: word_of(_value),
      copy: copy_routine_of(_value),
    )
  }
}

/// What a `select`'s `recv` arm binds, from the outcome the runtime gives for the arm it carried out (0: a value was taken).
pub fn select_received[T](_outcome: s64) -> Option[T] {
  if _outcome == 0 {
    Some(owned_of(runtime_channel_received()))
  } else {
    None
  }
}

/// What a `select`'s `send` arm binds, from the outcome the runtime gives (0: the value was sent).
pub fn select_sent(_outcome: s64) -> Result[(), NoReceiver] {
  if _outcome == 0 {
    ()
  } else {
    NoReceiver
  }
}

/// `recv` gives `None` exactly when every copy of the sender is closed and nothing is left.
law recv_none(run: Run, waited: ChannelId, at: Time)
  holds received_none(run, channel: waited, at)
    == (open_senders(run, channel: waited, at) == 0
      && buffered(run, channel: waited, at) == 0)

/// `send` gives an error exactly when no copy of the receiver is left.
law send_no_receiver(run: Run, waited: ChannelId, at: Time)
  holds send_failed(run, channel: waited, at)
    == (receivers(run, channel: waited, at) == 0)

/// The values one sender sends are received in the order it sent them.
law per_sender_order(run: Run, first, second: Message)
  requires first.sender == second.sender
    && first.number < second.number
    && received_at(run, message: first) >= 0
    && received_at(run, message: second) >= 0
  holds received_at(run, message: first) < received_at(run, message: second)

/// A `select` carries out exactly one arm's operation.
law select_one(run: Run, selected: SelectId)
  requires select_ended(run, select_: selected)
  holds operations_done(run, select_: selected) == 1
