//! The `next` command: checks, views, edits, stores, builds, runs, tests
//! and verifies a package of the new language. Each command is a module of
//! its own; this one reads the command line and calls it.

use std.io.Console
use std.fs.Files
use std.process.Process
use command_line.{parse_options, mistaken, usage}
use command_check
use command_view
use command_holes
use command_edit
use command_store
use command_build
use command_test
use verify_command
use command_rename
use command_merge

fn main(cap console: Console, cap disk: Files, cap process: Process) -> Int {
  options := parse_options(process.arguments()) except problem {
    return mistaken(messages: ["next: " + problem, usage()], cap console)
  }
  command := options.command
  if command == "check" {
    return command_check.command(options, cap console, cap disk, cap process)
  }
  if command == "view" {
    return command_view.command(options, cap console, cap disk, cap process)
  }
  if command == "holes" {
    return command_holes.command(options, cap console, cap disk, cap process)
  }
  if command == "edit" {
    return command_edit.command(options, cap console, cap disk, cap process)
  }
  if command == "store" {
    return command_store.command(options, cap console, cap disk, cap process)
  }
  if command == "build" || command == "run" || command == "dump" {
    return command_build.command(options, cap console, cap disk, cap process)
  }
  if command == "test" {
    return command_test.command(options, cap console, cap disk, cap process)
  }
  if command == "verify" {
    return verify_command.command(options, cap console, cap disk, cap process)
  }
  if command == "merge-file" || command == "view-file" || command == "setup-git" {
    return command_merge.command(options, cap console, cap disk, cap process)
  }
  if command == "rename-parameters" {
    return command_rename.command(options, cap console, cap disk, cap process)
  }
  mistaken(
    messages: ["next: no command `" + command + "`", usage()],
    cap console,
  )
}
