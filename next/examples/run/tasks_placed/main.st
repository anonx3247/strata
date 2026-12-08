//! Where tasks run (SPEC.md 9.1, 9.9): `await` of a list and of a tuple of handles, a task on each carrier, a task on the spawner's carrier and a task on a thread of its own with a stack of its own size.

use std.io.Console

fn sum(_numbers: List[Int]) -> Int {
  mut total := 0
  for number in _numbers {
    total += number
  }
  total
}

fn depth(levels: Int) -> Int {
  if levels == 0 {
    0
  } else {
    1 + depth(levels: levels - 1)
  }
}

fn main(cap console: Console) {
  mut parts: List[List[Int]] = []
  for part in 0..8 {
    mut numbers: List[Int] = []
    for number in 0..100 {
      mut numbers.push(part * 100 + number)
    }
    mut parts.push(numbers)
  }
  totals: List[Int] = scope {
    tasks: List[Task[Int]] = [(spawn sum(part)) for part in parts]
    await tasks
  }
  console.print(f"the sum of 0 to 799, in 8 tasks: {sum(totals)}")
  placed: Bool = scope {
    mut handles: List[Task[Int]] = []
    for place in 0..carrier_count() {
      numbers := parts[place % 8]
      mut handles.push(spawn(on: Carrier(place)) sum(numbers))
    }
    (await handles).len().to_int() == carrier_count()
  }
  console.print(f"a task on each carrier: {placed}")
  pair: (Int, Int) = scope {
    here: Task[Int] = spawn(on: Here) sum([1, 2, 3])
    own: Task[Int] = spawn(stack: stack_size_from_mebibytes(64), on: OwnThread) depth(
      levels: 200000,
    )
    await (here, own)
  }
  console.print(
    f"here {pair.0}, and 200000 calls deep on a thread and a stack of its own: {pair.1}",
  )
}
