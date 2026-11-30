//! Interim access to the outside world, until std's capabilities exist: each function calls the C runtime.

/// Writes `text` and a newline to standard output.
pub fn print_line(_text: String) {
  _ := strata_print_line(word_of(_text))
}

/// The whole file at `path` as text, or why it could not be read.
pub fn read_file(_path: String) -> Result[String, String] {
  text := strata_read_file(word_of(_path))
  if text == 0 {
    Err(value_of(strata_last_error()))
  } else {
    Ok(value_of(text))
  }
}

/// Replaces the file at `path` with `text`, creating it if needed.
pub fn write_file(_path: String, _text: String) -> Result[(), String] {
  if strata_write_file(word_of(_path), word_of(_text)) == 0 {
    Err(value_of(strata_last_error()))
  } else {
    Ok(())
  }
}

/// The command-line arguments, without the program's own name.
pub fn arguments() -> List[String] {
  mut given: List[String] = []
  mut at: s64 = 0
  while at < strata_argument_count() {
    mut given.push(value_of(strata_argument(at)))
    at += 1
  }
  given
}

/// The entry names of the folder at `path`, sorted.
pub fn list_folder(_path: String) -> Result[List[String], String] {
  count := strata_list_folder(word_of(_path))
  if count < 0 {
    return Err(value_of(strata_last_error()))
  }
  mut names: List[String] = []
  mut at: s64 = 0
  while at < count {
    mut names.push(value_of(strata_folder_entry(at)))
    at += 1
  }
  Ok(names)
}

/// Whether `path` is a folder.
pub fn is_folder(_path: String) -> Bool {
  strata_is_folder(word_of(_path)) == 1
}

/// Runs `program` with `arguments` and `input` as its standard input, and waits for it: its exit code, its output and its error output.
pub fn run_program(_program: String, _arguments: List[String], _input: String) -> Result[(s64, String, String), String] { ?primitive }
