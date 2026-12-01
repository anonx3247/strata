//! Tasks (SPEC.md 9.1, 9.2, 9.9, 12.8), over the runtime's tasks, and the laws of tasks (9.16) over `run_model`: stated, and tested on the C runtime by next/runtime/tests, plain, under the sanitizers and under the seeded scheduler.

use runtime.{
  word_of,
  value_of,
  int_word,
  int_of,
  runtime_task_carriers,
  runtime_task_await,
}
use run_model.{
  Run,
  Time,
  TaskId,
  ScopeId,
  RaceId,
  CallId,
  Lock,
  ChannelLock,
  RunLock,
  CarrierLock,
  scope_ended,
  tasks_of,
  task_ended,
  end_visible,
  scope_end,
  losers,
  body_start,
  carrier_at,
  placed_carrier,
  carriers_of,
  placed_own_thread,
  thread_at,
  cancelled,
  work_after,
  next_point,
  all_wait_forever,
  panics_with_report,
  schedule,
  seeded_run,
  parked,
  unparked_after,
  runs_after,
  holds_lock,
  takes_lock,
  memory_returned,
  is_blocking,
  task_of,
  during,
}

/// The handle of a task: what `spawn` gives and `await` takes. A supervised task's is a `Task[Result[T, Panic]]`.
pub type Task[T] = ?primitive

/// What a supervised task's `await` gives when the task panicked.
pub type Panic = { pub message: String, pub trace: List[String] }

/// Where a task runs (SPEC.md 9.9).
pub type Placement =
  | Anywhere
  | Here
  | Carrier(Natural)
  | OwnThread

/// The number of carriers.
pub fn carriers() -> Natural {
  int_of(runtime_task_carriers())
}

/// A stack's size in bytes, from mebibytes.
pub fn mebibytes(_count: Natural) -> Natural {
  _count * 1048576
}

/// A placement as the runtime takes it: -1 anywhere, -2 here, -3 a thread of its own, else a carrier's number.
pub fn placement_word(_placement: Placement) -> s64 {
  match _placement {
    Anywhere => -1,
    Here => -2,
    Carrier(number) => int_word(number),
    OwnThread => -3,
  }
}

/// A task's value, once it has ended: what `await` of one handle is.
pub fn awaited[T](_task: Task[T]) -> T {
  word_of(_task) |> runtime_task_await |> value_of
}

/// The values of a list of tasks, in the list's order: what `await` of a list of handles is.
pub fn awaited_all[T](_tasks: List[Task[T]]) -> List[T] {
  mut values: List[T] = []
  for task in _tasks {
    mut values.push(awaited(task))
  }
  values
}

/// The panic of a supervised task, from the runtime's message and the calls that led to it, one a line.
pub fn panic_of(message, trace: String) -> Panic {
  mut trace_: List[String] = []
  for line in trace.split("\n") {
    if line.byte_len() > 0 {
      mut trace_.push(line.trimmed())
    }
  }
  Panic { message, trace: trace_ }
}

/// A supervised task's value when its body ended: `Ok` of what it gave.
pub fn succeeded[T](_value: T) -> Result[T, Panic] {
  Ok(_value)
}

/// A supervised task's value when it panicked: `Err` of the panic.
pub fn panicked[T](message, trace: String) -> Result[T, Panic] {
  Err(panic_of(message, trace))
}

/// A scope ends only after every task spawned in it has ended (`strata_scope_end`).
law scope_waits(run: Run, finished: ScopeId, spawned: TaskId)
  requires scope_ended(run, scope_: finished)
    && tasks_of(run, scope_: finished).contains(spawned)
  holds task_ended(run, task: spawned)
    && end_visible(run, task: spawned).at <= scope_end(run, scope_: finished).at

/// A race runs its winner's body only after every loser has stopped (`strata_race_wait`).
law race_waits(run: Run, raced: RaceId, loser: TaskId)
  requires losers(run, race_: raced).contains(loser)
  holds task_ended(run, task: loser)
    && end_visible(run, task: loser).at <= body_start(run, race_: raced).at

/// A task runs on one carrier for its whole life (`Task.carrier` is written once).
law task_stays(run: Run, placed: TaskId, first, second: Time)
  holds carrier_at(run, task: placed, at: first)
    == carrier_at(run, task: placed, at: second)

/// A task placed on a carrier runs there for its whole life.
law placement_kept(run: Run, placed: TaskId, at: Time)
  requires placed_carrier(run, task: placed) >= 0
  holds carrier_at(run, task: placed, at)
    == placed_carrier(run, task: placed) % carriers_of(run)

/// An `OwnThread` task shares its thread with no other task.
law own_thread_alone(run: Run, alone, other: TaskId, at: Time)
  requires placed_own_thread(run, task: alone) && other != alone
  holds thread_at(run, task: other, at) != thread_at(run, task: alone, at)

/// A cancelled task does no work past its next cancellation point (`strata_attend`, and every wait).
law cancellation_prompt(run: Run, stopped: TaskId)
  requires cancelled(run, task: stopped)
  holds work_after(run, task: stopped, at: next_point(run, task: stopped)) == 0

/// When every task waits on something that can't end by itself, the program panics with the report (`stuck_run`).
law deadlock_reported(run: Run, at: Time)
  requires all_wait_forever(run, at)
  holds panics_with_report(run, at)

/// A run under one seed gives one order of tasks.
law seed_replays(program, seed: s64)
  holds schedule(seeded_run(program, seed))
    == schedule(seeded_run(program, seed))

/// No wake is lost: a task parked and then unparked runs again (`park`, `unpark`).
law no_lost_wake(run: Run, waiting: TaskId, at: Time)
  requires parked(run, task: waiting, at)
    && unparked_after(run, task: waiting, at)
  holds runs_after(run, task: waiting, at)

/// The rank of a lock: channels by address, then the run, then a carrier.
pub fn lock_rank(_lock: Lock) -> (s64, s64) {
  match _lock {
    ChannelLock(address) => (0, address),
    RunLock => (1, 0),
    CarrierLock(_) => (2, 0),
  }
}

/// Locks are taken in the one order: a thread that holds a lock takes only a lock of a higher rank.
law lock_order(run: Run, thread: s64, held, taken: Lock, at: Time)
  requires holds_lock(run, thread, lock: held, at)
    && takes_lock(run, thread, lock: taken, at)
  holds lock_rank(held).0 < lock_rank(taken).0
    || lock_rank(held).0 == 0
      && lock_rank(taken).0 == 0
      && lock_rank(held).1 < lock_rank(taken).1

/// A task's memory is given back before any other task can see its end (`task_end`).
law end_after_memory(run: Run, finished: TaskId)
  requires task_ended(run, task: finished)
  holds memory_returned(run, task: finished).at
    <= end_visible(run, task: finished).at

/// A blocking call never holds its carrier: its task is parked while it is under way (`strata_blocking_call`).
law blocking_frees_carrier(run: Run, call: CallId, at: Time)
  requires is_blocking(run, call)
    && !placed_own_thread(run, task: task_of(run, call))
    && during(run, call, at)
  holds parked(run, task: task_of(run, call), at)
