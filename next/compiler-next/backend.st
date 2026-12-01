//! The LLVM backend, end to end: stored packages lowered to the mid-level IR, checked, printed as LLVM IR, and linked with the C runtime.

use std.fs.Files
use std.process.Process
use program.Package
use mir.{Program, well_formed, first_misfit}
use lower.{lower_program, lower_tests, LoweredTest}
use count.counted_program
use llvm_text.llvm_text
use link.link

/// Builds the program of `packages` (core first, the program's own package last) as the executable `output`, beside its LLVM IR `output.ll`. `runtime_path` is the C runtime's source. Else the problems, as messages.
pub fn build_llvm(
  packages: List[Package],
  runtime_path, output: String,
  left_out: Set[String],
  cap disk: Files,
  cap process: Process,
) -> Result[(), List[String]] {
  lowered := match lower_program(packages, left_out) {
    Ok(found) => counted_program(found),
    Err(problems) => {
      mut messages: List[String] = []
      for problem in problems {
        mut messages.push(
          join(parts: problem.module.path, separator: ".")
            + ": "
            + problem.message,
        )
      }
      return messages
    },
  }
  write_and_link(lowered, runtime_path, output, cap disk, cap process)
}

/// Builds the tests of the last package whose names hold `filter` as the executable `output`: run with a test's position, it runs that test. Gives the tests, in the order of their positions.
pub fn build_tests_llvm(
  packages: List[Package],
  filter, runtime_path, output: String,
  cap disk: Files,
  cap process: Process,
) -> Result[List[LoweredTest], List[String]] {
  lowered := match lower_tests(packages, filter) {
    Ok(found) => found,
    Err(problems) => {
      mut messages: List[String] = []
      for problem in problems {
        mut messages.push(
          join(parts: problem.module.path, separator: ".")
            + ": "
            + problem.message,
        )
      }
      return messages
    },
  }
  match write_and_link(
    lowered: counted_program(lowered.program),
    runtime_path,
    output,
    cap disk,
    cap process,
  ) {
    Ok(_) => lowered.tests,
    Err(messages) => messages,
  }
}

/// A lowered program checked, written as `output.ll` and linked as `output`.
fn write_and_link(
  lowered: Program,
  runtime_path, output: String,
  cap disk: Files,
  cap process: Process,
) -> Result[(), List[String]] {
  if !well_formed(lowered) {
    return Err(
      [
        "backend: the lowered program is not well formed: "
          + (first_misfit(lowered) or "its entry, or a name defined twice"),
      ],
    )
  }
  match disk.write(path: output + ".ll", text: llvm_text(lowered)) {
    Ok(_) => {},
    Err(problem) => {
      return Err([problem.message])
    },
  }
  match link(llvm_path: output + ".ll", runtime_path, output, cap process) {
    Ok(_) => (),
    Err(problem) => Err([problem]),
  }
}
