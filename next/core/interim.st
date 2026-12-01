//! Interim access to the outside world, until std's capabilities exist: each function calls the C runtime.

use runtime.{
  word_of,
  owned_of,
  runtime_print_line,
  runtime_last_error,
  runtime_read_file,
  runtime_write_file,
  runtime_argument_count,
  runtime_argument,
  runtime_is_folder,
  runtime_list_folder,
  runtime_folder_entry,
  runtime_run_argument,
  runtime_run,
  runtime_run_output,
  runtime_run_errors,
  runtime_run_folder,
  runtime_print_error_line,
  runtime_environment,
  runtime_file_exists,
  runtime_remove_file,
  runtime_make_folder,
  runtime_text_new,
  runtime_text_address,
  runtime_store_byte,
  int_word,
}

/// Writes `text` and a newline to standard output.
pub fn print_line(_text: String) {
  _ := runtime_print_line(word_of(_text))
}

/// The whole file at `path` as text, or why it could not be read.
pub fn read_file(_path: String) -> Result[String, String] {
  text := runtime_read_file(word_of(_path))
  if text == 0 {
    Err(owned_of(runtime_last_error()))
  } else {
    Ok(owned_of(text))
  }
}

/// Replaces the file at `path` with `text`, creating it if needed.
pub fn write_file(path, text: String) -> Result[(), String] {
  if runtime_write_file(path: word_of(path), text: word_of(text)) == 0 {
    Err(owned_of(runtime_last_error()))
  } else {
    ()
  }
}

/// The command-line arguments, without the program's own name.
pub fn arguments() -> List[String] {
  mut given: List[String] = []
  mut at: s64 = 0
  while at < runtime_argument_count() {
    mut given.push(owned_of(runtime_argument(at)))
    at += 1
  }
  given
}

/// The entry names of the folder at `path`, sorted.
pub fn list_folder(_path: String) -> Result[List[String], String] {
  count := runtime_list_folder(word_of(_path))
  if count < 0 {
    return Err(owned_of(runtime_last_error()))
  }
  mut names: List[String] = []
  mut at: s64 = 0
  while at < count {
    mut names.push(owned_of(runtime_folder_entry(at)))
    at += 1
  }
  names
}

/// Whether `path` is a folder.
pub fn is_folder(_path: String) -> Bool {
  runtime_is_folder(word_of(_path)) == 1
}

/// Runs `program` with `arguments` and `input` as its standard input, and waits for it: its exit code, its output and its error output.
pub fn run_program(
  program: String,
  arguments: List[String],
  input: String,
) -> Result[(s64, String, String), String] {
  _ := runtime_run_argument(word_of(program))
  for argument in arguments {
    _ := runtime_run_argument(word_of(argument))
  }
  code := runtime_run(word_of(input))
  if code < 0 {
    Err(owned_of(runtime_last_error()))
  } else {
    Ok((code, owned_of(runtime_run_output()), owned_of(runtime_run_errors())))
  }
}

/// `run_program` in the folder `folder`.
pub fn run_program_in(
  program: String,
  arguments: List[String],
  input, folder: String,
) -> Result[(s64, String, String), String] {
  _ := runtime_run_folder(word_of(folder))
  run_program(program, arguments, input)
}

/// Writes `text` and a newline to standard error.
pub fn print_error_line(_text: String) {
  _ := runtime_print_error_line(word_of(_text))
}

/// The environment variable `name`, when it is set.
pub fn environment_variable(_name: String) -> Option[String] {
  value := runtime_environment(word_of(_name))
  if value == 0 {
    None
  } else {
    Some(owned_of(value))
  }
}

/// The whole file at `path` as bytes.
pub fn read_bytes(_path: String) -> Result[List[u8], String] {
  text := runtime_read_file(word_of(_path))
  if text == 0 {
    return Err(owned_of(runtime_last_error()))
  }
  held: String = owned_of(text)
  held.bytes()
}

/// Replaces the file at `path` with `bytes`.
pub fn write_bytes(path: String, contents: List[u8]) -> Result[(), String] {
  made := runtime_text_new(int_word(contents.len()))
  mut at: s64 = 0
  for byte in contents {
    _ := runtime_store_byte(
      address: runtime_text_address(made),
      offset: at,
      value: word_of(byte),
    )
    at += 1
  }
  text: String = owned_of(made)
  if runtime_write_file(path: word_of(path), text: word_of(text)) == 0 {
    Err(owned_of(runtime_last_error()))
  } else {
    ()
  }
}

/// Removes the file at `path`.
pub fn remove_file(_path: String) -> Result[(), String] {
  if runtime_remove_file(word_of(_path)) == 0 {
    Err(owned_of(runtime_last_error()))
  } else {
    ()
  }
}

/// Makes the folder at `path` and the missing ones above it.
pub fn make_folder(_path: String) -> Result[(), String] {
  if runtime_make_folder(word_of(_path)) == 0 {
    Err(owned_of(runtime_last_error()))
  } else {
    ()
  }
}

/// Whether a file or a folder is at `path`.
pub fn file_exists(_path: String) -> Bool {
  runtime_file_exists(word_of(_path)) == 1
}
