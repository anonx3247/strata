# std.cli

Command-line options read into a record, and commands into a sum, by `derive CommandLine` (SPEC.md 13.2).

```
use std.io.Console
use std.cli.CommandLine

/// Greets, or counts.
derive CommandLine for
type Tool =
  /// Greets someone, a number of times.
  | Greet {
    /// Who is greeted.
    name: String,
    /// -t How many times (once when not given).
    times: Int?,
    /// Shout the greeting.
    loud: Bool,
    /// --also Someone else greeted too.
    others: []String,
  }
  /// Counts up to a number.
  | Count {
    /// Where counting stops.
    upto: Int,
  }

fn main(tool: Tool, cap console: Console) { … }
```

`tool greet ada -t 2 --also bo` gives `Greet { name: "ada", times: Some(2), loud: false, others: ["bo"] }`. `tool --help` lists the commands, `tool greet --help` prints greet's usage; a mistake prints its message and that usage on standard error, and the program exits with 2.

A record's field is, by its type:

- `Bool`: a flag, `--name`, false unless given.
- `T?`: an option, `--name VALUE` or `--name=VALUE`, `None` unless given; an optional argument when its doc starts with `[NAME]`.
- `T`: a required argument, in field order.
- `[]T`: the arguments left; an option given any number of times when its doc starts with its flag (`--also`); the arguments after `--` when its doc starts with `--`.

`T` is `String` or `Int`. A doc may start with `-x`, a short name. Names are written in kebab case: `dry_run` is `--dry-run`, `MergeFile` is `merge-file`. A sum's members are records or atoms.

Reading works in two passes over a record's fields, each field's type implementing `CommandLine`: the first adds each field's `Spec` (its flag, short name, help and `Shape`), the words are then split by them (`given_by`), and the second reads each field's value.

```
/// The value `words` give for a type deriving `CommandLine`, `program` naming the command in its usage.
pub fn parsed[T: CommandLine](program: String, words: []String) -> T ! Refusal

/// The value the program's arguments give, read before `main` runs: `--help` prints the usage and ends the program with 0; a mistake prints the message and the usage on standard error and ends it with 2.
pub fn command_line[T: CommandLine](cap console: Console, cap process: Process) -> T

/// Why a command line was not read: `--help` was asked, or it is mistaken; with the usage of the command it was for.
pub type Refusal =
  | HelpAsked { pub usage: String }
  | Mistaken { pub message: String, pub usage: String }

/// Prints a refusal; the exit code: 0 for `--help`, 2 for a mistake.
pub fn refused(refusal: Refusal, cap console: Console) -> Int
```
