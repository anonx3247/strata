# std.process

The program's arguments, environment and exit, and the programs it runs (SPEC.md 13.1), over the runtime.

What a program that ran left: its exit code, its output and its error output.

```
pub type Finished = { pub code: Int, pub output: String, pub errors: String }
```

The process the program runs as.

```
pub contract Process: Capability {
  /// The command-line arguments, without the program's own name.
  fn arguments(self) -> []String
  /// A variable of the environment, when it is set.
  fn variable(self, _name: String) -> String?
  /// Ends the program with an exit code.
  fn exit(self, _code: Int) -> Never
  /// Runs a program with arguments and a text as its standard input, and waits for it.
  fn run(
    self,
    program: String,
    arguments: []String,
    input: String,
  ) -> Finished ! IoError
  /// `run`, for at most `milliseconds`: a program still running then is stopped, and the result is an error for which `stopped_at_its_limit` holds.
  fn run_within(
    self,
    program: String,
    arguments: []String,
    input: String,
    milliseconds: Int where it > 0,
  ) -> Finished ! IoError
}
```

The process the runtime gives `main`.

```
pub type SystemProcess =
  | TheSystemProcess
```

The running program's identity: two builds of one program have the same, two different programs almost never do. A cache written by one program is told apart from another's by it.

```
pub fn program_identity() -> s64
```

Whether an error of `run_within` says the program was stopped at its time limit.

```
pub fn stopped_at_its_limit(_error: IoError) -> Bool
```
