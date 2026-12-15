
## State 2026-12-15 (later)
Implemented in commit 44a9e0c24 (branch unwinding, origin/blocks-left + origin/main merged). With stage1: mutex_poisoned
and examples/run/panic_unwinds end with 0 blocks under STRATA_POISON+STRATA_MEMORY.
- Cleanups: compiler/backend/mir/unwinding.strata (`routine_cleanups`, made in count.strata `counted_at`), Routine.cleanups
  keyed by the call's `defines`; module.strata `credits_step`. without_passed_along leaves out its pairs' holders;
  under shifts them; shared bodies clear them (gap: releases vary per instance).
- builder.strata: `landing_pad`, `called` (invoke when Place.unwinding), `unwind_stop_function`; main stores it in C
  global `strata_unwind_stop` (NULL = no unwinding, so the seed links).
- tasks.c: Task.unwound/unwinding/closure; task_stop unwinds once; task_panic -> task_stop when unwound.
Waiting for main's go on checks (check, examples, tests, full bootstrap) + measurements; then the PR.

## Results (end of session, 2026-12-15)
- Full bootstrap (seed = shared): fixed point holds (stages 2 and 3 same LLVM text).
- check.sh check examples tests: stopped by its 3500 s alarm (exit 142) during examples; 141 ok; `tests` not reached.
  FAIL arena_spawn_captures: 12000 blocks left. Pre-existing: same with the seed (no pads) and with origin/main's
  runtime, on this branch's core/std; not from this change (check on origin/main).
  FAIL checks_at_call: "no call of main.half goes to its entry without checks". Likely this change: check.sh greps
  `call ` in program.ll, a call with a pad is now `invoke`. Fix check.sh's grep (`call \|invoke `) or confirm.
- Measurements (base = shared-seed build, which has no pads; new = target/strata; same runtime; median of 11,
  samples in scratchpad unwinding/{calls,texts}, rebuilt: binary tree weighed by recursion; text functions in a loop):
  | calls | 1,544,492,340 -> 1,550,788,744 instructions (+0.41%) | __text 86,968 -> 92,856 (+6.8%) |
  | texts | 8,218,752,158 -> 8,220,667,684 (+0.02%) | __text 85,552 -> 90,732 (+6.1%) |
  Caveat: the seed is main's build, so base differs from new by blocks-left's changes too.
- BUGS.md entries added: shared bodies have no landing pads; stack overflow unwinds nothing.

## Next steps
1. Fix checks_at_call (grep invoke too), rerun `tools/check.sh examples` from checks_at_call on, and `tests`
   (longer alarm). Rebootstrap only if compiler code changes.
2. Open the PR (base blocks-left) with the table above and rejected options (shadow drop-list, stack maps, heap scan),
   the gaps (shared bodies, stack overflow), and the arena_spawn_captures note; message main the number.
