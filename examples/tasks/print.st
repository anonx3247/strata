// tasks/print: the example task family and its entrypoints.

from model use Task, TaskAttempt, TaskResult, TaskPolicy, Producer, Worker,
  run_producer, drain, Succeeded, Failed

from memory use empty_queue, describe

from std.time use Instant, seconds

pub type PrintJob = { message: NonEmptyString, fail_times: Natural }

pub type Boom = { reason: NonEmptyString }

/// A console that keeps the lines in memory.
pub type Log = { lines: List[String] }

/// The example producer: `count` jobs; job #3 fails once. A hundred at
/// most, as a demo.
pub type PrintProducer = { count: Int where 0 <= it && it <= 100 }

/// The example worker: prints to the console it carries, and fails the
/// first `fail_times` attempts of each job.
pub type PrintWorker = { console: Console }

/// Where the print worker writes.
pub trait Console {
  fn print(mut self, line: String)
}

pub type DemoReport = {
  enqueued: Int,
  batches: Int,
  log: List[String],
  tasks: List[String],
}

impl Console for Log {
  fn print(mut self, line: String) {
    mut self.lines.push(line)
  }
}

impl model.Producer[PrintJob] for PrintProducer {
  fn discover(self) -> List[model.Task[PrintJob]] {
    (0..self.count).map(
      i -> model.Task {
        id: f"task-{i}",
        kind: "print",
        payload: PrintJob { message: f"job #{i}", fail_times: if i == 3 {
          1
        } else {
          0
        } },
      },
    )
  }
}

impl model.Worker[PrintJob, Boom] for PrintWorker {
  fn run(
    mut self,
    attempts: List[model.TaskAttempt[PrintJob]],
  ) -> List[model.TaskResult[PrintJob, Boom]] {
    mut results := []
    for a in attempts {
      mut self.console.print(
        f"[attempt {a.attempt}] {a.task.payload.message}",
      )
      if a.attempt <= a.task.payload.fail_times {
        mut results.push(
          model.Failed {
            task: a.task,
            error: Boom { reason: "boom" },
          },
        )
      } else {
        mut results.push(model.Succeeded { ..a })
      }
    }
    results
  }
}

/// The reference's producer + worker entrypoints with the in-memory backend.
/// For SQLite or SQS, only the queue value passed in would change.
pub fn demo() -> DemoReport {
  policy := model.TaskPolicy {
    max_workers: 4,
    tasks_per_worker: 2,
    retries: 3,
  }
  mut queue := memory.empty_queue(policy)
  mut worker := PrintWorker { console: Log { lines: [] } }
  enqueued := model.run_producer(mut queue, PrintProducer { count: 5 })
  batches := model.drain(
    mut queue,
    mut worker,
    "printer",
    policy,
    Instant(0),
    seconds(30),
    100,
  )
  log := match worker.console {
    Log { lines } => lines,
    _ => [],
  }
  DemoReport {
    enqueued,
    batches,
    log,
    tasks: memory.describe(queue),
  }
}

test "demo: job #3 fails once, then everything is done" {
  r := demo()
  assert r.enqueued == 5
  assert r.tasks == [
    "task-0: Done after 1",
    "task-1: Done after 1",
    "task-2: Done after 1",
    "task-3: Done after 2",
    "task-4: Done after 1",
  ]
  assert len(r.log) == 6
}
