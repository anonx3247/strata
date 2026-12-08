//! What sqlite3's header doesn't say.

extern c blocking fn sqlite3_open(filename: CString, mut db: Option[Sqlite3]) -> s32

extern c blocking fn sqlite3_step(statement: Sqlite3Stmt) -> s32

extern c pure fn sqlite3_libversion() -> CString

extern c pure fn sqlite3_libversion_number() -> s32 where it >= 3000000

impl Resource for Sqlite3 {
  fn close(self) {
    _ := sqlite3_close_v2(self)
  }
}

/// The version as text and as a number agree.
law versions_agree()
  holds version_number(sqlite3_libversion()) == sqlite3_libversion_number()
  by assume

// checked: a Resource is closed, returned or given to a task on every path out of a block holding it
law resource_duty_met(d: Definition, block: NodeIndex, path: Path)
  requires holds_resource(d, block) && exits(path, block)
  holds closes(path) || returns_it(path) || gives_to_task(path)

// checked: a note's extern agrees with the library's declaration it replaces
law notes_agree(note: Definition, library: Library)
  requires replaces(note, library)
  holds foreign_signature(note) == declared_signature(library, symbol(note))

// checked: verify runs no extern that isn't pure
law fuzz_only_pure(f: Definition where is_extern(it), run: VerifyRun)
  requires runs(run, f)
  holds is_pure_extern(f)

// checked: a foreign object's handle is held only where a capability may be
law handles_are_capabilities(d: Definition, n: NodeIndex)
  requires is_foreign_handle(type_of(d, n))
  holds holds_capability_only(d, n)

// a Python or Rust object is released exactly once, when its last handle goes
law released_once(run: Run, o: ForeignObject)
  requires ended(run)
  holds count(releases(run, o)) == 1 && released_after_last_handle(run, o)

// a non-Send Rust handle never reaches another task
law send_respected(run: Run, h: Handle where !is_send(rust_type(it)))
  holds len(tasks_holding(run, h)) <= 1

// checked: a CString argument holds no NUL
law cstrings_hold_no_nul(d: Definition, call: NodeIndex, i: u32)
  requires passes_cstring(d, call, i)
  holds argument(d, call, i) |> no_nul |> proven(d, _)

