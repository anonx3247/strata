//! Tasks (SPEC.md 9.1, 9.2, 9.9, 12.8), over the runtime's tasks.

use runtime.{runtime_task_carriers, int_of}

/// The handle of a task: what `spawn` gives and `await` takes. A supervised task's is a `Task[Result[T, Panic]]`.
pub type Task[T] = { handle: s64 }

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
