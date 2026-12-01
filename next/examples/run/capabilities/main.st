//! std's capabilities given to `main`: the console, the files and the process, each passed on as `cap`.

use std.io.Console
use std.fs.Files
use std.process.Process

fn report(line: String, cap console: Console) {
  console.print(line)
}

fn saved(path, text: String, cap files: Files) -> Bool {
  match files.write(path, text) {
    Ok(_) => true,
    Err(_) => false,
  }
}

fn main(cap console: Console, cap files: Files, cap process: Process) {
  report(line: "started", cap console)
  console.print(f"{process.arguments().len()} arguments")
  console.print(f"{process.variable("NEXT_NO_SUCH_VARIABLE") is None}")
  console.print(
    f"{saved(path: ".next/capabilities.txt", text: "kept\n", cap files)}",
  )
  match files.read(".next/capabilities.txt") {
    Ok(text) => console.print(text.trimmed()),
    Err(problem) => console.print(problem.message),
  }
  console.print(f"{files.is_folder(".next")} {files.exists(".next/none")}")
  match process.run(program: "/bin/echo", arguments: ["ran"], input: "") {
    Ok(finished) => console.print(
      f"{finished.code} {finished.output.trimmed()}",
    ),
    Err(problem) => console.print(problem.message),
  }
  console.print_error("to the error output")
}
