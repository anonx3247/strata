//! Arguments and files, reached through functions that take the capabilities.

use std.io.Console
use std.fs.Files
use std.process.Process

fn saved(path, text: String, cap disk: Files) -> Bool {
  match disk.write(path, text) {
    Ok(_) => true,
    Err(_) => false,
  }
}

fn length_of_file(_path: String, cap disk: Files) -> Int {
  match disk.read(_path) {
    Ok(text) => text.byte_len().to_int(),
    Err(_) => -1,
  }
}

fn main(cap console: Console, cap disk: Files, cap process: Process) -> Int {
  given := process.arguments()
  console.print(f"{given.len()} arguments")
  for argument in given {
    console.print(argument)
  }
  if !saved(path: ".next/world.txt", text: "hello\n", cap disk) {
    return 1
  }
  present := length_of_file(".next/world.txt", cap disk)
  missing := length_of_file(".next/missing.txt", cap disk)
  console.print(f"{present} {missing}")
  console.print(f"{disk.is_folder(".next")}")
  3
}
