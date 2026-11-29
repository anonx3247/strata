use c
from std.time use SystemClock

fn main(clock: SystemClock) {
  print(f"unmarked: {c.seen(clock, false)}, marked: {c.seen(clock, true)}")
  print(c.calls())
  print(c.in_a_task())
}
