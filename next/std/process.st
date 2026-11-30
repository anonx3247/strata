//! The program's arguments, environment and exit, and the programs it runs (SPEC.md 13.1).

use io.{IoError}

/// What a program that ran left: its exit code, its output and its error output.
pub type Finished = { pub code: Int, pub output: String, pub errors: String }

/// The process the program runs as.
pub trait Process: Capability {
  /// The command-line arguments, without the program's own name.
  fn arguments(self) -> List[String]
  /// A variable of the environment, when it is set.
  fn variable(self, _name: String) -> Option[String]
  /// Ends the program with an exit code.
  fn exit(mut self, _code: Int) -> Never
  /// Runs a program with arguments and a text as its standard input, and waits for it.
  fn run(mut self, _program: String, _arguments: List[String], _input: String) -> Finished ! IoError
}

/// The process the runtime gives `main`.
pub type SystemProcess = ?primitive

impl Process for SystemProcess {
  fn arguments(self) -> List[String] {
    ?primitive
  }
  fn variable(self, _name: String) -> Option[String] {
    ?primitive
  }
  fn exit(mut self, _code: Int) -> Never {
    ?primitive
  }
  fn run(mut self, _program: String, _arguments: List[String], _input: String) -> Finished ! IoError {
    ?primitive
  }
}
