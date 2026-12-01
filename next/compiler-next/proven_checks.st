//! The run-time checks a build leaves out (SPEC.md 7.6, 8.1): those whose obligations `strata.proofs` holds as proven for the code being built. A verdict counts only when its definition's code hash, and the hash of everything its proofs read, are the ones it was found with.
//! A proof takes each loop invariant of its function as a fact, and the backend runs no invariant: so a function with an invariant that is not proven keeps every check.

use program.Package
use proof_cache.{CachedVerdict, CachedProven, prover_version, load}
use obligation_walk.{start_walk, code_hash_of, current_hash}

/// The key of an `assert`'s check: the function's key and the statement's node.
pub fn assert_check(function: String, node: Int) -> String {
  f"{function} assert {node}"
}

/// The key of a function's `ensures` checks, all of them.
pub fn ensures_check(_function: String) -> String {
  f"{_function} ensures"
}

/// The checks to leave out of a build of the packages, the last of them kept in `folder`: each `assert` whose every obligation is proven, and the `ensures` of each function whose every `ensures` obligation, at every return, is proven.
pub fn proven_checks(packages: List[Package], folder: String) -> Set[String] {
  mut left_out: Set[String] = Set {}
  cache := load(folder, prover: prover_version())
  if cache.definitions.len() == 0 {
    return left_out
  }
  mut entries: Dict[String, List[CachedVerdict]] = Dict {}
  for entry in cache.verdicts {
    longer := (entries.get(entry.definition) or []) + [entry]
    mut entries.insert(key: entry.definition, value: longer)
  }
  mut walk := start_walk(packages, hashing: true)
  for kept in cache.definitions {
    placed := walk.places.get(kept.definition) or continue
    if code_hash_of(mut walk, placed) != kept.code_hash {
      continue
    }
    mut stands := true
    for read in kept.depends {
      if stands && current_hash(mut walk, origin: read.origin) != read.stamp {
        stands = false
      }
    }
    found := entries.get(kept.definition) or []
    if !stands
      || found.any(
        entry -> (entry.what == 4 || entry.what == 5)
          && entry.kind != CachedProven,
      ) {
      continue
    }
    mut ensured := 0
    mut all_ensured := true
    mut asserted: Dict[Int, Bool] = Dict {}
    for entry in found {
      proven := entry.kind == CachedProven
      if entry.what == 1 {
        ensured += 1
        all_ensured = all_ensured && proven
      } else if entry.what == 3 {
        before := asserted.get(entry.node) or true
        mut asserted.insert(key: entry.node, value: before && proven)
      }
    }
    if ensured > 0 && all_ensured {
      mut left_out.insert(ensures_check(kept.definition))
    }
    for item in asserted.items() {
      if item.1 {
        mut left_out.insert(
          assert_check(function: kept.definition, node: item.0),
        )
      }
    }
  }
  left_out
}
