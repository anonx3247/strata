// expect: the capability `io.files` is passed and never used
use std.io.{Console}
use std.fs.{Files}
fn report(cap io: { console: Console, files: Files }) {
  io.console.print("checked")
}
