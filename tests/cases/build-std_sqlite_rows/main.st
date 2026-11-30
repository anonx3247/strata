from std.sqlite use Sqlite, SqlError, Database, Schema, Column, KeyValue, SqlValue, create_sql

/// A table of notes: an id the database gives, and a text.
fn notes() -> Schema where it.table == "note" {
  Schema {
    table: "note",
    columns: [
      Column { name: "id", sql_type: "INTEGER", nullable: false, key: true, references: None, condition: None, generated: true },
      Column { name: "text", sql_type: "TEXT", nullable: false, key: false, references: None, condition: None },
    ],
    key: ["id"],
    condition: None,
  }
}

/// Adds a note: its key is then one of the rows.
fn add(mut db: Database, text: String) -> Result[KeyValue, SqlError]
  ensures match it {
    Ok(k) => contains(db.rows(), ("note", k)),
    Err(_) => db.rows() == old db.rows(),
  } {
  mut db.insert_row(notes(), [Some(0), Some(text)])
}

/// Removes a note: its key is then none of the rows.
fn forget(mut db: Database, k: Int) -> Result[Bool, SqlError]
  ensures match it {
    Ok(_) => !contains(db.rows(), ("note", KeyValue(k))),
    Err(_) => db.rows() == old db.rows(),
  } {
  mut db.delete_row(notes(), [k])
}

/// Rewrites a note: the rows are as before.
fn rewrite(mut db: Database, k: Int, text: String) -> Result[Bool, SqlError]
  ensures db.rows() == old db.rows() {
  mut db.update_row(notes(), [Some(k), Some(text)])
}

fn main(sqlite: Sqlite) -> Result[(), SqlError] {
  mut db := sqlite.memory()!
  mut db.create_table(notes())!
  print(create_sql(notes()))
  k := add(mut db, "milk")!
  print(k)
  print(rewrite(mut db, 1, "tea"))
  print(db.load_row(notes(), [1]))
  print(forget(mut db, 1))
  print(db.load_row(notes(), [1]))
  print(forget(mut db, 1))
  Ok(())
}
