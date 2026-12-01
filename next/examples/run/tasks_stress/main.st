//! Many tasks at once (SPEC.md 9): workers take jobs from one channel and answer on another, some jobs panic inside a supervised task, some are raced against a spinner, and a `select` gathers the answers. The total does not depend on the order tasks run in: `next/tools/tasks-check.sh` runs it under many seeds of the seeded scheduler.

use std.io.Console

fn checked(numbers: List[Int], index: Int) -> Int {
  numbers[index]
}

fn spin() -> Int {
  mut count := 0
  loop {
    count += 1
  }
  count
}

/// A job's answer: the job doubled; a job that divides by 7 panics in a supervised task and answers 0; one that divides by 5 is raced against a task that never ends.
fn answer(job: Int) -> Int {
  if job % 7 == 0 {
    scope {
      failing: Task[Result[Int, Panic]] = supervised spawn checked(
        numbers: [job],
        index: 3,
      )
      match await failing {
        Ok(value) => value,
        Err(_) => 0,
      }
    }
  } else if job % 5 == 0 {
    race {
      spin() as count => count,
      job * 2 as doubled => doubled,
    }
  } else {
    job * 2
  }
}

fn work(jobs: Receiver[Int], answers: Sender[(Int, Int)]) {
  for job in jobs {
    answers.send((job, answer(job))) except return
  }
}

fn main(cap console: Console) {
  jobs := 300
  total: Int = scope {
    (job_tx, job_rx) := channel(capacity: 4)
    (answer_tx, answer_rx) := channel()
    for _ in 0..16 {
      spawn work(jobs: job_rx, answers: answer_tx)
    }
    answer_tx.close()
    mut next := 0
    mut sum := 0
    mut answered := 0
    while answered < jobs {
      if next < jobs {
        select {
          job_tx.send(next) as sent => {
            sent except break
            next += 1
          },
          answer_rx.recv() as got => match got {
            Some(pair) => {
              sum += pair.1
              answered += 1
            },
            None => break,
          },
        }
      } else {
        match answer_rx.recv() {
          Some(pair) => {
            sum += pair.1
            answered += 1
          },
          None => break,
        }
      }
    }
    job_tx.close()
    sum
  }
  mut expected := 0
  for job in 0..jobs {
    if job % 7 != 0 {
      expected += job * 2
    }
  }
  console.print(
    f"{jobs} jobs by 16 workers: {total}, and {expected} is expected",
  )
}
