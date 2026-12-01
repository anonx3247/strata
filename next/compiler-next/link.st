//! Linking: a program's LLVM IR text and the C runtime made an executable by `clang`.

use std.process.{Process}

/// Compiles the LLVM IR at `llvm_path` with the runtime's C source at `runtime_path` into the executable `output`.
pub fn link(_llvm_path: String, _runtime_path: String, _output: String, cap process: Process) -> Result[(), String] {
  match process.run("clang", ["-O1", "-Wno-override-module", "-o", _output, _llvm_path, _runtime_path], "") {
    Ok(finished) => if finished.code == 0 {
      Ok(())
    } else {
      Err("clang: " + finished.errors)
    },
    Err(problem) => Err("clang: " + problem.message),
  }
}
