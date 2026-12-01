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
pub fn scope_ended(_run: Run, _scope: ScopeId) -> Bool { ?primitive }

/// The tasks spawned in a scope.
pub fn tasks_of(_run: Run, _scope: ScopeId) -> List[TaskId] { ?primitive }

/// When a task's end became visible to other tasks: it was marked done under the run's lock.
pub fn end_visible(_run: Run, _task: TaskId) -> Time { ?primitive }

/// When a scope ended.
pub fn scope_end(_run: Run, _scope: ScopeId) -> Time { ?primitive }

/// Whether a task has ended.
pub fn task_ended(_run: Run, _task: TaskId) -> Bool { ?primitive }

/// When a task gave its memory back.
pub fn memory_returned(_run: Run, _task: TaskId) -> Time { ?primitive }

/// The carrier a task runs on at a time.
pub fn carrier_at(_run: Run, _task: TaskId, _at: Time) -> s64 { ?primitive }

/// The thread a task runs on at a time.
pub fn thread_at(_run: Run, _task: TaskId, _at: Time) -> s64 { ?primitive }

/// The carrier a task was asked to run on, or -1 when it was not asked.
pub fn placed_carrier(_run: Run, _task: TaskId) -> s64 { ?primitive }

/// Whether a task was spawned on a thread of its own.
pub fn placed_own_thread(_run: Run, _task: TaskId) -> Bool { ?primitive }

/// The number of carriers of a run.
pub fn carriers_of(_run: Run) -> s64 { ?primitive }

/// Whether a task was cancelled.
pub fn cancelled(_run: Run, _task: TaskId) -> Bool { ?primitive }

/// A cancelled task's next cancellation point after it was cancelled.
pub fn next_point(_run: Run, _task: TaskId) -> Time { ?primitive }

/// How many instructions of compiled code a task ran after a time.
pub fn work_after(_run: Run, _task: TaskId, _at: Time) -> s64 { ?primitive }

/// Whether a task is parked at a time.
pub fn parked(_run: Run, _task: TaskId, _at: Time) -> Bool { ?primitive }

/// Whether a task was unparked after a time at which it was parked.
pub fn unparked_after(_run: Run, _task: TaskId, _at: Time) -> Bool { ?primitive }

/// Whether a task ran after a time.
pub fn runs_after(_run: Run, _task: TaskId, _at: Time) -> Bool { ?primitive }

/// Whether every task of a run waits, at a time, on something that cannot end on its own.
pub fn all_wait_forever(_run: Run, _at: Time) -> Bool { ?primitive }

/// Whether a run ended at a time with the deadlock's report and exit code 3.
pub fn panics_with_report(_run: Run, _at: Time) -> Bool { ?primitive }

/// The order tasks ran in under the seeded scheduler, as one number.
pub fn schedule(_run: Run) -> s64 { ?primitive }

/// The run of a program under the seeded scheduler with a seed.
pub fn seeded_run(_program: s64, _seed: s64) -> Run { ?primitive }

/// Whether a thread holds a lock at a time.
pub fn holds_lock(_run: Run, _thread: s64, _lock: Lock, _at: Time) -> Bool { ?primitive }

/// Whether a thread takes a lock at a time.
pub fn takes_lock(_run: Run, _thread: s64, _lock: Lock, _at: Time) -> Bool { ?primitive }

/// Whether a call is of an `extern c blocking fn`.
pub fn is_blocking(_run: Run, _call: CallId) -> Bool { ?primitive }

/// The task that made a call.
pub fn task_of(_run: Run, _call: CallId) -> TaskId { ?primitive }

/// Whether a call is under way at a time.
pub fn during(_run: Run, _call: CallId, _at: Time) -> Bool { ?primitive }

/// What a `recv` that returned at a time gave: whether it was `None`.
pub fn received_none(_run: Run, _channel: ChannelId, _at: Time) -> Bool { ?primitive }

/// What a `send` that returned at a time gave: whether it was `Err(NoReceiver)`.
pub fn send_failed(_run: Run, _channel: ChannelId, _at: Time) -> Bool { ?primitive }

/// The copies of a channel's sender that are open at a time.
pub fn open_senders(_run: Run, _channel: ChannelId, _at: Time) -> s64 { ?primitive }

/// The copies of a channel's receiver there are at a time.
pub fn receivers(_run: Run, _channel: ChannelId, _at: Time) -> s64 { ?primitive }

/// The values a channel holds at a time.
pub fn buffered(_run: Run, _channel: ChannelId, _at: Time) -> s64 { ?primitive }

/// When a message was received, or -1 when it never was.
pub fn received_at(_run: Run, _message: Message) -> s64 { ?primitive }

/// How many arms' operations a `select` that ended carried out.
pub fn operations_done(_run: Run, _select: SelectId) -> s64 { ?primitive }

/// Whether a `select` has ended.
pub fn select_ended(_run: Run, _select: SelectId) -> Bool { ?primitive }

/// The arms of a race that did not win.
pub fn losers(_run: Run, _race: RaceId) -> List[TaskId] { ?primitive }

/// When a race's winner's body started.
pub fn body_start(_run: Run, _race: RaceId) -> Time { ?primitive }

/// The thread that counts a block at a time.
pub fn counting_thread(_run: Run, _block: Block, _at: Time) -> s64 { ?primitive }

/// Whether a block can be reached from a task's variables at a time.
pub fn reachable(_run: Run, _block: Block, _at: Time) -> Bool { ?primitive }

/// Whether a block was freed by a time.
pub fn freed(_run: Run, _block: Block, _at: Time) -> Bool { ?primitive }

/// Whether a block reaches another through the words it holds, at a time.
pub fn reaches(_run: Run, _from: Block, _to: Block, _at: Time) -> Bool { ?primitive }

/// Whether a block holds the address of another at a time.
pub fn points_to(_run: Run, _from: Block, _to: Block, _at: Time) -> Bool { ?primitive }

/// Whether a block is in an arena.
pub fn inside(_run: Run, _block: Block, _arena: ArenaId) -> Bool { ?primitive }

/// Whether a block is in a frozen region.
pub fn is_frozen(_run: Run, _block: Block) -> Bool { ?primitive }

/// Whether a block is one of the program's own texts.
pub fn is_static(_run: Run, _block: Block) -> Bool { ?primitive }

/// The count of a block at a time.
pub fn count_at(_run: Run, _block: Block, _at: Time) -> s64 { ?primitive }

/// Whether an arena holds a count of a block at a time.
pub fn held_by_arena(_run: Run, _arena: ArenaId, _block: Block, _at: Time) -> Bool { ?primitive }
