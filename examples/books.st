// books: a reading list kept in SQLite (std.sqlite).
//
//   strata run examples/books.strata                     # in memory
//   strata run examples/books.strata -- --db books.db    # in a file
//
// `main` asks for `Sqlite` and opens the database. The rest of the program
// works on a `Database`, which tests give as a database in memory. Adding a
// shelf of books is one transaction: if one book is refused (a title given
// twice), the whole shelf is undone.

from std.cli use CommandLine

from std.sqlite use Sqlite, Database, Connection, SqlError, Constraint, sql

/// A reading list in SQLite.
derive CommandLine for
type Options = {
  /// The database file (`:memory:` for one that goes away).
  db: String = ":memory:",
}

/// A book on the list.
type Book = { title: String, author: String, year: Option[Int], read: Bool }

fn main(
  opts: Options,
  sqlite: std.sqlite.Sqlite,
) -> Result[(), std.sqlite.SqlError] {
  mut db := sqlite.open(opts.db)!
  create(mut db)!
  print(add_shelf(mut db, shelf()))
  // a shelf with a title already there: refused, and nothing of it kept
  print(add_shelf(mut db, [Book {
    title: "Solaris",
    author: "Stanisław Lem",
    year: Some(1961),
    read: false,
  }, dune()]))
  print(mark_read(mut db, "Dune"))
  print(mark_read(mut db, "Solaris"))
  for b in books(db, None)! {
    mark := if b.read {
      "x"
    } else {
      " "
    }
    year := match b.year {
      Some(y) => f"{y}",
      None => "?",
    }
    print(f"[{mark}] {b.title}, {b.author} ({year})")
  }
  print(f"by Le Guin: {len(books(db, Some("Ursula K. Le Guin"))!)}")
  print(f"left to read: {unread(db)!}")
  mut db.close()
}

/// The table, made if missing. `UNIQUE` keeps each title once.
fn create(mut db: std.sqlite.Database) -> Result[(), std.sqlite.SqlError] {
  mut db.run(
    "CREATE TABLE IF NOT EXISTS book (id INTEGER PRIMARY KEY, title TEXT NOT NULL UNIQUE, author TEXT NOT NULL, year INTEGER, read INTEGER NOT NULL DEFAULT 0)",
  )
}

/// Adds every book of a shelf, or none: one transaction.
fn add_shelf(
  mut db: std.sqlite.Database,
  books: List[Book],
) -> Result[Int, std.sqlite.SqlError] {
  (mut db.begin())!
  for b in books {
    match add(mut db, b) {
      Ok(_) => (),
      Err(e) => {
        _ := mut db.rollback()
        return Err(e)
      },
    }
  }
  (mut db.commit())!
  Ok(len(books))
}

/// The books by an author (every author for `None`), oldest first, those
/// without a year last.
fn books(
  db: std.sqlite.Database,
  author: Option[String],
) -> Result[List[Book], std.sqlite.SqlError] {
  rows := db.query(
    "SELECT title, author, year, read FROM book WHERE ?1 IS NULL OR author = ?1 ORDER BY year IS NULL, year, title",
    [std.sqlite.sql(author)],
  )!
  mut out := []
  for r in rows {
    year := if r.is_null(2)! {
      None
    } else {
      Some(r.int(2)!)
    }
    mut out.push(
      Book {
        title: r.text(0)!,
        author: r.text(1)!,
        year,
        read: r.bool(3)!,
      },
    )
  }
  Ok(out)
}

/// Adds one book and gives its row id.
fn add(
  mut db: std.sqlite.Database,
  b: Book,
) -> Result[Int, std.sqlite.SqlError] {
  _ := (mut db.execute(
    "INSERT INTO book (title, author, year, read) VALUES (?, ?, ?, ?)",
    [
      Some(std.sqlite.SqlValue(b.title)),
      Some(std.sqlite.SqlValue(b.author)),
      std.sqlite.sql(b.year),
      Some(std.sqlite.SqlValue(b.read)),
    ],
  ))!
  Ok(db.last_insert_id())
}

/// Four books, one without a year.
fn shelf() -> List[Book] {
  [dune(), Book {
    title: "The Left Hand of Darkness",
    author: "Ursula K. Le Guin",
    year: Some(1969),
    read: true,
  }, Book {
    title: "The Dispossessed",
    author: "Ursula K. Le Guin",
    year: Some(1974),
    read: false,
  }, Book {
    title: "Notes",
    author: "Anonymous",
    year: None,
    read: false,
  }]
}

/// A book the shelf and the tests have.
fn dune() -> Book {
  Book {
    title: "Dune",
    author: "Frank Herbert",
    year: Some(1965),
    read: false,
  }
}

/// Marks a book read. Gives whether it was on the list.
fn mark_read(
  mut db: std.sqlite.Database,
  title: String,
) -> Result[Bool, std.sqlite.SqlError] {
  changed := (mut db.execute(
    "UPDATE book SET read = 1 WHERE title = ?",
    [Some(std.sqlite.SqlValue(title))],
  ))!
  Ok(changed > 0)
}

/// How many books are left to read.
fn unread(db: std.sqlite.Database) -> Result[Int, std.sqlite.SqlError] {
  rows := db.query("SELECT count(*) FROM book WHERE read = 0", [])!
  match rows {
    [r, ..] => r.int(0),
    [] => Ok(0),
  }
}

/// A shelf added, the same shelf's first book again (refused), and how
/// many books are on the list then.
fn shelves(
  sqlite: std.sqlite.Sqlite,
) -> Result[(Int, Bool, Int), std.sqlite.SqlError] {
  mut db := fresh(sqlite)!
  added := add_shelf(mut db, shelf())!
  refused := match add_shelf(mut db, [dune()]) {
    Err(std.sqlite.Constraint { .. }) => true,
    _ => false,
  }
  count := len(books(db, None)!)
  (mut db.close())!
  Ok((added, refused, count))
}

/// A new database in memory with the table.
fn fresh(
  sqlite: std.sqlite.Sqlite,
) -> Result[std.sqlite.Connection, std.sqlite.SqlError] {
  mut db := sqlite.memory()!
  create(mut db)!
  Ok(db)
}

/// What is left to read, before and after a book is marked read, and
/// whether marking found it, then a book not there.
fn marking(
  sqlite: std.sqlite.Sqlite,
) -> Result[(Int, Bool, Bool, Int), std.sqlite.SqlError] {
  mut db := fresh(sqlite)!
  _ := add(mut db, dune())!
  before := unread(db)!
  found := mark_read(mut db, "Dune")!
  missing := mark_read(mut db, "Missing")!
  after := unread(db)!
  (mut db.close())!
  Ok((before, found, missing, after))
}

test "a shelf is added whole or not at all" (sqlite: std.sqlite.Sqlite) {
  assert shelves(sqlite) == Ok((4, true, 4))
}

test "marking a book read" (sqlite: std.sqlite.Sqlite) {
  assert marking(sqlite) == Ok((1, true, false, 0))
}
