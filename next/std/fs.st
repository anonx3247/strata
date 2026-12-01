//! Files and folders (SPEC.md 13.1), over the runtime.

use core.runtime.{
  word_of,
  owned_of,
  int_word,
  runtime_read_file,
  runtime_write_file,
  runtime_last_error,
  runtime_list_folder,
  runtime_folder_entry,
  runtime_is_folder,
  runtime_file_exists,
  runtime_make_folder,
  runtime_remove_file,
  runtime_rename_file,
  runtime_text_new,
  runtime_text_address,
  runtime_store_byte,
}
use io.IoError

/// Files and folders.
pub trait Files: Capability {
  /// The whole file at a path, as text.
  fn read(self, _path: String) -> Result[String, IoError]
  /// Replaces the file at a path with a text, making it if needed.
  fn write(self, path, text: String) -> Result[(), IoError]
  /// The names in the folder at a path, sorted.
  fn list(self, _path: String) -> Result[List[String], IoError]
  /// Whether a path is a folder.
  fn is_folder(self, _path: String) -> Bool
  /// Whether something is at a path.
  fn exists(self, _path: String) -> Bool
  /// Removes the file at a path.
  fn remove(self, _path: String) -> Result[(), IoError]
  /// Puts the file at a path in another's place, in one step.
  fn rename(self, from, to: String) -> Result[(), IoError]
  /// Makes the folder at a path, and the missing ones above it.
  fn make_folder(self, _path: String) -> Result[(), IoError]
  /// The whole file at a path, as bytes.
  fn read_bytes(self, _path: String) -> Result[List[u8], IoError]
  /// Replaces the file at a path with bytes, making it if needed.
  fn write_bytes(self, path: String, contents: List[u8]) -> Result[(), IoError]
}

/// The files of the machine, which the runtime gives `main`.
pub type Disk =
  | TheDisk

/// Why the last file operation failed.
fn last_failure() -> IoError {
  IoError { code: 1, message: owned_of(runtime_last_error()) }
}

impl Files for Disk {
  fn read(self, _path: String) -> Result[String, IoError] {
    text_ := runtime_read_file(word_of(_path))
    if text_ == 0 {
      last_failure()
    } else {
      Ok(owned_of(text_))
    }
  }
  fn write(self, path, text: String) -> Result[(), IoError] {
    if runtime_write_file(path: word_of(path), text: word_of(text)) == 0 {
      last_failure()
    } else {
      ()
    }
  }
  fn list(self, _path: String) -> Result[List[String], IoError] {
    count := runtime_list_folder(word_of(_path))
    if count < 0 {
      return last_failure()
    }
    mut names: List[String] = []
    mut at: s64 = 0
    while at < count {
      mut names.push(owned_of(runtime_folder_entry(at)))
      at += 1
    }
    names
  }
  fn is_folder(self, _path: String) -> Bool {
    runtime_is_folder(word_of(_path)) == 1
  }
  fn exists(self, _path: String) -> Bool {
    runtime_file_exists(word_of(_path)) == 1
  }
  fn remove(self, _path: String) -> Result[(), IoError] {
    if runtime_remove_file(word_of(_path)) == 0 {
      last_failure()
    } else {
      ()
    }
  }
  fn rename(self, from, to: String) -> Result[(), IoError] {
    if runtime_rename_file(from: word_of(from), to: word_of(to)) == 0 {
      last_failure()
    } else {
      ()
    }
  }
  fn make_folder(self, _path: String) -> Result[(), IoError] {
    if runtime_make_folder(word_of(_path)) == 0 {
      last_failure()
    } else {
      ()
    }
  }
  fn read_bytes(self, _path: String) -> Result[List[u8], IoError] {
    text_ := runtime_read_file(word_of(_path))
    if text_ == 0 {
      return last_failure()
    }
    held: String = owned_of(text_)
    held.bytes()
  }
  fn write_bytes(self, path: String, contents: List[u8]) -> Result[(), IoError] {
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
    text_: String = owned_of(made)
    if runtime_write_file(path: word_of(path), text: word_of(text_)) == 0 {
      last_failure()
    } else {
      ()
    }
  }
}
