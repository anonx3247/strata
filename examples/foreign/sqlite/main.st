// sqlite3 through its header: the `Sqlite` capability is the binding's.

from sqlite use Sqlite, Sqlite3, Sqlite3Stmt, ok, row

fn main(lite: Sqlite) {
  print(f"SQLite {lite.libversion()} ({lite.libversion_number()})")
  mut db: Option[Sqlite3] = None
  if lite.open(":memory:", mut db) != ok() {
    print("can't open")
    return
  }
  connection := db ?? return
  mut statement: Option[Sqlite3Stmt] = None
  code := lite.prepare_v2(connection, "select 1 + 2, 'three', 4.5", -1, mut statement, 0)
  if code != ok() {
    print(f"prepare: {lite.errmsg(connection)}")
    return
  }
  s := statement ?? return
  while lite.step(s) == row() {
    print(f"{lite.column_int64(s, 0)} {lite.column_text(s, 1)} {lite.column_double(s, 2)}")
  }
}
