//! Files and folders (SPEC.md 13.1), over the runtime.

use core.runtime.{word_of, value_of, runtime_read_file, runtime_write_file, runtime_last_error, runtime_list_folder, runtime_folder_entry, runtime_is_folder, runtime_file_exists}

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
pub type Disk =
  | TheDisk

/// Why the last file operation failed.
fn last_failure() -> IoError {
  IoError { code: 1, message: value_of(runtime_last_error()) }
}

impl Files for Disk {
  fn read(self, _path: String) -> String ! IoError {
    text := runtime_read_file(word_of(_path))
    if text == 0 {
      Err(last_failure())
    } else {
      Ok(value_of(text))
    }
  }
  fn write(mut self, _path: String, _text: String) -> () ! IoError {
    if runtime_write_file(word_of(_path), word_of(_text)) == 0 {
      Err(last_failure())
    } else {
      Ok(())
    }
  }
  fn list(self, _path: String) -> List[String] ! IoError {
    count := runtime_list_folder(word_of(_path))
    if count < 0 {
      return Err(last_failure())
    }
    mut names: List[String] = []
    mut at: s64 = 0
    while at < count {
      mut names.push(value_of(runtime_folder_entry(at)))
      at += 1
    }
    Ok(names)
  }
  fn is_folder(self, _path: String) -> Bool {
    runtime_is_folder(word_of(_path)) == 1
  }
  fn exists(self, _path: String) -> Bool {
    runtime_file_exists(word_of(_path)) == 1
  }
}
