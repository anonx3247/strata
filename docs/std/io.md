# std.io

Standard input, output and error (SPEC.md 13.1), over the runtime.

Why the outside world refused something.

```
pub type IoError = { pub code: Int, pub message: String }
```

Standard input, output and error.

```
pub contract Console: Capability {
  /// Writes a line to standard output.
  fn print(self, _line: String)
  /// Writes a line to standard error.
  fn print_error(self, _line: String)
  /// The next line of standard input, without its end, or `None` at the end.
  fn read_line(self) -> String?
}
```

The console the runtime gives `main`.

```
pub type SystemConsole =
  | TheSystemConsole
```
