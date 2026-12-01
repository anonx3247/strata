//! A folder without `module.st` is only a prefix: `use mem` puts `mem` in scope.

use mem

fn f() -> s64 {
  mem.pool.empty().used
}

fn g(held: mem.pool.Pool) -> s64 {
  held.used
}
