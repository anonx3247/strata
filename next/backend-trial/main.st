//! A trial of the backend before the front end runs in the new language: reads stored packages the lab-built `next dump` wrote, lowers them, and writes LLVM IR. `main STORED OUT.ll`.

use literal.{read_literal, items_of}
use tree_reader.{read_package}
use program.{Package}
use mir.{well_formed, first_misfit}
use lower.{lower_program}
use llvm_text.{llvm_text}

fn main() -> Int {
  given := arguments()
  stored := given.get(0) or ""
  output := given.get(1) or "out.ll"
  text := match read_file(stored) {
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
  program := match lower_program(packages) {
    Ok(found) => found,
    Err(problems) => {
      for problem in problems {
        print_line(problem.message)
      }
      return 1
    },
  }
  if !well_formed(program) {
    print_line("the lowered program is not well formed: " + (first_misfit(program) or "its entry or a name defined twice"))
    return 1
  }
  match write_file(output, llvm_text(program)) {
    Ok(_) => 0,
    Err(problem) => {
      print_line(problem)
      1
    },
  }
}
