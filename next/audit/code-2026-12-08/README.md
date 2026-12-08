# Code audit (2026-12-08)

A read-only audit of `next/compiler-next/` and `next/runtime/` at `origin/main` `17dfccd6` (#1045): correctness bugs, soundness holes, drift from SPEC.md and REBUILD.md, and CLAUDE.md rule breaches. Nothing was built or run; each finding comes from reading the code. CONFIRMED findings were traced in the code; PLAUSIBLE ones were not fully traced. `core/` and `std/` were left out.

| Report | Area | High | Medium | Low |
|---|---|---|---|---|
| [verification-kernel.md](verification-kernel.md) | kernel, evidence, ladder, proof cache, proven checks | 2 | 4 | 7 |
| [verification-smt.md](verification-smt.md) | SMT, obligations, static, fuzz | 2 | 2 | 3 |
| [elaborate.md](elaborate.md) | elaborate | 2 | 3 | 5 |
| [backend.md](backend.md) | lower, MIR, LLVM text | 0 | 2 | 6 |
| [syntax-parse.md](syntax-parse.md) | lexer, parser | 2 | 4 | 10 |
| [laws.md](laws.md) | laws | 4 | 12 | 11 |
| [runtime.md](runtime.md) | runtime.c, tasks.c | 4 | 6 | 12 |
| [print.md](print.md) | print | 0 | 3 | 3 |
| [storage-package-bytes.md](storage-package-bytes.md) | storage, package, bytes | 0 | 3 | 6 |
| [command-tools.md](command-tools.md) | command, tools (light pass) | 0 | 1 | 3 |

No critical findings. The kernel core (`kernel/core.strata`) was read in full, and no way to prove a false statement through it was found.

## High findings checked again by reading the code

- `continue` drops a pass from an explicit `decreases` obligation (`verification/obligation/walk.strata:2783`, `:3767`): a loop that never ends is proven to end.
- `verify --rung kernel` reuses cached verdicts whatever rung found them (`command/verify.strata:299`).
- `is_capability` looks inside `Option` and `Result` only (`elaborate/infer.strata:3830`), so `Box[Files]`, `[]Files` and sum members holding a capability are accepted.
- `proven_is_true` and `proven_holds` require only `entry.kind == CachedProven` (`laws/run.strata:185-203`).
- The keyword list differs from SPEC 1.3 (`syntax/lex.strata:705`).
- A channel buffer's `calloc` is unchecked (`runtime/tasks.c:1629`).

## Not covered closely

- `backend/mir/count.strata` (reference counts) and most of `backend/lower/module.strata`.
- About half of `elaborate/`: `infer`, `declare`, `settle` and `types` were read in part.
