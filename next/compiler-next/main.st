//! The `next` command: checks, views, edits, stores, builds, runs, tests
//! and verifies a package of the new language. Each command is a module of
//! its own; this one reads the command line and calls it.

use core.interim.{arguments}

use command_line.{parse_options, mistaken, usage}

use command_check

use command_view

use command_edit

use command_store

use command_build

use command_test

use verify_command

fn main() -> Int {
  options := parse_options(arguments()) except problem {
    return mistaken(["next: " + problem, usage()])
  }
  command := options.command
  if command == "check" { return command_check.command(options) }
  if command == "view" { return command_view.command(options) }
  if command == "edit" { return command_edit.command(options) }
  if command == "store" { return command_store.command(options) }
  if command == "build" || command == "run" || command == "emit" || command == "dump" { return command_build.command(options) }
  if command == "test" { return command_test.command(options) }
  if command == "verify" { return verify_command.command(options) }
  mistaken(["next: no command `" + command + "`", usage()])
}
