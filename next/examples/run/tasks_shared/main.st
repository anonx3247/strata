//! Captures shared by the scope (SPEC.md 10.5): four tasks read one list of 100000 numbers and one record that holds texts, and no task gets a copy. The scope's own task goes on using the values meanwhile: a change makes its variable hold a new value, and the tasks still read the one they were given.

use std.io.Console

type Settings = { name: String, words: List[String] }

fn sum(_numbers: List[Int], from: Int) -> Int {
  mut total := 0
  mut index := from
  while index < len(_numbers) {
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
    tasks := [0, 1, 2, 3].map(from -> spawn sum(shared, from))
    labels := [1, 2].map(number -> spawn described(settings, number))
    mut numbers.push(1000000)
    texts := await labels
    console.print(f"{texts[0]}; {texts[1]}")
    await tasks
  }
  console.print(f"four tasks summed {len(shared)} numbers: {totals[0] + totals[1] + totals[2] + totals[3]}")
  console.print(f"the scope's task changed its own list meanwhile: {len(numbers)} numbers, the last {numbers[100000]}")
}
