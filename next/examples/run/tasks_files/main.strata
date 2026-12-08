//! Files and programs from tasks (SPEC.md 9.13): a file's read and write and a program's run wait on a helper thread, so the tasks of one carrier go on meanwhile.

use std.io.Console
use std.fs.Files
use std.process.Process

fn copied(number: Int, cap files: Files) -> Int {
  path := f".next/tasks_files_{number}.txt"
  match files.write(path, text: f"task {number} wrote this\n") {
    Ok(_) => {},
    Err(_) => return -1,
  }
  match files.read(path) {
    Ok(found) => found.byte_len().to_int(),
    Err(_) => -1,
  }
}

fn echoed(word: String, cap process: Process) -> String {
  match process.run(program: "/bin/echo", arguments: [word], input: "") {
    Ok(finished) => finished.output.trimmed(),
    Err(problem) => problem.message,
  }
}

fn main(cap console: Console, cap files: Files, cap process: Process) {
  _ := files.make_folder(".next")
  scope {
    first := spawn(on: Here) copied(number: 1, cap files)
    second := spawn(on: Here) copied(number: 2, cap files)
    said := spawn(on: Here) echoed(word: "ran", cap process)
    sizes := await (first, second)
    console.print(f"two tasks each wrote and read a file: {sizes.0} and {sizes.1} bytes")
    console.print(f"a third ran a program: {await said}")
  }
}
