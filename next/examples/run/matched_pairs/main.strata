//! A value matched, then a pair of its fields matched with a fall-through arm: every block the arms leave is let go.

use std.io.Console

type Placed = { written: String, start: Int }

type Callee =
  | Named(String)
  | Computed(Placed)

type Reading =
  | Called { callee: Callee, receiver: Placed?, marked: Bool, arguments: List[String] }
  | Plain

type Step = { name: String, arguments: List[String] }

fn placed(_number: Int) -> Placed {
  Placed { written: f"placed {_number}", start: _number }
}

fn reading(_number: Int) -> Reading {
  if _number % 5 == 0 {
    Plain
  } else if _number % 5 == 1 {
    Called { callee: Computed(placed(_number)), receiver: Some(placed(_number)), marked: false, arguments: [f"argument {_number}"] }
  } else if _number % 5 == 2 {
    Called { callee: Named(f"name {_number}"), receiver: Some(placed(_number)), marked: false, arguments: [f"argument {_number}"] }
  } else if _number % 5 == 3 {
    Called { callee: Computed(placed(_number)), receiver: None, marked: false, arguments: [f"argument {_number}"] }
  } else {
    Called { callee: Named(f"name {_number}"), receiver: None, marked: true, arguments: [f"argument {_number}"] }
  }
}

fn step(_number: Int) -> Step? {
  match reading(_number) {
    Called { callee, receiver, arguments, .. } => match (callee, receiver) {
      (Named(name), None) => Step { name, arguments },
      _ => None,
    },
    _ => None,
  }
}

fn main(cap console: Console) {
  mut found := 0
  for number in 0..10 {
    match step(number) {
      Some(found_step) => {
        console.print(f"{found_step.name} {found_step.arguments.len()}")
        found += 1
      },
      None => {},
    }
  }
  console.print(f"{found}")
}
