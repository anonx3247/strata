from std.time use Clock, ms

type Small = Int where 0 <= it && it < 10

fn five() -> Small {
  5
}

fn six() -> Int {
  6
}

/// Either arm's value is a `Small`.
fn picked(clock: Clock) -> Small {
  race {
    five() as x => x,
    clock.sleep(ms(1)) => 3,
  }
}

/// The arm that wins depends on timing.
fn either(clock: Clock) -> Int
  ensures it == 5 {
  race {
    five() as x => x,
    six() as y => y,
  }
}

/// Both arms give a value at least 5.
fn at_least(clock: Clock) -> Int
  ensures it >= 5 {
  race {
    five() as x => x,
    six() as y => y,
  }
}

fn main() {
}
