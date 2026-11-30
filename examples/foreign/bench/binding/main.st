// N calls of sqlite3_libversion_number through the binding's capability.

from std.process use Process

from sqlite use Sqlite

fn main(process: Process, lite: Sqlite) {
  n := parse_int(process.var("N") ?? "0") ?? 0
  mut total := 0
  for _ in 0..n {
    total = total + lite.libversion_number().to_int()
  }
  print(total)
}
