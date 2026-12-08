//! Captures shared by the scope (SPEC.md 10.5): four tasks read one list of 100000 numbers and two a record that holds texts, both bound before the scope, and no task gets a copy; a value bound inside the scope is copied. The scope's own task goes on using the values meanwhile: a change makes its variable hold a new value, and the tasks still read the one they were given.

use std.io.Console

type Settings = { name: String, words: List[String] }

fn sum(_numbers: List[Int], from: Int) -> Int {
  mut total := 0
  mut index := from
  while index < len(_numbers).to_int() {
    total += _numbers[index]
    index += 4
  }
  total
}

fn described(settings: Settings, number: Int) -> String {
  f"{settings.name} {number} of {len(settings.words)} words"
}

fn main(cap console: Console) {
  mut numbers: List[Int] = []
  for number in 0..100000 {
    mut numbers.push(number)
  }
  settings := Settings { name: "task", words: ["shared", "by", "the", "scope"] }
  shared := numbers
  totals := scope {
    mut tasks: List[Task[Int]] = []
    for from in [0, 1, 2, 3] {
      mut tasks.push(spawn sum(shared, from))
    }
    first := spawn described(settings, number: 1)
    second := spawn described(settings, number: 2)
    mut numbers.push(1000000)
    inside := [7, 8, 9]
    copied := spawn sum(inside, from: 0)
    console.print(f"{await first}; {await second}")
    console.print(f"a list made inside the scope is copied for its task: {await copied}")
    await tasks
  }
  console.print(f"four tasks summed {len(shared)} numbers: {totals[0] + totals[1] + totals[2] + totals[3]}")
  console.print(f"the scope's task changed its own list meanwhile: {len(numbers)} numbers, the last {numbers[100000]}")
}
