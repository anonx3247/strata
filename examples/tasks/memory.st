// tasks/memory: the in-memory backend of `model`'s `Queue`, with the
// reference's SQLite semantics. Its model is its table, and `strata verify`
// proves each method against the trait's contracts through it.

from model use TaskId, WorkerId, Task, TaskAttempt, TaskResult, task_of,
  TaskPolicy, max_attempts, Queue, Failed, Succeeded, Skipped, Status, Entry,
  Pending, Running, Done, Exhausted, NotYours, holds, ids, after_attempt,
  lease_end, overdue, Worker, run_worker, held, tasks_kept, new_pending, all_in,
  all_locked, all_settled, all_unlocked, locked, settled, unlocked, locked_none

from std.time use Instant, Duration, seconds

from std.lemmas use frame_with, frame_without, frame_grows, with_reads,
  with_keeps

/// The tasks by id, the ids in the order they came (oldest first, for
/// claiming), and every recorded attempt. Each entry is under its task's
/// id, and `order` holds every key, so claiming, which walks `order`, sees
/// every task.
pub type MemQueue[P, E] = {
  policy: model.TaskPolicy,
  table: Dict[model.TaskId, model.Entry[P]],
  order: List[model.TaskId],
  history: List[Row[P, E]],
}
  where keyed(table) && listed(table, order)

/// One row of the reference `results` table.
pub type Row[P, E] = { attempt: Positive, result: model.TaskResult[P, E] }

/// A worker that behaves as scripted.
pub type Scripted = { behaviour: Behaviour }

// ──────────────────────── the reference test suite ─────────────────────────
// The safety properties are proven (the trait's invariants and laws); these
// are the reference's scenarios, as examples.

/// How a scripted worker answers.
pub type Behaviour =
  | AllSucceed
  | AllFail
  | DropOne

impl[P, E] model.Queue[P, E] for MemQueue[P, E] {
  model policy = self.policy
  model entries = self.table

  /// INSERT OR IGNORE: tasks whose id is already known are skipped.
  fn enqueue(mut self, tasks: List[model.Task[P]]) -> Natural {
    before := self.table
    mut added := 0
    mut seen := Set[String] {}
    mut i := 0
    assert model.tasks_kept(before, self.table) by kept_same(before)
    assert model.new_pending(
      before,
      self.table,
      model.max_attempts(self.policy),
    ) by pending_same(before, model.max_attempts(self.policy))
    assert known(self.table, tasks, 0) by known_none(self.table, tasks)
    assert seen == ids_upto(tasks, 0) by ids_none(tasks, seen)
    while i < len(tasks)
      invariant 0 <= i && i <= len(tasks)
      invariant added <= i
      invariant len(self.table) == len(before) + added
      invariant known(self.table, tasks, i)
      invariant seen == ids_upto(tasks, i)
      invariant self.table.excluding(seen) == before.excluding(seen)
      invariant model.tasks_kept(before, self.table)
      invariant model.new_pending(
        before,
        self.table,
        model.max_attempts(self.policy),
      )
      invariant added > 0 ==> some_new(before, tasks, i)
      decreases len(tasks) - i {
      t := tasks[i]
      assert ids_upto(tasks, i + 1) == seen.with(t.id) by {
        assert seen == ids_upto(tasks, i)
        ids_step(tasks, i)
      }
      if self.table.contains(t.id) {
        assert self.table.excluding(seen.with(t.id)) == before.excluding(seen.with(t.id)) by frame_grows(self.table, before, seen, t.id)
        assert known(self.table, tasks, i + 1) by known_step(self.table, tasks, i)
        assert added > 0 ==> some_new(before, tasks, i + 1) by some_new_kept(before, tasks, i, added)
        mut seen.insert(t.id)
        i += 1
        continue
      }
      e := model.Entry {
        task: t,
        status: model.Pending,
        attempts: 0,
        max: model.max_attempts(self.policy),
      }
      assert model.tasks_kept(before, self.table.with(t.id, e)) by kept_insert(before, self.table, t.id, e)
      assert model.new_pending(
        before,
        self.table.with(t.id, e),
        model.max_attempts(self.policy),
      ) by pending_insert(
        before,
        self.table,
        t.id,
        e,
        model.max_attempts(self.policy),
      )
      assert self.table.with(t.id, e).excluding(seen.with(t.id)) == before.excluding(seen.with(t.id)) by {
        frame_with(self.table, t.id, e, seen)
        frame_grows(self.table, before, seen, t.id)
      }
      assert known(self.table.with(t.id, e), tasks, i + 1) by known_insert(self.table, tasks, i, e)
      assert some_new(before, tasks, i + 1) by {
        assert model.tasks_kept(before, self.table)
        some_new_here(before, tasks, i)
      }
      assert listed(self.table, self.order + [t.id]) by listed_push(self.table, self.order, t.id)
      assert (self.order + [t.id]).contains(t.id) by pushed_contains(self.order, t.id)
      // (the id in `order` first: each key is in `order`)
      mut self.order.push(t.id)
      assert keyed(self.table.with(t.id, e)) by keyed_insert(self.table, t.id, e)
      assert listed(self.table.with(t.id, e), self.order) by listed_insert(self.table, self.order, t.id, e)
      mut self.table.insert(t.id, e)
      added += 1
      mut seen.insert(t.id)
      i += 1
    }
    assert all(tasks, t -> self.table.contains(t.id)) by known_all(self.table, tasks)
    assert model.all_in(before, tasks) ==> added == 0 by {
      assert added >= 0
      assert added > 0 ==> some_new(before, tasks, len(tasks))
      none_new(before, tasks)
    }
    assert self.table.excluding(tasks.map(t -> t.id)) == before.excluding(tasks.map(t -> t.id)) by frame_ids(self.table, before, tasks, seen)
    added
  }

  /// Pending tasks, oldest first, up to `limit`.
  fn claim(
    mut self,
    by: model.WorkerId,
    limit: Positive,
    now: Instant,
    lease: Duration,
  ) -> List[model.TaskAttempt[P]] {
    claim_in(mut self, by, limit, now, lease)
  }

  /// Every attempt is kept in the history.
  fn record(
    mut self,
    by: model.WorkerId,
    results: List[model.TaskResult[P, E]],
  ) -> Result[(), model.NotYours] {
    record_in(mut self, by, results)
  }

  /// Differs from the reference on purpose. The reference's `_release` sets
  /// the status back to `pending` even when the attempt it released was the
  /// last one. Since `_claim` only picks tasks with `attempts < max_attempts`,
  /// such a task stays `pending` forever: never retried, never marked
  /// `failed`. Here those tasks become Exhausted (`after_attempt`), as the
  /// trait's invariant demands of every implementation.
  fn release(
    mut self,
    by: model.WorkerId,
    attempts: List[model.TaskAttempt[P]],
  ) -> Result[(), model.NotYours] {
    release_in(mut self, by, attempts)
  }

  fn expire(mut self, now: Instant) -> List[model.TaskId] {
    gone := model.overdue(self.table, now)
    assert running_all(self.table, gone) by overdue_running(self.table, now)
    unlock_in(mut self, gone)
    gone
  }
}

/// A dict keeps its own tasks.
lemma kept_same[P](d: Dict[model.TaskId, model.Entry[P]])
  ensures model.tasks_kept(d, d)

/// A dict has no new entry of its own.
lemma pending_same[P](d: Dict[model.TaskId, model.Entry[P]], max: Positive)
  ensures model.new_pending(d, d, max)

/// The first `i` tasks are all keys of `d`.
fn known[P](
  d: Dict[model.TaskId, model.Entry[P]],
  tasks: List[model.Task[P]],
  i: Int,
) -> Bool {
  all(tasks[..i], t -> d.contains(t.id))
}

/// None of no task is known yet.
lemma known_none[P](
  d: Dict[model.TaskId, model.Entry[P]],
  tasks: List[model.Task[P]],
)
  ensures known(d, tasks, 0)

/// The ids of the first `i` tasks.
fn ids_upto[P](tasks: List[model.Task[P]], i: Int) -> Set[String] {
  set(tasks[..i].map(t -> t.id))
}

/// The ids of no task.
lemma ids_none[P](tasks: List[model.Task[P]], s: Set[String])
  requires (s == Set[String] {})
  ensures s == ids_upto(tasks, 0)

/// Some of the first `i` tasks is new to `d`.
fn some_new[P](
  d: Dict[model.TaskId, model.Entry[P]],
  tasks: List[model.Task[P]],
  i: Int,
) -> Bool {
  any(tasks[..i], t -> !d.contains(t.id))
}

/// The ids of one more task.
lemma ids_step[P](tasks: List[model.Task[P]], i: Int)
  requires 0 <= i && i < len(tasks)
  ensures ids_upto(tasks, i + 1) == ids_upto(tasks, i).with(tasks[i].id)

/// One more task known: it was a key already.
lemma known_step[P](
  d: Dict[model.TaskId, model.Entry[P]],
  tasks: List[model.Task[P]],
  i: Int,
)
  requires 0 <= i && i < len(tasks)
  requires known(d, tasks, i)
  requires d.contains(tasks[i].id)
  ensures known(d, tasks, i + 1)

/// Still some new task, or nothing added.
lemma some_new_kept[P](
  d: Dict[model.TaskId, model.Entry[P]],
  tasks: List[model.Task[P]],
  i: Int,
  added: Int,
)
  requires 0 <= i && i < len(tasks)
  requires added > 0 ==> some_new(d, tasks, i)
  ensures added > 0 ==> some_new(d, tasks, i + 1)

/// A new key keeps every task of `before`.
lemma kept_insert[P](
  before: Dict[model.TaskId, model.Entry[P]],
  d: Dict[model.TaskId, model.Entry[P]],
  k: model.TaskId,
  e: model.Entry[P],
)
  requires model.tasks_kept(before, d)
  requires !d.contains(k)
  ensures model.tasks_kept(before, d.with(k, e))

/// A new pending entry keeps every new entry pending.
lemma pending_insert[P](
  before: Dict[model.TaskId, model.Entry[P]],
  d: Dict[model.TaskId, model.Entry[P]],
  k: model.TaskId,
  e: model.Entry[P],
  max: Positive,
)
  requires model.new_pending(before, d, max)
  requires e.status == model.Pending && e.attempts == 0 && e.max == max
  ensures model.new_pending(before, d.with(k, e), max)

/// One more task known: it is the key written.
lemma known_insert[P](
  d: Dict[model.TaskId, model.Entry[P]],
  tasks: List[model.Task[P]],
  i: Int,
  e: model.Entry[P],
)
  requires 0 <= i && i < len(tasks)
  requires known(d, tasks, i)
  ensures known(d.with(tasks[i].id, e), tasks, i + 1)

/// A task new to `d` among the first `i + 1`.
lemma some_new_here[P](
  d: Dict[model.TaskId, model.Entry[P]],
  tasks: List[model.Task[P]],
  i: Int,
)
  requires 0 <= i && i < len(tasks)
  requires !d.contains(tasks[i].id)
  ensures some_new(d, tasks, i + 1)

/// `order` holds every key of `table`.
pub fn listed[P](
  table: Dict[model.TaskId, model.Entry[P]],
  order: List[model.TaskId],
) -> Bool {
  all(table.items(), (id, _) -> order.contains(id))
}

/// An id pushed onto the order keeps the table listed.
lemma listed_push[P](
  table: Dict[model.TaskId, model.Entry[P]],
  order: List[model.TaskId],
  k: model.TaskId,
)
  requires listed(table, order)
  ensures listed(table, order + [k])

/// Pushed, then in the list.
lemma pushed_contains(order: List[model.TaskId], k: model.TaskId)
  ensures (order + [k]).contains(k)

/// Each entry is under its task's id.
pub fn keyed[P](table: Dict[model.TaskId, model.Entry[P]]) -> Bool {
  all(table.items(), (id, e) -> e.task.id == id)
}

/// An entry under its task's id keeps the table keyed.
lemma keyed_insert[P](
  table: Dict[model.TaskId, model.Entry[P]],
  k: model.TaskId,
  e: model.Entry[P],
)
  requires keyed(table)
  requires e.task.id == k
  ensures keyed(table.with(k, e))

/// A key in the order keeps the table listed when written.
lemma listed_insert[P](
  table: Dict[model.TaskId, model.Entry[P]],
  order: List[model.TaskId],
  k: model.TaskId,
  e: model.Entry[P],
)
  requires listed(table, order)
  requires order.contains(k)
  ensures listed(table.with(k, e), order)

/// Every task known.
lemma known_all[P](
  d: Dict[model.TaskId, model.Entry[P]],
  tasks: List[model.Task[P]],
)
  requires known(d, tasks, len(tasks))
  ensures all(tasks, t -> d.contains(t.id))

/// All tasks in `d`: none is new.
lemma none_new[P](
  d: Dict[model.TaskId, model.Entry[P]],
  tasks: List[model.Task[P]],
)
  ensures model.all_in(d, tasks) ==> !some_new(d, tasks, len(tasks))

/// A frame over every task's id.
lemma frame_ids[P](
  a: Dict[model.TaskId, model.Entry[P]],
  b: Dict[model.TaskId, model.Entry[P]],
  tasks: List[model.Task[P]],
  seen: Set[String],
)
  requires seen == ids_upto(tasks, len(tasks))
  requires a.excluding(seen) == b.excluding(seen)
  ensures a.excluding(tasks.map(t -> t.id)) == b.excluding(tasks.map(t -> t.id))

/// `claim`'s work on the queue `q`.
fn claim_in[P, E](
  mut q: MemQueue[P, E],
  by: model.WorkerId,
  limit: Positive,
  now: Instant,
  lease: Duration,
) -> List[model.TaskAttempt[P]]
  ensures len(it) <= limit
  ensures it.map(a -> a.task.id).unique()
  ensures model.all_locked(
    old q.table,
    q.table,
    it,
    by,
    model.lease_end(now, lease),
  )
  ensures q.table.excluding(it.map(a -> a.task.id)) == (old q.table).excluding(it.map(a -> a.task.id))
  ensures q.policy == old q.policy
  ensures model.tasks_kept(old q.table, q.table)
  ensures model.new_pending(
    old q.table,
    q.table,
    model.max_attempts(q.policy),
  ) {
  until := model.lease_end(now, lease)
  before := q.table
  policy := q.policy
  n := len(q.order)
  max := model.max_attempts(q.policy)
  mut got := []
  mut i := 0
  assert model.all_locked(before, q.table, got, by, until) by locked_empty(before, q.table, got, by, until)
  assert model.tasks_kept(before, q.table) by kept_same(before)
  assert model.new_pending(before, q.table, max) by pending_same(before, max)
  assert q.table.excluding(got_ids(got)) == before.excluding(got_ids(got))
  while i < len(q.order) && len(got) < limit
    invariant 0 <= i && i <= len(q.order)
    invariant len(q.order) == n
    invariant q.policy == policy
    invariant len(got) <= limit
    invariant got.map(x -> x.task.id).unique()
    invariant q.table.excluding(got_ids(got)) == before.excluding(got_ids(got))
    invariant model.all_locked(before, q.table, got, by, until)
    invariant model.tasks_kept(before, q.table)
    invariant model.new_pending(before, q.table, max)
    decreases len(q.order) - i {
    claim_step(mut q, mut got, before, i, by, until, max, limit)
    i += 1
  }
  assert q.table.excluding(got.map(x -> x.task.id)) == before.excluding(got.map(x -> x.task.id)) by frame_got(q.table, before, got, got_ids(got))
  got
}

/// No attempt locked yet.
lemma locked_empty[P](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  got: List[model.TaskAttempt[P]],
  by: model.WorkerId,
  until: Instant,
)
  requires len(got) == 0
  ensures model.all_locked(before, after, got, by, until)

/// The ids of some attempts.
fn got_ids[P](got: List[model.TaskAttempt[P]]) -> Set[String] {
  set(got.map(a -> a.task.id))
}

/// One pass of `claim`'s loop: the task at `i` added to `got` if it is
/// pending.
fn claim_step[P, E](
  mut q: MemQueue[P, E],
  mut got: List[model.TaskAttempt[P]],
  before: Dict[model.TaskId, model.Entry[P]],
  i: Int,
  by: model.WorkerId,
  until: Instant,
  max: Positive,
  limit: Positive,
)
  requires 0 <= i && i < len(q.order)
  requires len(got) < limit
  requires got.map(x -> x.task.id).unique()
  requires q.table.excluding(got_ids(got)) == before.excluding(got_ids(got))
  requires model.all_locked(before, q.table, got, by, until)
  requires model.tasks_kept(before, q.table)
  requires model.new_pending(before, q.table, max)
  ensures len(q.order) == old len(q.order)
  ensures q.policy == old q.policy
  ensures len(got) <= limit
  ensures got.map(x -> x.task.id).unique()
  ensures q.table.excluding(got_ids(got)) == before.excluding(got_ids(got))
  ensures model.all_locked(before, q.table, got, by, until)
  ensures model.tasks_kept(before, q.table)
  ensures model.new_pending(before, q.table, max) {
  id := q.order[i]
  match q.table.get(id) {
    Some(e) => if e.status == model.Pending && e.task.id == id {
      lock_one(mut q, mut got, before, id, e, by, until, max)
      return
    },
    None => (),
  }
}

/// One pending task locked for `by`, its attempt added to `got`: a step of
/// `claim`.
fn lock_one[P, E](
  mut q: MemQueue[P, E],
  mut got: List[model.TaskAttempt[P]],
  before: Dict[model.TaskId, model.Entry[P]],
  id: model.TaskId,
  e: model.Entry[P],
  by: model.WorkerId,
  until: Instant,
  max: Positive,
)
  requires q.order.contains(id)
  requires q.table.get(id) == Some(e)
  requires e.status == model.Pending && e.task.id == id
  requires got.map(x -> x.task.id).unique()
  requires q.table.excluding(got_ids(got)) == before.excluding(got_ids(got))
  requires model.all_locked(before, q.table, got, by, until)
  requires model.tasks_kept(before, q.table)
  requires model.new_pending(before, q.table, max)
  ensures len(got) == old len(got) + 1
  ensures q.order == old q.order
  ensures q.policy == old q.policy
  ensures got.map(x -> x.task.id).unique()
  ensures q.table.excluding(got_ids(got)) == before.excluding(got_ids(got))
  ensures model.all_locked(before, q.table, got, by, until)
  ensures model.tasks_kept(before, q.table)
  ensures model.new_pending(before, q.table, max) {
  seen := got_ids(got)
  ne := model.Entry {
    ..e,
    status: model.Running { by, until },
    attempts: e.attempts + 1,
  }
  a := model.TaskAttempt { task: e.task, attempt: e.attempts + 1 }
  assert !seen.contains(id) by {
    assert seen == got_ids(got)
    not_claimed(before, q.table, got, by, until, id)
  }
  assert before.get(id) == Some(e) by frame_reads(q.table, before, seen, id)
  assert q.table.with(id, ne).get(id) == Some(ne) by with_reads(q.table, id, ne)
  assert model.locked(before, q.table.with(id, ne), a, by, until) by {
    assert before.get(id) == Some(e)
  }
  assert model.all_locked(before, q.table.with(id, ne), got, by, until) by locked_insert(before, q.table, got, by, until, id, ne)
  assert model.all_locked(
    before,
    q.table.with(id, ne),
    got + [a],
    by,
    until,
  ) by locked_push(before, q.table.with(id, ne), got, a, by, until)
  assert model.tasks_kept(before, q.table.with(id, ne)) by kept_update(before, q.table, id, ne)
  assert model.new_pending(before, q.table.with(id, ne), max) by pending_update(before, q.table, id, ne, max)
  assert q.table.with(id, ne).excluding(seen.with(id)) == before.excluding(seen.with(id)) by outside_step(q.table, before, seen, id, ne)
  assert got_ids(got + [a]) == seen.with(id) by {
    assert seen == got_ids(got)
    got_step(got, a)
  }
  assert q.table.with(id, ne).excluding(got_ids(got + [a])) == before.excluding(got_ids(got + [a]))
  assert (got + [a]).map(x -> x.task.id).unique() by unique_push(got, a)
  assert keyed(q.table.with(id, ne)) by keyed_insert(q.table, id, ne)
  assert listed(q.table.with(id, ne), q.order) by listed_insert(q.table, q.order, id, ne)
  mut q.table.insert(id, ne)
  got += [a]
}

/// A task still pending is not among the locked attempts: those run.
lemma not_claimed[P](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  got: List[model.TaskAttempt[P]],
  by: model.WorkerId,
  until: Instant,
  k: model.TaskId,
)
  requires model.all_locked(before, after, got, by, until)
  requires match after.get(k) {
    Some(e) => e.status == model.Pending,
    None => false,
  }
  ensures !got_ids(got).contains(k)

/// Dicts equal outside `s` read the same at a key outside it.
lemma frame_reads[P](
  a: Dict[model.TaskId, model.Entry[P]],
  b: Dict[model.TaskId, model.Entry[P]],
  s: Set[String],
  k: model.TaskId,
)
  requires a.excluding(s) == b.excluding(s)
  requires !s.contains(k)
  ensures a.get(k) == b.get(k)

/// A write under a key no attempt names keeps them locked.
lemma locked_insert[P](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  got: List[model.TaskAttempt[P]],
  by: model.WorkerId,
  until: Instant,
  k: model.TaskId,
  e: model.Entry[P],
)
  requires model.all_locked(before, after, got, by, until)
  requires !got_ids(got).contains(k)
  ensures model.all_locked(before, after.with(k, e), got, by, until)

/// One more locked attempt.
lemma locked_push[P](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  got: List[model.TaskAttempt[P]],
  a: model.TaskAttempt[P],
  by: model.WorkerId,
  until: Instant,
)
  requires model.all_locked(before, after, got, by, until)
  requires model.locked(before, after, a, by, until)
  ensures model.all_locked(before, after, got + [a], by, until)

/// A write at a key, with the task there, keeps the tasks.
lemma kept_update[P](
  before: Dict[model.TaskId, model.Entry[P]],
  d: Dict[model.TaskId, model.Entry[P]],
  k: model.TaskId,
  e: model.Entry[P],
)
  requires model.tasks_kept(before, d)
  requires match d.get(k) {
    Some(x) => x.task == e.task,
    None => false,
  }
  ensures model.tasks_kept(before, d.with(k, e))

/// A write at a key `before` has adds no new entry.
lemma pending_update[P](
  before: Dict[model.TaskId, model.Entry[P]],
  d: Dict[model.TaskId, model.Entry[P]],
  k: model.TaskId,
  e: model.Entry[P],
  max: Positive,
)
  requires model.new_pending(before, d, max)
  requires before.contains(k)
  ensures model.new_pending(before, d.with(k, e), max)

/// A write at `k` keeps the agreement outside the keys and `k`.
lemma outside_step[P](
  a: Dict[model.TaskId, model.Entry[P]],
  b: Dict[model.TaskId, model.Entry[P]],
  s: Set[String],
  k: model.TaskId,
  e: model.Entry[P],
)
  requires a.excluding(s) == b.excluding(s)
  ensures a.with(k, e).excluding(s.with(k)) == b.excluding(s.with(k)) {
  assert a.excluding(s) == b.excluding(s)
  frame_with(a, k, e, s)
  frame_grows(a, b, s, k)
}

/// A pushed attempt adds its id.
lemma got_step[P](got: List[model.TaskAttempt[P]], a: model.TaskAttempt[P])
  ensures got_ids(got + [a]) == got_ids(got).with(a.task.id)

/// A pushed attempt with a new id keeps the ids unique.
lemma unique_push[P](got: List[model.TaskAttempt[P]], a: model.TaskAttempt[P])
  requires got.map(x -> x.task.id).unique()
  requires !got_ids(got).contains(a.task.id)
  ensures (got + [a]).map(x -> x.task.id).unique()

/// The frame by the attempts' ids, from the frame by their set.
lemma frame_got[P](
  a: Dict[model.TaskId, model.Entry[P]],
  b: Dict[model.TaskId, model.Entry[P]],
  got: List[model.TaskAttempt[P]],
  seen: Set[String],
)
  requires seen == got_ids(got)
  requires a.excluding(seen) == b.excluding(seen)
  ensures a.excluding(got.map(x -> x.task.id)) == b.excluding(got.map(x -> x.task.id))

/// `record`'s work on the queue `q`.
fn record_in[P, E](
  mut q: MemQueue[P, E],
  by: model.WorkerId,
  results: List[model.TaskResult[P, E]],
) -> Result[(), model.NotYours]
  ensures it is Ok == (model.held(old q.table, by, model.ids(results))
    && model.ids(results).unique())
  ensures it is Ok ==> model.all_settled(old q.table, q.table, results)
  ensures it is Ok ==> q.table.excluding(model.ids(results)) == (old q.table).excluding(model.ids(results))
  ensures it is Err ==> q.table == old q.table
  ensures q.policy == old q.policy
  ensures model.tasks_kept(old q.table, q.table)
  ensures model.new_pending(
    old q.table,
    q.table,
    model.max_attempts(q.policy),
  ) {
  max := model.max_attempts(q.policy)
  if !model.held(q.table, by, model.ids(results))
    || !model.ids(results).unique() {
    assert model.tasks_kept(q.table, q.table) by kept_same(q.table)
    assert model.new_pending(q.table, q.table, max) by pending_same(q.table, max)
    return Err(model.NotYours {
      ids: model.ids(results).filter(id -> !model.holds(q.table, by, id)),
    })
  }
  before := q.table
  policy := q.policy
  mut i := 0
  assert q.table.excluding(done_ids(results, 0)) == before.excluding(done_ids(results, 0))
  assert settled_upto(before, q.table, results, 0) by settled_upto_none(before, q.table, results)
  assert model.tasks_kept(before, q.table) by kept_same(before)
  assert model.new_pending(before, q.table, max) by pending_same(before, max)
  while i < len(results)
    invariant 0 <= i && i <= len(results)
    invariant q.policy == policy
    invariant q.table.excluding(done_ids(results, i)) == before.excluding(done_ids(results, i))
    invariant settled_upto(before, q.table, results, i)
    invariant model.tasks_kept(before, q.table)
    invariant model.new_pending(before, q.table, max)
    decreases len(results) - i {
    record_step(mut q, results, before, i, by, max)
    i += 1
  }
  assert model.all_settled(before, q.table, results) by settled_every(before, q.table, results)
  assert q.table.excluding(model.ids(results)) == before.excluding(model.ids(results)) by outside_done(q.table, before, results)
  Ok(())
}

/// The ids of the first `i` results.
fn done_ids[P, E](
  results: List[model.TaskResult[P, E]],
  i: Int,
) -> Set[String] {
  set(results[..i].map(r -> model.task_of(r).id))
}

/// The first `i` results are recorded (`settled`).
fn settled_upto[P, E](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  results: List[model.TaskResult[P, E]],
  i: Int,
) -> Bool {
  all(results[..i], r -> model.settled(before, after, r))
}

/// No result recorded yet.
lemma settled_upto_none[P, E](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  results: List[model.TaskResult[P, E]],
)
  ensures settled_upto(before, after, results, 0)

/// One pass of `record`'s loop: the result at `i` recorded.
fn record_step[P, E](
  mut q: MemQueue[P, E],
  results: List[model.TaskResult[P, E]],
  before: Dict[model.TaskId, model.Entry[P]],
  i: Int,
  by: model.WorkerId,
  max: Positive,
)
  requires 0 <= i && i < len(results)
  requires model.ids(results).unique()
  requires model.held(before, by, model.ids(results))
  requires q.table.excluding(done_ids(results, i)) == before.excluding(done_ids(results, i))
  requires settled_upto(before, q.table, results, i)
  requires model.tasks_kept(before, q.table)
  requires model.new_pending(before, q.table, max)
  ensures q.policy == old q.policy
  ensures q.table.excluding(done_ids(results, i + 1)) == before.excluding(done_ids(results, i + 1))
  ensures settled_upto(before, q.table, results, i + 1)
  ensures model.tasks_kept(before, q.table)
  ensures model.new_pending(before, q.table, max) {
  id := model.task_of(results[i]).id
  assert !done_ids(results, i).contains(id) by done_fresh(results, i)
  assert model.holds(before, by, id) by {
    held_at(before, by, model.ids(results), i)
    ids_at(results, i)
  }
  assert match before.get(id) {
    Some(e) => e.status is model.Running && e.attempts >= 1,
    None => false,
  } by {
    assert model.holds(before, by, id)
  }
  assert q.table.get(id) == before.get(id) by frame_reads(q.table, before, done_ids(results, i), id)
  match q.table.get(id) {
    Some(e) => settle_one(mut q, results, before, i, max, e, id),
    None => {
      assert false
    },
  }
}

/// With every id once, the next result's id is not among the first `i`.
lemma done_fresh[P, E](results: List[model.TaskResult[P, E]], i: Int)
  requires 0 <= i && i < len(results)
  requires model.ids(results).unique()
  ensures !done_ids(results, i).contains(model.task_of(results[i]).id)

/// Each of the ids is held.
lemma held_at[P](
  es: Dict[model.TaskId, model.Entry[P]],
  by: model.WorkerId,
  ids: List[model.TaskId],
  i: Int,
)
  requires model.held(es, by, ids)
  requires 0 <= i && i < len(ids)
  ensures model.holds(es, by, ids[i])

/// The ids of the results, by index.
lemma ids_at[P, E](results: List[model.TaskResult[P, E]], i: Int)
  requires 0 <= i && i < len(results)
  ensures model.ids(results)[i] == model.task_of(results[i]).id

/// The result at `i` recorded, its entry `e` found: a step of `record`.
fn settle_one[P, E](
  mut q: MemQueue[P, E],
  results: List[model.TaskResult[P, E]],
  before: Dict[model.TaskId, model.Entry[P]],
  i: Int,
  max: Positive,
  e: model.Entry[P],
  id: model.TaskId,
)
  requires 0 <= i && i < len(results)
  requires model.ids(results).unique()
  requires id == model.task_of(results[i]).id
  requires q.table.get(id) == Some(e)
  requires before.get(id) == Some(e)
  requires e.status is model.Running && e.attempts >= 1
  requires q.table.excluding(done_ids(results, i)) == before.excluding(done_ids(results, i))
  requires settled_upto(before, q.table, results, i)
  requires model.tasks_kept(before, q.table)
  requires model.new_pending(before, q.table, max)
  ensures q.policy == old q.policy
  ensures q.table.excluding(done_ids(results, i + 1)) == before.excluding(done_ids(results, i + 1))
  ensures settled_upto(before, q.table, results, i + 1)
  ensures model.tasks_kept(before, q.table)
  ensures model.new_pending(before, q.table, max) {
  r := results[i]
  mut q.history.push(Row { attempt: e.attempts, result: r })
  done := done_ids(results, i)
  v := model.after_attempt(e, r is model.Failed)
  assert v.task == e.task by after_task(e, r is model.Failed)
  assert e.task.id == id by keyed_at(q.table, id)
  assert q.table.with(id, v).get(id) == Some(v) by with_reads(q.table, id, v)
  assert model.settled(before, q.table.with(id, v), r) by {
    assert before.get(id) == Some(e)
  }
  assert !done.contains(id) by {
    assert done == done_ids(results, i)
    done_fresh(results, i)
  }
  assert settled_upto(before, q.table.with(id, v), results, i) by settled_insert(before, q.table, results, i, id, v)
  assert settled_upto(before, q.table.with(id, v), results, i + 1) by settled_push(before, q.table.with(id, v), results, i)
  assert model.tasks_kept(before, q.table.with(id, v)) by kept_update(before, q.table, id, v)
  assert model.new_pending(before, q.table.with(id, v), max) by pending_update(before, q.table, id, v, max)
  assert q.table.with(id, v).excluding(done.with(id)) == before.excluding(done.with(id)) by outside_step(q.table, before, done, id, v)
  assert done_ids(results, i + 1) == done.with(id) by {
    assert done == done_ids(results, i)
    done_step(results, i)
  }
  assert q.table.with(id, v).excluding(done_ids(results, i + 1)) == before.excluding(done_ids(results, i + 1))
  assert keyed(q.table.with(id, v)) by keyed_insert(q.table, id, v)
  assert listed(q.table.with(id, v), q.order) by {
    listed_at(q.table, q.order, id)
    listed_insert(q.table, q.order, id, v)
  }
  mut q.table.insert(id, v)
}

/// An attempt moves the entry on with its task.
lemma after_task[P](e: model.Entry[P], failed: Bool)
  ensures model.after_attempt(e, failed).task == e.task

/// An entry is under its task's id.
lemma keyed_at[P](table: Dict[model.TaskId, model.Entry[P]], k: model.TaskId)
  requires keyed(table)
  ensures match table.get(k) {
    Some(e) => e.task.id == k,
    None => true,
  }

/// A write under a key no recorded result names keeps them recorded.
lemma settled_insert[P, E](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  results: List[model.TaskResult[P, E]],
  i: Int,
  k: model.TaskId,
  e: model.Entry[P],
)
  requires 0 <= i && i <= len(results)
  requires settled_upto(before, after, results, i)
  requires !done_ids(results, i).contains(k)
  ensures settled_upto(before, after.with(k, e), results, i)

/// One more result recorded.
lemma settled_push[P, E](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  results: List[model.TaskResult[P, E]],
  i: Int,
)
  requires 0 <= i && i < len(results)
  requires settled_upto(before, after, results, i)
  requires model.settled(before, after, results[i])
  ensures settled_upto(before, after, results, i + 1)

/// The ids of one more result.
lemma done_step[P, E](results: List[model.TaskResult[P, E]], i: Int)
  requires 0 <= i && i < len(results)
  ensures done_ids(results, i + 1) == done_ids(results, i).with(model.task_of(results[i]).id)

/// A key of the table is in the order.
lemma listed_at[P](
  table: Dict[model.TaskId, model.Entry[P]],
  order: List[model.TaskId],
  k: model.TaskId,
)
  requires listed(table, order)
  requires table.contains(k)
  ensures order.contains(k)

/// Every result recorded.
lemma settled_every[P, E](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  results: List[model.TaskResult[P, E]],
)
  requires settled_upto(before, after, results, len(results))
  ensures model.all_settled(before, after, results)

/// The frame by the results' ids, from the agreement outside their set.
lemma outside_done[P, E](
  a: Dict[model.TaskId, model.Entry[P]],
  b: Dict[model.TaskId, model.Entry[P]],
  results: List[model.TaskResult[P, E]],
)
  requires a.excluding(done_ids(results, len(results))) == b.excluding(done_ids(results, len(results)))
  ensures a.excluding(model.ids(results)) == b.excluding(model.ids(results))

/// `release`'s work on the queue `q`.
fn release_in[P, E](
  mut q: MemQueue[P, E],
  by: model.WorkerId,
  attempts: List[model.TaskAttempt[P]],
) -> Result[(), model.NotYours]
  ensures it is Ok == model.held(old q.table, by, attempts.map(a -> a.task.id))
  ensures it is Ok ==> model.all_unlocked(
    old q.table,
    q.table,
    attempts.map(a -> a.task.id),
  )
  ensures it is Ok ==> q.table.excluding(attempts.map(a -> a.task.id)) == (old q.table).excluding(attempts.map(a -> a.task.id))
  ensures it is Err ==> q.table == old q.table
  ensures q.policy == old q.policy
  ensures model.tasks_kept(old q.table, q.table)
  ensures model.new_pending(
    old q.table,
    q.table,
    model.max_attempts(q.policy),
  ) {
  ids := attempts.map(a -> a.task.id)
  if !model.held(q.table, by, ids) {
    assert model.tasks_kept(q.table, q.table) by kept_same(q.table)
    assert model.new_pending(
      q.table,
      q.table,
      model.max_attempts(q.policy),
    ) by pending_same(q.table, model.max_attempts(q.policy))
    return Err(model.NotYours {
      ids: ids.filter(id -> !model.holds(q.table, by, id)),
    })
  }
  assert running_all(q.table, ids) by held_running(q.table, by, ids)
  unlock_in(mut q, ids)
  Ok(())
}

/// Every one of `ids` is running.
fn running_all[P](
  es: Dict[model.TaskId, model.Entry[P]],
  ids: List[model.TaskId],
) -> Bool {
  all(ids, id -> is_running(es, id))
}

/// Task `id` is running.
fn is_running[P](
  es: Dict[model.TaskId, model.Entry[P]],
  id: model.TaskId,
) -> Bool {
  match es.get(id) {
    Some(e) => e.status is model.Running,
    None => false,
  }
}

/// A held task is running.
lemma held_running[P](
  es: Dict[model.TaskId, model.Entry[P]],
  by: model.WorkerId,
  ids: List[model.TaskId],
)
  requires model.held(es, by, ids)
  ensures running_all(es, ids)

/// Give back every running task of `ids` (each once).
fn unlock_in[P, E](mut q: MemQueue[P, E], ids: List[model.TaskId])
  requires running_all(q.table, ids)
  ensures model.all_unlocked(old q.table, q.table, ids)
  ensures q.table.excluding(ids) == (old q.table).excluding(ids)
  ensures q.policy == old q.policy
  ensures model.tasks_kept(old q.table, q.table)
  ensures model.new_pending(
    old q.table,
    q.table,
    model.max_attempts(q.policy),
  ) {
  before := q.table
  policy := q.policy
  max := model.max_attempts(q.policy)
  mut i := 0
  assert q.table.excluding(id_set(ids, 0)) == before.excluding(id_set(ids, 0))
  assert unlocked_upto(before, q.table, ids, 0) by unlocked_upto_none(before, q.table, ids)
  assert model.tasks_kept(before, q.table) by kept_same(before)
  assert model.new_pending(before, q.table, max) by pending_same(before, max)
  while i < len(ids)
    invariant 0 <= i && i <= len(ids)
    invariant q.policy == policy
    invariant q.table.excluding(id_set(ids, i)) == before.excluding(id_set(ids, i))
    invariant unlocked_upto(before, q.table, ids, i)
    invariant model.tasks_kept(before, q.table)
    invariant model.new_pending(before, q.table, max)
    decreases len(ids) - i {
    unlock_step(mut q, ids, before, i, max)
    i += 1
  }
  assert model.all_unlocked(before, q.table, ids) by unlocked_every(before, q.table, ids)
  assert q.table.excluding(ids) == before.excluding(ids) by outside_ids(q.table, before, ids)
}

/// The first `i` ids.
fn id_set(ids: List[model.TaskId], i: Int) -> Set[String] {
  set(ids[..i])
}

/// The first `i` ids given back (`unlocked`).
fn unlocked_upto[P](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  ids: List[model.TaskId],
  i: Int,
) -> Bool {
  all(ids[..i], id -> model.unlocked(before, after, id))
}

/// None given back yet.
lemma unlocked_upto_none[P](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  ids: List[model.TaskId],
)
  ensures unlocked_upto(before, after, ids, 0)

/// One pass of `unlock_in`'s loop: the id at `i` given back, unless it was
/// already.
fn unlock_step[P, E](
  mut q: MemQueue[P, E],
  ids: List[model.TaskId],
  before: Dict[model.TaskId, model.Entry[P]],
  i: Int,
  max: Positive,
)
  requires 0 <= i && i < len(ids)
  requires running_all(before, ids)
  requires q.table.excluding(id_set(ids, i)) == before.excluding(id_set(ids, i))
  requires unlocked_upto(before, q.table, ids, i)
  requires model.tasks_kept(before, q.table)
  requires model.new_pending(before, q.table, max)
  ensures q.policy == old q.policy
  ensures q.table.excluding(id_set(ids, i + 1)) == before.excluding(id_set(ids, i + 1))
  ensures unlocked_upto(before, q.table, ids, i + 1)
  ensures model.tasks_kept(before, q.table)
  ensures model.new_pending(before, q.table, max) {
  id := ids[i]
  if is_running(q.table, id) {
    assert match q.table.get(id) {
      Some(e) => e.status is model.Running,
      None => false,
    } by {
      assert is_running(q.table, id)
    }
    match q.table.get(id) {
      Some(e) => unlock_one(mut q, ids, before, i, max, id, e),
      None => {
        assert false
      },
    }
    return
  }
  assert unlocked_upto(before, q.table, ids, i + 1) by skip_step(before, q.table, ids, i)
  assert q.table.excluding(id_set(ids, i + 1)) == before.excluding(id_set(ids, i + 1)) by skip_step(before, q.table, ids, i)
}

/// The running entry `e` of the id at `i` given back: a step of `unlock_in`.
fn unlock_one[P, E](
  mut q: MemQueue[P, E],
  ids: List[model.TaskId],
  before: Dict[model.TaskId, model.Entry[P]],
  i: Int,
  max: Positive,
  id: model.TaskId,
  e: model.Entry[P],
)
  requires 0 <= i && i < len(ids)
  requires id == ids[i]
  requires q.table.get(id) == Some(e)
  requires e.status is model.Running
  requires q.table.excluding(id_set(ids, i)) == before.excluding(id_set(ids, i))
  requires unlocked_upto(before, q.table, ids, i)
  requires model.tasks_kept(before, q.table)
  requires model.new_pending(before, q.table, max)
  ensures q.policy == old q.policy
  ensures q.table.excluding(id_set(ids, i + 1)) == before.excluding(id_set(ids, i + 1))
  ensures unlocked_upto(before, q.table, ids, i + 1)
  ensures model.tasks_kept(before, q.table)
  ensures model.new_pending(before, q.table, max) {
  done := id_set(ids, i)
  v := model.after_attempt(e, true)
  assert is_running(q.table, id) by {
    assert q.table.get(id) == Some(e)
  }
  assert !done.contains(id) by {
    assert done == id_set(ids, i)
    fresh_if_running(before, q.table, ids, i, id)
  }
  assert before.get(id) == Some(e) by frame_reads(q.table, before, done, id)
  assert v.task == e.task by after_task(e, true)
  assert e.task.id == id by keyed_at(q.table, id)
  assert q.table.with(id, v).get(id) == Some(v) by with_reads(q.table, id, v)
  assert model.unlocked(before, q.table.with(id, v), id) by {
    assert before.get(id) == Some(e)
  }
  assert unlocked_upto(before, q.table.with(id, v), ids, i) by unlocked_insert(before, q.table, ids, i, id, v)
  assert unlocked_upto(before, q.table.with(id, v), ids, i + 1) by unlocked_push(before, q.table.with(id, v), ids, i)
  assert model.tasks_kept(before, q.table.with(id, v)) by kept_update(before, q.table, id, v)
  assert model.new_pending(before, q.table.with(id, v), max) by pending_update(before, q.table, id, v, max)
  assert q.table.with(id, v).excluding(done.with(id)) == before.excluding(done.with(id)) by outside_step(q.table, before, done, id, v)
  assert id_set(ids, i + 1) == done.with(id) by {
    assert done == id_set(ids, i)
    id_set_step(ids, i)
  }
  assert q.table.with(id, v).excluding(id_set(ids, i + 1)) == before.excluding(id_set(ids, i + 1))
  assert keyed(q.table.with(id, v)) by keyed_insert(q.table, id, v)
  assert listed(q.table.with(id, v), q.order) by {
    listed_at(q.table, q.order, id)
    listed_insert(q.table, q.order, id, v)
  }
  mut q.table.insert(id, v)
}

/// A task running now was not given back yet.
lemma fresh_if_running[P](
  before: Dict[model.TaskId, model.Entry[P]],
  table: Dict[model.TaskId, model.Entry[P]],
  ids: List[model.TaskId],
  i: Int,
  id: model.TaskId,
)
  requires 0 <= i && i <= len(ids)
  requires unlocked_upto(before, table, ids, i)
  requires is_running(table, id)
  ensures !id_set(ids, i).contains(id) {
  if id_set(ids, i).contains(id) {
    unlocked_seen(before, table, ids, i, id)
    unlocked_not_running(before, table, id)
  }
}

/// An id among the first `i` is given back.
lemma unlocked_seen[P](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  ids: List[model.TaskId],
  i: Int,
  k: model.TaskId,
)
  requires 0 <= i && i <= len(ids)
  requires unlocked_upto(before, after, ids, i)
  requires id_set(ids, i).contains(k)
  ensures model.unlocked(before, after, k)

/// A task given back is not running.
lemma unlocked_not_running[P](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  id: model.TaskId,
)
  requires model.unlocked(before, after, id)
  ensures !is_running(after, id)

/// A write under a key not among the first `i` keeps them given back.
lemma unlocked_insert[P](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  ids: List[model.TaskId],
  i: Int,
  k: model.TaskId,
  e: model.Entry[P],
)
  requires 0 <= i && i <= len(ids)
  requires unlocked_upto(before, after, ids, i)
  requires !id_set(ids, i).contains(k)
  ensures unlocked_upto(before, after.with(k, e), ids, i)

/// One more given back.
lemma unlocked_push[P](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  ids: List[model.TaskId],
  i: Int,
)
  requires 0 <= i && i < len(ids)
  requires unlocked_upto(before, after, ids, i)
  requires model.unlocked(before, after, ids[i])
  ensures unlocked_upto(before, after, ids, i + 1)

/// One more id.
lemma id_set_step(ids: List[model.TaskId], i: Int)
  requires 0 <= i && i < len(ids)
  ensures id_set(ids, i + 1) == id_set(ids, i).with(ids[i])

/// The id at `i` was given back already, so the table stays: the loop's
/// invariants hold one further.
lemma skip_step[P](
  before: Dict[model.TaskId, model.Entry[P]],
  table: Dict[model.TaskId, model.Entry[P]],
  ids: List[model.TaskId],
  i: Int,
)
  requires 0 <= i && i < len(ids)
  requires running_all(before, ids)
  requires table.excluding(id_set(ids, i)) == before.excluding(id_set(ids, i))
  requires unlocked_upto(before, table, ids, i)
  requires !is_running(table, ids[i])
  ensures table.excluding(id_set(ids, i + 1)) == before.excluding(id_set(ids, i + 1))
  ensures unlocked_upto(before, table, ids, i + 1) {
  running_at(before, ids, i)
  seen_if_moved(before, table, id_set(ids, i), ids[i])
  unlocked_seen(before, table, ids, i, ids[i])
  unlocked_push(before, table, ids, i)
  outside_more(table, before, id_set(ids, i), ids[i])
  id_set_step(ids, i)
}

/// Each of `ids` is running.
lemma running_at[P](
  es: Dict[model.TaskId, model.Entry[P]],
  ids: List[model.TaskId],
  i: Int,
)
  requires running_all(es, ids)
  requires 0 <= i && i < len(ids)
  ensures is_running(es, ids[i])

/// A task running before and not now was among the ids written.
lemma seen_if_moved[P](
  before: Dict[model.TaskId, model.Entry[P]],
  table: Dict[model.TaskId, model.Entry[P]],
  s: Set[String],
  id: model.TaskId,
)
  requires table.excluding(s) == before.excluding(s)
  requires is_running(before, id)
  requires !is_running(table, id)
  ensures s.contains(id) {
  if !s.contains(id) {
    frame_reads(table, before, s, id)
  }
}

/// Agreement outside `s` holds outside `s` and `k`.
lemma outside_more[P](
  a: Dict[model.TaskId, model.Entry[P]],
  b: Dict[model.TaskId, model.Entry[P]],
  s: Set[String],
  k: model.TaskId,
)
  requires a.excluding(s) == b.excluding(s)
  ensures a.excluding(s.with(k)) == b.excluding(s.with(k)) {
  assert a.excluding(s) == b.excluding(s)
  frame_grows(a, b, s, k)
}

/// Every id given back.
lemma unlocked_every[P](
  before: Dict[model.TaskId, model.Entry[P]],
  after: Dict[model.TaskId, model.Entry[P]],
  ids: List[model.TaskId],
)
  requires unlocked_upto(before, after, ids, len(ids))
  ensures model.all_unlocked(before, after, ids)

/// The frame by the ids, from the agreement outside their set.
lemma outside_ids[P](
  a: Dict[model.TaskId, model.Entry[P]],
  b: Dict[model.TaskId, model.Entry[P]],
  ids: List[model.TaskId],
)
  requires a.excluding(id_set(ids, len(ids))) == b.excluding(id_set(ids, len(ids)))
  ensures a.excluding(ids) == b.excluding(ids) {
  assert a.excluding(id_set(ids, len(ids))) == b.excluding(id_set(ids, len(ids)))
}

/// An overdue task is running.
lemma overdue_running[P](es: Dict[model.TaskId, model.Entry[P]], now: Instant)
  ensures running_all(es, model.overdue(es, now))

/// A one-line summary per task, oldest first, for reports and assertions.
pub fn describe[P, E](q: MemQueue[P, E]) -> List[String] {
  mut out := []
  for id in q.order {
    match q.table.get(id) {
      Some(e) => mut out.push(f"{id}: {e.status} after {e.attempts}"),
      None => (),
    }
  }
  out
}

impl model.Worker[Int, String] for Scripted {
  fn run(
    mut self,
    attempts: List[model.TaskAttempt[Int]],
  ) -> List[model.TaskResult[Int, String]] {
    match self.behaviour {
      AllSucceed => attempts.map(a -> model.Succeeded { ..a }),
      AllFail => attempts.map(a -> model.Failed { task: a.task, error: "boom" }),
      DropOne => drop(attempts, 1).map(a -> model.Succeeded { ..a }),
    }
  }
}

/// A fresh queue with tasks `ns`, after batches by workers behaving so.
pub fn queue_after(
  per_worker: Positive,
  retries: Natural,
  ns: List[Int where 0 <= it && it < 1000000],
  batches: List[Behaviour],
) -> MemQueue[Int, String] {
  policy := model.TaskPolicy {
    max_workers: 1,
    tasks_per_worker: per_worker,
    retries,
  }
  mut q: MemQueue[Int, String] = empty_queue(policy)
  _ := mut q.enqueue(tasks_of(ns))
  for b in batches {
    mut w := Scripted { behaviour: b }
    match model.run_worker(
      mut q,
      mut w,
      "w1",
      policy,
      Instant(0),
      seconds(30),
    ) {
      Ok(_) => (),
      // a worker that misreports: its claim was released, as the tests check
      Err(_) => (),
    }
  }
  q
}

pub fn empty_queue[P, E](policy: model.TaskPolicy) -> MemQueue[P, E] {
  assert keyed(Dict[model.TaskId, model.Entry[P]] {})
    && listed(Dict[model.TaskId, model.Entry[P]] {}, []) by empty_refined()
  MemQueue {
    policy,
    table: Dict[model.TaskId, model.Entry[P]] {},
    order: [],
    history: [],
  }
}

/// No task, no key.
lemma empty_refined[P]()
  ensures keyed(Dict[model.TaskId, model.Entry[P]] {})
    && listed(Dict[model.TaskId, model.Entry[P]] {}, [])

/// Tasks `t{i}` for each `i`. Below a million, `i` makes a short id.
pub fn tasks_of(
  ns: List[Int where 0 <= it && it < 1000000],
) -> List[model.Task[Int]] {
  ns.map(i -> model.Task { id: f"t{i}", kind: "sim", payload: i })
}

test "end to end: batches of two, everything succeeds" {
  q := queue_after(2, 3, [1, 2, 3], [AllSucceed, AllSucceed])
  assert describe(q) == ["t1: Done after 1", "t2: Done after 1", "t3: Done after 1"]
  assert len(q.history) == 3
}

test "retry then success" {
  q := queue_after(1, 2, [1], [AllFail, AllSucceed])
  assert describe(q) == ["t1: Done after 2"]
  assert q.history.map(r -> r.attempt) == [1, 2]
}

test "retries exhausted marks the task failed and it is never claimed again" {
  q := queue_after(1, 1, [1], [AllFail, AllFail, AllSucceed])
  assert describe(q) == ["t1: Exhausted after 2"]
}

test "a worker that misreports gets its claim released; on the last attempt, exhausted" {
  assert describe(queue_after(2, 3, [1, 2], [DropOne])) == ["t1: Pending after 1", "t2: Pending after 1"]
  assert describe(queue_after(1, 0, [1], [DropOne])) == ["t1: Exhausted after 1"]
}

test "a lease that ran out gives the task back, and the late worker is refused" {
  mut q: MemQueue[Int, String] = empty_queue(model.TaskPolicy {
    max_workers: 2,
    tasks_per_worker: 1,
    retries: 3,
  })
  _ := mut q.enqueue(tasks_of([1]))
  got := mut q.claim("slow", 1, Instant(0), seconds(30))
  assert mut q.expire(Instant(31000000000)) == ["t1"]
  again := mut q.claim("fast", 1, Instant(31000000000), seconds(30))
  assert again.map(a -> a.attempt) == [2]
  assert mut q.record("slow", got.map(a -> model.Succeeded { ..a })) == Err(model.NotYours { ids: ["t1"] })
}
