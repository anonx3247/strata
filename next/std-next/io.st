//! Standard input, output and error (SPEC.md 13.1), over the runtime.

use core.runtime.{word_of, owned_of, runtime_print_line, runtime_print_error_line, runtime_read_line}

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
pub type SystemConsole =
  | TheSystemConsole

impl Console for SystemConsole {
  fn print(mut self, _line: String) {
    _ := runtime_print_line(word_of(_line))
  }
  fn print_error(mut self, _line: String) {
    _ := runtime_print_error_line(word_of(_line))
  }
  fn read_line(mut self) -> Option[String] {
    line := runtime_read_line()
    if line == 0 {
      None
    } else {
      Some(owned_of(line))
    }
  }
}
