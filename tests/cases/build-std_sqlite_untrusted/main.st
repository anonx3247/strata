from std.sqlite use Sqlite, SqlError, Database, Connection, Row, create_sql

from std.orm use Table

from std.fs use Disk, Files

type Item = { id: Int = 0, price: Real where 0 <= it && it <= 1000, name: String where it != "" }

derive Table for Item

type Deal = { id: Int = 0, low: Real, high: Real where it <= 1000 }
  where it.low <= it.high && it.id >= 0

derive Table for Deal

fn first(db: Connection, sql: String) -> String {
  match db.query(sql, []) {
    Ok(rows) => match rows {
      [r] => f"{r.values}",
      _ => f"{len(rows)} rows",
    },
    Err(e) => f"error {e}",
  }
}

fn main(sqlite: Sqlite, mut disk: Disk) -> Result[(), SqlError] {
  _ := mut disk.remove("keys.db")
  // a database made earlier, opened without `Schema.create`
  mut made := sqlite.open("keys.db")!
  (mut made.run("CREATE TABLE p (id INTEGER PRIMARY KEY); CREATE TABLE c (id INTEGER PRIMARY KEY, p INTEGER NOT NULL REFERENCES p (id))"))!
  (mut made.close())!
  mut db := sqlite.open("keys.db")!
  print(mut db.execute("INSERT INTO c (p) VALUES (99)", []))
  (mut db.close())!
  mut m := sqlite.memory()!
  print(first(m, "SELECT 'a' || char(0) || 'b'"))
  print(first(m, "SELECT CAST(x'61ff' AS TEXT)"))
  print(first(m, "SELECT 'é'"))
  print(create_sql(Item.table().schema))
  print(create_sql(Deal.table().schema))
  mut m.create(Item.table())!
  mut m.create(Deal.table())!
  print((mut m.insert(Item { price: 5.0, name: "pen" })) is Ok)
  print((mut m.insert(Deal { low: 5.0, high: 10.0 })) is Ok)
  (mut m.close())!
  _ := mut disk.remove("keys.db")
  Ok(())
}
