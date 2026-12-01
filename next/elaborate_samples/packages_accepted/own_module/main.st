//! `use mem` reaches the folder's own module; `use mem.{…}` may name submodules.

use mem
use mem.{pool as region}

fn f() -> s64 {
  mem.total() + mem.pool.size(mem.pool.empty())
}

fn g(held: mem.pool.Pool) -> s64 {
  held.used
}
