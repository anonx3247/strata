//! Tasks (SPEC.md 9.1, 9.2, 9.9, 12.8), over the runtime's tasks.

use runtime.{word_of, value_of, int_word, int_of, runtime_task_carriers, runtime_task_await}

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
  value_of(runtime_task_await(word_of(_task)))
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
pub fn panic_of(_message: String, _trace: String) -> Panic {
  mut trace: List[String] = []
  for line in _trace.split("\n") {
    if line.byte_len() > 0 {
      mut trace.push(line.trimmed())
    }
  }
  Panic { message: _message, trace }
}
