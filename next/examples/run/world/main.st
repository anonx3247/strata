//! The interim outside world: arguments and files, reached through functions and a closure.

fn saved(path, text: String) -> Bool {
  match write_file(path, text) {
    Ok(_) => true,
    Err(_) => false,
  }
}

fn length_of_file(_path: String) -> Int {
  match read_file(_path) {
    Ok(text) => text.byte_len(),
    Err(_) => -1,
  }
}

fn main() -> Int {
  given := arguments()
  print_line(f"{given.len()} arguments")
  for argument in given {
    print_line(argument)
  }
  if !saved(path: ".next/world.txt", text: "hello\n") {
    return 1
  }
  measure := (_path: String) -> length_of_file(_path)
  print_line(f"{measure(".next/world.txt")} {measure(".next/missing.txt")}")
  print_line(f"{is_folder(".next")}")
  3
}
