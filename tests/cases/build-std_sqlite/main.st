from std.sqlite use Sqlite, Database, Connection, SqlError, sql, Schema, SqlValue, KeyValue, Row, Selection, Filter

from std.fs use Disk

/// A table, rows in it (`None` as NULL), a query back.
fn basics(mut db: Database) -> Result[(), SqlError] {
  (mut db.run(
    "CREATE TABLE item (id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE, price REAL, qty INTEGER, note TEXT, fresh INTEGER)",
  ))!
  let note: Option[String] = None
  print(mut db.execute(
    "INSERT INTO item (name, price, qty, note, fresh) VALUES (?, ?, ?, ?, ?)",
    [Some("apple"), Some(1.25), Some(3), sql(note), Some(true)],
  ))
  print(db.last_insert_id())
  print(mut db.execute(
    "INSERT INTO item (name, price, qty, note, fresh) VALUES (?, ?, ?, ?, ?), (?, ?, ?, ?, ?)",
    [
      Some("pear"),
      Some(0.5),
      Some(-9223372036854775808),
      sql(Some("ripe")),
      Some(false),
      Some("fig"),
      None,
      Some(9223372036854775807),
      Some("é ✓"),
      None,
    ],
  ))
  for r in db.query("SELECT id, name, price, qty, note, fresh FROM item ORDER BY id", [])! {
    print(r)
    print((r.int(0), r.text(1), r.float(2), r.int(3), r.is_null(4), r.bool(5)))
  }
  print(db.query("SELECT name FROM item WHERE price > ? ORDER BY name", [Some(0.75)]))
  Ok(())
}

/// A transaction rolled back, then one committed.
fn transactions(mut db: Database) -> Result[(), SqlError] {
  (mut db.begin())!
  print(mut db.execute("DELETE FROM item", []))
  print(db.query("SELECT count(*) FROM item", []))
  (mut db.rollback())!
  print(db.query("SELECT count(*) FROM item", []))
  (mut db.begin())!
  print(mut db.execute("UPDATE item SET qty = qty + 1 WHERE name = ?", [Some("apple")]))
  (mut db.commit())!
  print(db.query("SELECT qty FROM item WHERE name = 'apple'", []))
  Ok(())
}

/// Failures, each a value.
fn errors(mut db: Database) {
  print(mut db.execute("INSERT INTO item (name) VALUES (?)", [Some("apple")]))
  print(mut db.execute("INSERT INTO item (price) VALUES (?)", [Some(1.0)]))
  print(db.query("SELECT nope FROM item", []))
  print(db.query("SELEC 1", []))
  print(db.query("SELECT ?", []))
  print(db.query("SELECT ?", [Some(1), Some(2)]))
  print(db.query("SELECT ?", [Some(9223372036854775808)]))
  print(db.query("SELECT ?", [Some("a" + chr(0) + "b")]))
  print(db.query("SELECT x'00ff'", []))
  print(mut db.run("CREATE TABLE item (x)"))
  match db.query("SELECT name, qty FROM item WHERE name = 'fig'", []) {
    Ok([r]) => print((r.text(1), r.int(1), r.int(2), r.float(0), r.bool(0))),
    other => print(other),
  }
}

/// A prepared statement: bound, stepped, reset, bound again.
fn prepared(db: Connection) -> Result[(), SqlError] {
  mut s := db.prepare("SELECT ? * 2 AS twice, upper(?) AS up")!
  print((s.parameter_count(), s.column_count(), s.column_name(0), s.column_name(1), s.column_name(2)))
  (mut s.bind(1, Some(21)))!
  (mut s.bind(2, Some("abc")))!
  print(mut s.step())
  print((s.value(0), s.value(1), s.row()))
  print(mut s.step())
  (mut s.reset())!
  (mut s.bind(1, Some(2.5)))!
  print(mut s.step())
  print(s.row())
  print(mut s.bind(3, Some(1)))
  mut s.finalize()
  print(db.prepare(""))
  Ok(())
}

/// A database in a file outlives its connection.
fn in_a_file(sqlite: Sqlite, mut disk: Disk) -> Result[(), SqlError] {
  // (no file yet is fine)
  match mut disk.remove("items.db") {
    Ok(_) => (),
    Err(_) => (),
  }
  mut db := sqlite.open("items.db")!
  (mut db.run("CREATE TABLE t (x TEXT); INSERT INTO t VALUES ('kept')"))!
  print(db.autocommit())
  (mut db.close())!
  mut again := sqlite.open("items.db")!
  print(again.query("SELECT x FROM t", []))
  (mut again.close())!
  print(disk.exists("items.db"))
  // (no file yet is fine)
  match mut disk.remove("items.db") {
    Ok(_) => (),
    Err(_) => (),
  }
  print(sqlite.open("no/such/folder/items.db"))
  Ok(())
}

fn main(sqlite: Sqlite, mut disk: Disk) -> Result[(), SqlError] {
  print(sqlite.version() != "")
  mut db := sqlite.memory()!
  (basics(mut db))!
  (transactions(mut db))!
  errors(mut db)
  (prepared(db))!
  (mut db.close())!
  in_a_file(sqlite, mut disk)
}

/// How many items a database holds.
fn count(db: Database) -> Result[Int, SqlError] {
  match db.query("SELECT count(*) FROM item", [])! {
    [r] => r.int(0),
    _ => Ok(0),
  }
}

/// A database in memory with two items.
fn two_items(sqlite: Sqlite) -> Result[Int, SqlError] {
  mut db := sqlite.memory()!
  (mut db.run("CREATE TABLE item (name TEXT)"))!
  _ := (mut db.execute("INSERT INTO item VALUES (?), (?)", [Some("a"), Some("b")]))!
  n := count(db)!
  (mut db.close())!
  Ok(n)
}

test "a test asks for SQLite" (sqlite: Sqlite) {
  assert two_items(sqlite) == Ok(2)
}

/// A database that can't be reached: every operation is `Busy`, and it
/// holds no rows.
type Unreachable = { message: String = "unreachable" }

impl Database for Unreachable {
  model rows = no_rows(self)

  fn create_table(mut self, schema: Schema) -> Result[(), SqlError] {
    Err(Busy { message: self.message })
  }
  fn insert_row(mut self, schema: Schema, values: List[Option[SqlValue]]) -> Result[KeyValue, SqlError] {
    Err(Busy { message: self.message })
  }
  fn update_row(mut self, schema: Schema, values: List[Option[SqlValue]]) -> Result[Bool, SqlError] {
    Err(Busy { message: self.message })
  }
  fn delete_row(mut self, schema: Schema, key: List[SqlValue]) -> Result[Bool, SqlError] {
    Err(Busy { message: self.message })
  }
  fn load_row(self, schema: Schema, key: List[SqlValue]) -> Result[Option[Row], SqlError] {
    Err(Busy { message: self.message })
  }
  fn select_rows(self, schema: Schema, selection: Selection) -> Result[List[Row], SqlError] {
    Err(Busy { message: self.message })
  }
  fn count_rows(self, schema: Schema, filter: Option[Filter]) -> Result[Natural, SqlError] {
    Err(Busy { message: self.message })
  }
  fn delete_rows(mut self, schema: Schema, filter: Option[Filter]) -> Result[Natural, SqlError] {
    Err(Busy { message: self.message })
  }
  fn execute(mut self, sql: String, params: List[Option[SqlValue]]) -> Result[Int, SqlError] {
    Err(Busy { message: self.message })
  }
  fn query(self, sql: String, params: List[Option[SqlValue]]) -> Result[List[Row], SqlError] {
    Err(Busy { message: self.message })
  }
  fn run(mut self, sql: String) -> Result[(), SqlError] {
    Err(Busy { message: self.message })
  }
  fn last_insert_id(self) -> Int {
    0
  }
}

/// The rows of a database that can't be reached: none.
fn no_rows(_d: Unreachable) -> Set[(String, KeyValue)] {
  Set[(String, KeyValue)] {}
}

test "a database that can't be reached" {
  assert count(Unreachable {}) is Err
}
