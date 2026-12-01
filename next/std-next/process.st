//! The program's arguments, environment and exit, and the programs it runs (SPEC.md 13.1), over the runtime.

use core.runtime.{word_of, value_of, owned_of, int_of, int_word, runtime_argument_count, runtime_argument, runtime_environment, runtime_exit, runtime_run_argument, runtime_run, runtime_run_output, runtime_run_errors, runtime_last_error}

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
pub type SystemProcess =
  | TheSystemProcess

impl Process for SystemProcess {
  fn arguments(self) -> List[String] {
    mut given: List[String] = []
    mut at: s64 = 0
    while at < runtime_argument_count() {
      mut given.push(owned_of(runtime_argument(at)))
      at += 1
    }
    given
  }
  fn variable(self, _name: String) -> Option[String] {
    value := runtime_environment(word_of(_name))
    if value == 0 {
      None
    } else {
      Some(owned_of(value))
    }
  }
  fn exit(mut self, _code: Int) -> Never {
    value_of(runtime_exit(int_word(_code)))
  }
  fn run(mut self, _program: String, _arguments: List[String], _input: String) -> Finished ! IoError {
    _ := runtime_run_argument(word_of(_program))
    for argument in _arguments {
      _ := runtime_run_argument(word_of(argument))
    }
    code := runtime_run(word_of(_input))
    if code < 0 {
      Err(IoError { code: 1, message: owned_of(runtime_last_error()) })
    } else {
      Ok(Finished { code: int_of(code), output: owned_of(runtime_run_output()), errors: owned_of(runtime_run_errors()) })
    }
  }
}
