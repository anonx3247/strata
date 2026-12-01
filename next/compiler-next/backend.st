//! The LLVM backend, end to end: stored packages lowered to the mid-level IR, checked, printed as LLVM IR, and linked with the C runtime.

use program.{Package}
use mir.{well_formed, first_misfit}
use lower.{lower_program}
use count.{counted_program}
use llvm_text.{llvm_text}
use link.{link}

/// Builds the program of `packages` (core first, the program's own package last) as the executable `output`, beside its LLVM IR `output.ll`. `runtime_path` is the C runtime's source. Else the problems, as messages.
pub fn build_llvm(_packages: List[Package], _runtime_path: String, _output: String) -> Result[(), List[String]] {
  lowered := match lower_program(_packages) {
    Ok(found) => counted_program(found),
    Err(problems) => {
      mut messages: List[String] = []
      for problem in problems {
        mut messages.push(join(problem.module.path, ".") + ": " + problem.message)
      }
      return Err(messages)
    },
  }
  if !well_formed(lowered) {
    return Err(["backend: the lowered program is not well formed: " + (first_misfit(lowered) or "its entry, or a name defined twice")])
  }
  match write_file(_output + ".ll", llvm_text(lowered)) {
    Ok(_) => {},
    Err(problem) => {
      return Err([problem])
    },
  }
  match link(_output + ".ll", _runtime_path, _output) {
    Ok(_) => Ok(()),
    Err(problem) => Err([problem]),
  }
}
