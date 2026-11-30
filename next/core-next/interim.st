//! Interim access to the outside world, until std's capabilities exist: each function calls the C runtime.

use runtime.{word_of, value_of, runtime_print_line, runtime_last_error, runtime_read_file, runtime_write_file, runtime_argument_count, runtime_argument, runtime_is_folder, runtime_list_folder, runtime_folder_entry, runtime_run_argument, runtime_run, runtime_run_output, runtime_run_errors}

/// Writes `text` and a newline to standard output.
pub fn print_line(_text: String) {
  _ := runtime_print_line(word_of(_text))
}

/// The whole file at `path` as text, or why it could not be read.
pub fn read_file(_path: String) -> Result[String, String] {
  text := runtime_read_file(word_of(_path))
  if text == 0 {
    Err(value_of(runtime_last_error()))
  } else {
    Ok(value_of(text))
  }
}

/// Replaces the file at `path` with `text`, creating it if needed.
pub fn write_file(_path: String, _text: String) -> Result[(), String] {
  if runtime_write_file(word_of(_path), word_of(_text)) == 0 {
    Err(value_of(runtime_last_error()))
  } else {
    Ok(())
  }
}

/// The command-line arguments, without the program's own name.
pub fn arguments() -> List[String] {
  mut given: List[String] = []
  mut at: s64 = 0
  while at < runtime_argument_count() {
    mut given.push(value_of(runtime_argument(at)))
    at += 1
  }
  given
}

/// The entry names of the folder at `path`, sorted.
pub fn list_folder(_path: String) -> Result[List[String], String] {
  count := runtime_list_folder(word_of(_path))
  if count < 0 {
    return Err(value_of(runtime_last_error()))
  }
  mut names: List[String] = []
  mut at: s64 = 0
  while at < count {
    mut names.push(value_of(runtime_folder_entry(at)))
    at += 1
  }
  Ok(names)
}

/// Whether `path` is a folder.
pub fn is_folder(_path: String) -> Bool {
  runtime_is_folder(word_of(_path)) == 1
}

/// Runs `program` with `arguments` and `input` as its standard input, and waits for it: its exit code, its output and its error output.
pub fn run_program(_program: String, _arguments: List[String], _input: String) -> Result[(s64, String, String), String] {
  _ := runtime_run_argument(word_of(_program))
  for argument in _arguments {
    _ := runtime_run_argument(word_of(argument))
  }
  code := runtime_run(word_of(_input))
  if code < 0 {
    Err(value_of(runtime_last_error()))
  } else {
    Ok((code, value_of(runtime_run_output()), value_of(runtime_run_errors())))
  }
}
