// the subscriber
fn subscriber(hub: Hub) {
  events := hub.ask(Subscribe) or return
  for event in events { show(event) }
}

// in the hub
fn hub_step(mut subscribers: List[Sender[Event]], message: Message, event: Event) {
  match message {
    Subscribe(reply) => {
      (tx, rx) := channel()
      mut subscribers.push(tx)
      reply.send(rx)
    },
  }
  ?rest
  mut kept: List[Sender[Event]] = []
  for s in subscribers {
    match s.send(event) {
      Ok(()) => mut kept.push(s),
      Err(NoReceiver) => s.close(),
    }
  }
  subscribers = kept
}

fn counter() {
  scope {
    (counter, server) := actor(
      initial: 0,
      update: (count, request) -> match request {
        Add(n) => count + n,
        Get(reply) => {
          reply.send(count)
          count
        },
      },
    )
    spawn server.run()
    counter.send(Add(3))
    total := counter.ask(Get) or 0
    counter.close()
  }
}

// checked: a task's handle never leaves its scope
law handles_stay_in_scope(d: Definition, h: NodeIndex)
  requires is_task_handle(d, h)
  holds !escapes_scope(d, h)

// checked: on every path out of a block holding a sender, the sender is closed, returned or given to a task
law close_duty_met(d: Definition, block: NodeIndex, path: Path)
  requires holds_sender(d, block) && exits(path, block)
  holds closes(path) || returns_it(path) || gives_to_task(path)

// a scope ends only after every task spawned in it has ended
law scope_waits(run: Run, s: ScopeId)
  requires ended(run, s)
  holds tasks_of(run, s).all(t -> ended_before(run, t, s))

// recv gives None exactly when every copy of the sender is closed and nothing is left
law recv_none(run: Run, c: Channel, at: Time)
  holds (recv_at(run, c, at) == None) == (open_senders(run, c, at) == 0 && buffered(run, c, at) == 0)

// send gives an error exactly when no copy of the receiver is left
law send_no_receiver(run: Run, c: Channel, at: Time)
  holds (send_at(run, c, at) is Err) == (receivers(run, c, at) == 0)

// checked: no message holds a Sender, Reply excepted
law no_sender_in_messages(d: Definition, send: NodeIndex)
  requires is_send(d, send)
  holds !holds_sender_type(sent_type(d, send)) || is_reply(sent_type(d, send))

// the values one sender sends are received in the order it sent them
law per_sender_order(run: Run, c: Channel, a: Message, b: Message)
  requires same_sender(a, b) && sent_before(run, a, b) && received(run, a) && received(run, b)
  holds received_before(run, a, b)

// a select carries out exactly one arm's operation
law select_one(run: Run, s: SelectId)
  requires ended(run, s)
  holds count(operations_done(run, s)) == 1

// a race runs its winner's body only after every loser has stopped
law race_waits(run: Run, r: RaceId)
  holds losers(run, r).all(l -> stopped_before(run, l, body_start(run, r)))

// a task runs on one carrier for its whole life
law task_stays(run: Run, t: TaskId, a: Time, b: Time)
  holds carrier_at(run, t, a) == carrier_at(run, t, b)

// no object is counted by two carriers
law one_counter(run: Run, o: Object, a: Time, b: Time)
  holds counting_carrier(run, o, a) == counting_carrier(run, o, b)

// a cancelled task does no work past its next cancellation point
law cancellation_prompt(run: Run, t: TaskId)
  requires cancelled(run, t)
  holds work_after(run, t, next_point(run, t)) == []

// when every task waits on something that can't end by itself, the program panics with the report
law deadlock_reported(run: Run, at: Time)
  requires all_wait_forever(run, at)
  holds panics_with_report(run, at)

// a test run with one seed gives one order of tasks
// for a test with no blocking call, no OwnThread task and no real I/O but its temporary folder
law seed_replays(test_case: Test where replayable(it), seed: u64)
  holds schedule(run_test(test_case, seed)) == schedule(run_test(test_case, seed))

// a task placed on a carrier runs there for its whole life
law placement_kept(run: Run, t: TaskId, c: u32, at: Time)
  requires placed(run, t) == Carrier(c)
  holds carrier_at(run, t, at) == c % carrier_count()

// an OwnThread task shares its thread with no other task
law own_thread_alone(run: Run, t: TaskId where placed(run, it) == OwnThread, u: TaskId, at: Time)
  requires u != t
  holds thread_at(run, u, at) != thread_at(run, t, at)

// no wake is lost: a task parked on an object that is then unparked runs again
law no_lost_wake(run: Run, t: TaskId, at: Time)
  requires parked(run, t, at) && unparked_after(run, t, at)
  holds runs_after(run, t, at)

// locks are taken in the one order: channels by address, then the run, then the carrier
law lock_order(run: Run, carrier_thread: Thread, a: Lock, b: Lock, at: Time)
  requires holds_lock(run, carrier_thread, a, at) && takes_lock(run, carrier_thread, b, at)
  holds lock_rank(a) < lock_rank(b)

// a task's memory is given back before any other task can see its end
law end_after_memory(run: Run, t: TaskId)
  requires ended(run, t)
  holds memory_returned_before(run, t, end_visible(run, t))

// a blocking call never holds its carrier
law blocking_frees_carrier(run: Run, call: CallId where is_blocking(it))
  requires placed(run, task_of(call)) != OwnThread
  holds during(run, call).all(at -> parked(run, task_of(call), at))

