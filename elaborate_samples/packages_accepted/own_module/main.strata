//! `use mem` reaches the folder's own module; `use mem.{…}` may name submodules.

use mem
use mem.{pool as region}

fn f() -> s64 {
  mem.total() + region.size(region.empty())
}

fn g(held: region.Pool) -> s64 {
  held.used
}
