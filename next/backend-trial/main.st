//! A trial of the backend before the front end runs in the new language: reads stored packages the lab-built `next dump` wrote, and builds them through the LLVM backend. `main STORED OUTPUT RUNTIME.c`.

use literal.{read_literal, items_of}
use tree_reader.{read_package}
use program.{Package}
use backend.{build_llvm}

fn main() -> Int {
  given := arguments()
  text := match read_file(given.get(0) or "") {
    Ok(found) => found,
    Err(problem) => {
      print_line(problem)
      return 1
    },
  }
  mut packages: List[Package] = []
  for item in items_of(read_literal(text)) {
    mut packages.push(read_package(item))
  }
  match build_llvm(packages, given.get(2) or "runtime.c", given.get(1) or "program") {
    Ok(_) => 0,
    Err(messages) => {
      for message in messages {
        print_line(message)
      }
      1
    },
  }
}
