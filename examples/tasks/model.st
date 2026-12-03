// tasks/model: backend-agnostic task queues, after a Python/TypeScript
// reference. Producers discover tasks and enqueue them. Workers claim
// batches of attempts, each under a lease, and report results.
//
// The queue is a `shared trait`: many workers use one queue at once. Its
// model is the policy and every task's entry, by id. The trait's invariants
// and `ensures` say what holds of every entry in every state, and each
// method's contract says what it does to the entries, with `old`.
// Entrypoints take a backend value and work with any implementation:
// swapping SQLite for SQS means passing a different queue value.

from std.time use Instant, Duration

// ───────────────────────── the three capabilities ─────────────────────────
// An implementation carries what it needs in its fields.

/// Discovers tasks to run.
pub trait Producer[P] {
  fn discover(self) -> List[Task[P]]
}

/// A unit of work. `kind` is the task family, e.g. "print". Every Strata
/// type can be written as JSON, so the payload needs no bound.
pub type Task[P] = { id: TaskId, kind: NonEmptyString, payload: P }

// ─────────────────────────────── the model ───────────────────────────────

/// Identifies a task. The reference uses a uuid4 hex string.
pub type TaskId = String
  where matches(it, "[A-Za-z0-9_-]{1,64}")

/// Runs a batch of attempts and reports one result per attempt. A worker
/// may change as it runs (e.g. a console it writes to).
pub trait Worker[P, E] {
  fn run(mut self, attempts: List[TaskAttempt[P]]) -> List[TaskResult[P, E]]
}

/// A single attempt at running a task. Attempt numbers are 1-based.
pub type TaskAttempt[P] = { task: Task[P], attempt: Positive }

/// The outcome a worker reports for one attempt. An error exists only on a
/// failure, so "success with an error" can't be written.
pub type TaskResult[P, E] =
  | Succeeded { task: Task[P] }
  | Failed { task: Task[P], error: E }
  | Skipped { task: Task[P] }

/// A queue backend, used by many workers at once: the only thing that
/// changes between SQLite, SQS, Redis… Every implementation is held to
/// what its model means: the invariants hold in every state, under every
/// interleaving of workers (each method is one atomic step), and each
/// method does exactly what its contract says to the entries: the tasks
/// it names (`excluding`: every other entry is as it was).
pub shared trait Queue[P, E] {
  /// The scheduling policy. It never changes.
  model policy: TaskPolicy
  /// Every task ever enqueued, by id.
  model entries: Dict[TaskId, Entry[P]]
  ensures self.policy == old self.policy
  ensures tasks_kept(old self.entries, self.entries)
  ensures new_pending(
    old self.entries,
    self.entries,
    max_attempts(self.policy),
  )

  /// Enqueue tasks, ignoring ids already present; returns how many were new.
  fn enqueue(mut self, tasks: List[Task[P]]) -> Natural
    ensures it <= len(tasks)
    ensures len(self.entries) == old len(self.entries) + it
    ensures all(tasks, t -> self.entries.contains(t.id))
    ensures all_in(old self.entries, tasks) ==> it == 0
    ensures self.entries.excluding(tasks.map(t -> t.id)) == (old self.entries).excluding(tasks.map(t -> t.id))
  /// Claim up to `limit` pending tasks for worker `by`, oldest first: each
  /// becomes Running under a lease ending `lease` after `now`, with one more
  /// attempt; nothing else changes.
  fn claim(
    mut self,
    by: WorkerId,
    limit: Positive,
    now: Instant,
    lease: Duration,
  ) -> List[TaskAttempt[P]]
    ensures len(it) <= limit
    ensures it.map(a -> a.task.id).unique()
    ensures all_locked(
      old self.entries,
      self.entries,
      it,
      by,
      lease_end(now, lease),
    )
    ensures self.entries.excluding(it.map(a -> a.task.id)) == (old self.entries).excluding(it.map(a -> a.task.id))
  /// Record the results of attempts worker `by` holds: each task moves on
  /// (`after_attempt`). If any is not held by `by`, or reported twice,
  /// nothing is recorded.
  fn record(
    mut self,
    by: WorkerId,
    results: List[TaskResult[P, E]],
  ) -> Result[(), NotYours]
    ensures it is Ok == (held(old self.entries, by, ids(results)) && ids(results).unique())
    ensures it is Ok ==> all_settled(old self.entries, self.entries, results)
    ensures it is Ok ==> self.entries.excluding(ids(results)) == (old self.entries).excluding(ids(results))
    ensures it is Err ==> self.entries == old self.entries
  /// Give back attempts worker `by` holds but didn't finish. If any is not
  /// held by `by`, nothing is released.
  fn release(
    mut self,
    by: WorkerId,
    attempts: List[TaskAttempt[P]],
  ) -> Result[(), NotYours]
    ensures it is Ok == held(old self.entries, by, attempts.map(a -> a.task.id))
    ensures it is Ok ==> all_unlocked(
      old self.entries,
      self.entries,
      attempts.map(a -> a.task.id),
    )
    ensures it is Ok ==> self.entries.excluding(attempts.map(a -> a.task.id)) == (old self.entries).excluding(attempts.map(a -> a.task.id))
    ensures it is Err ==> self.entries == old self.entries
  /// Give back every task whose lease ended before `now` (its worker is
  /// presumed dead); returns their ids.
  fn expire(mut self, now: Instant) -> List[TaskId]
    ensures it == old overdue(self.entries, now)
    ensures all_unlocked(old self.entries, self.entries, it)
    ensures self.entries.excluding(it) == (old self.entries).excluding(it)
  /// Enqueuing the same tasks again adds none: producers may re-run.
  law enqueue_once(q: Self, tasks: List[Task[P]]) {
    mut r := q
    _ := mut r.enqueue(tasks)
    mut r.enqueue(tasks) == 0
  }
  /// Two claims never hand out the same task.
  law no_double_claim(q: Self, a: WorkerId, b: WorkerId, limit: Positive, now: Instant, lease: Duration) {
    mut r := q
    first := mut r.claim(a, limit, now, lease)
    second := mut r.claim(b, limit, now, lease)
    all(first, x -> all(second, y -> x.task.id != y.task.id))
  }
  /// A worker whose lease ran out can't report: its tasks were given back
  /// (and may be another worker's by now).
  law late_worker_refused(q: Self, w: WorkerId, now: Instant, lease: Duration, late: Instant) {
    mut r := q
    got := mut r.claim(w, 1, now, lease)
    if late.value <= lease_end(now, lease).value || got == [] {
      return true
    }
    _ := mut r.expire(late)
    mut r.record(w, got.map(a -> Succeeded { ..a })) is Err
  }
}

/// Identifies a worker holding a lease.
pub type WorkerId = String
  where 1 <= len(it) && len(it) <= 32

/// A worker reported or released tasks it doesn't hold (its lease ran out
/// and another worker may have them now, or it never had them).
pub type NotYours = { ids: List[TaskId] }

/// Standard scheduling policy. `Positive` and `Natural` reject an invalid
/// policy when it is made.
pub type TaskPolicy = {
  max_workers: Positive,
  tasks_per_worker: Positive,
  retries: Natural,
}

/// One task in a queue: the task, where it is, how many attempts it had
/// and may have (`max`, fixed by the policy when it was enqueued). Every
/// entry, in every state of every queue, obeys:
/// - never more attempts than allowed.
/// - a pending task has one left, else it would be stuck: never claimed,
/// never exhausted.
/// - an exhausted one used them all.
/// - a running one is on one.
pub type Entry[P] = {
  task: Task[P],
  status: Status,
  attempts: Natural,
  max: Positive,
}
  where it.attempts <= it.max
    && (it.status is Pending ==> it.attempts < it.max)
    && (it.status is Exhausted ==> it.attempts == it.max)
    && (it.status is Running ==> it.attempts >= 1)

/// Where a task is. A running task is leased: held by one worker until an
/// instant, after which `expire` gives it back.
pub type Status =
  | Pending
  | Running { by: WorkerId, until: Instant }
  | Done
  | Exhausted

/// What went wrong with a batch.
pub type WorkerError =
  // the worker didn't report exactly one result per claimed attempt: the
  // claim was released
  | ResultsMismatch { claimed: List[TaskId], reported: List[TaskId] }
  // the lease ran out before the results came: nothing was recorded
  | LeaseLost { ids: List[TaskId] }

/// Total runs of a task: the first try plus `retries` retries.
pub fn max_attempts(p: TaskPolicy) -> Positive
  ensures it == p.retries + 1 {
  p.retries + 1
}

/// A lease of `lease` from `now`: when it ends.
pub fn lease_end(now: Instant, lease: Duration) -> Instant {
  Instant(now.value + lease.value)
}

/// The running tasks whose lease ended before `now`.
pub fn overdue[P](es: Dict[TaskId, Entry[P]], now: Instant) -> List[TaskId] {
  [id for (id, e) in es.items() where match e.status {
    Running { until, .. } => until.value < now.value,
    _ => false,
  }]
}

/// No task leaves, and none changes.
pub fn tasks_kept[P](
  before: Dict[TaskId, Entry[P]],
  after: Dict[TaskId, Entry[P]],
) -> Bool {
  all(before.items(), (id, e) -> match after.get(id) {
    Some(now) => now.task == e.task,
    None => false,
  })
}

/// A new task starts pending, with no attempt, and the policy's budget.
pub fn new_pending[P](
  before: Dict[TaskId, Entry[P]],
  after: Dict[TaskId, Entry[P]],
  max: Positive,
) -> Bool {
  all(after.items(), (id, e) -> before.contains(id)
    || e.status == Pending && e.attempts == 0 && e.max == max)
}

// ───────────────────────────── entrypoints ─────────────────────────────────

/// Run the producer once and enqueue every task it discovers: how many were
/// new.
pub fn run_producer[P, E](
  mut queue: Queue[P, E],
  producer: Producer[P],
) -> Natural {
  mut queue.enqueue(producer.discover())
}

/// The worker entrypoint's loop: run batches until the queue has nothing
/// claimable (or `max_batches` is reached). Returns the number of batches
/// run.
pub fn drain[P, E](
  mut queue: Queue[P, E],
  mut worker: Worker[P, E],
  by: WorkerId,
  policy: TaskPolicy,
  now: Instant,
  lease: Duration,
  max_batches: Natural,
) -> Natural
  ensures it <= max_batches {
  mut batches := 0
  while batches < max_batches {
    // an empty batch means nothing is left to claim
    if run_worker(mut queue, mut worker, by, policy, now, lease) == Ok([]) {
      break
    }
    batches += 1
  }
  batches
}

/// Claims one batch as worker `by`, runs it, and records the results. If
/// the worker does not report exactly one result per claimed attempt, the
/// claim is released and the mismatch is returned as a value. What it does
/// to the queue is the methods' contracts, one call at a time, with other
/// workers acting between them. It returns one result per attempt it
/// claimed, at most a batch.
pub fn run_worker[P, E](
  mut queue: Queue[P, E],
  mut worker: Worker[P, E],
  by: WorkerId,
  policy: TaskPolicy,
  now: Instant,
  lease: Duration,
) -> Result[List[TaskResult[P, E]], WorkerError]
  ensures match it {
    Ok(rs) => len(rs) <= policy.tasks_per_worker && ids(rs).unique(),
    Err(_) => true,
  } {
  attempts := mut queue.claim(by, policy.tasks_per_worker, now, lease)
  if len(attempts) == 0 {
    return Ok([])
  }
  results := mut worker.run(attempts)
  claimed := attempts.map(a -> a.task.id)
  reported := ids(results)
  if !same_ids(claimed, reported) {
    _ := mut queue.release(by, attempts)
    return Err(ResultsMismatch { claimed, reported })
  }
  assert len(attempts) <= policy.tasks_per_worker
  assert len(claimed) == len(attempts)
  assert len(reported) == len(results)
  assert len(reported) == len(claimed) && reported.unique()
  assert len(results) <= policy.tasks_per_worker
  match mut queue.record(by, results) {
    Ok(_) => Ok(results),
    Err(e) => Err(LeaseLost { ..e }),
  }
}

/// The ids the results are for.
pub fn ids[P, E](results: List[TaskResult[P, E]]) -> List[TaskId]
  ensures len(it) == len(results) {
  results.map(r -> task_of(r).id)
}

pub fn task_of[P, E](r: TaskResult[P, E]) -> Task[P] {
  match r {
    Succeeded { task } => task,
    Failed { task, .. } => task,
    Skipped { task } => task,
  }
}

/// Exactly the same ids, each reported once.
fn same_ids(claimed: List[TaskId], reported: List[TaskId]) -> Bool
  ensures it ==> len(reported) == len(claimed) && reported.unique() {
  len(claimed) == len(reported)
    && reported.unique()
    && all(claimed, c -> count(reported, r -> r == c) == 1)
}

/// Every task is already in `es`.
pub fn all_in[P](es: Dict[TaskId, Entry[P]], tasks: List[Task[P]]) -> Bool {
  all(tasks, t -> es.contains(t.id))
}

// ───────────────────────── lemmas about the contracts ─────────────────────────
// Facts about the helpers above, proven once, for the proofs of the
// backends (`assert … by`). A helper a lemma names is a spec function: the
// methods' queries see it as a symbol, and the lemmas say what it means.

/// No attempt is claimed by none.
pub lemma locked_none[P](
  before: Dict[TaskId, Entry[P]],
  after: Dict[TaskId, Entry[P]],
  by: WorkerId,
  until: Instant,
)
  ensures all_locked(before, after, [], by, until)

/// Every attempt claimed by `by` until `until` (`locked`).
pub fn all_locked[P](
  before: Dict[TaskId, Entry[P]],
  after: Dict[TaskId, Entry[P]],
  attempts: List[TaskAttempt[P]],
  by: WorkerId,
  until: Instant,
) -> Bool {
  all(attempts, a -> locked(before, after, a, by, until))
}

/// `es` with the attempt `a` claimed by `by` until `until`: the task was
/// pending, with one attempt fewer, and is now running.
pub fn locked[P](
  before: Dict[TaskId, Entry[P]],
  after: Dict[TaskId, Entry[P]],
  a: TaskAttempt[P],
  by: WorkerId,
  until: Instant,
) -> Bool {
  match before.get(a.task.id) {
    Some(e) => e.task == a.task
      && e.status == Pending
      && e.attempts + 1 == a.attempt
      && after.get(a.task.id) == Some(Entry {
        ..e,
        status: Running { by, until },
        attempts: a.attempt,
      }),
    None => false,
  }
}

/// A worker holds none of no task.
pub lemma held_none[P](es: Dict[TaskId, Entry[P]], by: WorkerId)
  ensures held(es, by, [])

/// Worker `by` holds every one of `ids`.
pub fn held[P](
  es: Dict[TaskId, Entry[P]],
  by: WorkerId,
  ids: List[TaskId],
) -> Bool {
  all(ids, id -> holds(es, by, id))
}

// ───────────────────────── what the contracts say ─────────────────────────
// Pure functions over a queue's model, for the contracts below.

/// Worker `by` holds task `id`'s lease.
pub fn holds[P](es: Dict[TaskId, Entry[P]], by: WorkerId, id: TaskId) -> Bool {
  match es.get(id) {
    Some(e) => match e.status {
      Running { by: w, .. } => w == by,
      _ => false,
    },
    None => false,
  }
}

/// No result, none recorded.
pub lemma settled_none[P, E](
  before: Dict[TaskId, Entry[P]],
  after: Dict[TaskId, Entry[P]],
  results: List[TaskResult[P, E]],
)
  requires len(results) == 0
  ensures all_settled(before, after, results)

/// Every result recorded (`settled`).
pub fn all_settled[P, E](
  before: Dict[TaskId, Entry[P]],
  after: Dict[TaskId, Entry[P]],
  results: List[TaskResult[P, E]],
) -> Bool {
  all(results, r -> settled(before, after, r))
}

/// The result `r` recorded: its task's entry moved on from its attempt.
pub fn settled[P, E](
  before: Dict[TaskId, Entry[P]],
  after: Dict[TaskId, Entry[P]],
  r: TaskResult[P, E],
) -> Bool {
  id := task_of(r).id
  match before.get(id) {
    Some(e) => after.get(id) == Some(after_attempt(e, r is Failed)),
    None => false,
  }
}

/// Where a task goes once its attempt is over: a failure back to Pending
/// while attempts are left, else Exhausted; a success or a skip to Done.
pub fn after_attempt[P](e: Entry[P], failed: Bool) -> Entry[P] {
  if !failed {
    Entry { ..e, status: Done }
  } else if e.attempts < e.max {
    Entry { ..e, status: Pending }
  } else {
    Entry { ..e, status: Exhausted }
  }
}

/// No task given back by none.
pub lemma unlocked_none[P](
  before: Dict[TaskId, Entry[P]],
  after: Dict[TaskId, Entry[P]],
)
  ensures all_unlocked(before, after, [])

/// Every one of `ids` given back (`unlocked`).
pub fn all_unlocked[P](
  before: Dict[TaskId, Entry[P]],
  after: Dict[TaskId, Entry[P]],
  ids: List[TaskId],
) -> Bool {
  all(ids, id -> unlocked(before, after, id))
}

/// The running task `id` given back: Pending with attempts left, else
/// Exhausted (never stuck pending without one).
pub fn unlocked[P](
  before: Dict[TaskId, Entry[P]],
  after: Dict[TaskId, Entry[P]],
  id: TaskId,
) -> Bool {
  match before.get(id) {
    Some(e) => after.get(id) == Some(after_attempt(e, true)),
    None => false,
  }
}
