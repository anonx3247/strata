//! A running program as the laws of tasks, channels and memory see it (SPEC.md 9.16, 10.8): what happened in a run, asked by time. The functions have no code: the laws over them are stated beside what they are about (`task`, `channel`, `memory`) and tested on the C runtime (next/runtime/tests), until the runtime is written in Strata.

/// All that happened in one run of a program, or of one test.
pub type Run = ?primitive

/// A moment of a run.
pub type Time = { pub at: s64 }

pub type TaskId = { pub number: s64 }

pub type ScopeId = { pub number: s64 }

pub type ChannelId = { pub number: s64 }

pub type SelectId = { pub number: s64 }

pub type RaceId = { pub number: s64 }

pub type CallId = { pub number: s64 }

pub type ArenaId = { pub number: s64 }

/// A block of memory, by its address.
pub type Block = { pub address: s64 }

/// A value sent on a channel, by the order it was sent in.
pub type Message = { pub sender: TaskId, pub number: s64 }

/// A lock of the runtime: a channel's (by its address), the run's, or a carrier's.
pub type Lock =
  | ChannelLock(s64)
  | RunLock
  | CarrierLock(s64)

/// Whether a scope has ended.
pub fn scope_ended(run: Run, scope_: ScopeId) -> Bool {
  ?primitive
}

/// The tasks spawned in a scope.
pub fn tasks_of(run: Run, scope_: ScopeId) -> List[TaskId] {
  ?primitive
}

/// When a task's end became visible to other tasks: it was marked done under the run's lock.
pub fn end_visible(run: Run, task: TaskId) -> Time {
  ?primitive
}

/// When a scope ended.
pub fn scope_end(run: Run, scope_: ScopeId) -> Time {
  ?primitive
}

/// Whether a task has ended.
pub fn task_ended(run: Run, task: TaskId) -> Bool {
  ?primitive
}

/// When a task gave its memory back.
pub fn memory_returned(run: Run, task: TaskId) -> Time {
  ?primitive
}

/// The carrier a task runs on at a time.
pub fn carrier_at(run: Run, task: TaskId, at: Time) -> s64 {
  ?primitive
}

/// The thread a task runs on at a time.
pub fn thread_at(run: Run, task: TaskId, at: Time) -> s64 {
  ?primitive
}

/// The carrier a task was asked to run on, or -1 when it was not asked.
pub fn placed_carrier(run: Run, task: TaskId) -> s64 {
  ?primitive
}

/// Whether a task was spawned on a thread of its own.
pub fn placed_own_thread(run: Run, task: TaskId) -> Bool {
  ?primitive
}

/// The number of carriers of a run.
pub fn carriers_of(_run: Run) -> s64 {
  ?primitive
}

/// Whether a task was cancelled.
pub fn cancelled(run: Run, task: TaskId) -> Bool {
  ?primitive
}

/// A cancelled task's next cancellation point after it was cancelled.
pub fn next_point(run: Run, task: TaskId) -> Time {
  ?primitive
}

/// How many instructions of compiled code a task ran after a time.
pub fn work_after(run: Run, task: TaskId, at: Time) -> s64 {
  ?primitive
}

/// Whether a task is parked at a time.
pub fn parked(run: Run, task: TaskId, at: Time) -> Bool {
  ?primitive
}

/// Whether a task was unparked after a time at which it was parked.
pub fn unparked_after(run: Run, task: TaskId, at: Time) -> Bool {
  ?primitive
}

/// Whether a task ran after a time.
pub fn runs_after(run: Run, task: TaskId, at: Time) -> Bool {
  ?primitive
}

/// Whether every task of a run waits, at a time, on something that cannot end on its own.
pub fn all_wait_forever(run: Run, at: Time) -> Bool {
  ?primitive
}

/// Whether a run ended at a time with the deadlock's report and exit code 3.
pub fn panics_with_report(run: Run, at: Time) -> Bool {
  ?primitive
}

/// The order tasks ran in under the seeded scheduler, as one number.
pub fn schedule(_run: Run) -> s64 {
  ?primitive
}

/// The run of a program under the seeded scheduler with a seed.
pub fn seeded_run(program, seed: s64) -> Run {
  ?primitive
}

/// Whether a thread holds a lock at a time.
pub fn holds_lock(run: Run, thread: s64, lock: Lock, at: Time) -> Bool {
  ?primitive
}

/// Whether a thread takes a lock at a time.
pub fn takes_lock(run: Run, thread: s64, lock: Lock, at: Time) -> Bool {
  ?primitive
}

/// Whether a call is of an `extern c blocking fn`.
pub fn is_blocking(run: Run, call: CallId) -> Bool {
  ?primitive
}

/// The task that made a call.
pub fn task_of(run: Run, call: CallId) -> TaskId {
  ?primitive
}

/// Whether a call is under way at a time.
pub fn during(run: Run, call: CallId, at: Time) -> Bool {
  ?primitive
}

/// What a `recv` that returned at a time gave: whether it was `None`.
pub fn received_none(run: Run, channel: ChannelId, at: Time) -> Bool {
  ?primitive
}

/// What a `send` that returned at a time gave: whether it was `Err(NoReceiver)`.
pub fn send_failed(run: Run, channel: ChannelId, at: Time) -> Bool {
  ?primitive
}

/// The copies of a channel's sender that are open at a time.
pub fn open_senders(run: Run, channel: ChannelId, at: Time) -> s64 {
  ?primitive
}

/// The copies of a channel's receiver there are at a time.
pub fn receivers(run: Run, channel: ChannelId, at: Time) -> s64 {
  ?primitive
}

/// The values a channel holds at a time.
pub fn buffered(run: Run, channel: ChannelId, at: Time) -> s64 {
  ?primitive
}

/// When a message was received, or -1 when it never was.
pub fn received_at(run: Run, message: Message) -> s64 {
  ?primitive
}

/// How many arms' operations a `select` that ended carried out.
pub fn operations_done(run: Run, select_: SelectId) -> s64 {
  ?primitive
}

/// Whether a `select` has ended.
pub fn select_ended(run: Run, select_: SelectId) -> Bool {
  ?primitive
}

/// The arms of a race that did not win.
pub fn losers(run: Run, race_: RaceId) -> List[TaskId] {
  ?primitive
}

/// When a race's winner's body started.
pub fn body_start(run: Run, race_: RaceId) -> Time {
  ?primitive
}

/// The thread that counts a block at a time.
pub fn counting_thread(run: Run, block: Block, at: Time) -> s64 {
  ?primitive
}

/// Whether a block can be reached from a task's variables at a time.
pub fn reachable(run: Run, block: Block, at: Time) -> Bool {
  ?primitive
}

/// Whether a block was freed by a time.
pub fn freed(run: Run, block: Block, at: Time) -> Bool {
  ?primitive
}

/// Whether a block reaches another through the words it holds, at a time.
pub fn reaches(run: Run, from, to: Block, at: Time) -> Bool {
  ?primitive
}

/// Whether a block holds the address of another at a time.
pub fn points_to(run: Run, from, to: Block, at: Time) -> Bool {
  ?primitive
}

/// Whether a block is in an arena.
pub fn inside(run: Run, block: Block, arena_: ArenaId) -> Bool {
  ?primitive
}

/// Whether a block is in a frozen region.
pub fn is_frozen(run: Run, block: Block) -> Bool {
  ?primitive
}

/// Whether a block is one of the program's own texts.
pub fn is_static(run: Run, block: Block) -> Bool {
  ?primitive
}

/// The count of a block at a time.
pub fn count_at(run: Run, block: Block, at: Time) -> s64 {
  ?primitive
}

/// Whether an arena holds a count of a block at a time.
pub fn held_by_arena(
  run: Run,
  arena_: ArenaId,
  block: Block,
  at: Time,
) -> Bool {
  ?primitive
}
