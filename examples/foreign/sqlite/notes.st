//! What sqlite3.h doesn't say.

from sqlite use Sqlite3, Sqlite3Stmt

/// Called with length -1 (read up to the NUL) and a NULL tail, `0`: the
/// header's `const char **` doesn't cross.
extern c fn sqlite3_prepare_v2(
  db: Sqlite3,
  sql: String,
  n: I32,
  mut statement: Option[Sqlite3Stmt],
  tail: I64,
) -> I32
  blocking

/// Runs the statement to its next row: waits on the disk and on locks.
extern c fn sqlite3_step(statement: Sqlite3Stmt) -> I32
  blocking

/// The library's version as a number, 3 million or more for SQLite 3.
extern c fn sqlite3_libversion_number() -> I32
  ensures it >= 3000000

/// A connection is closed when its last holder drops it.
impl Release for Sqlite3 {
  fn release(self) {
    _ := sqlite3_close_v2(self)
  }
}

/// A statement is finalized when its last holder drops it.
impl Release for Sqlite3Stmt {
  fn release(self) {
    _ := sqlite3_finalize(self)
  }
}
