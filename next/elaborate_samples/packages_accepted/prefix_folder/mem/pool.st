//! A module of a folder without its own module.

pub type Pool = { pub used: s64 }

pub fn empty() -> Pool {
  Pool { used: 0 }
}
