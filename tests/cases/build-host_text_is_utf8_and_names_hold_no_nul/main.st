from std.fs use Disk, Files, OtherFsError
from std.io use Console
from std.process use Process, Environment, Launcher, Commands

/// Text from outside the program: from files, a program's output, standard
/// input, variables and arguments. A path or argument holding a NUL byte.
fn main(disk: Disk, mut console: Console, process: Process, mut launcher: Launcher) {
  if process.args().contains("all") {
    print(mut console.read_all())
    return
  }
  print(disk.read("bad.txt"))
  print(disk.read_bytes("bad.txt"))
  print(match disk.read("secret" + chr(0) + ".txt") {
    Ok(text) => f"read: {text}",
    Err(OtherFsError { message, .. }) => f"error: {message}",
    Err(e) => f"error: {e}",
  })
  print(disk.exists("secret" + chr(0) + ".txt"))
  print(process.args().map(a -> byte_len(a)))
  print(bytes_in(process.var("BAD")))
  print(match mut launcher.run("cat", ["bad.txt"], "") {
    Ok(f) => f"ran: {f.out}",
    Err(e) => f"can't: {e}",
  })
  print(match mut launcher.run("echo", ["a" + chr(0) + "b"], "") {
    Ok(f) => f"ran: {f.out}",
    Err(e) => f"can't: {e}",
  })
  print(bytes_in(mut console.read_line()))
}

/// How many bytes the text has, -1 for none.
fn bytes_in(text: Option[String]) -> Int {
  match text {
    Some(t) => byte_len(t),
    None => -1,
  }
}
