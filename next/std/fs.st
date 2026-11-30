//! Files and folders (SPEC.md 13.1).

use io.{IoError}

/// Files and folders.
pub trait Files: Capability {
  /// The whole file at a path, as text.
  fn read(self, _path: String) -> String ! IoError
  /// Replaces the file at a path with a text, making it if needed.
  fn write(mut self, _path: String, _text: String) -> () ! IoError
  /// The names in the folder at a path, sorted.
  fn list(self, _path: String) -> List[String] ! IoError
  /// Whether a path is a folder.
  fn is_folder(self, _path: String) -> Bool
  /// Whether something is at a path.
  fn exists(self, _path: String) -> Bool
}

/// The files of the machine, which the runtime gives `main`.
pub type Disk = ?primitive

impl Files for Disk {
  fn read(self, _path: String) -> String ! IoError {
    ?primitive
  }
  fn write(mut self, _path: String, _text: String) -> () ! IoError {
    ?primitive
  }
  fn list(self, _path: String) -> List[String] ! IoError {
    ?primitive
  }
  fn is_folder(self, _path: String) -> Bool {
    ?primitive
  }
  fn exists(self, _path: String) -> Bool {
    ?primitive
  }
}
