//! Interim access to the outside world, until std's capabilities exist. The lab backend maps each function to lab code.

/// Writes `text` and a newline to standard output.
pub fn print_line(_text: String) { ?primitive }

/// The whole file at `path` as text, or why it could not be read.
pub fn read_file(_path: String) -> Result[String, String] { ?primitive }

/// Replaces the file at `path` with `text`, creating it if needed.
pub fn write_file(_path: String, _text: String) -> Result[(), String] { ?primitive }

/// The command-line arguments, without the program's own name.
pub fn arguments() -> List[String] { ?primitive }

/// The entry names of the folder at `path`, sorted.
pub fn list_folder(_path: String) -> Result[List[String], String] { ?primitive }

/// Whether `path` is a folder.
pub fn is_folder(_path: String) -> Bool { ?primitive }

/// Runs `program` with `arguments` and `input` as its standard input, and waits for it: its exit code, its output and its error output.
pub fn run_program(_program: String, _arguments: List[String], _input: String) -> Result[(s64, String, String), String] { ?primitive }

/// Runs `program` as `run_program` does, in the folder `folder`.
pub fn run_program_in(_program: String, _arguments: List[String], _input: String, _folder: String) -> Result[(s64, String, String), String] { ?primitive }

/// Writes `text` and a newline to standard error.
pub fn print_error_line(_text: String) { ?primitive }

/// The environment variable `name`, when it is set.
pub fn environment_variable(_name: String) -> Option[String] { ?primitive }

/// The whole file at `path` as bytes, or why it could not be read.
pub fn read_bytes(_path: String) -> Result[List[u8], String] { ?primitive }

/// Replaces the file at `path` with `bytes`, creating it if needed.
pub fn write_bytes(_path: String, _bytes: List[u8]) -> Result[(), String] { ?primitive }

/// Removes the file at `path`.
pub fn remove_file(_path: String) -> Result[(), String] { ?primitive }

/// Makes the folder at `path`, and the folders above it that are missing.
pub fn make_folder(_path: String) -> Result[(), String] { ?primitive }

/// Whether a file or a folder is at `path`.
pub fn file_exists(_path: String) -> Bool { ?primitive }
