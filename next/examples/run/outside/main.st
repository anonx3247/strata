//! The interim outside world: error output, environment variables, files of bytes, folders, a program run in a folder, `main`'s `Err` as the exit code 1, and a law over a function that reaches outside, which the backend leaves out.

fn checked(done: Result[(), String], what: String) -> Result[(), String] {
  match done {
    Ok(_) => (),
    Err(problem) => f"{what}: {problem}",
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
  checked(done: make_folder(".next/outside"), what: "make_folder")!
  print_line(
    f"{is_folder(".next/outside")} {file_exists(".next/outside/bytes")}",
  )
  checked(
    done: write_bytes(path: ".next/outside/bytes", contents: [0, 200, 255]),
    what: "write_bytes",
  )!
  print_line(f"{file_exists(".next/outside/bytes")}")
  match read_bytes(".next/outside/bytes") {
    Ok(bytes) => print_line(f"{bytes.len()} bytes, the last {bytes[2]}"),
    Err(problem) => print_line(problem),
  }
  match run_program_in(
    program: "/bin/ls",
    arguments: [],
    input: "",
    folder: ".next/outside",
  ) {
    Ok((code, output, _)) => print_line(f"{code} {output.trimmed()}"),
    Err(problem) => print_line(problem),
  }
  checked(done: remove_file(".next/outside/bytes"), what: "remove_file")!
  print_line(f"{file_exists(".next/outside/bytes")}")
  "the end"
}
