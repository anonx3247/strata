//! The LLVM backend, end to end: stored packages lowered to the mid-level IR, checked, printed as LLVM IR, and linked with the C runtime.

use std.fs.{Files}

use std.process.{Process}

use program.{Package}
use mir.{Program, well_formed, first_misfit}
use lower.{lower_program, lower_tests, LoweredTest}
use count.{counted_program}
use llvm_text.{llvm_text}
use link.{link}

/// Builds the program of `packages` (core first, the program's own package last) as the executable `output`, beside its LLVM IR `output.ll`. `runtime_path` is the C runtime's source. Else the problems, as messages.
pub fn build_llvm(_packages: List[Package], _runtime_path: String, _output: String, _left_out: Set[String], cap disk: Files, cap process: Process) -> Result[(), List[String]] {
  lowered := match lower_program(_packages, _left_out) {
    Ok(found) => counted_program(found),
    Err(problems) => {
      mut messages: List[String] = []
      for problem in problems {
        mut messages.push(join(problem.module.path, ".") + ": " + problem.message)
      }
      return Err(messages)
    },
  }
  write_and_link(lowered, _runtime_path, _output, cap disk, cap process)
}

/// Builds the tests of the last package whose names hold `filter` as the executable `output`: run with a test's position, it runs that test. Gives the tests, in the order of their positions.
pub fn build_tests_llvm(_packages: List[Package], _filter: String, _runtime_path: String, _output: String, cap disk: Files, cap process: Process) -> Result[List[LoweredTest], List[String]] {
  lowered := match lower_tests(_packages, _filter) {
    Ok(found) => found,
    Err(problems) => {
      mut messages: List[String] = []
      for problem in problems {
        mut messages.push(join(problem.module.path, ".") + ": " + problem.message)
      }
      return Err(messages)
    },
  }
  match write_and_link(counted_program(lowered.program), _runtime_path, _output, cap disk, cap process) {
    Ok(_) => Ok(lowered.tests),
    Err(messages) => Err(messages),
  }
}

/// A lowered program checked, written as `output.ll` and linked as `output`.
fn write_and_link(_lowered: Program, _runtime_path: String, _output: String, cap disk: Files, cap process: Process) -> Result[(), List[String]] {
  if !well_formed(_lowered) {
    return Err(["backend: the lowered program is not well formed: " + (first_misfit(_lowered) or "its entry, or a name defined twice")])
  }
  match disk.write(_output + ".ll", llvm_text(_lowered)) {
    Ok(_) => {},
    Err(problem) => {
      return Err([problem.message])
    },
  }
  match link(_output + ".ll", _runtime_path, _output, cap process) {
    Ok(_) => Ok(()),
    Err(problem) => Err([problem]),
  }
}
