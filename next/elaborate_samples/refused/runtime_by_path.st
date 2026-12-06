// expect: only core and std reach `core.runtime`
fn word() -> s64 {
  core.runtime.word_of("a")
}
