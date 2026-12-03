// todos_db: a to-do list kept in SQLite through the ORM (std.orm).
//
//   strata run examples/todos_db.strata                     # in memory
//   strata run examples/todos_db.strata -- --db todos.db    # in a file
//
// `derive Table for Todo` maps the record to a table (std.orm): a column
// per field, the `id` its key (SQLite's row id), `project: Key[Project]` a
// key of the `project` table, the refinements `CHECK`s. The `Database`
// runs every operation on a record through that mapping (`db.insert(t)`,
// `db.load(k)`, `db.select(q)`), and its contracts say how each changes the
// database's rows. Queries are written with the fields themselves
// (`Todo.done.eq(false)`), checked against their types, and run with their
// values as parameters. Every row read back is checked against the
// record's refinements again.

from std.cli use CommandLine

from std.sqlite use Sqlite, Connection, Database, Sql, SqlValue, SqlError,
  Constraint

from std.orm use Table, Compare, Key

/// A to-do list in SQLite.
derive CommandLine for
type Options = {
  /// The database file (`:memory:` for one that goes away).
  db: String = ":memory:",
}

/// Something to do: its title, how urgent (1 first), when it is due (a day
/// number), whether it is done.
derive Table for
type Todo = {
  id: TodoId = TodoId(0),
  project: Key[Project],
  title: String where it != "" && byte_len(it) <= 80,
  priority: Int where 1 <= it && it <= 5,
  due: Option[Int] = None,
  done: Bool = false,
}

/// A to-do's key.
distinct type TodoId = Int

/// A project the to-dos belong to.
derive Table for
type Project = { id: Int = 0, name: String where it != "" }

fn main(
  opts: Options,
  sqlite: std.sqlite.Sqlite,
) -> Result[(), std.sqlite.SqlError] {
  mut db := sqlite.open(opts.db)!
  create(mut db)!
  home := (mut db.insert(Project { name: "home" }))!
  docs := add(mut db, home, "write the docs", 2)!
  milk := add(mut db, home, "buy milk", 1)!
  match db.load(milk)! {
    Some(t) => {
      _ := (mut db.update(Todo { ..t, due: Some(3) }))!
    },
    None => (),
  }
  bike := (mut db.insert(
    Todo {
      project: home,
      title: "fix the bike",
      priority: 4,
      due: Some(10),
    },
  ))!
  print(finish(mut db, docs))
  print(finish(mut db, Key { value: std.sqlite.KeyValue(99) }))
  for t in open(db)! {
    print(line(t))
  }
  print(f"due by day 5: {due_by(db, 5)!.map(t -> t.title)}")
  // a title the table's CHECK refuses, written by hand: the record
  // can't hold it
  print((mut db.execute(
    "INSERT INTO todo (project, title, priority) VALUES (?, '', 3)",
    [home.to_sql()],
  )))
  // a to-do of a project that isn't there: SQLite refuses it
  print((mut db.insert(
    Todo {
      project: Key { value: std.sqlite.KeyValue(7) },
      title: "lost",
      priority: 3,
    },
  )))
  print(f"done: {db.count(Todo.filter(Todo.done.eq(true)))!}")
  print((mut db.delete(bike)))
  print(f"left: {db.count(Todo.query())!}")
  mut db.close()
}

/// What is left to do, the most urgent first, then by title.
fn open(db: std.sqlite.Database) -> Result[List[Todo], std.sqlite.SqlError] {
  db.select(
    Todo
      .filter(Todo.done.eq(false))
      .order_by(Todo.priority)
      .order_by(Todo.title),
  )
}

/// The tables, made if missing.
fn create(mut db: std.sqlite.Database) -> Result[(), std.sqlite.SqlError] {
  (mut db.create(Project.table()))!
  mut db.create(Todo.table())
}

/// Add a to-do to a project. Gives its key, which names a row.
fn add(
  mut db: std.sqlite.Database,
  p: Key[Project],
  title: String where it != "" && byte_len(it) <= 80,
  priority: Int where 1 <= it && it <= 5,
) -> Result[Key[Todo], std.sqlite.SqlError]
  ensures match it {
    Ok(k) => contains(db.rows, (Todo.table().schema.table, k.value)),
    Err(_) => true,
  } {
  mut db.insert(Todo { project: p, title, priority })
}

/// Marks a to-do done. Gives whether it was there.
fn finish(
  mut db: std.sqlite.Database,
  k: Key[Todo],
) -> Result[Bool, std.sqlite.SqlError] {
  match db.load(k)! {
    Some(t) => mut db.update(Todo { ..t, done: true }),
    None => Ok(false),
  }
}

/// The to-do's line: `[x] title (priority 2, due day 3)`.
fn line(t: Todo) -> String {
  mark := if t.done {
    "x"
  } else {
    " "
  }
  due := match t.due {
    Some(d) => f", due day {d}",
    None => "",
  }
  f"[{mark}] {t.title} (priority {t.priority}{due})"
}

/// The to-dos left that are due by `day` (those with no day aren't).
fn due_by(
  db: std.sqlite.Database,
  day: Int,
) -> Result[List[Todo], std.sqlite.SqlError] {
  db.select(
    Todo
      .filter(Todo.done.eq(false).and(Todo.due.le(Some(day))))
      .order_by(Todo.due),
  )
}

// a key in a query is a value of the column's type: `Todo.id.eq(id)`

impl std.sqlite.Sql for TodoId {
  fn to_sql(self) -> Option[std.sqlite.SqlValue] {
    self.value.to_sql()
  }
}

/// Two to-dos added, one finished: what is left, and how many are done.
fn finishing(
  sqlite: std.sqlite.Sqlite,
) -> Result[(List[String], Int), std.sqlite.SqlError] {
  (db0, p) := fresh(sqlite)!
  mut db := db0
  a := add(mut db, p, "review", 2)!
  _ := add(mut db, p, "deploy", 1)!
  _ := finish(mut db, a)!
  left := open(db)!.map(t -> t.title)
  done := db.count(Todo.filter(Todo.done.eq(true)))!
  Ok((left, done))
}

/// A new database in memory with the tables, and a project.
fn fresh(
  sqlite: std.sqlite.Sqlite,
) -> Result[(std.sqlite.Connection, Key[Project]), std.sqlite.SqlError] {
  mut db := sqlite.memory()!
  create(mut db)!
  p := (mut db.insert(Project { name: "work" }))!
  Ok((db, p))
}

/// Whether the table refuses a priority out of range written by hand.
fn refused(sqlite: std.sqlite.Sqlite) -> Result[Bool, std.sqlite.SqlError] {
  (db0, p) := fresh(sqlite)!
  mut db := db0
  added := match mut db.execute(
    "INSERT INTO todo (project, title, priority) VALUES (?, 'x', 9)",
    [p.to_sql()],
  ) {
    Err(std.sqlite.Constraint { .. }) => true,
    _ => false,
  }
  Ok(added)
}

test "finishing a to-do" (sqlite: std.sqlite.Sqlite) {
  assert finishing(sqlite) == Ok((["deploy"], 1))
}

test "the table refuses what the record refuses" (sqlite: std.sqlite.Sqlite) {
  assert refused(sqlite) == Ok(true)
}
