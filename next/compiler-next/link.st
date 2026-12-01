//! Linking: a program's LLVM IR text and the C runtime made an executable by `clang`.

use std.process.Process

/// Compiles the LLVM IR at `llvm_path` with the runtime's C source at `runtime_path` into the executable `output`.
pub fn link(
  llvm_path, runtime_path, output: String,
  cap process: Process,
) -> Result[(), String] {
  match process.run(
    program: "clang",
    arguments: [
      "-O1",
      "-Wno-override-module",
      "-o",
      output,
      llvm_path,
      runtime_path,
    ],
    input: "",
  ) {
    Ok(finished) => if finished.code == 0 {
      ()
    } else {
      "clang: " + finished.errors
    },
    Err(problem) => "clang: " + problem.message,
  }
}
