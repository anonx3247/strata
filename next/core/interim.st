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
