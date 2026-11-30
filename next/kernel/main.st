//! The kernel's tests: the classic goals proven, and false statements refused.
use library.{base_library}
use kernel_core.{constant_count, inductive_count}

fn main() -> Int {
  match base_library() {
    Ok(library) => {
      print_line(f"base library: {constant_count(library.environment)} constants, {inductive_count(library.environment)} inductive types")
      0
    },
    Err(error) => {
      print_line(f"{error.step}: {error.reason} ({error.goal})")
      1
    },
  }
}
