//! `mem.pool`, beside its folder's own module.

pub type Pool = { pub used: s64 }

pub fn empty() -> Pool {
  Pool { used: 0 }
}

pub fn size(_pool: Pool) -> s64 {
  _pool.used
}
