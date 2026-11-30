//! Standard input, output and error (SPEC.md 13.1).

/// Why the outside world refused something.
pub type IoError = { pub code: Int, pub message: String }

/// Standard input, output and error.
pub trait Console: Capability {
  /// Writes a line to standard output.
  fn print(mut self, _line: String)
  /// Writes a line to standard error.
  fn print_error(mut self, _line: String)
  /// The next line of standard input, without its end, or `None` at the end.
  fn read_line(mut self) -> Option[String]
}

/// The console the runtime gives `main`.
pub type SystemConsole = ?primitive

impl Console for SystemConsole {
  fn print(mut self, _line: String) {
    ?primitive
  }
  fn print_error(mut self, _line: String) {
    ?primitive
  }
  fn read_line(mut self) -> Option[String] {
    ?primitive
  }
}
