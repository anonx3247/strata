//! The outside world through std's capabilities: error output, environment variables, files of bytes, folders, a program run, and `main`'s `Err` as the exit code 1.

use std.io.{Console, IoError}
use std.fs.Files
use std.process.Process

fn checked(done: Result[(), IoError], what: String) -> Result[(), String] {
  match done {
    Ok(_) => (),
    Err(problem) => f"{what}: {problem.message}",
  }
}

fn main(
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Result[(), String] {
  console.print_error("starting")
  console.print(f"{process.variable("NEXT_NO_SUCH_VARIABLE") is None}")
  console.print(f"{process.variable("HOME") is Some(_)}")
  checked(done: disk.make_folder(".next/outside"), what: "make_folder")!
  console.print(
    f"{disk.is_folder(".next/outside")} {disk.exists(".next/outside/bytes")}",
  )
  checked(
    done: disk.write_bytes(path: ".next/outside/bytes", contents: [0, 200, 255]),
    what: "write_bytes",
  )!
  console.print(f"{disk.exists(".next/outside/bytes")}")
  match disk.read_bytes(".next/outside/bytes") {
    Ok(bytes) => console.print(f"{bytes.len()} bytes, the last {bytes[2]}"),
    Err(problem) => console.print(problem.message),
  }
  match process.run(
    program: "/bin/ls",
    arguments: [".next/outside"],
    input: "",
  ) {
    Ok(finished) => console.print(
      f"{finished.code} {finished.output.trimmed()}",
    ),
    Err(problem) => console.print(problem.message),
  }
  checked(done: disk.remove(".next/outside/bytes"), what: "remove")!
  console.print(f"{disk.exists(".next/outside/bytes")}")
  "the end"
}
