// N calls of sqlite3_libversion_number through an `extern c` written by hand.

from std.process use Process

extern c fn sqlite3_libversion_number() -> I32

fn main(process: Process) {
  n := parse_int(process.var("N") ?? "0") ?? 0
  mut total := 0
  for _ in 0..n {
    total = total + sqlite3_libversion_number().to_int()
  }
  print(total)
}
