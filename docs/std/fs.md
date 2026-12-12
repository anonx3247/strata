# std.fs

Files and folders (SPEC.md 13.1), over the runtime.

Files and folders.

```
pub contract Files: Capability {
  /// The whole file at a path, as text.
  fn read(self, _path: String) -> String ! IoError
  /// Replaces the file at a path with a text, making it if needed.
  fn write(self, path, text: String) -> () ! IoError
  /// The names in the folder at a path, sorted.
  fn list(self, _path: String) -> []String ! IoError
  /// Whether a path is a folder.
  fn is_folder(self, _path: String) -> Bool
  /// Whether something is at a path.
  fn exists(self, _path: String) -> Bool
  /// Removes the file at a path.
  fn remove(self, _path: String) -> () ! IoError
  /// Puts the file at a path in another's place, in one step.
  fn rename(self, from, to: String) -> () ! IoError
  /// Makes the folder at a path, and the missing ones above it.
  fn make_folder(self, _path: String) -> () ! IoError
  /// The whole file at a path, as bytes.
  fn read_bytes(self, _path: String) -> []u8 ! IoError
  /// Replaces the file at a path with bytes, making it if needed.
  fn write_bytes(self, path: String, contents: []u8) -> () ! IoError
}
```

The files of the machine, which the runtime gives `main`.

```
pub type Disk =
  | TheDisk
```
