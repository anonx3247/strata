from std.sqlite use Sqlite, SqlError, Sql, SqlValue, Database, sql, create_sql

from std.orm use Table, Compare, Key

from std.json use Json

distinct type ProjectId = Int

distinct type TodoId = Int

impl Sql for TodoId {
  fn to_sql(self) -> Option[SqlValue] {
    sql(self.value)
  }
}

type Project = { id: ProjectId = ProjectId(0), name: String where it != "" && !contains(it, "/") }

derive Table for Project

type Todo = {
  id: TodoId = TodoId(0),
  project: Key[Project],
  title: String where it != "" && byte_len(it) <= 80,
  priority: Int where 1 <= it && it <= 5,
  due: Option[Int] = None,
  done: Bool = false,
}

derive Table for Todo

fn demo(sqlite: Sqlite) -> Result[(), SqlError] {
  mut db := sqlite.memory()!
  mut db.create(Project.table())!
  mut db.create(Todo.table())!
  print(create_sql(Todo.table().schema))
  home := added(mut db, Project { name: "home" })!
  print(home)
  a := added(mut db, Todo { project: home.key(), title: "write docs", priority: 2 })!
  b := added(mut db, Todo { project: home.key(), title: "buy milk", priority: 1, due: Some(3) })!
  _ := added(mut db, Todo { project: home.key(), title: "fix bike", priority: 4 })!
  print(a)
  print(db.load(b.key())!)
  print(db.load(a.project))
  print(db.select(Todo.filter(Todo.done.eq(false)).order_by(Todo.priority))!.map(t -> t.title))
  print(mut db.update(Todo { ..a, done: true }))
  print(db.count(Todo.filter(Todo.done.eq(false).and(Todo.priority.ge(2)))))
  print(db.select(Todo.query().order_by_desc(Todo.title).limit(2))!.map(t -> t.title))
  print(db.count(Todo.filter(Todo.due.eq(None))))
  print(mut db.delete(b.key()))
  print(db.select(Todo.query())!.map(t -> t.title))
  // a to-do of a project that isn't there: SQLite refuses it (`insert` requires
  // the project, so the program would fault there)
  print(mut db.execute("INSERT INTO todo (project, title, priority) VALUES (7, 'lost', 3)", []))
  // a project a to-do names: SQLite refuses to delete it
  print(mut db.delete(home.key()))
  // a row SQL's CHECK refuses
  print(mut db.execute("INSERT INTO todo (project, title, priority) VALUES (1, '', 3)", []))
  // a row read back that breaks a refinement no CHECK states
  (mut db.run("CREATE TABLE weird (id INTEGER PRIMARY KEY, name TEXT NOT NULL)"))!
  print(mut db.execute("INSERT INTO project (name) VALUES ('')", []))
  _ := (mut db.execute("INSERT INTO project (name) VALUES ('a/b')", []))!
  print(db.select(Project.query()))
  print(create_sql(Project.table().schema))
  print(mut db.delete_where(Todo.filter(Todo.title.eq("fix bike"))))
  print(db.select(Todo.query())!.map(t -> t.title))
  Ok(())
}

/// A span of time with a note: its own refinement a table CHECK.
type Span = {
  id: Int = 0,
  start: Float,
  end: Float,
  note: Option[String] = None,
}
  where it.start <= it.end

derive Table for Span

/// A tag, keyed by its text.
type Tag = { id: String where it != "", color: String = "red" }

derive Table for Tag

/// An item, keyed by its code (a field other than `id`).
type Item = { code: String where it != "", name: String }

derive Table for Item {
  key code
}

/// A place on a shelf: its key two columns.
type Slot = { shelf: Int, slot: Int, item: Key[Item], note: Option[Key[Tag]] = None }

derive Table for Slot {
  key (shelf, slot)
}

/// Where something is: kept as JSON.
type Address = { city: String where it != "", zip: String }

derive Json for Address

/// A delivery, with a record and a list kept as JSONB.
type Delivery = { id: Int = 0, to: Address, items: List[String] = [] }

derive Table for Delivery

fn more(sqlite: Sqlite) -> Result[(), SqlError] {
  mut db := sqlite.memory()!
  mut db.create(Span.table())!
  mut db.create(Tag.table())!
  mut db.create(Item.table())!
  mut db.create(Slot.table())!
  mut db.create(Delivery.table())!
  print(create_sql(Span.table().schema))
  print(create_sql(Tag.table().schema))
  print(create_sql(Item.table().schema))
  print(create_sql(Slot.table().schema))
  print(create_sql(Delivery.table().schema))
  s := added(mut db, Span { start: 1.5, end: 2.0, note: Some("lunch") })!
  print(s)
  print(mut db.execute("INSERT INTO span (start, \"end\") VALUES (3.0, 1.0)", []))
  print(added(mut db, Tag { id: "home" }))
  print(mut db.execute("INSERT INTO tag (id) VALUES ('home')", []))
  print(db.load(tag_key("home")))
  print(db.load(tag_key("work")))
  print(db.select(Span.filter(Span.note.ne(None))))
  bolt := added(mut db, Item { code: "B1", name: "bolt" })!
  print(bolt)
  print(mut db.execute("INSERT INTO item (code, name) VALUES ('B1', 'another')", []))
  print(inserted(mut db, Slot { shelf: 1, slot: 2, item: bolt.key() }))
  print(inserted(mut db, Slot { shelf: 1, slot: 3, item: bolt.key(), note: Some(Key { value: "home" }) }))
  print(mut db.execute("INSERT INTO slot (shelf, slot, item) VALUES (1, 2, 'B1')", []))
  print(mut db.execute("INSERT INTO slot (shelf, slot, item) VALUES (1, 4, 'X9')", []))
  print(mut db.execute("INSERT INTO slot (shelf, slot, item, note) VALUES (1, 4, 'B1', 'work')", []))
  print(mut db.delete_where(Slot.filter(Slot.shelf.eq(1).and(Slot.slot.eq(2)))))
  print(db.select(Slot.query()))
  d := added(mut db, Delivery { to: Address { city: "Paris", zip: "75001" }, items: ["tea", "cups"] })!
  print(db.select(Delivery.query()))
  print(db.load(d.key()))
  // JSON the record refuses, written by hand
  _ := (mut db.execute("INSERT INTO delivery (\"to\", items) VALUES (jsonb('{\"city\": \"\", \"zip\": \"1\"}'), jsonb('[]'))", []))!
  print(db.select(Delivery.query()))
  Ok(())
}

fn main(sqlite: Sqlite) {
  print(demo(sqlite))
  print(more(sqlite))
}

/// `r` added as a row, as the database keeps it (with the key it gives).
fn added[R: Table](mut db: Database, r: R) -> Result[R, SqlError] {
  k := (mut db.insert(r))!
  match db.load(k)! {
    Some(x) => Ok(x),
    None => Ok(r),
  }
}

/// `r` inserted, as given: a key of two columns can't be loaded back yet.
fn inserted[R: Table](mut db: Database, r: R) -> Result[R, SqlError] {
  _ := (mut db.insert(r))!
  Ok(r)
}

/// The key of the tag `name`.
fn tag_key(name: String) -> Key[Tag] {
  Key { value: name }
}
