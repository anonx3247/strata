//! The interim outside world: error output, environment variables, files of bytes, folders, a program run in a folder, `main`'s `Err` as the exit code 1, and a law over a function that reaches outside, which the backend leaves out.

fn checked(_done: Result[(), String], _what: String) -> Result[(), String] {
  match _done {
    Ok(_) => Ok(()),
    Err(problem) => Err(f"{_what}: {problem}"),
  }
}

fn is_there(_path: String) -> Bool {
  file_exists(_path)
}

law there_or_not(path: String)
  holds is_there(path) || !is_there(path)

fn main() -> Result[(), String] {
  print_error_line("starting")
  print_line(f"{environment_variable("NEXT_NO_SUCH_VARIABLE") is None}")
  print_line(f"{environment_variable("HOME") is Some(_)}")
  checked(make_folder(".next/outside"), "make_folder")!
  print_line(f"{is_folder(".next/outside")} {file_exists(".next/outside/bytes")}")
  checked(write_bytes(".next/outside/bytes", [0, 200, 255]), "write_bytes")!
  print_line(f"{file_exists(".next/outside/bytes")}")
  match read_bytes(".next/outside/bytes") {
    Ok(bytes) => print_line(f"{bytes.len()} bytes, the last {bytes[2]}"),
    Err(problem) => print_line(problem),
  }
  match run_program_in("/bin/ls", [], "", ".next/outside") {
    Ok((code, output, _)) => print_line(f"{code} {output.trimmed()}"),
    Err(problem) => print_line(problem),
  }
  checked(remove_file(".next/outside/bytes"), "remove_file")!
  print_line(f"{file_exists(".next/outside/bytes")}")
  Err("the end")
}
