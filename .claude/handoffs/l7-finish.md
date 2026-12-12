# l7-finish (2026-12-12)

- PR 1 #1248 merged (REBUILD.md L7 done, GAPS leftovers, status file).
- PR 2 branch l7-move, worktree .claude/worktrees/l7-move: lab removed, next/* to root.
  - old/std/*.strata.old: lab std as text via installed strata 0.5.8 (`view M --proofs`; target/strata is too old to read sqlite/python/rust/ts).
  - Decisions: binary `strata`; env NEXT_* -> STRATA_*; `.next/` package folders -> `.strata/`; defaults core/, std beside core, runtime/runtime.c, or under $STRATA_HOME; ~/.cache/strata-next (seed, runtime cache) kept.
